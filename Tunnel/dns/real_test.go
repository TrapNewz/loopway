// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 TrapNewz and the Loopway contributors.

//go:build real

package dns

import (
	"strings"
	"testing"
)

// TestRealServices asks the services that the app offers, as it asks them on a phone. Not part of
// every build: a release must not depend on somebody else's server. The addresses are the ones in
// Core/Sources/LoopwayCore/DNSServer.swift and NextDNS.swift.
func TestRealServices(t *testing.T) {
	for name, text := range map[string]string{
		"Cloudflare https": "kind=https\nplace=https://cloudflare-dns.com/dns-query\naddress=1.1.1.1\naddress=1.0.0.1",
		"Cloudflare tls":   "kind=tls\nplace=one.one.one.one\naddress=1.1.1.1\naddress=1.0.0.1",
		"Cloudflare plain": "kind=plain\naddress=1.1.1.1\naddress=1.0.0.1",
		"Quad9 https":      "kind=https\nplace=https://dns.quad9.net/dns-query\naddress=9.9.9.9\naddress=149.112.112.112",
		"Quad9 tls":        "kind=tls\nplace=dns.quad9.net\naddress=9.9.9.9\naddress=149.112.112.112",
		"AdGuard https":    "kind=https\nplace=https://dns.adguard-dns.com/dns-query\naddress=94.140.14.14\naddress=94.140.15.15",
		"AdGuard tls":      "kind=tls\nplace=dns.adguard-dns.com\naddress=94.140.14.14\naddress=94.140.15.15",
		"Google https":     "kind=https\nplace=https://dns.google/dns-query\naddress=8.8.8.8\naddress=8.8.4.4",
		"Google tls":       "kind=tls\nplace=dns.google\naddress=8.8.8.8\naddress=8.8.4.4",
		// Without a profile: nobody's settings or log are touched.
		"NextDNS https": "kind=https\nplace=https://dns.nextdns.io/dns-query\naddress=45.90.28.0\naddress=45.90.30.0",
	} {
		t.Run(name, func(t *testing.T) {
			config, err := Parse(text)
			if err != nil {
				t.Fatal(err)
			}
			f := New(config)
			defer f.Close()
			// The second and the third go over the connection of the first.
			for _, website := range []string{"example.com", "apple.com", "wikipedia.org"} {
				answer := f.Ask(t.Context(), ask(7, website))
				if code(answer) != noError || len(answer) < 12 || answer[7] == 0 {
					t.Errorf("%s: no address, code %d, %d bytes", website, code(answer), len(answer))
				}
			}
			if answer := f.Ask(t.Context(), ask(8, "nobody-has-this-name."+strings.Repeat("x", 20)+".example")); code(answer) != 3 {
				t.Errorf("a name that doesn't exist: code %d", code(answer))
			}
		})
	}
}
