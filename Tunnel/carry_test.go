// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package main

import (
	"bytes"
	"net/netip"
	"testing"
	"time"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/tuntest"
)

// pair is ours and the one that the tunnel gets.
func pair(t *testing.T) (ours, theirs int) {
	t.Helper()
	sockets, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_DGRAM, 0)
	if err != nil {
		t.Fatal(err)
	}
	unix.SetsockoptTimeval(sockets[0], unix.SOL_SOCKET, unix.SO_RCVTIMEO, &unix.Timeval{Sec: 5})
	t.Cleanup(func() { unix.Close(sockets[0]); unix.Close(sockets[1]) })
	return sockets[0], sockets[1]
}

func TestCarryingPackets(t *testing.T) {
	ours, theirs := pair(t)
	phone := newMadeUp()
	tunnel, err := carry(phone, true, theirs, device.NewLogger(device.LogLevelError, ""))
	if err != nil {
		t.Fatal(err)
	}
	phone.in <- hello
	packet := make([]byte, 2000)
	if count, err := unix.Read(ours, packet); err != nil || !bytes.Equal(packet[:count], hello) {
		t.Fatalf("got %d bytes, %v", count, err)
	}
	if _, err := unix.Write(ours, hello); err != nil {
		t.Fatal(err)
	}
	eventually(t, "a packet for the phone", func() bool { return phone.arrived.Load() == 1 })
	// The loopback is for the phone alone, and nobody out there may speak as it.
	phone.in <- tuntest.Ping(netip.MustParseAddr("10.7.0.1"), netip.MustParseAddr("10.66.12.34"))
	eventually(t, "the loopback", func() bool { return phone.arrived.Load() == 2 })
	unix.Write(ours, tuntest.Ping(netip.MustParseAddr("10.66.12.34"), netip.MustParseAddr("10.7.0.1")))
	eventually(t, "a refusal", func() bool { _, _, refused := tunnel.loop.Counts(); return refused == 1 })
	if values, ok := tunnel.statistics(); !ok || values[3] != 1 {
		t.Fatalf("statistics say %v, %v", values, ok)
	}
	inTime(t, "closing", 5*time.Second, tunnel.close)
	// The next tunnel gets the same socket.
	next := newMadeUp()
	tunnel, err = carry(next, false, theirs, device.NewLogger(device.LogLevelError, ""))
	if err != nil {
		t.Fatal(err)
	}
	next.in <- hello
	if count, err := unix.Read(ours, packet); err != nil || !bytes.Equal(packet[:count], hello) {
		t.Fatalf("got %d bytes after a restart, %v", count, err)
	}
	inTime(t, "closing again", 5*time.Second, tunnel.close)
}

// While there is no connection nobody takes the packets. The loopback has to work all the same.
func TestCarryingNeverWaits(t *testing.T) {
	_, theirs := pair(t)
	phone := newMadeUp()
	tunnel, err := carry(phone, true, theirs, device.NewLogger(device.LogLevelError, ""))
	if err != nil {
		t.Fatal(err)
	}
	inTime(t, "packets that nobody takes", 10*time.Second, func() {
		for range 20_000 {
			phone.in <- hello
		}
		phone.in <- tuntest.Ping(netip.MustParseAddr("10.7.0.1"), netip.MustParseAddr("10.66.12.34"))
	})
	eventually(t, "the loopback", func() bool { return phone.arrived.Load() == 1 })
	close(phone.broken)
	eventually(t, "the end", func() bool { _, ok := tunnel.statistics(); return !ok })
	inTime(t, "closing", 5*time.Second, tunnel.close)
}

func TestCarryingWithoutASocket(t *testing.T) {
	phone := newMadeUp()
	if _, err := carry(phone, true, -1, device.NewLogger(device.LogLevelError, "")); err == nil {
		t.Fatal("it started")
	}
	<-phone.closed
}
