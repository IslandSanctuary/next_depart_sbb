package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

const configDirName = "next_depart_sbb"

// config is the persisted set of tracked stations.
type config struct {
	Stations []stationMatch `json:"stations"`
}

// configPath returns $XDG_CONFIG_HOME/next_depart_sbb/config.json, falling
// back to ~/.config/next_depart_sbb/config.json.
func configPath() (string, error) {
	if dir := os.Getenv("XDG_CONFIG_HOME"); dir != "" && filepath.IsAbs(dir) {
		return filepath.Join(dir, configDirName, "config.json"), nil
	}

	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("finding home directory: %w", err)
	}
	return filepath.Join(home, ".config", configDirName, "config.json"), nil
}

// loadConfig reads the config file. A missing file yields an empty config;
// corrupt JSON is an error. Invalid and duplicate stations are dropped.
func loadConfig() (config, error) {
	path, err := configPath()
	if err != nil {
		return config{}, err
	}

	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return config{}, nil
	}
	if err != nil {
		return config{}, fmt.Errorf("reading config %s: %w", path, err)
	}

	var cfg config
	if err := json.Unmarshal(data, &cfg); err != nil {
		return config{}, fmt.Errorf("parsing config %s: %w", path, err)
	}
	cfg.Stations = sanitizeStations(cfg.Stations)
	return cfg, nil
}

// saveConfig writes the config atomically through a mode-0600 temp file in
// the destination directory followed by a rename.
func saveConfig(cfg config) error {
	path, err := configPath()
	if err != nil {
		return err
	}

	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return fmt.Errorf("creating config directory: %w", err)
	}

	data, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return fmt.Errorf("encoding config: %w", err)
	}
	data = append(data, '\n')

	tmp, err := os.CreateTemp(dir, ".config-*.tmp")
	if err != nil {
		return fmt.Errorf("creating temp config: %w", err)
	}
	tmpName := tmp.Name()
	defer func() {
		if tmpName != "" {
			os.Remove(tmpName)
		}
	}()

	if err := tmp.Chmod(0600); err != nil {
		tmp.Close()
		return fmt.Errorf("setting config permissions: %w", err)
	}
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return fmt.Errorf("writing config: %w", err)
	}
	if err := tmp.Sync(); err != nil {
		tmp.Close()
		return fmt.Errorf("syncing config: %w", err)
	}
	if err := tmp.Close(); err != nil {
		return fmt.Errorf("closing config: %w", err)
	}

	if err := os.Rename(tmpName, path); err != nil {
		return fmt.Errorf("replacing config: %w", err)
	}
	tmpName = ""
	return nil
}

func sanitizeStations(stations []stationMatch) []stationMatch {
	seen := make(map[string]struct{}, len(stations))
	valid := make([]stationMatch, 0, len(stations))
	for _, station := range stations {
		if station.ID == "" || station.Name == "" {
			continue
		}
		if _, ok := seen[station.ID]; ok {
			continue
		}
		seen[station.ID] = struct{}{}
		valid = append(valid, station)
	}
	return valid
}
