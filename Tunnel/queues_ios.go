// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package main

import "golang.zx2c4.com/wireguard/device"

// On iOS wireguard-go has 1024 buffers, and its queues can hold all of them. New sockets then
// wait for a receiver that waits for a buffer, forever. With shorter queues some buffers are
// always left.
func init() {
	device.QueueOutboundSize = 256
	device.QueueInboundSize = 256
	device.QueueHandshakeSize = 128
}
