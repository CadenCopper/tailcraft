package main

import (
	"sync"
	"time"

	"github.com/tailscale/tailcat"
	"tailscale.com/types/key"
)

// Gate is the live allow-list. Allow runs under tailcat's backend mutex, so it
// does no I/O: a timestamp check, then a non-blocking send drained by a goroutine.
type Gate struct {
	keys tailcat.KeySet
	ev   *Events
	rej  chan key.NodePublic
	done chan struct{}
	once sync.Once

	now func() time.Time // injectable for tests

	mu       sync.Mutex
	last     map[key.NodePublic]time.Time
	winStart time.Time // global 1s window for the rejected-event cap
	winCount int
}

const (
	maxTracked    = 4096 // reset the per-key map beyond this; worst case one extra event per key
	maxRejectedPS = 10   // global rejected events per second
)

func NewGate(ev *Events) *Gate {
	g := &Gate{ev: ev, rej: make(chan key.NodePublic, 64), done: make(chan struct{}), last: map[key.NodePublic]time.Time{}, now: time.Now}
	go g.drain()
	return g
}

func (g *Gate) drain() {
	for {
		select {
		case k := <-g.rej:
			g.ev.Emit("rejected", map[string]string{"key": k.String()})
		case <-g.done:
			return
		}
	}
}

// Close stops the drain goroutine; Allow stays safe to call afterwards.
func (g *Gate) Close() { g.once.Do(func() { close(g.done) }) }

func (g *Gate) Add(k key.NodePublic)    { g.keys.Add(k) }
func (g *Gate) Remove(k key.NodePublic) { g.keys.Remove(k) }

func (g *Gate) Allow(k key.NodePublic) bool {
	if g.keys.Contains(k) {
		return true
	}
	now := g.now()
	g.mu.Lock()
	t, seen := g.last[k]
	emit := !seen || now.Sub(t) >= time.Second
	if emit {
		if now.Sub(g.winStart) >= time.Second {
			g.winStart, g.winCount = now, 0
		}
		if g.winCount >= maxRejectedPS {
			emit = false
		} else {
			g.winCount++
			if len(g.last) >= maxTracked {
				g.last = make(map[key.NodePublic]time.Time)
			}
			g.last[k] = now
		}
	}
	g.mu.Unlock()
	if emit {
		select {
		case g.rej <- k:
		default: // full: drop
		}
	}
	return false
}
