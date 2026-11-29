package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLoadOrCreateStateCreatesThenReuses(t *testing.T) {
	dir := t.TempDir()
	a, err := LoadOrCreateState(dir)
	if err != nil {
		t.Fatal(err)
	}
	b, err := LoadOrCreateState(dir)
	if err != nil {
		t.Fatal(err)
	}
	if a.Key.Public() != b.Key.Public() || !a.PSK.Equal(b.PSK) || a.PSK.IsZero() {
		t.Fatal("state not reused")
	}
	fi, err := os.Stat(filepath.Join(dir, "server-state.json"))
	if err != nil {
		t.Fatal(err)
	}
	if fi.Mode().Perm() != 0o600 {
		t.Fatalf("mode %v", fi.Mode().Perm())
	}
}

func TestPinRegionPersists(t *testing.T) {
	dir := t.TempDir()
	s, _ := LoadOrCreateState(dir)
	if err := s.PinRegion(dir, 2); err != nil {
		t.Fatal(err)
	}
	r, err := LoadOrCreateState(dir)
	if err != nil || r.RegionID != 2 {
		t.Fatalf("got %v %v", r, err)
	}
	if err := r.PinRegion(dir, 5); err != nil {
		t.Fatal(err)
	}
	r, _ = LoadOrCreateState(dir)
	if r.RegionID != 2 {
		t.Fatalf("region changed to %d", r.RegionID)
	}
}

func TestPinRegionFailedSaveStaysUnpinned(t *testing.T) {
	dir := t.TempDir()
	s, _ := LoadOrCreateState(dir)
	if err := s.PinRegion(filepath.Join(dir, "missing"), 2); err == nil {
		t.Fatal("expected save error")
	}
	if s.RegionID != 0 {
		t.Fatalf("RegionID %d after failed save", s.RegionID)
	}
}

func TestCorruptStateIsAnError(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "server-state.json")
	os.WriteFile(p, []byte("{"), 0o600)
	if _, err := LoadOrCreateState(dir); err == nil {
		t.Fatal("expected error")
	}
	if b, _ := os.ReadFile(p); string(b) != "{" {
		t.Fatalf("file overwritten: %q", b)
	}
}
