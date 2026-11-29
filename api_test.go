package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func fastRetries(t *testing.T) {
	t.Helper()
	old := retryBaseDelay
	retryBaseDelay = time.Millisecond
	t.Cleanup(func() { retryBaseDelay = old })
}

func TestFetchJSONRetriesServerErrors(t *testing.T) {
	fastRetries(t)

	var attempts int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if atomic.AddInt32(&attempts, 1) < maxAttempts {
			http.Error(w, "temporary", http.StatusBadGateway)
			return
		}
		fmt.Fprint(w, `{"value":"ok"}`)
	}))
	defer server.Close()

	var got struct {
		Value string `json:"value"`
	}
	if err := fetchJSON(context.Background(), server.URL, &got); err != nil {
		t.Fatalf("fetchJSON() error = %v", err)
	}
	if got.Value != "ok" {
		t.Fatalf("value = %q, want ok", got.Value)
	}
	if attempts != maxAttempts {
		t.Fatalf("attempts = %d, want %d", attempts, maxAttempts)
	}
}

func TestFetchJSONDoesNotRetryClientErrors(t *testing.T) {
	fastRetries(t)

	var attempts int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&attempts, 1)
		http.Error(w, "nope", http.StatusNotFound)
	}))
	defer server.Close()

	var got any
	err := fetchJSON(context.Background(), server.URL, &got)
	if err == nil {
		t.Fatal("fetchJSON() error = nil, want error")
	}
	if !strings.Contains(err.Error(), "404") {
		t.Fatalf("error = %q, want HTTP 404", err)
	}
	if attempts != 1 {
		t.Fatalf("attempts = %d, want 1", attempts)
	}
}

func TestFetchJSONStopsAfterMaxAttempts(t *testing.T) {
	fastRetries(t)

	var attempts int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&attempts, 1)
		http.Error(w, "down", http.StatusInternalServerError)
	}))
	defer server.Close()

	var got any
	err := fetchJSON(context.Background(), server.URL, &got)
	if err == nil {
		t.Fatal("fetchJSON() error = nil, want error")
	}
	if !strings.Contains(err.Error(), "after 3 attempts") {
		t.Fatalf("error = %q, want attempt count", err)
	}
	if attempts != maxAttempts {
		t.Fatalf("attempts = %d, want %d", attempts, maxAttempts)
	}
}

func TestFetchJSONRejectsBadJSON(t *testing.T) {
	fastRetries(t)

	var attempts int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&attempts, 1)
		fmt.Fprint(w, "this is not json")
	}))
	defer server.Close()

	var got any
	err := fetchJSON(context.Background(), server.URL, &got)
	if err == nil {
		t.Fatal("fetchJSON() error = nil, want error")
	}
	if !strings.Contains(err.Error(), "decoding") {
		t.Fatalf("error = %q, want decoding error", err)
	}
	if attempts != 1 {
		t.Fatalf("attempts = %d, want 1", attempts)
	}
}

func TestFetchJSONHonorsContextCancellation(t *testing.T) {
	fastRetries(t)

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "down", http.StatusInternalServerError)
	}))
	defer server.Close()

	ctx, cancel := context.WithCancel(context.Background())
	cancel()

	var got any
	err := fetchJSON(ctx, server.URL, &got)
	if err == nil {
		t.Fatal("fetchJSON() error = nil, want error")
	}
	if !strings.Contains(err.Error(), context.Canceled.Error()) {
		t.Fatalf("error = %q, want context cancellation", err)
	}
}

func TestFetchStationsBuildsQueryAndDropsInvalidEntries(t *testing.T) {
	old := locationsURL
	t.Cleanup(func() { locationsURL = old })

	var query, kind string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		query = r.URL.Query().Get("query")
		kind = r.URL.Query().Get("type")
		fmt.Fprint(w, `{"stations":[{"id":"1","name":"Basel SBB"},{"id":"","name":"Broken"},{"id":"2","name":""},{"id":"3","name":"Zürich HB"}]}`)
	}))
	defer server.Close()
	locationsURL = server.URL

	stations, err := fetchStations(context.Background(), "Basel HB")
	if err != nil {
		t.Fatalf("fetchStations() error = %v", err)
	}
	if query != "Basel HB" {
		t.Fatalf("query = %q, want %q", query, "Basel HB")
	}
	if kind != "station" {
		t.Fatalf("type = %q, want station", kind)
	}
	if len(stations) != 2 || stations[0].ID != "1" || stations[1].ID != "3" {
		t.Fatalf("stations = %+v, want ids 1 and 3", stations)
	}
}

func TestFetchAllBoardsFetchesEveryStation(t *testing.T) {
	old := stationboardURL
	t.Cleanup(func() { stationboardURL = old })

	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		station := r.URL.Query().Get("station")
		fmt.Fprintf(w, `{"stationboard":[{"name":"S3","category":"S","number":"3","to":"Station %s","stop":{"departureTimestamp":1700000000}}]}`, station)
	}))
	defer server.Close()
	stationboardURL = server.URL

	stations := []stationMatch{{ID: "1", Name: "One"}, {ID: "2", Name: "Two"}}
	results := fetchAllBoards(context.Background(), stations)
	if len(results) != len(stations) {
		t.Fatalf("results = %d, want %d", len(results), len(stations))
	}
	for i, result := range results {
		if result.Err != nil {
			t.Fatalf("result %d error = %v", i, result.Err)
		}
		if result.Station != stations[i] {
			t.Fatalf("result %d station = %+v, want %+v", i, result.Station, stations[i])
		}
		wantTo := "Station " + stations[i].ID
		if len(result.Departures) != 1 || result.Departures[0].To != wantTo {
			t.Fatalf("result %d departures = %+v, want to %q", i, result.Departures, wantTo)
		}
	}
}

func TestLineLabel(t *testing.T) {
	tests := []struct {
		name string
		d    departure
		want string
	}{
		{name: "tram", d: departure{Category: "T", Number: "10"}, want: "10"},
		{name: "bus", d: departure{Category: "B", Number: "50"}, want: "50"},
		{name: "s-bahn", d: departure{Category: "S", Number: "3"}, want: "S3"},
		{name: "leading zero", d: departure{Category: "T", Number: "010"}, want: "10"},
		{name: "category only", d: departure{Category: "EC", Number: "000"}, want: "EC"},
		{name: "name fallback", d: departure{Name: "Walk"}, want: "Walk"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := lineLabel(test.d); got != test.want {
				t.Fatalf("lineLabel() = %q, want %q", got, test.want)
			}
		})
	}
}

func TestDepartureTimePrefersPrognosis(t *testing.T) {
	scheduled := time.Date(2026, time.November, 29, 12, 0, 0, 0, time.Local)
	prognosisTime := scheduled.Add(3 * time.Minute)

	d := departure{Stop: stop{
		DepartureTimestamp: int64Ptr(scheduled.Unix()),
		Prognosis:          &prognosis{Departure: prognosisTime.Format(timeLayout)},
	}}
	got, ok := departureTime(d)
	if !ok {
		t.Fatal("departureTime() ok = false, want true")
	}
	if !got.Equal(prognosisTime) {
		t.Fatalf("departureTime() = %v, want %v", got, prognosisTime)
	}

	d.Stop.Prognosis = &prognosis{Departure: "not a timestamp"}
	got, ok = departureTime(d)
	if !ok || !got.Equal(scheduled) {
		t.Fatalf("departureTime() = %v, %v, want scheduled %v", got, ok, scheduled)
	}
}
