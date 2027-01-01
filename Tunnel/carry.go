// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package main

import (
	"fmt"
	"os"
	"time"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"

	"github.com/TrapNewz/loopway/tunnel/loopback"
)

// Larger than any packet: the interface has an MTU of 1280 to 1500.
const largestPacket = 65535

// carry leaves the VPN to someone else, who takes packets from the other end of a pair of
// sockets and puts others in, one at a time. Only the loopback is done here. The socket is copied,
// so the one that comes in stays open, and can be given to the next tunnel.
func carry(inner tun.Device, isLoopbackOn bool, socket int, log *device.Logger) (tunnel, error) {
	copied, err := unix.Dup(socket)
	if err == nil {
		if err = unix.SetNonblock(copied, true); err != nil {
			unix.Close(copied)
		}
	}
	if err != nil {
		inner.Close()
		return tunnel{}, fmt.Errorf("unable to use the socket: %w", err)
	}
	other := os.NewFile(uintptr(copied), "other")
	connection, err := other.SyscallConn()
	if err != nil {
		inner.Close()
		other.Close()
		return tunnel{}, err
	}
	// Without waiting: as long as nobody takes them, packets have to go, or the loopback would
	// wait as well. Whoever sent them sends them again.
	pump := loopback.Start(inner, isLoopbackOn, func(packet []byte) {
		connection.Write(func(socket uintptr) bool {
			unix.Write(int(socket), packet)
			return true
		})
	}, func(err error) { log.Errorf("The tunnel stopped: %v", err) })
	go func() {
		packet := make([]byte, largestPacket)
		for {
			count, err := other.Read(packet)
			switch {
			case err == nil && count > 0:
				pump.Send(packet[:count])
			case pump.HasEnded():
				return
			case err != nil:
				// iOS can break a socket for a moment. Closing it ends this.
				if _, gone := other.Stat(); gone != nil {
					return
				}
				time.Sleep(time.Second / 10)
			}
		}
	}()
	log.Verbosef("Carrying packets started")
	return tunnel{loop: pump.Device, pump: pump, other: other}, nil
}
