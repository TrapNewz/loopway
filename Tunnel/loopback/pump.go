// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package loopback

import (
	"errors"
	"os"
	"sync"

	"golang.zx2c4.com/wireguard/tun"
)

const (
	// The BSD kind of device needs four bytes in front of each packet.
	headroom = 16
	// Larger than any packet: the interface has an MTU of 1280 to 1500.
	bufferSize = headroom + 65535
)

// Pump runs a Device without any VPN: what isn't for the loopback is dropped. Nothing
// else is routed into the tunnel then, so nothing else should come.
type Pump struct {
	*Device
	done chan struct{}
	once sync.Once
}

// Start reads until Close or until the device fails, which it tells `failed`.
func Start(inner tun.Device, failed func(error)) *Pump {
	pump := &Pump{Device: Wrap(inner, true), done: make(chan struct{})}
	// The device stops when nobody takes its news.
	go func() {
		for range inner.Events() {
		}
	}()
	go pump.run(failed)
	return pump
}

func (p *Pump) run(failed func(error)) {
	defer close(p.done)
	count := max(p.BatchSize(), 1)
	bufs, sizes := make([][]byte, count), make([]int, count)
	for i := range bufs {
		bufs[i] = make([]byte, bufferSize)
	}
	for {
		if _, err := p.Read(bufs, sizes, headroom); err != nil {
			if errors.Is(err, tun.ErrTooManySegments) {
				continue
			}
			if !errors.Is(err, os.ErrClosed) && failed != nil {
				failed(err)
			}
			return
		}
	}
}

// Done is closed when the pump has ended, also by itself.
func (p *Pump) Done() <-chan struct{} { return p.done }

// Close ends the pump and waits until it has let go of the device.
func (p *Pump) Close() error {
	var err error
	p.once.Do(func() { err = p.Device.Close() })
	<-p.done
	return err
}
