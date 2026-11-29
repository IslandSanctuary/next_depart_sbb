package main

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/rivo/tview"
)

func testDeparture(to string) departure {
	return departure{
		Name:     "S10",
		Category: "S",
		Number:   "10",
		To:       to,
		Stop:     stop{DepartureTimestamp: int64Ptr(time.Now().Add(5 * time.Minute).Unix())},
	}
}

func int64Ptr(value int64) *int64 { return &value }

func TestApplyResultsKeepsStaleRowsAndRecovers(t *testing.T) {
	station := stationMatch{ID: "1", Name: "One"}
	ui := &tui{
		states: []*stationState{{station: station}},
		panels: []*tview.Table{tview.NewTable()},
		status: tview.NewTextView().SetDynamicColors(true),
	}

	ui.applyResults([]boardResult{{
		Station:    station,
		Departures: []departure{testDeparture("Dornach")},
	}}, time.Now())
	if len(ui.states[0].departures) != 1 {
		t.Fatalf("departures = %d, want 1", len(ui.states[0].departures))
	}

	ui.applyResults([]boardResult{{
		Station: station,
		Err:     errors.New("network down"),
	}}, time.Now())
	if ui.states[0].err == nil {
		t.Fatal("err = nil, want failure")
	}
	if len(ui.states[0].departures) != 1 {
		t.Fatalf("stale departures = %d, want 1", len(ui.states[0].departures))
	}
	if status := ui.status.GetText(true); !strings.Contains(status, "network down") {
		t.Fatalf("status = %q, want error", status)
	}

	ui.applyResults([]boardResult{{
		Station:    station,
		Departures: []departure{testDeparture("Rodersdorf")},
	}}, time.Now())
	if ui.states[0].err != nil {
		t.Fatalf("err = %v after recovery, want nil", ui.states[0].err)
	}
	if len(ui.states[0].departures) != 1 || ui.states[0].departures[0].To != "Rodersdorf" {
		t.Fatalf("departures = %+v, want Rodersdorf", ui.states[0].departures)
	}
}

func TestApplyResultsIgnoresCanceledRefreshes(t *testing.T) {
	station := stationMatch{ID: "1", Name: "One"}
	ui := &tui{
		states: []*stationState{{station: station}},
		panels: []*tview.Table{tview.NewTable()},
		status: tview.NewTextView().SetDynamicColors(true),
	}

	ui.applyResults([]boardResult{{
		Station:    station,
		Departures: []departure{testDeparture("Dornach")},
	}}, time.Now())

	ui.applyResults([]boardResult{{
		Station: station,
		Err:     fmt.Errorf("fetching departures: %w", context.Canceled),
	}}, time.Now())
	if ui.states[0].err != nil {
		t.Fatalf("err = %v, want canceled result ignored", ui.states[0].err)
	}
}

func TestUpdateFocusClampsFocusedIndex(t *testing.T) {
	ui := &tui{
		app:     tview.NewApplication(),
		panels:  []*tview.Table{tview.NewTable(), tview.NewTable()},
		board:   newBoardView(),
		focused: 5,
	}

	ui.updateFocus()
	if ui.focused != 1 {
		t.Fatalf("focused = %d, want 1", ui.focused)
	}
	if ui.board.focusIndex != 1 {
		t.Fatalf("board focus = %d, want 1", ui.board.focusIndex)
	}
}

func TestBoardViewScrollsToFocusedPanel(t *testing.T) {
	board := newBoardView()
	board.SetRect(0, 0, 80, 2*panelHeight)
	board.panels = make([]*tview.Table, 5)
	for i := range board.panels {
		board.panels[i] = tview.NewTable()
	}

	board.focusIndex = 3
	board.ensureFocusedVisible()
	if board.offset != 2 {
		t.Fatalf("offset = %d, want 2", board.offset)
	}

	board.focusIndex = 0
	board.ensureFocusedVisible()
	if board.offset != 0 {
		t.Fatalf("offset = %d after moving to top, want 0", board.offset)
	}
}
