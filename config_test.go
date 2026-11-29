package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func useTempConfigHome(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	return dir
}

func TestConfigPathUsesXDGConfigHome(t *testing.T) {
	home := useTempConfigHome(t)

	path, err := configPath()
	if err != nil {
		t.Fatalf("configPath() error = %v", err)
	}
	want := filepath.Join(home, "next_depart_sbb", "config.json")
	if path != want {
		t.Fatalf("configPath() = %q, want %q", path, want)
	}
}

func TestConfigRoundTrip(t *testing.T) {
	useTempConfigHome(t)

	want := config{Stations: []stationMatch{
		{ID: "8588071", Name: "Basel, Peter-Merian"},
		{ID: "8500010", Name: "Basel SBB"},
	}}
	if err := saveConfig(want); err != nil {
		t.Fatalf("saveConfig() error = %v", err)
	}

	got, err := loadConfig()
	if err != nil {
		t.Fatalf("loadConfig() error = %v", err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("loadConfig() = %+v, want %+v", got, want)
	}

	path, err := configPath()
	if err != nil {
		t.Fatalf("configPath() error = %v", err)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatalf("stat config: %v", err)
	}
	if perm := info.Mode().Perm(); perm != 0600 {
		t.Fatalf("config mode = %o, want 600", perm)
	}
}

func TestLoadConfigMissingFileIsEmpty(t *testing.T) {
	useTempConfigHome(t)

	cfg, err := loadConfig()
	if err != nil {
		t.Fatalf("loadConfig() error = %v", err)
	}
	if len(cfg.Stations) != 0 {
		t.Fatalf("stations = %+v, want none", cfg.Stations)
	}
}

func TestLoadConfigCorruptFileFails(t *testing.T) {
	useTempConfigHome(t)

	path, err := configPath()
	if err != nil {
		t.Fatalf("configPath() error = %v", err)
	}
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatalf("create config dir: %v", err)
	}
	if err := os.WriteFile(path, []byte("{not json"), 0600); err != nil {
		t.Fatalf("write corrupt config: %v", err)
	}

	if _, err := loadConfig(); err == nil {
		t.Fatal("loadConfig() error = nil, want parse error")
	}
}

func TestLoadConfigDropsInvalidAndDuplicateStations(t *testing.T) {
	useTempConfigHome(t)

	path, err := configPath()
	if err != nil {
		t.Fatalf("configPath() error = %v", err)
	}
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatalf("create config dir: %v", err)
	}
	raw := `{"stations":[
		{"id":"1","name":"One"},
		{"id":"","name":"Missing ID"},
		{"id":"2","name":""},
		{"id":"1","name":"Duplicate"}
	]}`
	if err := os.WriteFile(path, []byte(raw), 0600); err != nil {
		t.Fatalf("write config: %v", err)
	}

	cfg, err := loadConfig()
	if err != nil {
		t.Fatalf("loadConfig() error = %v", err)
	}
	want := []stationMatch{{ID: "1", Name: "One"}}
	if !reflect.DeepEqual(cfg.Stations, want) {
		t.Fatalf("stations = %+v, want %+v", cfg.Stations, want)
	}
}

func TestSaveConfigLeavesNoTempFiles(t *testing.T) {
	home := useTempConfigHome(t)

	for i := 0; i < 3; i++ {
		cfg := config{Stations: []stationMatch{{ID: "1", Name: "One"}}}
		if err := saveConfig(cfg); err != nil {
			t.Fatalf("saveConfig() error = %v", err)
		}
	}

	entries, err := os.ReadDir(filepath.Join(home, configDirName))
	if err != nil {
		t.Fatalf("read config dir: %v", err)
	}
	if len(entries) != 1 || entries[0].Name() != "config.json" {
		names := make([]string, 0, len(entries))
		for _, entry := range entries {
			names = append(names, entry.Name())
		}
		t.Fatalf("config dir entries = %v, want only config.json", names)
	}
}
