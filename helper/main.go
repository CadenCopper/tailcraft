// Command helper is the TailCraft helper: it serves one TCP port over tailcat to approved node
// keys only, controlled by JSON lines on stdin and reporting JSON events on stdout.
package main

import (
	"context"
	"flag"
	"log"
	"net"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/tailscale/tailcat"
	"tailscale.com/tailcfg"
)

func main() {
	stateDir := flag.String("state-dir", "", "directory holding server-state.json (required)")
	target := flag.String("target", "", "host:port to pipe accepted connections to (required)")
	port := flag.Uint("port", 25565, "tailcat virtual TCP port to serve")
	flag.Parse()
	if *stateDir == "" || *target == "" || *port == 0 || *port > 65535 {
		flag.Usage()
		os.Exit(2)
	}
	os.Exit(run(*stateDir, *target, uint16(*port)))
}

func run(stateDir, target string, port uint16) int {
	ev := NewEvents(os.Stdout)
	fail := func(err error) int { ev.Emit("error", map[string]string{"msg": err.Error()}); return 1 }

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer stop()

	st, err := LoadOrCreateState(stateDir)
	if err != nil {
		return fail(err)
	}
	// Pick the nearest region once and pin it, like `tailcat genkey --fixed-region`,
	// so later starts reuse it and the address stays the same.
	var region *tailcfg.DERPRegion
	if st.RegionID == 0 {
		ci := tailcat.ConnInfo{RegionID: -1}
		if err := ci.Expand(ctx, tailcat.ExpandForServer); err != nil {
			return fail(err)
		}
		region = ci.Region[0]
		if err := st.PinRegion(stateDir, region.RegionID); err != nil {
			return fail(err)
		}
	} else {
		// Display name only: the address does not carry it, so ask the DERP map; never fail startup over it.
		ci := tailcat.ConnInfo{RegionID: st.RegionID}
		if err := ci.Expand(ctx, tailcat.ExpandForServer); err == nil && len(ci.Region) > 0 {
			region = ci.Region[0]
		}
	}

	gate := NewGate(ev)
	defer gate.Close()
	srv := &tailcat.Server{
		Key:          st.Key,
		PresharedKey: st.PSK,
		RegionID:     st.RegionID,
		AllowClient:  gate.Allow,
		// tailcat logs every meow; stderr keeps that off the event stream (and its rate cap).
		Logf: log.New(os.Stderr, "tailcat: ", log.LstdFlags).Printf,
	}
	dial := func(a string) (net.Conn, error) { return net.DialTimeout("tcp", a, 5*time.Second) }
	srv.OnTCP = func(p uint16) func(net.Conn) {
		if p != port {
			return nil
		}
		return func(c net.Conn) {
			k, _ := srv.PeerKey(c.RemoteAddr()) // what PeerEnv reports as TAILCAT_PEER_KEY
			f := map[string]string{"key": k.String()}
			ev.Emit("client-connected", f)
			if err := Pipe(c, target, dial); err != nil {
				f["msg"] = err.Error()
			}
			ev.Emit("client-disconnected", f)
		}
	}
	if err := srv.StartContext(ctx); err != nil {
		return fail(err)
	}
	defer srv.Close()

	// Short form names the region by ID (clients fetch the DERP map); the full
	// form embeds the relay so it works without that fetch (e.g. a TXT record).
	ci, err := tailcat.ParseAddr(srv.TailcatAddr())
	if err != nil {
		return fail(err)
	}
	ci.Region, ci.RegionID = nil, st.RegionID
	addr := ci.Addr()
	full, err := addr.Resolve(ctx, tailcat.ExpandForServer)
	if err != nil {
		return fail(err)
	}
	ev.Emit("ready", readyFields(string(addr), string(full), int(st.RegionID), pickRegionName(region, int(st.RegionID))))

	done := make(chan error, 1)
	go func() { done <- RunControl(os.Stdin, gate, srv, ev) }()
	select {
	case err := <-done:
		if err != nil {
			return fail(err)
		}
	case <-ctx.Done():
	}
	return 0
}

// readyFields is the payload of the ready event.
func readyFields(addr, full string, regionID int, regionName string) map[string]string {
	return map[string]string{"address": addr, "fullAddress": full, "region": strconv.Itoa(regionID), "regionName": regionName}
}

// pickRegionName prefers the region's name, then its code, then the numeric ID.
func pickRegionName(r *tailcfg.DERPRegion, id int) string {
	if r != nil {
		if r.RegionName != "" {
			return r.RegionName
		}
		if r.RegionCode != "" {
			return r.RegionCode
		}
	}
	return strconv.Itoa(id)
}
