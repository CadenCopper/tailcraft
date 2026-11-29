package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"strings"
	"sync"
	"time"

	"tailscale.com/types/key"
)

// Command is one plugin -> helper line on stdin.
type Command struct{ Op, Key string }

// ParseCommand validates one JSON line. Add/remove/disconnect require a well-formed
// nodekey (lowercase hex is accepted case-insensitively and normalized).
func ParseCommand(line []byte) (Command, error) {
	var c struct{ Op, Key string }
	if err := json.Unmarshal(line, &c); err != nil {
		return Command{}, fmt.Errorf("bad json: %w", err)
	}
	switch c.Op {
	case "shutdown":
		return Command{Op: c.Op}, nil
	case "add", "remove", "disconnect":
		k, err := parseKey(c.Key)
		if err != nil {
			return Command{}, err
		}
		return Command{Op: c.Op, Key: k.String()}, nil
	}
	return Command{}, fmt.Errorf("unknown op %q", c.Op)
}

func parseKey(s string) (key.NodePublic, error) {
	var k key.NodePublic
	// UnmarshalText rejects wrong length, prefix and non-hex; spaces fail as non-hex.
	if err := k.UnmarshalText([]byte(strings.ToLower(s))); err != nil {
		return k, fmt.Errorf("bad key %q: %w", s, err)
	}
	return k, nil
}

// Events writes one JSON object per line, serialized by a mutex.
type Events struct {
	mu sync.Mutex
	w  io.Writer
}

func NewEvents(w io.Writer) *Events { return &Events{w: w} }

func (e *Events) Emit(event string, fields map[string]string) {
	m := make(map[string]string, len(fields)+1)
	for k, v := range fields {
		m[k] = v
	}
	m["event"] = event
	b, _ := json.Marshal(m) // map[string]string cannot fail
	e.mu.Lock()
	defer e.mu.Unlock()
	e.w.Write(append(b, '\n'))
}

// redisconnectAfter: tailcat's onMeow can AllowClient (true), release its lock,
// lose the race to our remove, then add the client anyway; a second disconnect
// after the window closes catches that. Var so tests can shorten it.
var redisconnectAfter = time.Second

type Disconnecter interface {
	DisconnectClient(key.NodePublic) bool
}

// RunControl executes commands until EOF (plugin gone) or shutdown; both return nil.
func RunControl(r io.Reader, g *Gate, srv Disconnecter, ev *Events) error {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 64*1024), 1<<20)
	for sc.Scan() {
		line := sc.Bytes()
		if len(strings.TrimSpace(string(line))) == 0 {
			continue
		}
		c, err := ParseCommand(line)
		if err != nil {
			ev.Emit("error", map[string]string{"msg": err.Error()})
			continue
		}
		if c.Op == "shutdown" {
			return nil
		}
		k, _ := parseKey(c.Key)
		switch c.Op {
		case "add":
			g.Add(k)
		case "remove":
			g.Remove(k)
		case "disconnect":
			srv.DisconnectClient(k)
			time.AfterFunc(redisconnectAfter, func() {
				if !g.keys.Contains(k) { // re-added meanwhile: leave the new session alone
					srv.DisconnectClient(k)
				}
			})
		}
	}
	return sc.Err()
}
