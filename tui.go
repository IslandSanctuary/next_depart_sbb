package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode"

	"github.com/gdamore/tcell/v2"
	"github.com/rivo/tview"
)

const (
	panelHeight = 8
	addPageName = "add-station"
)

type stationState struct {
	station    stationMatch
	departures []timedDeparture
	fetchedAt  time.Time
	err        error
}

// boardView stacks station panels vertically and scrolls just enough to keep
// the focused panel visible on short terminals.
type boardView struct {
	*tview.Box
	panels     []*tview.Table
	offset     int
	focusIndex int
}

func newBoardView() *boardView {
	return &boardView{Box: tview.NewBox()}
}

func (b *boardView) Draw(screen tcell.Screen) {
	b.Box.DrawForSubclass(screen, b)
	x, y, width, height := b.GetRect()
	if len(b.panels) == 0 || width <= 0 || height <= 0 {
		return
	}

	b.ensureFocusedVisible()
	for i := 0; i < b.visibleCount() && b.offset+i < len(b.panels); i++ {
		rowY := y + i*panelHeight
		rowHeight := panelHeight
		if remaining := y + height - rowY; remaining < rowHeight {
			rowHeight = remaining
		}
		if rowHeight <= 0 {
			break
		}
		panel := b.panels[b.offset+i]
		panel.SetRect(x, rowY, width, rowHeight)
		panel.Draw(screen)
	}
}

func (b *boardView) visibleCount() int {
	_, _, _, height := b.GetRect()
	if height <= 0 {
		return 1
	}
	count := height / panelHeight
	if count < 1 {
		return 1
	}
	return count
}

func (b *boardView) ensureFocusedVisible() {
	count := b.visibleCount()
	if b.focusIndex < 0 {
		b.focusIndex = 0
	}
	if b.focusIndex < b.offset {
		b.offset = b.focusIndex
	}
	if b.focusIndex >= b.offset+count {
		b.offset = b.focusIndex - count + 1
	}

	maxOffset := len(b.panels) - count
	if maxOffset < 0 {
		maxOffset = 0
	}
	if b.offset > maxOffset {
		b.offset = maxOffset
	}
	if b.offset < 0 {
		b.offset = 0
	}
}

type addDialog struct {
	ui         *tui
	root       *tview.Grid
	input      *tview.InputField
	status     *tview.TextView
	list       *tview.List
	matches    []stationMatch
	cancel     context.CancelFunc
	generation int
}

type tui struct {
	app             *tview.Application
	refreshInterval time.Duration

	mu     sync.RWMutex
	cfg    config
	states []*stationState

	pages     *tview.Pages
	header    *tview.TextView
	boardArea *tview.Flex
	board     *boardView
	empty     *tview.TextView
	status    *tview.TextView
	root      *tview.Flex
	panels    []*tview.Table
	focused   int

	addDialog   *addDialog
	lastRefresh time.Time
	statusErr   error

	ctx    context.Context
	cancel context.CancelFunc

	refreshRequests chan struct{}
	refreshing      atomic.Bool
	refreshPending  atomic.Bool
	refreshMu       sync.Mutex
	refreshCancel   context.CancelFunc
}

func runTUI(refreshInterval time.Duration) error {
	cfg, err := loadConfig()
	if err != nil {
		fmt.Fprintf(os.Stderr, "warning: %v\n", err)
		cfg = config{}
	}

	app := tview.NewApplication()
	ui := newTUI(app, refreshInterval, cfg)
	if err != nil {
		ui.statusErr = fmt.Errorf("loading config: %w", err)
		ui.updateStatus()
	}

	ctx, cancel := context.WithCancel(context.Background())
	ui.ctx = ctx
	ui.cancel = cancel
	defer cancel()
	go ui.run(ctx)

	return app.SetRoot(ui.pages, true).Run()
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
	ui.board = newBoardView()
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

	ui.pages = tview.NewPages()
	ui.pages.AddPage("main", ui.root, true, true)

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
			ui.queueUpdateDraw(func() {
				ui.renderAll()
			})
		}
	}
}

func (ui *tui) requestRefresh(parent context.Context) {
	if !ui.refreshing.CompareAndSwap(false, true) {
		ui.refreshPending.Store(true)
		return
	}

	stations := ui.stationSnapshot()
	if len(stations) == 0 {
		ui.refreshing.Store(false)
		ui.queueUpdateDraw(func() {
			ui.updateStatus()
		})
		return
	}

	ctx, cancel := context.WithCancel(parent)
	ui.refreshMu.Lock()
	ui.refreshCancel = cancel
	ui.refreshMu.Unlock()

	started := time.Now()
	go func() {
		defer func() {
			cancel()
			ui.refreshMu.Lock()
			ui.refreshCancel = nil
			ui.refreshMu.Unlock()
			ui.refreshing.Store(false)
			if ui.refreshPending.Swap(false) && parent.Err() == nil {
				ui.requestRefresh(parent)
			}
		}()

		results := fetchAllBoards(ctx, stations)
		ui.queueUpdateDraw(func() {
			ui.applyResults(results, started)
		})
	}()
}

// cancelRefresh stops an in-flight board refresh, e.g. before quitting or
// after deleting a station.
func (ui *tui) cancelRefresh() {
	ui.refreshMu.Lock()
	defer ui.refreshMu.Unlock()
	if ui.refreshCancel != nil {
		ui.refreshCancel()
		ui.refreshCancel = nil
	}
}

// queueUpdateDraw schedules a UI mutation on the tview event loop unless the
// application is already shutting down.
func (ui *tui) queueUpdateDraw(fn func()) {
	if ui.ctx != nil {
		select {
		case <-ui.ctx.Done():
			return
		default:
		}
	}
	ui.app.QueueUpdateDraw(fn)
}

func (ui *tui) stationSnapshot() []stationMatch {
	ui.mu.RLock()
	defer ui.mu.RUnlock()

	stations := make([]stationMatch, len(ui.cfg.Stations))
	copy(stations, ui.cfg.Stations)
	return stations
}

func (ui *tui) setStations(stations []stationMatch) {
	ui.mu.Lock()
	ui.cfg.Stations = stations
	ui.mu.Unlock()
}

func (ui *tui) applyResults(results []boardResult, fetchedAt time.Time) {
	succeeded := false
	for _, result := range results {
		idx := ui.stationIndex(result.Station.ID)
		if idx < 0 {
			continue
		}

		state := ui.states[idx]
		if result.Err != nil {
			if errors.Is(result.Err, context.Canceled) {
				continue
			}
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
		succeeded = true
	}
	if succeeded {
		ui.lastRefresh = fetchedAt
	}
	ui.updateStatus()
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
		ui.updateStatus()
		return
	}

	for i := range ui.states {
		panel := tview.NewTable().SetSelectable(false, false)
		panel.SetBorder(true)
		panel.SetBorderPadding(0, 0, 1, 1)
		ui.panels = append(ui.panels, panel)
		ui.renderPanel(i)
	}

	ui.board.panels = ui.panels
	ui.boardArea.AddItem(ui.board, 0, 1, false)

	if ui.focused >= len(ui.panels) {
		ui.focused = len(ui.panels) - 1
	}
	if ui.focused < 0 {
		ui.focused = 0
	}
	ui.updateFocus()
	ui.updateStatus()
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
		panel.SetCell(row, 2, tview.NewTableCell(departureClock(dep.dep)).SetTextColor(tcell.ColorLightGray).SetAlign(tview.AlignRight))
		panel.SetCell(row, 3, tview.NewTableCell(countdown(dep.dep)).SetTextColor(tcell.ColorLightGreen).SetAlign(tview.AlignRight))
	}
}

func (ui *tui) updateFocus() {
	if len(ui.panels) == 0 {
		ui.app.SetFocus(ui.empty)
		return
	}
	if ui.focused >= len(ui.panels) {
		ui.focused = len(ui.panels) - 1
	}
	if ui.focused < 0 {
		ui.focused = 0
	}
	ui.board.focusIndex = ui.focused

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
	if ui.pages.HasPage(addPageName) {
		if event.Key() == tcell.KeyEscape {
			ui.closeAddDialog()
			return nil
		}
		return event
	}

	switch event.Key() {
	case tcell.KeyEscape:
		ui.stop()
		return nil
	case tcell.KeyTab, tcell.KeyDown:
		ui.moveFocus(1)
		return nil
	case tcell.KeyBacktab, tcell.KeyUp:
		ui.moveFocus(-1)
		return nil
	}

	switch unicode.ToLower(event.Rune()) {
	case 'q':
		ui.stop()
		return nil
	case 'a':
		ui.openAddDialog()
		return nil
	case 'd':
		ui.deleteFocused()
		return nil
	case 'r':
		ui.requestRefreshNow()
		return nil
	}
	return event
}

func (ui *tui) requestRefreshNow() {
	select {
	case ui.refreshRequests <- struct{}{}:
	default:
	}
}

func (ui *tui) stop() {
	if ui.addDialog != nil {
		ui.closeAddDialog()
	}
	ui.cancelRefresh()
	if ui.cancel != nil {
		ui.cancel()
	}
	ui.app.Stop()
}

func (ui *tui) openAddDialog() {
	if ui.addDialog != nil {
		return
	}

	dialog := &addDialog{ui: ui}
	dialog.input = tview.NewInputField().
		SetLabel("Station: ").
		SetPlaceholder("e.g. Basel SBB")
	dialog.input.SetDoneFunc(func(key tcell.Key) {
		if key != tcell.KeyEnter {
			return
		}
		query := strings.TrimSpace(dialog.input.GetText())
		if query == "" {
			return
		}
		dialog.search(query)
	})

	dialog.status = tview.NewTextView().
		SetDynamicColors(true).
		SetText("Type a station name and press Enter.")

	dialog.list = tview.NewList().ShowSecondaryText(false)
	dialog.list.SetSelectedFunc(func(index int, _, _ string, _ rune) {
		if index < 0 || index >= len(dialog.matches) {
			return
		}
		dialog.selectStation(dialog.matches[index])
	})

	body := tview.NewFlex().SetDirection(tview.FlexRow).
		AddItem(dialog.input, 1, 0, true).
		AddItem(dialog.status, 1, 0, false).
		AddItem(dialog.list, 0, 1, false)
	body.SetBorder(true).SetTitle(" Add station ")

	dialog.root = tview.NewGrid().
		SetColumns(0, 64, 0).
		SetRows(0, 12, 0).
		AddItem(body, 1, 1, 1, 1, 0, 0, true)

	ui.addDialog = dialog
	ui.pages.AddPage(addPageName, dialog.root, true, true)
	ui.app.SetFocus(dialog.input)
}

func (ui *tui) closeAddDialog() {
	dialog := ui.addDialog
	if dialog == nil {
		return
	}
	dialog.generation++
	if dialog.cancel != nil {
		dialog.cancel()
	}
	ui.addDialog = nil
	ui.pages.RemovePage(addPageName)
	ui.updateFocus()
}

func (d *addDialog) search(query string) {
	if d.cancel != nil {
		d.cancel()
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	d.cancel = cancel
	d.generation++
	generation := d.generation

	d.input.SetDisabled(true)
	d.status.SetText("Searching…")
	d.list.Clear()
	d.matches = nil

	ui := d.ui
	go func() {
		matches, err := fetchStations(ctx, query)
		ui.queueUpdateDraw(func() {
			if ui.addDialog != d || d.generation != generation {
				return
			}
			if d.cancel != nil {
				d.cancel()
				d.cancel = nil
			}

			d.input.SetDisabled(false)
			if err != nil {
				d.status.SetText("[red]⚠ " + tview.Escape(err.Error()) + "[-]")
				ui.app.SetFocus(d.input)
				return
			}
			if len(matches) == 0 {
				d.status.SetText(fmt.Sprintf("No stations found for %q", query))
				ui.app.SetFocus(d.input)
				return
			}

			d.matches = matches
			d.list.Clear()
			for i, station := range matches {
				d.list.AddItem(fmt.Sprintf("%d) %s", i+1, station.Name), "", 0, nil)
			}
			d.status.SetText(fmt.Sprintf("%d matches — Enter selects, Esc cancels", len(matches)))
			ui.app.SetFocus(d.list)
		})
	}()
}

func (d *addDialog) selectStation(station stationMatch) {
	ui := d.ui
	for _, existing := range ui.cfg.Stations {
		if existing.ID == station.ID {
			d.status.SetText(fmt.Sprintf("%s is already tracked.", station.Name))
			return
		}
	}

	stations := append(append([]stationMatch(nil), ui.cfg.Stations...), station)
	if err := saveConfig(config{Stations: stations}); err != nil {
		d.status.SetText("[red]⚠ saving config: " + tview.Escape(err.Error()) + "[-]")
		return
	}

	ui.statusErr = nil
	ui.setStations(stations)
	ui.states = append(ui.states, &stationState{station: station})
	ui.closeAddDialog()
	ui.focused = len(ui.states) - 1
	ui.rebuildBoard()
	ui.requestRefreshNow()
}

func (ui *tui) deleteFocused() {
	if len(ui.states) == 0 {
		return
	}
	idx := ui.focused
	if idx < 0 || idx >= len(ui.states) {
		return
	}

	stations := make([]stationMatch, 0, len(ui.cfg.Stations)-1)
	for i, station := range ui.cfg.Stations {
		if i != idx {
			stations = append(stations, station)
		}
	}
	if err := saveConfig(config{Stations: stations}); err != nil {
		ui.statusErr = fmt.Errorf("deleting station: %w", err)
		ui.updateStatus()
		return
	}
	ui.statusErr = nil

	ui.cancelRefresh()
	ui.setStations(stations)
	ui.states = append(ui.states[:idx], ui.states[idx+1:]...)
	if len(ui.states) == 0 {
		ui.lastRefresh = time.Time{}
	}
	if ui.focused >= len(ui.states) {
		ui.focused = len(ui.states) - 1
	}
	if ui.focused < 0 {
		ui.focused = 0
	}
	ui.rebuildBoard()
	ui.requestRefreshNow()
}

func (ui *tui) updateStatus() {
	parts := make([]string, 0, 3)
	switch {
	case len(ui.states) == 0:
		parts = append(parts, "No stations")
	case ui.lastRefresh.IsZero():
		parts = append(parts, "Not refreshed yet")
	default:
		parts = append(parts, "Last refresh "+ui.lastRefresh.Format("15:04:05"))
	}

	var failures []string
	if ui.statusErr != nil {
		failures = append(failures, ui.statusErr.Error())
	}
	for _, state := range ui.states {
		if state.err != nil {
			failures = append(failures, state.station.Name+": "+state.err.Error())
		}
	}
	if len(failures) > 0 {
		parts = append(parts, "[red]⚠ "+tview.Escape(strings.Join(failures, " · "))+"[-]")
	}

	parts = append(parts, "a add · d delete · r refresh · tab focus · q quit")
	ui.status.SetText(strings.Join(parts, " · "))
}
