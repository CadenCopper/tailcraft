package main

import (
	"errors"
	"io"
	"net"
	"os"
	"testing"
	"time"
)

func TestPipeCopiesBothWays(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	go func() {
		c, err := ln.Accept()
		if err != nil {
			return
		}
		io.Copy(c, c) // echo
		c.Close()
	}()
	client, near := net.Pipe()
	done := make(chan error, 1)
	go func() {
		done <- Pipe(near, ln.Addr().String(), func(a string) (net.Conn, error) { return net.Dial("tcp", a) })
	}()

	if _, err := client.Write([]byte("hello")); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 5)
	if _, err := io.ReadFull(client, buf); err != nil || string(buf) != "hello" {
		t.Fatalf("got %q, %v", buf, err)
	}
	client.Close()
	select {
	case err := <-done:
		if err != nil {
			t.Fatalf("clean close should return nil, got %v", err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("Pipe did not return after client close")
	}
}

func TestPipeClosesClientWhenTargetCloses(t *testing.T) {
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	defer ln.Close()
	go func() {
		c, err := ln.Accept()
		if err == nil {
			c.Close()
		}
	}()
	client, near := net.Pipe()
	go Pipe(near, ln.Addr().String(), func(a string) (net.Conn, error) { return net.Dial("tcp", a) })
	client.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, err := client.Read(make([]byte, 1)); err == nil || errors.Is(err, os.ErrDeadlineExceeded) {
		t.Fatalf("expected EOF/closed, got %v", err)
	}
}
