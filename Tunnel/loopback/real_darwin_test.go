// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package loopback

import (
	"bytes"
	"io"
	"net"
	"os"
	"os/exec"
	"testing"
	"time"

	"golang.zx2c4.com/wireguard/tun"
)

// The loopback on a real interface of a Mac, with a real TCP connection through it:
// sudo go test -run TestRealInterface ./loopback
func TestRealInterface(t *testing.T) {
	if os.Geteuid() != 0 {
		t.Skip("only root may make an interface")
	}
	device, err := tun.CreateTUN("utun", 1280)
	if err != nil {
		t.Fatal(err)
	}
	name, _ := device.Name()
	pump := Start(device, true, nil, func(err error) { t.Errorf("failed: %v", err) })
	defer pump.Close()
	if out, err := exec.Command("ifconfig", name, "inet", "10.7.0.0", "10.7.0.1", "netmask", "255.255.255.255", "up").CombinedOutput(); err != nil {
		t.Fatalf("%s: %v", out, err)
	}

	service, err := net.Listen("tcp4", "0.0.0.0:0")
	if err != nil {
		t.Fatal(err)
	}
	defer service.Close()
	go func() {
		client, err := service.Accept()
		if err != nil {
			return
		}
		defer client.Close()
		if host, _, _ := net.SplitHostPort(client.RemoteAddr().String()); host != Address.String() {
			t.Errorf("the service sees %v", client.RemoteAddr())
		}
		io.Copy(client, client)
	}()

	_, port, _ := net.SplitHostPort(service.Addr().String())
	client, err := net.DialTimeout("tcp4", net.JoinHostPort(Address.String(), port), 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	client.SetDeadline(time.Now().Add(20 * time.Second))
	sent := bytes.Repeat([]byte("around and back "), 5<<16)
	go client.Write(sent)
	got := make([]byte, len(sent))
	if _, err := io.ReadFull(client, got); err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(sent, got) {
		t.Error("it changed on the way")
	}
	turned, failed, refused := pump.Counts()
	t.Logf("%d MB there and back, %d packets turned around, %d failed, %d refused", len(sent)>>20, turned, failed, refused)
}
