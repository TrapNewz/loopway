// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package loopback

import (
	"bytes"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"net/netip"
	"testing"
	"time"

	"golang.zx2c4.com/wireguard/conn/bindtest"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/tuntest"
)

// Two real WireGuard devices, one of them with the loopback in front.
func TestWithWireGuard(t *testing.T) {
	keys := [2]*ecdh.PrivateKey{}
	for i := range keys {
		keys[i], _ = ecdh.X25519().GenerateKey(rand.Reader)
	}
	binds := bindtest.NewChannelBinds()
	tuns := [2]*tuntest.ChannelTUN{tuntest.NewChannelTUN(), tuntest.NewChannelTUN()}
	devices := [2]*device.Device{}
	for i := range devices {
		inner := tuns[i].TUN()
		if i == 0 {
			inner = Wrap(inner, true)
		}
		devices[i] = device.NewDevice(inner, binds[i], device.NewLogger(device.LogLevelError, ""))
		defer devices[i].Close()
		other := keys[1-i].PublicKey().Bytes()
		config := fmt.Sprintf("private_key=%s\nlisten_port=0\nreplace_peers=true\npublic_key=%s\nreplace_allowed_ips=true\nallowed_ip=0.0.0.0/0\n",
			hex.EncodeToString(keys[i].Bytes()), hex.EncodeToString(other))
		if err := devices[i].IpcSet(config); err != nil {
			t.Fatal(err)
		}
		if err := devices[i].Up(); err != nil {
			t.Fatal(err)
		}
	}
	// This kind of bind only knows where the other one listens once both are up.
	for i := range devices {
		var port string
		settings, _ := devices[1-i].IpcGet()
		for _, line := range bytes.Split([]byte(settings), []byte("\n")) {
			if value, found := bytes.CutPrefix(line, []byte("listen_port=")); found {
				port = string(value)
			}
		}
		if err := devices[i].IpcSet(fmt.Sprintf("public_key=%s\nendpoint=127.0.0.1:%s\n", hex.EncodeToString(keys[1-i].PublicKey().Bytes()), port)); err != nil {
			t.Fatal(err)
		}
	}

	receive := func(from chan []byte, what string) []byte {
		t.Helper()
		select {
		case got := <-from:
			return got
		case <-time.After(5 * time.Second):
			t.Fatalf("%s did not arrive", what)
			return nil
		}
	}
	// ChannelTUN calls what the phone sends Outbound, and what reaches the phone Inbound.
	web := tuntest.Ping(netip.MustParseAddr(internet), netip.MustParseAddr(phone))
	tuns[0].Outbound <- web
	if !bytes.Equal(receive(tuns[1].Inbound, "a packet for the internet"), web) {
		t.Error("it changed on the way")
	}
	tuns[0].Outbound <- packet(phone, loop, 6, 5, "stay here")
	back := receive(tuns[0].Inbound, "the packet for the loopback")
	if !bytes.HasSuffix(back, []byte("stay here")) || !bytes.Equal(back[16:20], []byte{10, 66, 12, 34}) {
		t.Error("it did not come back turned around")
	}
	// The next thing the other side sees has to be this one.
	tuns[0].Outbound <- web
	if !bytes.Equal(receive(tuns[1].Inbound, "the second packet"), web) {
		t.Error("the packet for the loopback left the phone")
	}
	// And a server can't pretend to be the loopback.
	tuns[1].Outbound <- packet(loop, phone, 6, 5, "let me in")
	answer := tuntest.Ping(netip.MustParseAddr(phone), netip.MustParseAddr(internet))
	tuns[1].Outbound <- answer
	if !bytes.Equal(receive(tuns[0].Inbound, "the answer"), answer) {
		t.Error("a false packet reached the phone")
	}
}
