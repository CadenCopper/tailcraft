package main

import (
	"testing"

	"github.com/tailscale/tailcat"
	"tailscale.com/types/key"
)

// Compile-time proof that the pinned tailcat has the API TailCraft relies on.
func TestTailcatAPI(t *testing.T) {
	var ks tailcat.KeySet
	k := key.NewNode().Public()
	ks.Add(k)
	if !ks.Contains(k) {
		t.Fatal("added key not contained")
	}
	ks.Remove(k)
	if ks.Contains(k) {
		t.Fatal("removed key still contained")
	}
	s := &tailcat.Server{AllowClient: ks.Contains}
	var _ func(key.NodePublic) bool = s.AllowClient
	var _ = (*tailcat.Server).DisconnectClient
}
