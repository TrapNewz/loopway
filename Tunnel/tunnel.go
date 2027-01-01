// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"

	"github.com/TrapNewz/loopway/tunnel/dns"
	"github.com/TrapNewz/loopway/tunnel/loopback"
)

// A tunnel is WireGuard with the loopback in front, or what the phone does without a VPN server:
// the loopback, its own DNS, or both.
type tunnel struct {
	wireguard *device.Device
	loop      *loopback.Device
	pump      *loopback.Pump
	names     *dns.Server
	// Where packets go when someone else does the VPN, see `carry`.
	other *os.File
	// Held while WireGuard gets a new configuration or new sockets. Both at the same time
	// can wait for each other forever inside wireguard-go.
	changing *sync.Mutex
}

// steady keeps it from WireGuard when iOS takes the interface down and up again, which it does
// for a moment with every change of routes or DNS. WireGuard would stop and start with new
// sockets, without `changing`. When the VPN ends, iOS tells the extension.
type steady struct {
	tun.Device
	events chan tun.Event
}

func (s *steady) Events() <-chan tun.Event { return s.events }

func onlySizes(all <-chan tun.Event) chan tun.Event {
	some := make(chan tun.Event)
	go func() {
		defer close(some)
		for event := range all {
			if event&tun.EventMTUUpdate != 0 {
				some <- tun.EventMTUUpdate
			}
		}
	}()
	return some
}

// alone runs without a VPN server. An empty `lookups` means that DNS stays as it is.
func alone(inner tun.Device, isLoopbackOn bool, lookups string, log *device.Logger) (tunnel, error) {
	failed := func(err error) { log.Errorf("The tunnel without a VPN stopped: %v", err) }
	if lookups == "" {
		pump := loopback.Start(inner, isLoopbackOn, nil, failed)
		log.Verbosef("Loopback started")
		return tunnel{loop: pump.Device, pump: pump}, nil
	}
	config, err := dns.Parse(lookups)
	if err != nil {
		inner.Close()
		return tunnel{}, err
	}
	mtu, err := inner.MTU()
	if err != nil {
		mtu = 1280
	}
	// The first packet can come before Start has returned.
	var pump *loopback.Pump
	isReady := make(chan struct{})
	names := dns.Serve(config, mtu, func(packet []byte) {
		<-isReady
		pump.Send(packet)
	})
	pump = loopback.Start(inner, isLoopbackOn, names.Take, failed)
	close(isReady)
	log.Verbosef("DNS alone started")
	return tunnel{loop: pump.Device, pump: pump, names: names}, nil
}

// ask changes the DNS server of a tunnel that runs without a VPN.
func (t tunnel) ask(lookups string) error {
	config, err := dns.Parse(lookups)
	if err != nil {
		return err
	}
	t.names.Set(config)
	return nil
}

func (t tunnel) close() {
	if t.wireguard != nil {
		t.wireguard.Close()
		return
	}
	if t.names != nil {
		t.names.Close()
	}
	t.pump.Close()
	if t.other != nil {
		t.other.Close()
	}
}

func start(inner tun.Device, settings string, isLoopbackOn bool, log *device.Logger) (tunnel, error) {
	// Everything iOS sends into the tunnel passes the loopback before WireGuard.
	loop := loopback.Wrap(inner, isLoopbackOn)
	dev := device.NewDevice(&steady{Device: loop, events: onlySizes(loop.Events())}, conn.NewStdNetBind(), log)
	if err := dev.IpcSet(settings); err != nil {
		dev.Close()
		return tunnel{}, fmt.Errorf("unable to set IPC settings: %w", err)
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return tunnel{}, fmt.Errorf("unable to start: %w", err)
	}
	log.Verbosef("Device started")
	return tunnel{wireguard: dev, loop: loop, changing: new(sync.Mutex)}, nil
}

const replacePeers = "replace_peers=true\n"

// set takes another server, or another address of the same one.
//
// The old server goes first, before the key changes. Servers can have keys of their own, and the
// old one would be called with the new key in between. wireguard-go could also wait for itself
// forever: a changing key waits for a server's handshake, and an answer to that for the key.
//
// A server that still has something for us calls every 5 seconds, for up to two minutes. So a
// new server gets a new port, and nobody listens where the old one calls. The port has to come
// after the old server is gone and before the new one exists: then nothing is sending while the
// sockets change, which is the one thing that could make wireguard-go wait for itself.
func (t tunnel) set(settings string) error {
	if strings.Contains(settings, replacePeers) {
		settings = replacePeers + "listen_port=0\n" + strings.Replace(settings, replacePeers, "", 1)
	}
	t.changing.Lock()
	defer t.changing.Unlock()
	return t.wireguard.IpcSet(settings)
}

// newSockets is for after a change of the network. It may take a few tries.
func (t tunnel) newSockets(log *device.Logger) {
	for i := range 10 {
		t.changing.Lock()
		err := t.wireguard.BindUpdate()
		if err == nil {
			t.wireguard.SendKeepalivesToPeersWithCurrentKeypair()
		}
		t.changing.Unlock()
		if err == nil {
			return
		}
		log.Errorf("Unable to update bind, try %d: %v", i+1, err)
		time.Sleep(time.Second / 2)
	}
	log.Errorf("Gave up trying to update bind; tunnel is likely dysfunctional")
}

// statistics are bytes received, bytes sent, the last handshake in seconds since 1970, and
// packets turned around. Nothing when it has ended by itself, because the interface failed.
func (t tunnel) statistics() (values [4]int64, ok bool) {
	var ended <-chan struct{}
	if t.pump != nil {
		ended = t.pump.Done()
	} else {
		ended = t.wireguard.Wait()
	}
	select {
	case <-ended:
		return values, false
	default:
	}
	turned, _, _ := t.loop.Counts()
	values[3] = int64(turned)
	if t.wireguard == nil {
		return values, true
	}
	settings, err := t.wireguard.IpcGet()
	if err != nil {
		return values, false
	}
	places := map[string]int{"rx_bytes": 0, "tx_bytes": 1, "last_handshake_time_sec": 2}
	for lines := bufio.NewScanner(strings.NewReader(settings)); lines.Scan(); {
		key, value, _ := strings.Cut(lines.Text(), "=")
		if place, ok := places[key]; ok {
			if number, err := strconv.ParseInt(value, 10, 64); err == nil {
				values[place] = number
			}
		}
	}
	return values, true
}
