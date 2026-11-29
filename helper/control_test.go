package main

import (
	"bytes"
	"strings"
	"sync"
	"testing"
	"time"

	"tailscale.com/types/key"
)

const hex64 = "0000000000000000000000000000000000000000000000000000000000000001"

func TestParseCommand(t *testing.T) {
	good := []string{
		`{"op":"add","key":"nodekey:` + hex64 + `"}`,
		`{"op":"remove","key":"nodekey:` + hex64 + `"}`,
		`{"op":"disconnect","key":"nodekey:` + hex64 + `"}`,
		`{"op":"shutdown"}`,
	}
	for _, l := range good {
		if _, err := ParseCommand([]byte(l)); err != nil {
			t.Errorf("%s: %v", l, err)
		}
	}
	bad := []string{
		`{"op":"add","key":"nodekey:ZZ"}`,
		`{"op":"nope"}`,
		`not json`,
		`{"op":"add"}`,
		`{"op":"add","key":" nodekey:` + hex64 + `"}`,
	}
	for _, l := range bad {
		if _, err := ParseCommand([]byte(l)); err == nil {
			t.Errorf("%s: want error", l)
		}
	}
}

type fakeDisc struct {
	mu  sync.Mutex
	got []key.NodePublic
}

func (f *fakeDisc) DisconnectClient(k key.NodePublic) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.got = append(f.got, k)
	return true
}

func (f *fakeDisc) snapshot() []key.NodePublic {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]key.NodePublic(nil), f.got...)
}

func (f *fakeDisc) count() int { return len(f.snapshot()) }

func TestDisconnectRetriesAfterWindow(t *testing.T) {
	old := redisconnectAfter
	redisconnectAfter = 20 * time.Millisecond
	defer func() { redisconnectAfter = old }()
	ev := NewEvents(&syncBuf{})
	g, g2 := NewGate(ev), NewGate(ev)
	defer g.Close()
	defer g2.Close()
	add := `{"op":"add","key":"nodekey:` + hex64 + "\"}\n"
	rm := `{"op":"remove","key":"nodekey:` + hex64 + "\"}\n"
	disc := `{"op":"disconnect","key":"nodekey:` + hex64 + "\"}\n"

	revoked := &fakeDisc{}
	if err := RunControl(strings.NewReader(add+rm+disc), g, revoked, ev); err != nil {
		t.Fatal(err)
	}
	readded := &fakeDisc{}
	if err := RunControl(strings.NewReader(disc+add), g2, readded, ev); err != nil {
		t.Fatal(err)
	}
	time.Sleep(200 * time.Millisecond)
	if n := revoked.count(); n != 2 {
		t.Fatalf("revoked key: want 2 disconnects, got %d", n)
	}
	if n := readded.count(); n != 1 {
		t.Fatalf("re-added key: want 1 disconnect, got %d", n)
	}
}

func mustKey(t *testing.T, s string) key.NodePublic {
	var k key.NodePublic
	if err := k.UnmarshalText([]byte(s)); err != nil {
		t.Fatal(err)
	}
	return k
}

func TestRunControlAddRemoveDisconnect(t *testing.T) {
	var out syncBuf
	ev := NewEvents(&out)
	g := NewGate(ev)
	defer g.Close()
	d := &fakeDisc{}
	k := mustKey(t, "nodekey:"+hex64)
	in := `{"op":"add","key":"nodekey:` + hex64 + "\"}\n" +
		"garbage\n\n" +
		`{"op":"disconnect","key":"nodekey:` + hex64 + "\"}\n" +
		`{"op":"remove","key":"nodekey:` + hex64 + "\"}\n"
	if err := RunControl(strings.NewReader(in), g, d, ev); err != nil {
		t.Fatal(err)
	}
	if got := d.snapshot(); len(got) != 1 || got[0] != k {
		t.Fatalf("disconnect: %v", got)
	}
	if g.Allow(k) {
		t.Fatal("key should be removed")
	}
	if n := strings.Count(out.String(), `"event":"error"`); n != 1 {
		t.Fatalf("want 1 error event, got %d: %s", n, out.String())
	}
}

func TestRunControlAdds(t *testing.T) {
	ev := NewEvents(&bytes.Buffer{})
	g := NewGate(ev)
	defer g.Close()
	in := `{"op":"add","key":"nodekey:` + hex64 + "\"}\n"
	if err := RunControl(strings.NewReader(in), g, &fakeDisc{}, ev); err != nil {
		t.Fatal(err)
	}
	if !g.Allow(mustKey(t, "nodekey:"+hex64)) {
		t.Fatal("key should be allowed")
	}
}

func TestRunControlShutdownStops(t *testing.T) {
	ev := NewEvents(&bytes.Buffer{})
	g := NewGate(ev)
	defer g.Close()
	in := `{"op":"shutdown"}` + "\n" + `{"op":"add","key":"nodekey:` + hex64 + "\"}\n"
	if err := RunControl(strings.NewReader(in), g, &fakeDisc{}, ev); err != nil {
		t.Fatal(err)
	}
	if g.Allow(mustKey(t, "nodekey:"+hex64)) {
		t.Fatal("lines after shutdown must not run")
	}
}

func TestRunExitsOnEOF(t *testing.T) {
	ev := NewEvents(&bytes.Buffer{})
	g := NewGate(ev)
	defer g.Close()
	done := make(chan error, 1)
	go func() { done <- RunControl(strings.NewReader(""), g, &fakeDisc{}, ev) }()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("did not return on EOF")
	}
}
