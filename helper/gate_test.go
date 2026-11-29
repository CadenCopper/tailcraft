package main

import (
	"bytes"
	"strings"
	"sync"
	"testing"
	"time"

	"tailscale.com/types/key"
)

func TestGateAllow(t *testing.T) {
	g := NewGate(NewEvents(&bytes.Buffer{}))
	defer g.Close()
	k := key.NewNode().Public()
	if g.Allow(k) {
		t.Fatal("allowed before Add")
	}
	g.Add(k)
	if !g.Allow(k) {
		t.Fatal("denied after Add")
	}
	g.Remove(k)
	if g.Allow(k) {
		t.Fatal("allowed after Remove")
	}
}

type syncBuf struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (s *syncBuf) Write(p []byte) (int, error) { s.mu.Lock(); defer s.mu.Unlock(); return s.b.Write(p) }
func (s *syncBuf) String() string              { s.mu.Lock(); defer s.mu.Unlock(); return s.b.String() }

func TestGateRejectedEventRateLimited(t *testing.T) {
	var out syncBuf
	g := NewGate(NewEvents(&out))
	k := key.NewNode().Public()
	for i := 0; i < 100; i++ {
		g.Allow(k)
	}
	time.Sleep(100 * time.Millisecond) // let the drain goroutine write
	g.Close()
	if n := strings.Count(out.String(), `"event":"rejected"`); n != 1 {
		t.Fatalf("want 1 rejected event, got %d", n)
	}
}

type stalledWriter struct{ release chan struct{} }

func (s stalledWriter) Write(p []byte) (int, error) { <-s.release; return len(p), nil }

func TestGateAllowNeverBlocks(t *testing.T) {
	w := stalledWriter{make(chan struct{})}
	g := NewGate(NewEvents(w))
	defer func() { close(w.release); g.Close() }()
	for i := 0; i < 200; i++ { // distinct keys defeat the rate limit and overflow the chan
		k := key.NewNode().Public()
		start := time.Now()
		g.Allow(k)
		if d := time.Since(start); d > 10*time.Millisecond {
			t.Fatalf("Allow took %v", d)
		}
	}
}

func fakeClockGate(out *syncBuf) (*Gate, *time.Time) {
	g := NewGate(NewEvents(out))
	now := time.Unix(1000, 0)
	g.now = func() time.Time { return now }
	return g, &now
}

func waitForRejected(out *syncBuf, want int) int {
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		if strings.Count(out.String(), `"event":"rejected"`) >= want {
			break
		}
		time.Sleep(5 * time.Millisecond)
	}
	time.Sleep(50 * time.Millisecond) // settle: catch any event beyond the cap
	return strings.Count(out.String(), `"event":"rejected"`)
}

func TestGateGlobalRejectedCap(t *testing.T) {
	var out syncBuf
	g, now := fakeClockGate(&out)
	defer g.Close()
	for i := 0; i < 500; i++ {
		g.Allow(key.NewNode().Public())
	}
	if n := waitForRejected(&out, 10); n != 10 {
		t.Fatalf("want exactly 10 rejected in one second, got %d", n)
	}
	*now = now.Add(1100 * time.Millisecond) // next window allows more
	for i := 0; i < 500; i++ {
		g.Allow(key.NewNode().Public())
	}
	if n := waitForRejected(&out, 20); n != 20 {
		t.Fatalf("want 20 after second window, got %d", n)
	}
}

func TestGateRejectedStateBounded(t *testing.T) {
	var out syncBuf
	g, now := fakeClockGate(&out)
	defer g.Close()
	for i := 0; i < 3*maxTracked; i++ {
		g.Allow(key.NewNode().Public())
		*now = now.Add(150 * time.Millisecond) // ~6-7/s, under the global cap, so keys get tracked
		g.mu.Lock()
		n := len(g.last)
		g.mu.Unlock()
		if n > maxTracked {
			t.Fatalf("last map grew to %d", n)
		}
	}
}
