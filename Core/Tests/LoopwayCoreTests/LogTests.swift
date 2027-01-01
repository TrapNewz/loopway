import Foundation
import Testing

@testable import LoopwayCore

@Suite struct LogTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let call = LogBook.wireGuard + "Received invalid initiation message from [server]:51820"

    /// What an old server did for two minutes in a real log.
    @Test func whatKeepsComingIsWrittenOnce() {
        var book = LogBook()
        for number in 0..<25 { book.add(call, at: start + Double(number) * 5) }
        #expect(book.after(0).map(\.text) == [call])
        book.add(LogBook.wireGuard + "something else", at: start + 140)
        #expect(book.after(0).map(\.text) == [call, "\(call) (25 times)", LogBook.wireGuard + "something else"])
        // The count belongs to the time it stopped, and it can be fetched like any other line.
        #expect(book.after(1).first?.date == start + 120)
        // Later it is news again.
        book.add(call, at: start + 200)
        #expect(book.after(3).map(\.text) == [call])
    }

    @Test func anEndlessOneIsCountedNowAndThen() {
        var book = LogBook()
        for number in 0..<300 { book.add(call, isError: true, at: start + Double(number) * 5) }
        let lines = book.after(0)
        #expect(lines.count == 5 && lines.allSatisfy(\.isError))
        #expect(lines[1].text == "\(call) (121 times)")
    }

    /// Around what Loopway does itself, the order of everything matters.
    @Test func ourOwnLinesBeginAgain() {
        var book = LogBook()
        book.add(call, at: start)
        book.add(call, at: start + 1)
        book.add("Trying us-lax-wg-001", at: start + 2)
        book.add("Trying us-lax-wg-001", at: start + 3)
        book.add(call, at: start + 4)
        #expect(book.after(0).map(\.text) == [call, "\(call) (2 times)", "Trying us-lax-wg-001", "Trying us-lax-wg-001", call])
        book.clear()
        book.add(call, at: start + 5)
        #expect(book.after(0).map(\.text) == [call])
    }

    @Test(arguments: [
        ("X-Api-Key: " + String(repeating: "0a", count: 20), "X-Api-Key: [hidden]"),
        ("key " + String(repeating: "0A", count: 12) + " end", "key [hidden] end"),
        ("https://dns.nextdns.io/abc123", "https://dns.nextdns.io/[profile]"),
        ("https://dns.nextdns.io/abc123/My%20iPhone failed", "https://dns.nextdns.io/[profile] failed"),
        ("URL=\"https://api.nextdns.io/profiles/abc123/analytics\", no", "URL=\"https://api.nextdns.io/[profile]\", no"),
        ("tls://abc123.dns.nextdns.io and phone-abc123.dns.nextdns.io:853", "tls://[profile].dns.nextdns.io and [profile].dns.nextdns.io:853"),
        // The addresses of a NextDNS profile hold its ID.
        ("DNS 2a07:a8c0::ab:c123, 2a07:a8c1::ab:c123", "DNS [profile], [profile]"),
        ("{\"status\":\"ok\",\"profile\":\"abc123\"}", "{\"status\":\"ok\",\"profile\":\"[profile]\"}"),
        ("nextDNS(Resolver(profile: \"abc123\"))", "nextDNS(Resolver(profile: \"[profile]\"))"),
        ("from fc00:bbbb:bbbb:bb01::1:2 to 2001:db8::1", "from [address] to 2001:db8::1"),
        ("Position(latitude: 33.7, longitude: -117.9)", "Position(latitude: [place], longitude: [place])"),
        // Any provider's network, and a server that may stand at home.
        ("from 10.2.0.2, 10.14.0.2/16, 172.16.0.2, 192.168.1.7 and 100.64.0.9", "from [address], [address]/16, [address], [address] and [address]"),
        ("write udp4 0.0.0.0:51234->192.0.2.1:51820: sendto", "write udp4 0.0.0.0:51234->[server]:51820: sendto"),
        ("write udp6 [::]:51234->[2001:db8::1]:51820: no route", "write udp6 [::]:51234->[server]:51820: no route"),
        // What has to stay readable.
        ("10.7.0.1 and 10.7.0.0, version 10.2.1, 127.0.0.1:20001", "10.7.0.1 and 10.7.0.0, version 10.2.1, 127.0.0.1:20001"),
        ("DNS at 10.7.0.53, not 10.7.0.5", "DNS at 10.7.0.53, not [address]"),
        ("profile fits its ID: yes, own profile no", "profile fits its ID: yes, own profile no"),
        ("https://api.nextdns.io said 403, test.nextdns.io said ok", "https://api.nextdns.io said 403, test.nextdns.io said ok"),
        ("face:b00c is no address of ours", "face:b00c is no address of ours"),
    ])
    func blacksOut(_ text: String, _ clean: String) { #expect(LogBook.clean(text) == clean) }

    /// Cut off first, half a key would no longer look like one.
    @Test func aKeyAtTheEndOfALongLine() {
        for length in 950...1000 {
            let text = LogBook.clean(String(repeating: "x ", count: length / 2) + Made.key("p"))
            #expect(!text.contains(Made.key("p").prefix(8)) && text.count <= 1000)
        }
    }
}
