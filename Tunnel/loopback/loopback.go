// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

// Package loopback answers one address inside a tunnel with the phone itself.
//
// Sideloading tools talk to 10.7.0.1 as if it were a computer. Device sits between
// iOS and WireGuard: a packet for that address goes straight back to iOS with its two
// addresses swapped, so the phone's own service receives it. Its answer goes to
// 10.7.0.1 again, is swapped again, and reaches the app that asked. Such packets never
// reach WireGuard, so they never leave the phone.
package loopback

import (
	"net/netip"
	"sync"
	"sync/atomic"

	"golang.zx2c4.com/wireguard/tun"
)

// Address is the one BariStore and SideStore expect.
var Address = netip.AddrFrom4([4]byte{10, 7, 0, 1})

const (
	minHeader = 20
	sourceAt  = 12
	targetAt  = 16
)

// Device is a tun.Device that turns packets for one address around.
type Device struct {
	tun.Device
	address [4]byte
	on      atomic.Bool
	turned  atomic.Uint64
	failed  atomic.Uint64
	refused atomic.Uint64

	// Read writes packets back while WireGuard writes its own.
	writing sync.Mutex
}

// Wrap puts the loopback in front of a device.
func Wrap(inner tun.Device, on bool) *Device {
	device := &Device{Device: inner, address: Address.As4()}
	device.on.Store(on)
	return device
}

// SetOn turns the loopback on or off while the tunnel runs.
func (d *Device) SetOn(on bool) { d.on.Store(on) }

// IsOn tells whether packets are turned around.
func (d *Device) IsOn() bool { return d.on.Load() }

// Counts are how many packets were turned around, could not be written back, and came
// out of the VPN pretending to be the loopback.
func (d *Device) Counts() (turned, failed, refused uint64) {
	return d.turned.Load(), d.failed.Load(), d.refused.Load()
}

// Read hands on everything that is not for the loopback. It only returns without a
// packet if the device below did.
func (d *Device) Read(bufs [][]byte, sizes []int, offset int) (int, error) {
	for {
		count, err := d.Device.Read(bufs, sizes, offset)
		if count == 0 || !d.on.Load() {
			return count, err
		}
		kept := 0
		for i := range count {
			packet := bufs[i][offset : offset+sizes[i]]
			if d.isForLoopback(packet) {
				d.turnAround(bufs[i][:offset+sizes[i]], offset)
				continue
			}
			// The buffers belong to the caller and stay in their order, so the bytes
			// move up instead.
			if kept != i {
				copy(bufs[kept][offset:], packet)
				sizes[kept] = sizes[i]
			}
			kept++
		}
		if kept > 0 || err != nil {
			return kept, err
		}
	}
}

// Write takes what came out of the VPN. Nobody out there may speak as the loopback
// address: the phone's services trust it.
func (d *Device) Write(bufs [][]byte, offset int) (int, error) {
	if d.on.Load() {
		for i := range bufs {
			if d.claimsLoopback(bufs[i], offset) {
				return d.writeHonest(bufs, offset)
			}
		}
	}
	return d.write(bufs, offset)
}

func (d *Device) writeHonest(bufs [][]byte, offset int) (int, error) {
	honest := make([][]byte, 0, len(bufs))
	for _, buf := range bufs {
		if d.claimsLoopback(buf, offset) {
			d.refused.Add(1)
			continue
		}
		honest = append(honest, buf)
	}
	if len(honest) > 0 {
		if written, err := d.write(honest, offset); err != nil {
			return written, err
		}
	}
	return len(bufs), nil
}

func (d *Device) write(bufs [][]byte, offset int) (int, error) {
	d.writing.Lock()
	defer d.writing.Unlock()
	return d.Device.Write(bufs, offset)
}

// turnAround swaps the two addresses. The checksums of IP, TCP and UDP are sums over
// both of them, so they stay right.
func (d *Device) turnAround(buf []byte, offset int) {
	packet := buf[offset:]
	source := [4]byte(packet[sourceAt:targetAt])
	if source == d.address {
		// From the loopback to itself: it would go round forever.
		d.failed.Add(1)
		return
	}
	copy(packet[sourceAt:targetAt], packet[targetAt:minHeader])
	copy(packet[targetAt:minHeader], source[:])
	// One lost packet must not end the VPN. TCP sends it again, and if the device is
	// gone, the next Read says so.
	if _, err := d.write([][]byte{buf}, offset); err != nil {
		d.failed.Add(1)
		return
	}
	d.turned.Add(1)
}

func (d *Device) isForLoopback(packet []byte) bool {
	return isIPv4(packet) && [4]byte(packet[targetAt:minHeader]) == d.address
}

func (d *Device) claimsLoopback(buf []byte, offset int) bool {
	if len(buf) < offset {
		return false
	}
	packet := buf[offset:]
	return isIPv4(packet) && [4]byte(packet[sourceAt:targetAt]) == d.address
}

// isIPv4 also refuses packets whose header is cut off or claims to be too short.
func isIPv4(packet []byte) bool {
	return len(packet) >= minHeader && packet[0]>>4 == 4 && packet[0]&0x0f >= 5
}
