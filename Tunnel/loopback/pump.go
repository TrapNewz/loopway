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

// Pump runs a Device without any VPN. What isn't for the loopback goes to `others`, and is
// dropped if there is nobody. Nothing else is routed into the tunnel then, so nothing else
// should come.
type Pump struct {
	*Device
	done   chan struct{}
	once   sync.Once
	others func(packet []byte)
}

// Start reads until Close or until the device fails, which it tells `failed`. `others` must not
// keep the packet or wait.
func Start(inner tun.Device, on bool, others func(packet []byte), failed func(error)) *Pump {
	pump := &Pump{Device: Wrap(inner, on), done: make(chan struct{}), others: others}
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
		kept, err := p.Read(bufs, sizes, headroom)
		if p.others != nil {
			for i := range kept {
				p.others(bufs[i][headroom : headroom+sizes[i]])
			}
		}
		if err != nil {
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

// Send hands one packet to iOS. If that fails, the next Read says why.
func (p *Pump) Send(packet []byte) {
	buf := make([]byte, headroom+len(packet))
	copy(buf[headroom:], packet)
	p.Write([][]byte{buf}, headroom)
}

// Done is closed when the pump has ended, also by itself.
func (p *Pump) Done() <-chan struct{} { return p.done }

// HasEnded says the same at once.
func (p *Pump) HasEnded() bool {
	select {
	case <-p.done:
		return true
	default:
		return false
	}
}

// Close ends the pump and waits until it has let go of the device.
func (p *Pump) Close() error {
	var err error
	p.once.Do(func() { err = p.Device.Close() })
	<-p.done
	return err
}
