// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package dns

import (
	"bytes"
	"context"
	"encoding/binary"
	"net/netip"
	"sync"
	"sync/atomic"
)

// Address is where the phone finds the answers, inside the tunnel. Next to the loopback's.
var Address = netip.AddrFrom4([4]byte{10, 7, 0, 53})

const (
	port       = 53
	ipHeader   = 20
	udpHeader  = 8
	udp        = 17
	moreToCome = 0x2000
	// So many at once. A page with a hundred sites needs less.
	mostAtOnce = 128
)

// Server takes lookups out of packets and puts the answers back into some.
type Server struct {
	*Forwarder
	// Hands one packet to iOS.
	send func([]byte)
	mtu  int

	context context.Context
	cancel  context.CancelFunc
	number  atomic.Uint32
	running sync.WaitGroup

	lock sync.Mutex
	// What is being asked. The phone repeats itself after a second.
	asked map[string]struct{}
}

// Serve starts to answer. `mtu` is the largest packet iOS takes.
func Serve(config Config, mtu int, send func([]byte)) *Server {
	s := &Server{Forwarder: New(config), send: send, mtu: max(mtu, 576), asked: make(map[string]struct{})}
	s.context, s.cancel = context.WithCancel(context.Background())
	return s
}

// Close stops, and waits until nothing is sent anymore.
func (s *Server) Close() {
	s.lock.Lock()
	s.cancel()
	s.lock.Unlock()
	s.running.Wait()
	s.Forwarder.Close()
}

// Take looks at one packet from the phone, and never waits. The packet stays with the caller.
func (s *Server) Take(packet []byte) {
	source, from, query, ok := read(packet)
	if !ok {
		return
	}
	// Who asks, and what.
	key := string(binary.BigEndian.AppendUint16(source[:], from)) + string(query)
	s.lock.Lock()
	_, isRunning := s.asked[key]
	if isRunning || len(s.asked) >= mostAtOnce || s.context.Err() != nil {
		s.lock.Unlock()
		return
	}
	s.asked[key] = struct{}{}
	s.running.Add(1)
	s.lock.Unlock()

	query = bytes.Clone(query)
	go func() {
		defer s.running.Done()
		answer := s.Ask(s.context, query)
		s.lock.Lock()
		delete(s.asked, key)
		s.lock.Unlock()
		if answer == nil || s.context.Err() != nil {
			return
		}
		for _, packet := range write(source, from, answer, uint16(s.number.Add(1)), s.mtu) {
			s.send(packet)
		}
	}()
}

// read takes a question out of a packet, if one is in there and it is whole.
func read(packet []byte) (source [4]byte, from uint16, query []byte, ok bool) {
	if len(packet) < ipHeader || packet[0]>>4 != 4 {
		return
	}
	header, total := int(packet[0]&0x0f)*4, int(binary.BigEndian.Uint16(packet[2:]))
	if header < ipHeader || total > len(packet) || total < header+udpHeader || packet[9] != udp {
		return
	}
	// A part of a larger one. No question is that long.
	if binary.BigEndian.Uint16(packet[6:])&0x3fff != 0 || [4]byte(packet[16:20]) != Address.As4() {
		return
	}
	inside := packet[header:total]
	size := int(binary.BigEndian.Uint16(inside[4:]))
	if binary.BigEndian.Uint16(inside[2:]) != port || size < udpHeader || size > len(inside) {
		return
	}
	return [4]byte(packet[12:16]), binary.BigEndian.Uint16(inside), inside[udpHeader:size], true
}

// write makes the packets for an answer. More than one if it doesn't fit, as IP does that.
func write(target [4]byte, to uint16, answer []byte, number uint16, mtu int) [][]byte {
	if len(answer) > 65535-ipHeader-udpHeader {
		return nil
	}
	whole := make([]byte, udpHeader, udpHeader+len(answer))
	binary.BigEndian.PutUint16(whole, port)
	binary.BigEndian.PutUint16(whole[2:], to)
	binary.BigEndian.PutUint16(whole[4:], uint16(udpHeader+len(answer)))
	whole = append(whole, answer...)
	source := Address.As4()
	sum := add(add(0, source[:]), target[:]) + udp + uint32(len(whole))
	check := fold(add(sum, whole))
	if check == 0 {
		// Zero would mean that nobody counted.
		check = 0xffff
	}
	binary.BigEndian.PutUint16(whole[6:], check)

	// Every part but the last has to be a multiple of eight.
	room := (mtu - ipHeader) &^ 7
	var packets [][]byte
	for start := 0; start < len(whole); start += room {
		part := whole[start:min(start+room, len(whole))]
		packet := make([]byte, ipHeader, ipHeader+len(part))
		packet[0] = 0x45
		binary.BigEndian.PutUint16(packet[2:], uint16(ipHeader+len(part)))
		binary.BigEndian.PutUint16(packet[4:], number)
		place := uint16(start / 8)
		if start+len(part) < len(whole) {
			place |= moreToCome
		}
		binary.BigEndian.PutUint16(packet[6:], place)
		packet[8], packet[9] = 64, udp
		copy(packet[12:], source[:])
		copy(packet[16:], target[:])
		binary.BigEndian.PutUint16(packet[10:], fold(add(0, packet)))
		packets = append(packets, append(packet, part...))
	}
	return packets
}

func add(sum uint32, bytes []byte) uint32 {
	for len(bytes) > 1 {
		sum += uint32(bytes[0])<<8 | uint32(bytes[1])
		bytes = bytes[2:]
	}
	if len(bytes) == 1 {
		sum += uint32(bytes[0]) << 8
	}
	return sum
}

func fold(sum uint32) uint16 {
	for sum > 0xffff {
		sum = sum>>16 + sum&0xffff
	}
	return ^uint16(sum)
}
