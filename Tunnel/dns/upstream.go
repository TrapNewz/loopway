// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

// Package dns answers the lookups of the phone inside a tunnel that carries nothing else.
//
// Without a VPN server only lookups go into the tunnel. They end here, and are asked again
// over the normal network at the server that was chosen, encrypted if it can do that.
// Names are never logged or kept.
package dns

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	// A little less than the phone waits before it gives up.
	patience = 5 * time.Second
	// After sleep or in another network a connection can look alive and be dead. So the
	// first try is short, and the second one starts with a new connection.
	firstTry   = 2500 * time.Millisecond
	perAddress = 1500 * time.Millisecond
	// How long a connection may wait for the next question.
	idleTime  = time.Minute
	mostBytes = 65535
	// Over TLS each question that goes on at the same time has a connection of its own. A page
	// with a hundred sites must not open a hundred: iOS counts files and memory.
	mostStreams = 16
)

var errBadAnswer = errors.New("not an answer to this question")

// Config is who to ask, and how.
type Config struct {
	// "plain", "https" or "tls".
	Kind string
	// For https: the whole address. For tls: the name in the certificate.
	Place string
	// Where that is. Names are never looked up here: that would need a DNS server.
	Addresses []netip.Addr
	// For trying things out.
	port  int
	roots *tls.Config
}

// Parse reads lines like "kind=https", "place=…" and "address=…".
func Parse(text string) (Config, error) {
	var config Config
	for line := range strings.Lines(text) {
		key, value, _ := strings.Cut(strings.TrimSpace(line), "=")
		switch key {
		case "":
		case "kind":
			config.Kind = value
		case "place":
			config.Place = value
		case "address":
			address, err := netip.ParseAddr(value)
			if err != nil {
				return config, errors.New("a DNS address can't be read")
			}
			config.Addresses = append(config.Addresses, address.Unmap())
		default:
			return config, errors.New("an unknown DNS setting")
		}
	}
	if len(config.Addresses) == 0 {
		return config, errors.New("no address for the DNS server")
	}
	switch config.Kind {
	case "plain":
	case "tls":
		if config.Place == "" {
			return config, errors.New("no name for the DNS server")
		}
	case "https":
		if place, err := url.Parse(config.Place); err != nil || place.Scheme != "https" || place.Hostname() == "" {
			return config, errors.New("the address for DNS over HTTPS can't be used")
		}
	default:
		return config, errors.New("an unknown kind of DNS")
	}
	return config, nil
}

// asker asks one server. It keeps connections, so there is a new one for every network.
type asker struct {
	config Config
	// The address that answered last goes first.
	good atomic.Int32
	// Somebody took a connection, and somebody even answered a question.
	hasReached, hasAnswered atomic.Bool

	client  *http.Client
	carrier *http.Transport
	idle    chan net.Conn
	streams chan struct{}
	closed  atomic.Bool
}

func newAsker(config Config) *asker {
	a := &asker{config: config, idle: make(chan net.Conn, 4), streams: make(chan struct{}, mostStreams)}
	if config.Kind == "https" {
		a.carrier = &http.Transport{
			DialContext: func(ctx context.Context, _, address string) (net.Conn, error) {
				_, port, err := net.SplitHostPort(address)
				if err != nil {
					return nil, err
				}
				return a.dial(ctx, "tcp", port)
			},
			TLSClientConfig:     a.tls(""),
			ForceAttemptHTTP2:   true,
			MaxConnsPerHost:     4,
			MaxIdleConnsPerHost: 4,
			IdleConnTimeout:     idleTime,
			TLSHandshakeTimeout: patience,
			// A question has no body worth it, and an answer isn't text.
			DisableCompression: true,
		}
		a.client = &http.Client{
			Transport: a.carrier,
			// The question names a site someone visits. It goes to nobody else.
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		}
	}
	return a
}

func (a *asker) close() {
	a.closed.Store(true)
	if a.carrier != nil {
		a.carrier.CloseIdleConnections()
	}
	for {
		select {
		case conn := <-a.idle:
			conn.Close()
		default:
			return
		}
	}
}

func (a *asker) tls(name string) *tls.Config {
	config := &tls.Config{}
	if a.config.roots != nil {
		config = a.config.roots.Clone()
	}
	config.MinVersion = tls.VersionTLS12
	config.ServerName = name
	return config
}

// each tries the addresses, beginning with the one that worked last.
func (a *asker) each(ctx context.Context, work func(context.Context, netip.Addr) error) error {
	all := a.config.Addresses
	first := int(a.good.Load())
	var last error
	for i := range all {
		place := (first + i) % len(all)
		// The last one may take all the time that is left.
		short, cancel := ctx, context.CancelFunc(func() {})
		if i+1 < len(all) {
			short, cancel = context.WithTimeout(ctx, perAddress)
		}
		last = work(short, all[place])
		cancel()
		if last == nil {
			a.good.Store(int32(place))
			return nil
		}
		if isOver(ctx) {
			// The next try goes on here, or it would never get to the last ones.
			a.good.CompareAndSwap(int32(first), int32(place))
			return last
		}
	}
	return last
}

// isOver also says so when a connection noticed the end of the time a moment before `ctx` did.
func isOver(ctx context.Context) bool {
	end, ok := ctx.Deadline()
	return ctx.Err() != nil || ok && !time.Now().Before(end)
}

func (a *asker) dial(ctx context.Context, network, port string) (conn net.Conn, err error) {
	// The HTTP client goes on after the question was given up, for up to a minute and more.
	ctx, cancel := context.WithTimeout(ctx, patience)
	defer cancel()
	err = a.each(ctx, func(ctx context.Context, address netip.Addr) (err error) {
		conn, err = new(net.Dialer).DialContext(ctx, network, net.JoinHostPort(address.String(), port))
		return err
	})
	if err == nil {
		a.hasReached.Store(true)
	}
	return conn, err
}

// mayBeDead says whether it's worth it to begin again soon. A connection that is only being made
// is slow, not dead, and in a slow network one that always began again would never be there.
func (a *asker) mayBeDead() bool { return a.config.Kind == "plain" || a.hasAnswered.Load() }

// next is the address to begin with after this one was given up.
func (a *asker) next() int {
	place := int(a.good.Load())
	// It takes connections, but nobody there answers. The others may.
	if a.hasReached.Load() && !a.hasAnswered.Load() {
		place++
	}
	return place
}

func (a *asker) port(usual int) string {
	if a.config.port != 0 {
		usual = a.config.port
	}
	return fmt.Sprint(usual)
}

func (a *asker) ask(ctx context.Context, query []byte) (answer []byte, err error) {
	switch a.config.Kind {
	case "https":
		answer, err = a.https(ctx, query)
	case "tls":
		answer, err = a.tlsStream(ctx, query)
	default:
		answer, err = a.plain(ctx, query)
	}
	if err == nil {
		a.hasAnswered.Store(true)
	}
	return answer, err
}

func (a *asker) https(ctx context.Context, query []byte) ([]byte, error) {
	// Always the same number, so that nothing on the way can tell questions apart by it.
	body := bytes.Clone(query)
	body[0], body[1] = 0, 0
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, a.config.Place, bytes.NewReader(body))
	if err != nil {
		return nil, errors.New("the address can't be used")
	}
	request.Header.Set("Content-Type", "application/dns-message")
	request.Header.Set("Accept", "application/dns-message")
	// Go's own name would only make this phone easier to tell apart.
	request.Header.Set("User-Agent", "")
	response, err := a.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK || !strings.HasPrefix(response.Header.Get("Content-Type"), "application/dns-message") {
		return nil, fmt.Errorf("HTTP %d", response.StatusCode)
	}
	answer, err := io.ReadAll(io.LimitReader(response.Body, mostBytes+1))
	if err != nil {
		return nil, err
	}
	if len(answer) < headerSize || len(answer) > mostBytes {
		return nil, errBadAnswer
	}
	answer[0], answer[1] = query[0], query[1]
	if !fits(answer, query) {
		return nil, errBadAnswer
	}
	return answer, nil
}

func (a *asker) tlsStream(ctx context.Context, query []byte) ([]byte, error) {
	select {
	case a.streams <- struct{}{}:
		defer func() { <-a.streams }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	var conn net.Conn
	select {
	case conn = <-a.idle:
	default:
		plain, err := a.dial(ctx, "tcp", a.port(853))
		if err != nil {
			return nil, err
		}
		secure := tls.Client(plain, a.tls(a.config.Place))
		if err := secure.HandshakeContext(ctx); err != nil {
			plain.Close()
			return nil, err
		}
		conn = secure
	}
	answer, err := overStream(ctx, conn, query)
	if err != nil {
		conn.Close()
		return nil, err
	}
	select {
	case a.idle <- conn:
		// Closed in between: nobody would ever take it out again.
		if a.closed.Load() {
			a.close()
		}
	default:
		conn.Close()
	}
	return answer, nil
}

// overStream asks one question on a connection where nothing else is going on.
func overStream(ctx context.Context, conn net.Conn, query []byte) ([]byte, error) {
	if end, ok := ctx.Deadline(); ok {
		conn.SetDeadline(end)
	}
	stop := context.AfterFunc(ctx, func() { conn.SetDeadline(time.Unix(1, 0)) })
	defer stop()
	message := binary.BigEndian.AppendUint16(make([]byte, 0, 2+len(query)), uint16(len(query)))
	if _, err := conn.Write(append(message, query...)); err != nil {
		return nil, err
	}
	var size [2]byte
	if _, err := io.ReadFull(conn, size[:]); err != nil {
		return nil, err
	}
	answer := make([]byte, binary.BigEndian.Uint16(size[:]))
	if _, err := io.ReadFull(conn, answer); err != nil {
		return nil, err
	}
	if !fits(answer, query) {
		return nil, errBadAnswer
	}
	return answer, nil
}

func (a *asker) plain(ctx context.Context, query []byte) (answer []byte, err error) {
	err = a.each(ctx, func(ctx context.Context, address netip.Addr) (err error) {
		answer, err = a.overUDP(ctx, address, query)
		if err == nil && answer[2]&truncated != 0 {
			var conn net.Conn
			conn, err = new(net.Dialer).DialContext(ctx, "tcp", net.JoinHostPort(address.String(), a.port(53)))
			if err != nil {
				return err
			}
			defer conn.Close()
			answer, err = overStream(ctx, conn, query)
		}
		return err
	})
	return answer, err
}

func (a *asker) overUDP(ctx context.Context, address netip.Addr, query []byte) ([]byte, error) {
	conn, err := new(net.Dialer).DialContext(ctx, "udp", net.JoinHostPort(address.String(), a.port(53)))
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	if end, ok := ctx.Deadline(); ok {
		conn.SetDeadline(end)
	}
	stop := context.AfterFunc(ctx, func() { conn.SetDeadline(time.Unix(1, 0)) })
	defer stop()
	if _, err := conn.Write(query); err != nil {
		return nil, err
	}
	buffer := make([]byte, 4096)
	for {
		count, err := conn.Read(buffer)
		if err != nil {
			return nil, err
		}
		// Anyone can send something here. Only an answer to this question counts.
		if fits(buffer[:count], query) {
			if count == len(buffer) {
				// The end was cut off on the way in here.
				buffer[2] |= truncated
			}
			return bytes.Clone(buffer[:count]), nil
		}
	}
}

// Forwarder asks for the phone. It can change servers and networks while it works.
type Forwarder struct {
	lock  sync.Mutex
	asker *asker
	// When the last question came, by the clock on the wall.
	last atomic.Int64
}

// New is ready to ask.
func New(config Config) *Forwarder { return &Forwarder{asker: newAsker(config)} }

func (f *Forwarder) current() *asker {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.asker
}

// replace gives up the connections of `old`, unless somebody else has done that already. The new
// ones begin with the address at `place`.
func (f *Forwarder) replace(old *asker, place int) {
	f.lock.Lock()
	if f.asker != old {
		f.lock.Unlock()
		return
	}
	f.asker = newAsker(old.config)
	f.asker.good.Store(int32(place % len(old.config.Addresses)))
	f.lock.Unlock()
	old.close()
}

// Set asks another server from now on.
func (f *Forwarder) Set(config Config) {
	f.lock.Lock()
	old := f.asker
	f.asker = newAsker(config)
	f.lock.Unlock()
	old.close()
}

// Refresh is for after a change of the network. The old connections lead nowhere.
func (f *Forwarder) Refresh() {
	old := f.current()
	f.replace(old, int(old.good.Load()))
}

// Close lets go of all connections.
func (f *Forwarder) Close() { f.current().close() }

// Ask gets the answer to a question. If nobody answers, it says that the server failed, so that
// the phone doesn't wait for nothing. Nothing for something that isn't a question.
func (f *Forwarder) Ask(ctx context.Context, query []byte) []byte {
	name, ok := question(query)
	if !ok {
		return nil
	}
	// iOS asks a DNS server with this name whether it also answers encrypted, and would go there
	// around this one. Then the phone's own profile would be lost.
	if strings.EqualFold(name, "_dns.resolver.arpa") {
		return reply(query, noError)
	}
	// The clock that Go counts idle time with stands still while the phone sleeps. Nobody would
	// notice that a connection is hours old, and the first lookups would wait for it.
	now := time.Now().UnixNano()
	if pause := now - f.last.Swap(now); pause > int64(idleTime) {
		f.Refresh()
	}
	ctx, cancel := context.WithTimeout(ctx, patience)
	defer cancel()
	for range 2 {
		asker, limit := f.current(), patience
		if asker.mayBeDead() {
			limit = firstTry
		}
		short, stop := context.WithTimeout(ctx, limit)
		answer, err := asker.ask(short, query)
		stop()
		if err == nil {
			return answer
		}
		f.replace(asker, asker.next())
		if isOver(ctx) {
			break
		}
	}
	return reply(query, serverFailed)
}
