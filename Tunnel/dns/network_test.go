// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package dns

import (
	"bytes"
	"crypto/tls"
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"net/netip"
	"runtime"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// far brings everything to the server later, as from a plane, and counts the connections.
func far(t *testing.T, config *Config, server net.Addr, delay time.Duration) *atomic.Int32 {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	var connections atomic.Int32
	go func() {
		for {
			outside, err := listener.Accept()
			if err != nil {
				return
			}
			connections.Add(1)
			inside, err := net.Dial("tcp", server.String())
			if err != nil {
				return
			}
			go io.Copy(outside, inside)
			type part struct {
				due  time.Time
				data []byte
			}
			parts := make(chan part, 1000)
			go func() {
				defer inside.Close()
				for part := range parts {
					time.Sleep(time.Until(part.due))
					inside.Write(part.data)
				}
			}()
			go func() {
				defer close(parts)
				buffer := make([]byte, 1<<16)
				for {
					count, err := outside.Read(buffer)
					if err != nil {
						return
					}
					parts <- part{time.Now().Add(delay), bytes.Clone(buffer[:count])}
				}
			}()
		}
	}()
	config.Place = "https://example.com:" + portOf(listener.Addr()) + "/"
	return &connections
}

func portOf(address net.Addr) string { return strconv.Itoa(address.(*net.TCPAddr).Port) }

// A new connection needs three ways there and back. It was given up just before it was ready,
// again and again, and nothing was ever looked up.
func TestSlowNetworks(t *testing.T) {
	config, server := secure(t, answerHTTPS)
	connections := far(t, &config, server.Listener.Addr(), 1400*time.Millisecond)
	f := New(config)
	defer f.Close()
	var all sync.WaitGroup
	for i := range 40 {
		all.Go(func() {
			if code(f.Ask(t.Context(), ask(uint16(i), "www.example.com"))) != noError {
				t.Error("no answer for", i)
			}
		})
		time.Sleep(100 * time.Millisecond)
	}
	all.Wait()
	if connections.Load() > 4 {
		t.Error("connections", connections.Load())
	}
}

// Somebody takes the connections at the first address, and never says anything.
func TestAnAddressThatOnlyListens(t *testing.T) {
	config, server := secure(t, answerHTTPS)
	mute, err := net.Listen("tcp", "127.0.0.2:"+portOf(server.Listener.Addr()))
	if err != nil {
		t.Skip("this needs another address")
	}
	defer mute.Close()
	config.Addresses = []netip.Addr{netip.MustParseAddr("127.0.0.2"), here}
	f := New(config)
	defer f.Close()
	f.Ask(t.Context(), ask(1, "a.example"))
	start := time.Now()
	if code(f.Ask(t.Context(), ask(2, "b.example"))) != noError || time.Since(start) > time.Second {
		t.Error("the other address was never asked", time.Since(start))
	}
}

// Three addresses lose everything, and the fourth is well. As where IPv4 doesn't work.
func TestAddressesThatLoseEverything(t *testing.T) {
	config, a := Config{Kind: "plain"}, 0
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: here.AsSlice()})
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	config.port = server.LocalAddr().(*net.UDPAddr).Port
	for a = 2; a < 5; a++ {
		address := netip.AddrFrom4([4]byte{127, 0, 0, byte(a)})
		mute, err := net.ListenUDP("udp", &net.UDPAddr{IP: address.AsSlice(), Port: config.port})
		if err != nil {
			t.Skip("this needs more addresses")
		}
		defer mute.Close()
		config.Addresses = append(config.Addresses, address)
	}
	config.Addresses = append(config.Addresses, here)
	go func() {
		buffer := make([]byte, 1500)
		for {
			count, from, err := server.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			server.WriteToUDP(tell(buffer[:count], 4), from)
		}
	}()
	f := New(config)
	defer f.Close()
	f.Ask(t.Context(), ask(1, "a.example"))
	if code(f.Ask(t.Context(), ask(2, "b.example"))) != noError {
		t.Error("the last address was never asked")
	}
	start := time.Now()
	if code(f.Ask(t.Context(), ask(3, "c.example"))) != noError || time.Since(start) > time.Second {
		t.Error("it began with the others again", time.Since(start))
	}
}

// While the phone sleeps, Go's clock stands still, and the one on the wall doesn't.
func TestAfterSleep(t *testing.T) {
	config, server := secure(t, answerHTTPS)
	connections := far(t, &config, server.Listener.Addr(), 0)
	f := New(config)
	defer f.Close()
	for i, want := range []int32{1, 1, 2, 2} {
		if i == 2 {
			f.last.Add(-int64(time.Hour))

		}
		if code(f.Ask(t.Context(), ask(uint16(i), "a.example"))) != noError || connections.Load() != want {
			t.Error("question", i, "connections", connections.Load())
		}
	}
}

func TestManySitesAtOnceOverTLS(t *testing.T) {
	config, server := secure(t, answerHTTPS)
	listener, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{Certificates: server.TLS.Certificates})
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	var now, most atomic.Int32
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			most.Store(max(most.Load(), now.Add(1)))
			go func() {
				defer now.Add(-1)
				defer conn.Close()
				for {
					var size [2]byte
					if _, err := io.ReadFull(conn, size[:]); err != nil {
						return
					}
					query := make([]byte, binary.BigEndian.Uint16(size[:]))
					io.ReadFull(conn, query)
					time.Sleep(20 * time.Millisecond)
					answer := tell(query, 50)
					conn.Write(append(binary.BigEndian.AppendUint16(nil, uint16(len(answer))), answer...))
				}
			}()
		}
	}()
	config.Kind, config.Place, config.port = "tls", "example.com", listener.Addr().(*net.TCPAddr).Port
	f := New(config)
	defer f.Close()
	var all sync.WaitGroup
	for i := range mostAtOnce {
		all.Go(func() {
			if code(f.Ask(t.Context(), ask(uint16(i), "www.example.com"))) != noError {
				t.Error("no answer for", i)
			}
		})
	}
	all.Wait()
	// One may still be closing while the next one opens.
	if most.Load() > 2*mostStreams {
		t.Error("connections at once:", most.Load())
	}
}

// An answer that is longer than the buffer must not arrive without its end.
func TestLongAnswersInOnePacket(t *testing.T) {
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: here.AsSlice()})
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	go func() {
		buffer := make([]byte, 1500)
		for {
			count, from, err := server.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			server.WriteToUDP(tell(buffer[:count], 6000), from)
		}
	}()
	f := New(Config{Kind: "plain", Addresses: []netip.Addr{here}, port: server.LocalAddr().(*net.UDPAddr).Port})
	defer f.Close()
	// Nobody is there over TCP, so nothing is better than a part.
	if answer := f.Ask(t.Context(), ask(1, "www.example.com")); code(answer) != serverFailed {
		t.Error("a part of the answer came through:", len(answer))
	}
}

// Questions, another server, another network and the end, all at once, with a server that
// answers, refuses, waits and hangs up. Nothing may stay behind.
func TestEverythingAtOnce(t *testing.T) {
	var count atomic.Int32
	config, server := secure(t, func(w http.ResponseWriter, r *http.Request) {
		switch count.Add(1) % 8 {
		case 0:
			w.WriteHeader(500)
		case 1:
			panic(http.ErrAbortHandler)
		case 2:
			select {
			case <-r.Context().Done():
			case <-time.After(3 * time.Second):
			}
		default:
			answerHTTPS(w, r)
		}
	})
	before := runtime.NumGoroutine()
	for range 5 {
		var isOver atomic.Bool
		s := Serve(config, 1280, func([]byte) {
			if isOver.Load() {
				t.Error("sent after the end")
			}
		})
		var all sync.WaitGroup
		stop := make(chan struct{})
		for part, work := range []func(int){
			func(i int) { s.Take(wrap(uint16(i), ask(uint16(i), "www.example.com"))) },
			func(int) { s.Refresh(); time.Sleep(5 * time.Millisecond) },
			func(int) { s.Set(config); time.Sleep(7 * time.Millisecond) },
			func(int) { s.last.Store(0); time.Sleep(3 * time.Millisecond) },
		} {
			all.Go(func() {
				for i := part; ; i++ {
					select {
					case <-stop:
						return
					default:
						work(i)
					}
				}
			})
		}
		time.Sleep(700 * time.Millisecond)
		start := time.Now()
		s.Close()
		isOver.Store(true)
		if time.Since(start) > time.Second {
			t.Error("the end waited", time.Since(start))
		}
		close(stop)
		all.Wait()
	}
	server.CloseClientConnections()
	for range 100 {
		if runtime.NumGoroutine() <= before+3 {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	all := make([]byte, 1<<20)
	t.Errorf("%d are left\n%s", runtime.NumGoroutine()-before, all[:runtime.Stack(all, true)])
}
