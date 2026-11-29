package main

import (
	"errors"
	"io"
	"net"
)

// Pipe joins a to a fresh connection to target. When either direction ends, both
// conns close so the other copy returns. It returns the first non-EOF error.
func Pipe(a net.Conn, target string, dial func(string) (net.Conn, error)) error {
	b, err := dial(target)
	if err != nil {
		a.Close()
		return err
	}
	res := make(chan error, 2)
	cp := func(dst, src net.Conn) {
		_, err := io.Copy(dst, src)
		res <- err
		a.Close()
		b.Close()
	}
	go cp(a, b)
	go cp(b, a)
	first := <-res
	second := <-res
	if first != nil && !errors.Is(first, io.EOF) {
		return first
	}
	// The second copy fails only because we closed it; that is not a real error.
	_ = second
	return nil
}
