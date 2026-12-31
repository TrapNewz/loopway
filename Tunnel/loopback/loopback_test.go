// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package loopback

import (
	"bytes"
	"encoding/binary"
	"errors"
	"net/netip"
	"os"
	"sync"
	"testing"
	"time"

	"golang.zx2c4.com/wireguard/tun"
)

const (
	phone    = "10.66.12.34"
	loop     = "10.7.0.1"
	internet = "203.0.113.9"
)

type batch struct {
	packets [][]byte
	err     error
}

// fake is a device that plays back batches and keeps what is written to it.
type fake struct {
	in     chan batch
	closed chan struct{}
	once   sync.Once
	events chan tun.Event
	size   int

	mu       sync.Mutex
	busy     bool
	written  [][]byte
	offsets  []int
	writeErr error
}

func newFake(size int, batches ...batch) *fake {
	f := &fake{in: make(chan batch, 1024), closed: make(chan struct{}), events: make(chan tun.Event), size: size}
	for _, b := range batches {
		f.in <- b
	}
	return f
}

func (f *fake) Read(bufs [][]byte, sizes []int, offset int) (int, error) {
	select {
	case b := <-f.in:
		for i, packet := range b.packets {
			sizes[i] = copy(bufs[i][offset:], packet)
		}
		return len(b.packets), b.err
	case <-f.closed:
		return 0, os.ErrClosed
	}
}

func (f *fake) Write(bufs [][]byte, offset int) (int, error) {
	f.mu.Lock()
	if f.busy {
		f.mu.Unlock()
		panic("two writes at once")
	}
	f.busy = true
	f.mu.Unlock()
	time.Sleep(time.Microsecond)
	f.mu.Lock()
	defer f.mu.Unlock()
	f.busy = false
	if f.writeErr != nil {
		return 0, f.writeErr
	}
	for _, buf := range bufs {
		f.written = append(f.written, bytes.Clone(buf[offset:]))
		f.offsets = append(f.offsets, offset)
		// The real one writes into the four bytes in front.
		clear(buf[offset-4 : offset])
	}
	return len(bufs), nil
}

func (f *fake) File() *os.File           { return nil }
func (f *fake) MTU() (int, error)        { return 1280, nil }
func (f *fake) Name() (string, error)    { return "fake", nil }
func (f *fake) Events() <-chan tun.Event { return f.events }
func (f *fake) BatchSize() int           { return f.size }
func (f *fake) Close() error {
	f.once.Do(func() { close(f.closed); close(f.events) })
	return nil
}

func sum(parts ...[]byte) uint16 {
	var total uint32
	for _, part := range parts {
		for i := 0; i < len(part); i += 2 {
			if i+1 < len(part) {
				total += uint32(binary.BigEndian.Uint16(part[i:]))
			} else {
				total += uint32(part[i]) << 8
			}
		}
	}
	for total > 0xffff {
		total = total>>16 + total&0xffff
	}
	return uint16(total)
}

// packet is IPv4 with right checksums. TCP is protocol 6, UDP 17.
func packet(from, to string, protocol byte, words int, payload string) []byte {
	source, target := netip.MustParseAddr(from).As4(), netip.MustParseAddr(to).As4()
	header := make([]byte, words*4)
	header[0] = 0x40 | byte(words)
	header[8], header[9] = 64, protocol
	copy(header[12:], source[:])
	copy(header[16:], target[:])
	body := make([]byte, map[byte]int{6: 20, 17: 8}[protocol])
	binary.BigEndian.PutUint16(body[0:], 50000)
	binary.BigEndian.PutUint16(body[2:], 62078)
	at := 16
	if protocol == 17 {
		binary.BigEndian.PutUint16(body[4:], uint16(8+len(payload)))
		at = 6
	} else {
		body[12] = 5 << 4
	}
	body = append(body, payload...)
	binary.BigEndian.PutUint16(header[2:], uint16(len(header)+len(body)))
	binary.BigEndian.PutUint16(header[10:], ^sum(header))
	binary.BigEndian.PutUint16(body[at:], ^sum(source[:], target[:], []byte{0, protocol}, length(body), body))
	return append(header, body...)
}

func length(body []byte) []byte { return binary.BigEndian.AppendUint16(nil, uint16(len(body))) }

func assertChecksums(t *testing.T, p []byte) {
	t.Helper()
	header := int(p[0]&15) * 4
	if sum(p[:header]) != 0xffff {
		t.Error("the IP checksum is wrong")
	}
	if sum(p[12:20], []byte{0, p[9]}, length(p[header:]), p[header:]) != 0xffff {
		t.Error("the checksum of the content is wrong")
	}
}

func buffers(count, offset int) ([][]byte, []int) {
	bufs := make([][]byte, count)
	for i := range bufs {
		bufs[i] = bytes.Repeat([]byte{0xee}, offset+2000)
	}
	return bufs, make([]int, count)
}

func TestTurnsPacketsAround(t *testing.T) {
	for name, want := range map[string][]byte{
		"tcp":          packet(phone, loop, 6, 5, "hello"),
		"udp, odd":     packet(phone, loop, 17, 5, "odd"),
		"with options": packet(phone, loop, 6, 8, "options"),
	} {
		for _, offset := range []int{4, 16, 80} {
			t.Run(name, func(t *testing.T) {
				other := packet(phone, internet, 6, 5, "web")
				inner := newFake(1, batch{packets: [][]byte{want}}, batch{packets: [][]byte{other}})
				device := Wrap(inner, true)
				bufs, sizes := buffers(1, offset)

				count, err := device.Read(bufs, sizes, offset)

				if count != 1 || err != nil || !bytes.Equal(bufs[0][offset:offset+sizes[0]], other) {
					t.Fatalf("WireGuard should only see the other packet, got %d, %v", count, err)
				}
				if len(inner.written) != 1 || inner.offsets[0] != offset {
					t.Fatalf("wrote %d packets", len(inner.written))
				}
				back := inner.written[0]
				if len(back) != len(want) || !bytes.Equal(back[12:16], want[16:20]) || !bytes.Equal(back[16:20], want[12:16]) {
					t.Error("the addresses are not swapped")
				}
				if !bytes.Equal(back[20:], want[20:]) || !bytes.Equal(back[:12], want[:12]) {
					t.Error("more than the addresses changed")
				}
				assertChecksums(t, want)
				assertChecksums(t, back)
			})
		}
	}
}

func TestAWholeConversation(t *testing.T) {
	// App to loopback, and the phone's service answering the loopback.
	ask := packet(phone, loop, 6, 5, "are you there")
	inner := newFake(1, batch{packets: [][]byte{ask}}, batch{err: os.ErrClosed})
	device := Wrap(inner, true)
	bufs, sizes := buffers(1, 16)
	device.Read(bufs, sizes, 16)
	arrived := netip.AddrFrom4([4]byte(inner.written[0][12:16]))
	if arrived.String() != loop {
		t.Fatalf("the service sees %v", arrived)
	}
	inner.in <- batch{packets: [][]byte{packet(phone, loop, 6, 5, "yes")}}
	inner.in <- batch{err: os.ErrClosed}
	device.Read(bufs, sizes, 16)
	if !bytes.HasSuffix(inner.written[1], []byte("yes")) || !bytes.Equal(inner.written[1][16:20], ask[12:16]) {
		t.Error("the answer did not come back to the phone")
	}
}

func TestMixedBatchKeepsTheOrder(t *testing.T) {
	a, b, c := packet(phone, internet, 6, 5, "a"), packet(phone, internet, 17, 5, "bbbb"), packet(phone, internet, 6, 5, "cc")
	inner := newFake(6, batch{packets: [][]byte{
		packet(phone, loop, 6, 5, "1"), a, packet(phone, loop, 6, 5, "22"), b, c, packet(phone, loop, 6, 5, "333"),
	}})
	device := Wrap(inner, true)
	bufs, sizes := buffers(6, 16)
	first := &bufs[0][0]

	count, err := device.Read(bufs, sizes, 16)

	if count != 3 || err != nil {
		t.Fatalf("got %d, %v", count, err)
	}
	for i, want := range [][]byte{a, b, c} {
		if !bytes.Equal(bufs[i][16:16+sizes[i]], want) {
			t.Errorf("packet %d changed", i)
		}
	}
	if &bufs[0][0] != first {
		t.Error("the caller's buffers were moved")
	}
	if len(inner.written) != 3 {
		t.Errorf("turned %d around", len(inner.written))
	}
}

func TestLeavesEverythingElseAlone(t *testing.T) {
	six := make([]byte, 60)
	six[0] = 0x60
	copy(six[12:], []byte{1, 2, 3, 4, 10, 7, 0, 1})
	short := packet(phone, loop, 6, 5, "")[:19]
	lying := packet(phone, loop, 6, 5, "")
	lying[0] = 0x44
	for name, p := range map[string][]byte{
		"internet":              packet(phone, internet, 6, 5, "x"),
		"neighbour":             packet(phone, "10.7.0.2", 6, 5, "x"),
		"from the loopback":     packet(loop, internet, 6, 5, "x"),
		"IPv6 with those bytes": six,
		"cut off":               short,
		"header too short":      lying,
		"one byte":              {0x45},
		"empty":                 {},
	} {
		t.Run(name, func(t *testing.T) {
			inner := newFake(1, batch{packets: [][]byte{p}})
			bufs, sizes := buffers(1, 16)
			count, err := Wrap(inner, true).Read(bufs, sizes, 16)
			if count != 1 || err != nil || !bytes.Equal(bufs[0][16:16+sizes[0]], p) || len(inner.written) != 0 {
				t.Errorf("count %d, err %v, written %d", count, err, len(inner.written))
			}
		})
	}
}

func TestOffMeansOff(t *testing.T) {
	p := packet(phone, loop, 6, 5, "x")
	inner := newFake(1, batch{packets: [][]byte{p}}, batch{packets: [][]byte{p}}, batch{err: os.ErrClosed})
	device := Wrap(inner, false)
	bufs, sizes := buffers(1, 16)
	if count, _ := device.Read(bufs, sizes, 16); count != 1 || len(inner.written) != 0 {
		t.Error("it is off, but the packet was turned around")
	}
	device.SetOn(true)
	if count, _ := device.Read(bufs, sizes, 16); count != 0 || len(inner.written) != 1 {
		t.Error("it is on, but the packet was not turned around")
	}
}

func TestErrors(t *testing.T) {
	boom := errors.New("boom")
	p, other := packet(phone, loop, 6, 5, "x"), packet(phone, internet, 6, 5, "y")
	bufs, sizes := buffers(4, 16)

	if count, err := Wrap(newFake(1, batch{err: boom}), true).Read(bufs, sizes, 16); count != 0 || err != boom {
		t.Errorf("got %d, %v", count, err)
	}
	// Packets and an error in one answer: both arrive.
	if count, err := Wrap(newFake(2, batch{[][]byte{p, other}, boom}), true).Read(bufs, sizes, 16); count != 1 || err != boom {
		t.Errorf("got %d, %v", count, err)
	}
	if count, err := Wrap(newFake(1, batch{[][]byte{p}, boom}), true).Read(bufs, sizes, 16); count != 0 || err != boom {
		t.Errorf("got %d, %v", count, err)
	}
	// A failed write loses that packet and nothing more.
	inner := newFake(1, batch{packets: [][]byte{p}}, batch{packets: [][]byte{other}})
	inner.writeErr = boom
	device := Wrap(inner, true)
	if count, err := device.Read(bufs, sizes, 16); count != 1 || err != nil {
		t.Errorf("got %d, %v", count, err)
	}
	if turned, failed, _ := device.Counts(); turned != 0 || failed != 1 {
		t.Errorf("counted %d and %d", turned, failed)
	}
}

func TestNoEndlessLoop(t *testing.T) {
	inner := newFake(1, batch{packets: [][]byte{packet(loop, loop, 6, 5, "x")}}, batch{err: os.ErrClosed})
	bufs, sizes := buffers(1, 16)
	Wrap(inner, true).Read(bufs, sizes, 16)
	if len(inner.written) != 0 {
		t.Error("a packet from the loopback to itself was written back")
	}
}

func TestNobodyOutsideSpeaksAsTheLoopback(t *testing.T) {
	good, bad := packet(internet, phone, 6, 5, "good"), packet(loop, phone, 6, 5, "bad")
	with := func(p []byte) []byte { return append(make([]byte, 16), p...) }
	inner := newFake(4)
	device := Wrap(inner, true)

	count, err := device.Write([][]byte{with(good), with(bad), with(good)}, 16)

	if count != 3 || err != nil || len(inner.written) != 2 {
		t.Errorf("count %d, err %v, written %d", count, err, len(inner.written))
	}
	if count, err := device.Write([][]byte{with(bad)}, 16); count != 1 || err != nil || len(inner.written) != 2 {
		t.Error("the false packet got through")
	}
	device.SetOn(false)
	if device.Write([][]byte{with(bad)}, 16); len(inner.written) != 3 {
		t.Error("without the loopback the address is like any other")
	}
}

func TestReadsAndWritesAtOnce(t *testing.T) {
	const rounds = 400
	inner := newFake(2)
	device := Wrap(inner, true)
	var group sync.WaitGroup
	for range 4 {
		group.Go(func() {
			for range rounds {
				buf := append(make([]byte, 16), packet(internet, phone, 6, 5, "down")...)
				if _, err := device.Write([][]byte{buf}, 16); err != nil {
					t.Error(err)
				}
			}
		})
	}
	group.Go(func() {
		for range rounds {
			inner.in <- batch{packets: [][]byte{packet(phone, loop, 6, 5, "loop"), packet(phone, internet, 6, 5, "up")}}
		}
	})
	group.Go(func() {
		bufs, sizes := buffers(2, 16)
		for range rounds {
			if count, err := device.Read(bufs, sizes, 16); count != 1 || err != nil {
				t.Errorf("got %d, %v", count, err)
			}
		}
	})
	group.Wait()
	if turned, _, _ := device.Counts(); turned != rounds || len(inner.written) != 5*rounds {
		t.Errorf("turned %d, written %d", turned, len(inner.written))
	}
}

func TestPump(t *testing.T) {
	inner := newFake(1, batch{packets: [][]byte{packet(phone, internet, 6, 5, "dropped")}}, batch{packets: [][]byte{packet(phone, loop, 6, 5, "x")}})
	pump := Start(inner, true, nil, func(err error) { t.Errorf("failed: %v", err) })
	for deadline := time.Now().Add(5 * time.Second); ; time.Sleep(time.Millisecond) {
		if turned, _, _ := pump.Counts(); turned == 1 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("nothing was turned around")
		}
	}
	pump.Close()
	pump.Close()

	failed := make(chan error, 1)
	broken := Start(newFake(1, batch{err: errors.New("boom")}), true, nil, func(err error) { failed <- err })
	select {
	case <-failed:
	case <-time.After(5 * time.Second):
		t.Error("nobody was told")
	}
	broken.Close()
}

func FuzzRead(f *testing.F) {
	f.Add(packet(phone, loop, 6, 5, "x"))
	f.Add([]byte{0x4f})
	f.Fuzz(func(t *testing.T, data []byte) {
		if len(data) > 1900 {
			return
		}
		inner := newFake(1, batch{packets: [][]byte{data}}, batch{err: os.ErrClosed})
		bufs, sizes := buffers(1, 16)
		count, _ := Wrap(inner, true).Read(bufs, sizes, 16)
		if count == 1 && !bytes.Equal(bufs[0][16:16+sizes[0]], data) {
			t.Error("a packet that was handed on changed")
		}
		if count+len(inner.written) > 1 {
			t.Error("one packet became two")
		}
	})
}

func BenchmarkPassing(b *testing.B) {
	p := packet(phone, internet, 6, 5, string(make([]byte, 1200)))
	device := Wrap(endless{newFake(1), p}, true)
	bufs, sizes := buffers(1, 16)
	b.ReportAllocs()
	for b.Loop() {
		device.Read(bufs, sizes, 16)
	}
}

type endless struct {
	*fake
	packet []byte
}

func (e endless) Read(bufs [][]byte, sizes []int, offset int) (int, error) {
	sizes[0] = copy(bufs[0][offset:], e.packet)
	return 1, nil
}
