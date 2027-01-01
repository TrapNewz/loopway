// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package main

import (
	"crypto/ecdh"
	"crypto/rand"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"os"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
	"golang.zx2c4.com/wireguard/tun/tuntest"
)

// madeUp is a made-up interface. It hands over what is put into `in`, or packets without
// end, and counts what reaches it.
type madeUp struct {
	in      chan []byte
	endless atomic.Bool
	arrived atomic.Int64
	events  chan tun.Event
	broken  chan struct{}
	closed  chan struct{}
	once    sync.Once
}

func newMadeUp() *madeUp {
	return &madeUp{in: make(chan []byte, 16), events: make(chan tun.Event), broken: make(chan struct{}), closed: make(chan struct{})}
}

var hello = tuntest.Ping(netip.MustParseAddr("203.0.113.9"), netip.MustParseAddr("10.66.12.34"))

func (m *madeUp) Read(bufs [][]byte, sizes []int, offset int) (int, error) {
	if m.endless.Load() {
		select {
		case <-m.closed:
			return 0, os.ErrClosed
		default:
			sizes[0] = copy(bufs[0][offset:], hello)
			return 1, nil
		}
	}
	select {
	case packet := <-m.in:
		sizes[0] = copy(bufs[0][offset:], packet)
		return 1, nil
	case <-m.broken:
		return 0, errors.New("the interface is gone")
	case <-m.closed:
		return 0, os.ErrClosed
	}
}

func (m *madeUp) Write(bufs [][]byte, _ int) (int, error) {
	m.arrived.Add(int64(len(bufs)))
	return len(bufs), nil
}

func (m *madeUp) File() *os.File           { return nil }
func (m *madeUp) MTU() (int, error)        { return 1280, nil }
func (m *madeUp) Name() (string, error)    { return "made up", nil }
func (m *madeUp) Events() <-chan tun.Event { return m.events }
func (m *madeUp) BatchSize() int           { return 1 }
func (m *madeUp) Close() error {
	m.once.Do(func() { close(m.closed); close(m.events) })
	return nil
}

func newKey() *ecdh.PrivateKey {
	key, _ := ecdh.X25519().GenerateKey(rand.Reader)
	return key
}

// server is one out there, on a port of this computer.
type server struct {
	key    *ecdh.PrivateKey
	shared string
	inside *madeUp
	device *device.Device
	port   string
}

func newServer(t *testing.T, client *ecdh.PrivateKey) server {
	return newServerWith(t, client, "", device.NewLogger(device.LogLevelSilent, ""))
}

// newServerWith is one that shares a second secret with the client, and writes a log.
func newServerWith(t *testing.T, client *ecdh.PrivateKey, shared string, log *device.Logger) server {
	t.Helper()
	free, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	_, port, _ := net.SplitHostPort(free.LocalAddr().String())
	free.Close()
	s := server{key: newKey(), shared: shared, inside: newMadeUp(), port: port}
	s.device = device.NewDevice(s.inside, conn.NewStdNetBind(), log)
	t.Cleanup(s.device.Close)
	if err := s.device.IpcSet(fmt.Sprintf("private_key=%x\nlisten_port=%s\npublic_key=%x\n%sallowed_ip=0.0.0.0/0\n", s.key.Bytes(), port, client.PublicKey().Bytes(), s.sharedLine())); err != nil {
		t.Fatal(err)
	}
	if err := s.device.Up(); err != nil {
		t.Fatal(err)
	}
	return s
}

func (s server) sharedLine() string {
	if s.shared == "" {
		return ""
	}
	return "preshared_key=" + s.shared + "\n"
}

// settings are what the app writes for this server.
func (s server) settings(client *ecdh.PrivateKey) string {
	return fmt.Sprintf("private_key=%x\nreplace_peers=true\npublic_key=%x\n%sendpoint=127.0.0.1:%s\npersistent_keepalive_interval=25\nreplace_allowed_ips=true\nallowed_ip=0.0.0.0/0\n",
		client.Bytes(), s.key.PublicKey().Bytes(), s.sharedLine(), s.port)
}

// calls makes this server ask the client for a new handshake, as it does for two minutes when
// it still has something for a client that left.
func (s server) calls(client *ecdh.PrivateKey) {
	peer := s.device.LookupPeer(device.NoisePublicKey(client.PublicKey().Bytes()))
	peer.ExpireCurrentKeypairs()
	peer.SendHandshakeInitiation(false)
}

// notes is a log that can be searched.
type notes struct {
	sync.Mutex
	lines []string
}

func (n *notes) logger() *device.Logger {
	add := func(format string, args ...any) {
		n.Lock()
		defer n.Unlock()
		n.lines = append(n.lines, fmt.Sprintf(format, args...))
	}
	return &device.Logger{Verbosef: add, Errorf: add}
}

func (n *notes) count(text string) (count int) {
	n.Lock()
	defer n.Unlock()
	for _, line := range n.lines {
		if strings.Contains(line, text) {
			count++
		}
	}
	return count
}

func eventually(t *testing.T, what string, is func() bool) {
	t.Helper()
	for end := time.Now().Add(20 * time.Second); !is(); time.Sleep(5 * time.Millisecond) {
		if time.Now().After(end) {
			t.Fatalf("never happened: %s", what)
		}
	}
}

func (s server) hears(t *testing.T, phone *madeUp, what string) {
	t.Helper()
	before := s.inside.arrived.Load()
	phone.in <- hello
	eventually(t, what, func() bool { return s.inside.arrived.Load() > before })
}

// The server before the last one kept calling the phone every 5 seconds, for two minutes.
func TestTheOldServerIsNotHeardAnymore(t *testing.T) {
	client := newKey()
	old, new := newServer(t, client), newServer(t, client)
	phone, log := newMadeUp(), &notes{}
	tunnel, err := start(phone, old.settings(client), true, log.logger())
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.wireguard.Close()
	old.hears(t, phone, "a packet at the first server")

	if err := tunnel.set(new.settings(client)); err != nil {
		t.Fatal(err)
	}
	new.hears(t, phone, "a packet at the second server")
	for range 3 {
		old.calls(client)
		time.Sleep(100 * time.Millisecond)
	}

	if count := log.count("Received invalid initiation"); count != 0 {
		t.Errorf("the old server was heard %d times", count)
	}
	new.hears(t, phone, "another packet at the second server")
}

// Servers of two providers: each knows the phone by another key, and one shares a second secret
// with it. The one that is left must never be called with the key for the other, also while a lot
// is being sent.
func TestAnotherIdentity(t *testing.T) {
	forFirst, forSecond := newKey(), newKey()
	heard := &notes{}
	shared := fmt.Sprintf("%x", newKey().Bytes())
	first, second := newServerWith(t, forFirst, "", heard.logger()), newServerWith(t, forSecond, shared, heard.logger())
	phone := newMadeUp()
	tunnel, err := start(phone, first.settings(forFirst), true, (&notes{}).logger())
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.wireguard.Close()
	first.hears(t, phone, "a packet at the first server")

	phone.endless.Store(true)
	phone.in <- hello
	for range 50 {
		if err := tunnel.set(second.settings(forSecond)); err != nil {
			t.Fatal(err)
		}
		time.Sleep(3 * time.Millisecond)
		if err := tunnel.set(first.settings(forFirst)); err != nil {
			t.Fatal(err)
		}
		time.Sleep(3 * time.Millisecond)
	}
	phone.endless.Store(false)
	// Two right calls within 20 ms are refused as well.
	if count := heard.count("Received invalid initiation") - heard.count("handshake flood") - heard.count("handshake replay"); count != 0 {
		t.Errorf("a server was called %d times with the key for the other", count)
	}

	// To the one with the second secret, and back to the one without: nothing of it may be left.
	time.Sleep(100 * time.Millisecond)
	if err := tunnel.set(second.settings(forSecond)); err != nil {
		t.Fatal(err)
	}
	second.hears(t, phone, "a packet at the server with a second secret")
	if err := tunnel.set(first.settings(forFirst)); err != nil {
		t.Fatal(err)
	}
	first.hears(t, phone, "a packet at the server without one")
	settings, _ := tunnel.wireguard.IpcGet()
	if strings.Contains(settings, shared) {
		t.Error("the second secret is left")
	}
	if strings.Count(settings, "public_key=") != 1 {
		t.Error("the other server is still there")
	}
}

// After a change of the network only the address of the server is written again. If that server is
// gone by then, it must not come back.
func TestAnAddressAloneBringsNoServerBack(t *testing.T) {
	client := newKey()
	old, new := newServer(t, client), newServer(t, client)
	tunnel, err := start(newMadeUp(), old.settings(client), true, (&notes{}).logger())
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.wireguard.Close()
	if err := tunnel.set(new.settings(client)); err != nil {
		t.Fatal(err)
	}
	if err := tunnel.set(fmt.Sprintf("public_key=%x\nupdate_only=true\nendpoint=127.0.0.1:%s\n", old.key.PublicKey().Bytes(), old.port)); err != nil {
		t.Fatal(err)
	}
	if settings, _ := tunnel.wireguard.IpcGet(); strings.Count(settings, "public_key=") != 1 {
		t.Error("the old server is back")
	}
}

// iOS takes the interface away for a moment when it gets new settings. WireGuard would stop, and
// start again with new sockets while it may be getting another server.
func TestTheInterfaceIsUpToIOS(t *testing.T) {
	client := newKey()
	there := newServer(t, client)
	phone, log := newMadeUp(), &notes{}
	tunnel, err := start(phone, there.settings(client), true, log.logger())
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.wireguard.Close()
	there.hears(t, phone, "a packet")
	phone.events <- tun.EventDown
	phone.events <- tun.EventMTUUpdate
	phone.events <- tun.EventMTUUpdate
	there.hears(t, phone, "a packet after the interface went down")
	if log.count("Sending handshake initiation") != 1 {
		t.Error("WireGuard began again")
	}
}

// Without this nobody would start it again.
func TestAnEndIsNoticed(t *testing.T) {
	client := newKey()
	there := newServer(t, client)
	phone := newMadeUp()
	tunnel, err := start(phone, there.settings(client), true, (&notes{}).logger())
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := tunnel.statistics(); !ok {
		t.Error("it runs, but there are no numbers")
	}
	close(phone.broken)
	eventually(t, "no numbers after the end", func() bool { _, ok := tunnel.statistics(); return !ok })
	if tunnel.set(there.settings(client)) == nil {
		t.Error("it took a server after its end")
	}

	only := newMadeUp()
	pump, err := alone(only, true, "", (&notes{}).logger())
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := pump.statistics(); !ok {
		t.Error("the loopback runs, but there are no numbers")
	}
	close(only.broken)
	eventually(t, "no numbers after the end of the loopback", func() bool { _, ok := pump.statistics(); return !ok })
}

// inTime fails with what everyone is waiting for, instead of hanging.
func inTime(t *testing.T, what string, limit time.Duration, work func()) {
	t.Helper()
	done := make(chan struct{})
	go func() { defer close(done); work() }()
	select {
	case <-done:
	case <-time.After(limit):
		all := make([]byte, 1<<20)
		t.Fatalf("%s hangs\n%s", what, all[:runtime.Stack(all, true)])
	}
}

// Everything that can come at once: another server, new sockets, a look at the numbers, and
// iOS saying that the interface went down and up, while a lot is sent both ways.
func TestChangesNeverLockUp(t *testing.T) {
	client := newKey()
	servers := []server{newServer(t, client), newServer(t, client)}
	phone, log := newMadeUp(), &notes{}
	tunnel, err := start(phone, servers[0].settings(client), true, log.logger())
	if err != nil {
		t.Fatal(err)
	}
	servers[0].hears(t, phone, "a packet at the first server")
	phone.endless.Store(true)
	for _, s := range servers {
		s.inside.endless.Store(true)
	}

	var group sync.WaitGroup
	stop := make(chan struct{})
	again := func(work func()) {
		group.Go(func() {
			for {
				select {
				case <-stop:
					return
				default:
					work()
				}
			}
		})
	}
	again(func() { tunnel.newSockets(log.logger()) })
	again(func() { tunnel.statistics(); time.Sleep(time.Millisecond) })
	again(func() {
		for _, event := range []tun.Event{tun.EventDown, tun.EventUp, tun.EventMTUUpdate} {
			select {
			case phone.events <- event:
			case <-stop:
			}
		}
	})
	inTime(t, "changing the server", 60*time.Second, func() {
		for i := range 100 {
			if err := tunnel.set(servers[(i+1)%2].settings(client)); err != nil {
				t.Error(err)
			}
			time.Sleep(time.Duration(i%10) * time.Millisecond)
		}
	})
	close(stop)
	inTime(t, "coming to rest", 20*time.Second, group.Wait)
	phone.endless.Store(false)
	for _, s := range servers {
		s.inside.endless.Store(false)
	}
	servers[0].hears(t, phone, "a packet after all that")
	inTime(t, "closing", 20*time.Second, tunnel.wireguard.Close)
}

// Without a VPN server: a lookup gets an answer, the loopback can be changed meanwhile, and the
// end doesn't wait for anyone.
func TestDNSAlone(t *testing.T) {
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 53})
	if err != nil {
		t.Skip("this needs port 53")
	}
	defer server.Close()
	go func() {
		buffer := make([]byte, 1500)
		for {
			count, from, err := server.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			buffer[2] |= 0x80
			server.WriteToUDP(buffer[:count], from)
		}
	}()
	if _, err := alone(newMadeUp(), true, "kind=other", (&notes{}).logger()); err == nil {
		t.Error("nonsense was taken")
	}
	phone := newMadeUp()
	tunnel, err := alone(phone, false, "kind=plain\naddress=127.0.0.1\n", (&notes{}).logger())
	if err != nil {
		t.Fatal(err)
	}
	// From 10.7.0.0 to 10.7.0.53, for "a.example".
	query := []byte{0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 'a', 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 0, 0, 1, 0, 1}
	packet := append([]byte{0x45, 0, 0, byte(28 + len(query)), 0, 0, 0, 0, 64, 17, 0, 0, 10, 7, 0, 0, 10, 7, 0, 53, 16, 0, 0, 53, 0, byte(8 + len(query)), 0, 0}, query...)
	phone.in <- packet
	eventually(t, "no answer", func() bool { return phone.arrived.Load() == 1 })
	if err := tunnel.ask("kind=plain\naddress=127.0.0.1\n"); err != nil {
		t.Error(err)
	}
	tunnel.names.Refresh()
	phone.in <- packet
	eventually(t, "no answer after a change", func() bool { return phone.arrived.Load() == 2 })
	loop := tuntest.Ping(netip.MustParseAddr("10.7.0.1"), netip.MustParseAddr("10.7.0.0"))
	phone.in <- loop
	time.Sleep(50 * time.Millisecond)
	if phone.arrived.Load() != 2 {
		t.Error("the loopback was off")
	}
	tunnel.loop.SetOn(true)
	phone.in <- loop
	eventually(t, "the loopback doesn't turn packets around", func() bool { return phone.arrived.Load() == 3 })
	inTime(t, "the end", 5*time.Second, tunnel.close)
	if _, ok := tunnel.statistics(); ok {
		t.Error("it still runs")
	}
}

// Everything that Swift can call, all at once, while the phone asks and the loopback turns packets
// around. Then the end, also when the interface broke before it.
func TestDNSAloneNeverLocksUp(t *testing.T) {
	server, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 53})
	if err != nil {
		t.Skip("this needs port 53")
	}
	defer server.Close()
	go func() {
		buffer := make([]byte, 1500)
		for {
			count, from, err := server.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			// One in four gets lost.
			if buffer[1]%4 != 0 {
				buffer[2] |= 0x80
				server.WriteToUDP(buffer[:count], from)
			}
		}
	}()
	query := []byte{0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 'a', 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e', 0, 0, 1, 0, 1}
	question := append([]byte{0x45, 0, 0, byte(28 + len(query)), 0, 0, 0, 0, 64, 17, 0, 0, 10, 7, 0, 0, 10, 7, 0, 53, 16, 0, 0, 53, 0, byte(8 + len(query)), 0, 0}, query...)
	loop := tuntest.Ping(netip.MustParseAddr("10.7.0.1"), netip.MustParseAddr("10.7.0.0"))
	before := runtime.NumGoroutine()
	for round := range 10 {
		phone := newMadeUp()
		tunnel, err := alone(phone, true, "kind=plain\naddress=127.0.0.1", (&notes{}).logger())
		if err != nil {
			t.Fatal(err)
		}
		stop := make(chan struct{})
		var group sync.WaitGroup
		for part, work := range []func(int){
			func(i int) {
				packet := question
				if i%3 == 0 {
					packet = loop
				} else {
					packet = append([]byte(nil), question...)
					packet[28], packet[29] = byte(i>>8), byte(i)
				}
				select {
				case phone.in <- packet:
				case <-stop:
				}
			},
			func(int) { tunnel.ask("kind=plain\naddress=127.0.0.1"); time.Sleep(time.Millisecond) },
			func(int) { tunnel.names.Refresh(); time.Sleep(time.Millisecond) },
			func(i int) { tunnel.loop.SetOn(i%2 == 0); tunnel.statistics(); time.Sleep(time.Millisecond) },
		} {
			group.Go(func() {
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
		time.Sleep(100 * time.Millisecond)
		if round%2 == 1 {
			close(phone.broken)
		}
		inTime(t, "the end", 5*time.Second, tunnel.close)
		arrived := phone.arrived.Load()
		if arrived == 0 {
			t.Error("nothing arrived")
		}
		time.Sleep(20 * time.Millisecond)
		if phone.arrived.Load() != arrived {
			t.Error("something was sent after the end")
		}
		close(stop)
		group.Wait()
	}
	eventually(t, "something is left running", func() bool { return runtime.NumGoroutine() <= before+2 })
}
