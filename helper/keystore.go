package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"github.com/tailscale/tailcat"
	"tailscale.com/tailcfg"
	"tailscale.com/types/key"
)

const stateFile = "server-state.json"

// ServerState is the helper's persistent identity; losing it changes the tailcat address.
// Keys serialize via their MarshalText (nodekey:/hex forms).
type ServerState struct {
	Key      key.NodePrivate
	PSK      tailcat.PresharedKey
	RegionID tailcfg.DERPRegionID // 0 until pinned
}

// LoadOrCreateState reads dir/server-state.json, creating it only if absent.
// An unreadable or corrupt file is an error: regenerating would strand every friend.
func LoadOrCreateState(dir string) (*ServerState, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	b, err := os.ReadFile(filepath.Join(dir, stateFile))
	if errors.Is(err, os.ErrNotExist) {
		s := &ServerState{Key: key.NewNode(), PSK: tailcat.NewPresharedKey()}
		return s, s.save(dir)
	}
	if err != nil {
		return nil, err
	}
	s := new(ServerState)
	if err := json.Unmarshal(b, s); err != nil {
		return nil, fmt.Errorf("corrupt %s (refusing to regenerate): %w", stateFile, err)
	}
	if s.Key.IsZero() || s.PSK.IsZero() {
		return nil, fmt.Errorf("%s is missing its key or PSK (refusing to regenerate)", stateFile)
	}
	return s, nil
}

// PinRegion records the DERP region once; later calls are no-ops.
func (s *ServerState) PinRegion(dir string, id tailcfg.DERPRegionID) error {
	if s.RegionID != 0 {
		return nil
	}
	s.RegionID = id
	if err := s.save(dir); err != nil {
		s.RegionID = 0 // unpinned in memory too, so the next start retries
		return err
	}
	return nil
}

// save writes atomically (temp file + rename) so a crash can't corrupt the identity.
func (s *ServerState) save(dir string) error {
	b, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, stateFile+".tmp*") // created 0600
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err := f.Write(b); err != nil {
		f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), filepath.Join(dir, stateFile))
}
