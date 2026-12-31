// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

package dns

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

var here = netip.MustParseAddr("127.0.0.1")

// ask makes a question. All names are made up.
func ask(id uint16, name string) []byte {
	query := []byte{byte(id >> 8), byte(id), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0}
	for label := range strings.SplitSeq(name, ".") {
		query = append(append(query, byte(len(label))), label...)
	}
	return append(query, 0, 0, 1, 0, 1)
}

// tell is an answer with some bytes after the question.
func tell(query []byte, more int) []byte {
	answer := append(bytes.Clone(query), make([]byte, more)...)
	answer[2] |= isAnswer
	return answer
}

func code(answer []byte) int {
	if len(answer) < headerSize {
		return -1
	}
	return int(answer[3] & 0x0f)
}

func TestSettings(t *testing.T) {
	good := map[string]string{
		"kind=plain\naddress=192.0.2.1\naddress=2001:db8::1\n":           "plain",
		"kind=https\nplace=https://dns.example/q=1/x\naddress=192.0.2.1": "https",
		"kind=tls\r\nplace=dns.example\r\naddress=::ffff:192.0.2.1\r\n":  "tls",
	}
	for text, kind := range good {
		config, err := Parse(text)
		if err != nil || config.Kind != kind || len(config.Addresses) == 0 || config.Addresses[0].String() != "192.0.2.1" {
			t.Errorf("%q: %+v %v", text, config, err)
		}
	}
	if config, _ := Parse("kind=https\nplace=https://dns.example/q=1/x\naddress=192.0.2.1"); config.Place != "https://dns.example/q=1/x" {
		t.Error("the address was cut", config.Place)
	}
	for _, text := range []string{
		"", "kind=plain", "address=192.0.2.1", "kind=other\naddress=192.0.2.1", "kind=plain\naddress=dns.example", "kind=tls\naddress=192.0.2.1",
		"kind=https\nplace=http://dns.example/\naddress=192.0.2.1", "kind=https\nplace=https:///\naddress=192.0.2.1", "kind=plain\naddress=192.0.2.1\nx=1",
	} {
		if _, err := Parse(text); err == nil {
			t.Errorf("%q was taken", text)
		}
	}
}

func TestQuestions(t *testing.T) {
	if name, ok := question(ask(1, "www.example.com")); !ok || name != "www.example.com" {
		t.Error(name, ok)
	}
	query := ask(1, "www.example.com")
	for cut := range len(query) {
		if _, ok := question(query[:cut]); ok {
			t.Errorf("cut at %d", cut)
		}
	}
	pointer := bytes.Clone(query)
	pointer[12] = 0xc0
	if _, ok := question(pointer); ok {
		t.Error("a pointer was followed")
	}
	if _, ok := question(tell(query, 0)); ok {
		t.Error("an answer isn't a question")
	}
	if !fits(tell(query, 4), query) || fits(tell(ask(2, "www.example.com"), 4), query) || fits(tell(ask(1, "www.example.org"), 4), query) || fits(query, query) {
		t.Error("wrong answers fit")
	}
	refused := reply(query, 5)[:headerSize]
	refused[5] = 0
	if !fits(refused, query) {
		t.Error("a refusal without the question doesn't fit")
	}
	failed := reply(append(query, 1, 2, 3), serverFailed)
	if code(failed) != serverFailed || len(failed) != len(query) || failed[2] != 0x81 || failed[3]&recursion == 0 || !fits(failed, query) {
		t.Errorf("% x", failed)
	}
}

// secure is a server for DNS over HTTPS, and what a client needs to trust it.
func secure(t *testing.T, handler http.HandlerFunc) (Config, *httptest.Server) {
	server := httptest.NewUnstartedServer(handler)
	server.EnableHTTP2 = true
	server.StartTLS()
	t.Cleanup(server.Close)
	pool := x509.NewCertPool()
	pool.AddCert(server.Certificate())
	_, port, _ := net.SplitHostPort(server.Listener.Addr().String())
	// The certificate of the test server is for example.com.
	return Config{Kind: "https", Place: "https://example.com:" + port + "/abc123/Loopway", Addresses: []netip.Addr{here}, roots: &tls.Config{RootCAs: pool}}, server
}

func answerHTTPS(w http.ResponseWriter, r *http.Request) {
	query, _ := io.ReadAll(r.Body)
	w.Header().Set("Content-Type", "application/dns-message")
	w.Write(tell(query, 16))
}

func TestOverHTTPS(t *testing.T) {
	var asked atomic.Int32
	config, _ := secure(t, func(w http.ResponseWriter, r *http.Request) {
		asked.Add(1)
		if r.ProtoMajor != 2 || r.Method != "POST" || r.URL.Path != "/abc123/Loopway" || r.Header.Get("User-Agent") != "" || r.Header.Get("Content-Type") != "application/dns-message" {
			t.Error("asked in another way", r.Proto, r.Method, r.URL.Path, r.Header)
		}
		answerHTTPS(w, r)
	})
	// The first address is nobody. The second try doesn't begin with it anymore.
	config.Addresses = []netip.Addr{netip.MustParseAddr("127.0.0.9"), here}
	f := New(config)
	defer f.Close()
	var all sync.WaitGroup
	for i := range 50 {
		all.Go(func() {
			query := ask(uint16(i+1), "www.example.com")
			if answer := f.Ask(t.Context(), query); !bytes.Equal(answer, tell(query, 16)) {
				t.Errorf("% x", answer)
			}
		})
	}
	all.Wait()
	if asked.Load() != 50 || f.current().good.Load() != 1 {
		t.Error(asked.Load(), f.current().good.Load())
	}
}

func TestStrangeAnswersOverHTTPS(t *testing.T) {
	cases := map[string]http.HandlerFunc{
		"error": func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(500) },
		"page":  func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("<html>")) },
		"nothing": func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/dns-message")
		},
		"huge": func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/dns-message")
			w.Write(make([]byte, 100_000))
		},
		"another": func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/dns-message")
			w.Write(tell(ask(0, "other.example"), 4))
		},
		"elsewhere": func(w http.ResponseWriter, r *http.Request) { http.Redirect(w, r, "https://other.example/", 307) },
	}
	for name, handler := range cases {
		t.Run(name, func(t *testing.T) {
			config, _ := secure(t, handler)
			f := New(config)
			defer f.Close()
			if answer := f.Ask(t.Context(), ask(7, "www.example.com")); code(answer) != serverFailed || answer[1] != 7 {
				t.Errorf("% x", answer)
			}
		})
	}
	t.Run("certificate", func(t *testing.T) {
		config, _ := secure(t, answerHTTPS)
		config.roots = nil
		f := New(config)
		defer f.Close()
		if answer := f.Ask(t.Context(), ask(7, "www.example.com")); code(answer) != serverFailed {
			t.Error("anyone is trusted")
		}
	})
}

// A connection that is dead without a word, as after sleep. The second try has a new one.
func TestDeadConnections(t *testing.T) {
	var isDead atomic.Bool
	config, server := secure(t, answerHTTPS)
	// In between, to be able to say nothing.
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			inside, err := net.Dial("tcp", server.Listener.Addr().String())
			if err != nil {
				return
			}
			began := isDead.Load()
			go func() {
				buffer := make([]byte, 4096)
				for {
					count, err := conn.Read(buffer)
					if err != nil {
						inside.Close()
						return
					}
					if isDead.Load() == began {
						inside.Write(buffer[:count])
					}
				}
			}()
			go io.Copy(conn, inside)
		}
	}()
	_, port, _ := net.SplitHostPort(listener.Addr().String())
	config.Place = "https://example.com:" + port + "/"
	f := New(config)
	defer f.Close()
	if code(f.Ask(t.Context(), ask(1, "a.example"))) != noError {
		t.Fatal("no answer in the beginning")
	}
	isDead.Store(true)
	start := time.Now()
	if code(f.Ask(t.Context(), ask(2, "b.example"))) != noError || time.Since(start) > 4*time.Second {
		t.Error("no answer after the connection died", time.Since(start))
	}
	// The next one doesn't wait anymore.
	start = time.Now()
	if code(f.Ask(t.Context(), ask(3, "c.example"))) != noError || time.Since(start) > time.Second {
		t.Error("it waited again", time.Since(start))
	}
	// Told about a new network, it doesn't wait at all.
	isDead.Store(false)
	f.Refresh()
	start = time.Now()
	if code(f.Ask(t.Context(), ask(4, "d.example"))) != noError || time.Since(start) > time.Second {
		t.Error("the old connection was kept", time.Since(start))
	}
}

func TestOverTLS(t *testing.T) {
	config, server := secure(t, answerHTTPS)
	listener, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{Certificates: server.TLS.Certificates})
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	var connections atomic.Int32
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			connections.Add(1)
			go func() {
				defer conn.Close()
				// Three questions, then it hangs up, as real ones do after a while.
				for range 3 {
					var size [2]byte
					if _, err := io.ReadFull(conn, size[:]); err != nil {
						return
					}
					query := make([]byte, binary.BigEndian.Uint16(size[:]))
					io.ReadFull(conn, query)
					answer := tell(query, 3000)
					conn.Write(append(binary.BigEndian.AppendUint16(nil, uint16(len(answer))), answer...))
				}
			}()
		}
	}()
	config.Kind, config.Place, config.port = "tls", "example.com", listener.Addr().(*net.TCPAddr).Port
	f := New(config)
	defer f.Close()
	for i := range 10 {
		if answer := f.Ask(t.Context(), ask(uint16(i), "www.example.com")); code(answer) != noError || len(answer) < 3000 {
			t.Errorf("%d: % x", i, answer[:min(len(answer), 20)])
		}
	}
	if count := connections.Load(); count < 4 || count > 5 {
		t.Error("connections", count)
	}
	// Another name in the certificate.
	config.Place = "other.example"
	f.Set(config)
	if code(f.Ask(t.Context(), ask(1, "www.example.com"))) != serverFailed {
		t.Error("the name wasn't checked")
	}
}

func TestPlain(t *testing.T) {
	stream, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer stream.Close()
	port := stream.Addr().(*net.TCPAddr).Port
	packets, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
	if err != nil {
		t.Skip("the port is taken")
	}
	defer packets.Close()
	var lost atomic.Int32
	go func() {
		buffer := make([]byte, 4096)
		for {
			count, from, err := packets.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			query := bytes.Clone(buffer[:count])
			name, _ := question(query)
			switch {
			case strings.HasPrefix(name, "long"):
				short := reply(query, noError)
				short[2] |= truncated
				packets.WriteToUDP(short, from)
			case strings.HasPrefix(name, "lost") && lost.Add(1) == 1:
			default:
				// Somebody guesses first.
				packets.WriteToUDP(tell(ask(9999, name), 4), from)
				packets.WriteToUDP([]byte("nonsense"), from)
				packets.WriteToUDP(tell(query, 8), from)
			}
		}
	}()
	go func() {
		for {
			conn, err := stream.Accept()
			if err != nil {
				return
			}
			var size [2]byte
			io.ReadFull(conn, size[:])
			query := make([]byte, binary.BigEndian.Uint16(size[:]))
			io.ReadFull(conn, query)
			answer := tell(query, 5000)
			conn.Write(append(binary.BigEndian.AppendUint16(nil, uint16(len(answer))), answer...))
			conn.Close()
		}
	}()
	f := New(Config{Kind: "plain", Addresses: []netip.Addr{here}, port: port})
	defer f.Close()
	query := ask(5, "www.example.com")
	if answer := f.Ask(t.Context(), query); !bytes.Equal(answer, tell(query, 8)) {
		t.Errorf("% x", answer)
	}
	if answer := f.Ask(t.Context(), ask(6, "long.example")); len(answer) < 5000 {
		t.Error("a long answer was cut", len(answer))
	}
	if answer := f.Ask(t.Context(), ask(7, "lost.example")); code(answer) != noError {
		t.Error("one lost packet and it gives up")
	}
}

func TestNobodyThere(t *testing.T) {
	f := New(Config{Kind: "plain", Addresses: []netip.Addr{here}, port: 9})
	defer f.Close()
	if answer := f.Ask(t.Context(), ask(5, "www.example.com")); code(answer) != serverFailed {
		t.Errorf("% x", answer)
	}
	// Answered here, or iOS would go around.
	if answer := f.Ask(t.Context(), ask(5, "_dns.Resolver.arpa")); code(answer) != noError {
		t.Errorf("% x", answer)
	}
	if f.Ask(t.Context(), []byte("nonsense")) != nil {
		t.Error("nonsense got an answer")
	}
	context, cancel := context.WithCancel(t.Context())
	cancel()
	f.Ask(context, ask(5, "www.example.com"))
}

// MARK: Packets

// wrap is what iOS sends.
func wrap(from uint16, query []byte) []byte {
	packet := make([]byte, ipHeader+udpHeader, ipHeader+udpHeader+len(query))
	packet[0], packet[8], packet[9] = 0x45, 64, udp
	binary.BigEndian.PutUint16(packet[2:], uint16(ipHeader+udpHeader+len(query)))
	copy(packet[12:], []byte{10, 7, 0, 0})
	target := Address.As4()
	copy(packet[16:], target[:])
	binary.BigEndian.PutUint16(packet[20:], from)
	binary.BigEndian.PutUint16(packet[22:], port)
	binary.BigEndian.PutUint16(packet[24:], uint16(udpHeader+len(query)))
	return append(packet, query...)
}

// unwrap puts the parts together and checks all sums, as iOS does.
func unwrap(t *testing.T, packets [][]byte, mtu int) (from uint16, answer []byte) {
	t.Helper()
	var whole []byte
	for i, packet := range packets {
		place := binary.BigEndian.Uint16(packet[6:])
		if len(packet) > mtu || fold(add(0, packet[:ipHeader])) != 0 || int(binary.BigEndian.Uint16(packet[2:])) != len(packet) || int(place&0x1fff)*8 != len(whole) ||
			(place&moreToCome != 0) != (i+1 < len(packets)) || !bytes.Equal(packet[12:20], []byte{10, 7, 0, 53, 10, 7, 0, 0}) {
			t.Fatalf("part %d of %d is wrong: % x", i, len(packets), packet[:ipHeader])
		}
		whole = append(whole, packet[ipHeader:]...)
	}
	if fold(add(add(0, packets[0][12:20])+udp+uint32(len(whole)), whole)) != 0 || int(binary.BigEndian.Uint16(whole[4:])) != len(whole) {
		t.Fatal("the sum is wrong")
	}
	return binary.BigEndian.Uint16(whole[2:]), whole[udpHeader:]
}

func TestAnswersOfAnySize(t *testing.T) {
	for _, mtu := range []int{576, 1280, 1500} {
		for size := range 5000 {
			answer := bytes.Repeat([]byte{0xa5}, size)
			from, got := unwrap(t, write([4]byte{10, 7, 0, 0}, 4711, answer, uint16(size), mtu), mtu)
			if from != 4711 || !bytes.Equal(got, answer) {
				t.Fatal(mtu, size)
			}
		}
	}
	if write([4]byte{}, 1, make([]byte, 65535), 1, 1280) != nil {
		t.Error("longer than IP allows")
	}
}

func TestOnlyQuestionsAreRead(t *testing.T) {
	good := wrap(1000, ask(1, "www.example.com"))
	if source, from, query, ok := read(good); !ok || source != [4]byte{10, 7, 0, 0} || from != 1000 || !bytes.Equal(query, ask(1, "www.example.com")) {
		t.Fatal("a question wasn't read")
	}
	for name, change := range map[string]func([]byte){
		"IPv6":            func(p []byte) { p[0] = 0x65 },
		"short header":    func(p []byte) { p[0] = 0x44 },
		"long header":     func(p []byte) { p[0] = 0x4f },
		"TCP":             func(p []byte) { p[9] = 6 },
		"another address": func(p []byte) { p[19] = 1 },
		"another port":    func(p []byte) { p[23] = 54 },
		"a part":          func(p []byte) { p[6] = 0x20 },
		"longer":          func(p []byte) { p[3]++ },
		"longer inside":   func(p []byte) { p[25]++ },
		"nothing inside":  func(p []byte) { p[25] = 7 },
	} {
		bad := bytes.Clone(good)
		change(bad)
		if _, _, _, ok := read(bad); ok {
			t.Error(name)
		}
	}
	for cut := range len(good) {
		if _, _, _, ok := read(good[:cut]); ok {
			t.Error("cut at", cut)
		}
	}
}

func FuzzPackets(f *testing.F) {
	f.Add(wrap(1000, ask(1, "www.example.com")))
	f.Fuzz(func(t *testing.T, packet []byte) {
		if _, _, query, ok := read(packet); ok {
			question(query)
			reply(query, serverFailed)
			fits(query, query)
		}
	})
}

func TestServer(t *testing.T) {
	release := make(chan struct{})
	var asked atomic.Int32
	config, _ := secure(t, func(w http.ResponseWriter, r *http.Request) {
		asked.Add(1)
		<-release
		answerHTTPS(w, r)
	})
	sent := make(chan []byte, 1000)
	s := Serve(config, 1280, func(packet []byte) { sent <- packet })
	packet := wrap(1000, ask(1, "www.example.com"))
	// iOS asks again while it waits.
	for range 5 {
		s.Take(packet)
	}
	other := wrap(1001, ask(1, "www.example.com"))
	s.Take(other)
	// The buffer is used for the next packet right away.
	clear(packet)
	clear(other)
	close(release)
	ports := map[uint16]bool{}
	for range 2 {
		select {
		case packet := <-sent:
			from, answer := unwrap(t, [][]byte{packet}, 1280)
			ports[from] = fits(answer, ask(1, "www.example.com"))
		case <-time.After(5 * time.Second):
			t.Fatal("no answer")
		}
	}
	if !ports[1000] || !ports[1001] || asked.Load() != 2 {
		t.Error(ports, asked.Load())
	}
	s.Close()
	s.Take(wrap(1002, ask(1, "www.example.com")))
	if len(sent) != 0 {
		t.Error("sent after the end")
	}
}

func TestTheEndDoesNotWait(t *testing.T) {
	config, _ := secure(t, func(_ http.ResponseWriter, r *http.Request) { <-r.Context().Done() })
	s := Serve(config, 1280, func([]byte) { t.Error("nobody answered") })
	for i := range 500 {
		s.Take(wrap(uint16(i), ask(uint16(i), "www.example.com")))
	}
	time.Sleep(100 * time.Millisecond)
	start := time.Now()
	s.Close()
	if time.Since(start) > time.Second {
		t.Error("it waited", time.Since(start))
	}
}
