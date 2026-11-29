package main

import (
	"context"
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gdamore/tcell/v2"
	"github.com/rivo/tview"
)

const panelHeight = 8

type stationState struct {
	station    stationMatch
	departures []timedDeparture
	fetchedAt  time.Time
	err        error
}

type tui struct {
	app             *tview.Application
	refreshInterval time.Duration

	mu     sync.RWMutex
	cfg    config
	states []*stationState

	header    *tview.TextView
	boardArea *tview.Flex
	empty     *tview.TextView
	status    *tview.TextView
	root      *tview.Flex
	panels    []*tview.Table
	focused   int

	refreshRequests chan struct{}
	refreshing      atomic.Bool
}

func runTUI(refreshInterval time.Duration) error {
	cfg, err := loadConfig()
	if err != nil {
		fmt.Fprintf(os.Stderr, "warning: %v\n", err)
		cfg = config{}
	}

	app := tview.NewApplication()
	ui := newTUI(app, refreshInterval, cfg)

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go ui.run(ctx)

	return app.SetRoot(ui.root, true).Run()
}

func newTUI(app *tview.Application, refreshInterval time.Duration, cfg config) *tui {
	ui := &tui{
		app:             app,
		refreshInterval: refreshInterval,
		cfg:             cfg,
		refreshRequests: make(chan struct{}, 1),
	}

	ui.header = tview.NewTextView().
		SetText("SBB Departures").
		SetTextAlign(tview.AlignCenter).
		SetTextColor(tcell.ColorWhite)
	ui.header.SetBackgroundColor(tcell.ColorDarkSlateGray)

	ui.boardArea = tview.NewFlex().SetDirection(tview.FlexRow)
	ui.empty = tview.NewTextView().
		SetTextAlign(tview.AlignCenter).
		SetTextColor(tcell.ColorGray)
	ui.status = tview.NewTextView().
		SetDynamicColors(true).
		SetTextColor(tcell.ColorLightGray)

	ui.root = tview.NewFlex().SetDirection(tview.FlexRow).
		AddItem(ui.header, 1, 0, false).
		AddItem(ui.boardArea, 0, 1, true).
		AddItem(ui.status, 1, 0, false)

	ui.states = make([]*stationState, 0, len(cfg.Stations))
	for _, station := range cfg.Stations {
		ui.states = append(ui.states, &stationState{station: station})
	}
	ui.rebuildBoard()

	app.SetInputCapture(ui.handleKey)
	return ui
}

func (ui *tui) run(ctx context.Context) {
	ui.requestRefresh(ctx)

	refreshTicker := time.NewTicker(ui.refreshInterval)
	defer refreshTicker.Stop()
	countdownTicker := time.NewTicker(time.Second)
	defer countdownTicker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-refreshTicker.C:
			ui.requestRefresh(ctx)
		case <-ui.refreshRequests:
			ui.requestRefresh(ctx)
		case <-countdownTicker.C:
			ui.app.QueueUpdateDraw(func() {
				ui.renderAll()
			})
		}
	}
}

func (ui *tui) requestRefresh(ctx context.Context) {
	if !ui.refreshing.CompareAndSwap(false, true) {
		return
	}

	stations := ui.stationSnapshot()
	if len(stations) == 0 {
		ui.refreshing.Store(false)
		ui.app.QueueUpdateDraw(func() {
			ui.updateStatus(time.Now())
		})
		return
	}

	started := time.Now()
	go func() {
		defer ui.refreshing.Store(false)
		results := fetchAllBoards(ctx, stations)
		ui.app.QueueUpdateDraw(func() {
			ui.applyResults(results, started)
		})
	}()
}

func (ui *tui) stationSnapshot() []stationMatch {
	ui.mu.RLock()
	defer ui.mu.RUnlock()

	stations := make([]stationMatch, len(ui.cfg.Stations))
	copy(stations, ui.cfg.Stations)
	return stations
}

func (ui *tui) applyResults(results []boardResult, fetchedAt time.Time) {
	for _, result := range results {
		idx := ui.stationIndex(result.Station.ID)
		if idx < 0 {
			continue
		}

		state := ui.states[idx]
		if result.Err != nil {
			// Keep the last good rows and surface the failure in the title and
			// status bar.
			state.err = result.Err
			ui.renderPanel(idx)
			continue
		}

		state.err = nil
		state.departures = timedDepartures(result.Departures)
		if len(state.departures) > limit {
			state.departures = state.departures[:limit]
		}
		state.fetchedAt = fetchedAt
		ui.renderPanel(idx)
	}
	ui.updateStatus(fetchedAt)
}

func (ui *tui) stationIndex(id string) int {
	for i, state := range ui.states {
		if state.station.ID == id {
			return i
		}
	}
	return -1
}

func (ui *tui) rebuildBoard() {
	ui.boardArea.Clear()
	ui.panels = make([]*tview.Table, 0, len(ui.states))

	if len(ui.states) == 0 {
		ui.empty.SetText("No stations configured.\nPress a to add one.")
		ui.boardArea.AddItem(ui.empty, 0, 1, false)
		ui.focused = 0
		ui.app.SetFocus(ui.empty)
		ui.updateStatus(time.Time{})
		return
	}

	for i := range ui.states {
		panel := tview.NewTable().SetSelectable(false, false)
		panel.SetBorder(true)
		panel.SetBorderPadding(0, 0, 1, 1)
		ui.panels = append(ui.panels, panel)
		ui.boardArea.AddItem(panel, panelHeight, 0, false)
		ui.renderPanel(i)
	}
	if ui.focused >= len(ui.panels) {
		ui.focused = len(ui.panels) - 1
	}
	if ui.focused < 0 {
		ui.focused = 0
	}
	ui.updateFocus()
	ui.updateStatus(time.Time{})
}

func (ui *tui) renderAll() {
	for i := range ui.panels {
		ui.renderPanel(i)
	}
}

func (ui *tui) renderPanel(idx int) {
	if idx < 0 || idx >= len(ui.panels) || idx >= len(ui.states) {
		return
	}

	state := ui.states[idx]
	panel := ui.panels[idx]
	panel.Clear()

	title := " " + state.station.Name + " "
	if state.err != nil {
		title = " ⚠ " + state.station.Name + " "
		panel.SetTitleColor(tcell.ColorRed)
	} else {
		panel.SetTitleColor(tcell.ColorWhite)
	}
	panel.SetTitle(title)

	headerStyle := func(text string, align int) *tview.TableCell {
		return tview.NewTableCell(text).
			SetTextColor(tcell.ColorYellow).
			SetAttributes(tcell.AttrBold).
			SetAlign(align).
			SetSelectable(false)
	}
	panel.SetCell(0, 0, headerStyle("Line", tview.AlignLeft))
	panel.SetCell(0, 1, headerStyle("Direction", tview.AlignLeft).SetExpansion(1))
	panel.SetCell(0, 2, headerStyle("Departs", tview.AlignRight))
	panel.SetCell(0, 3, headerStyle("In", tview.AlignRight))

	if len(state.departures) == 0 {
		text := "No departures"
		if state.err != nil {
			text = "Unavailable"
		}
		panel.SetCell(1, 1, tview.NewTableCell(text).SetTextColor(tcell.ColorGray))
		return
	}

	for row, dep := range state.departures {
		row++
		panel.SetCell(row, 0, tview.NewTableCell(lineLabel(dep.departure)).SetTextColor(tcell.ColorWhite))
		panel.SetCell(row, 1, tview.NewTableCell(dep.To).SetTextColor(tcell.ColorWhite).SetExpansion(1))
		panel.SetCell(row, 2, tview.NewTableCell(dep.dep.Format("15:04")).SetTextColor(tcell.ColorLightGray).SetAlign(tview.AlignRight))
		panel.SetCell(row, 3, tview.NewTableCell(countdown(dep.dep)).SetTextColor(tcell.ColorLightGreen).SetAlign(tview.AlignRight))
	}
}

func (ui *tui) updateFocus() {
	if len(ui.panels) == 0 {
		ui.app.SetFocus(ui.empty)
		return
	}

	for i, panel := range ui.panels {
		if i == ui.focused {
			panel.SetBorderColor(tcell.ColorYellow)
		} else {
			panel.SetBorderColor(tcell.ColorGray)
		}
	}
	ui.app.SetFocus(ui.panels[ui.focused])
}

func (ui *tui) moveFocus(delta int) {
	if len(ui.panels) == 0 {
		return
	}
	ui.focused = (ui.focused + delta + len(ui.panels)) % len(ui.panels)
	ui.updateFocus()
}

func (ui *tui) handleKey(event *tcell.EventKey) *tcell.EventKey {
	switch event.Key() {
	case tcell.KeyEscape:
		ui.app.Stop()
		return nil
	case tcell.KeyTab, tcell.KeyDown:
		ui.moveFocus(1)
		return nil
	case tcell.KeyBacktab, tcell.KeyUp:
		ui.moveFocus(-1)
		return nil
	}

	switch event.Rune() {
	case 'q':
		ui.app.Stop()
		return nil
	case 'r':
		select {
		case ui.refreshRequests <- struct{}{}:
		default:
		}
		return nil
	}
	return event
}

func (ui *tui) updateStatus(refreshedAt time.Time) {
	parts := make([]string, 0, 3)
	if !refreshedAt.IsZero() {
		parts = append(parts, "Last refresh "+refreshedAt.Format("15:04:05"))
	} else {
		parts = append(parts, "Not refreshed yet")
	}

	var failures []string
	for _, state := range ui.states {
		if state.err != nil {
			failures = append(failures, state.station.Name+": "+state.err.Error())
		}
	}
	if len(failures) > 0 {
		parts = append(parts, "[red]⚠ "+strings.Join(failures, " · ")+"[-]")
	}

	parts = append(parts, "r refresh · tab focus · q quit")
	ui.status.SetText(strings.Join(parts, " · "))
}
