import XCTest

/// Taps through the app with the pretend tunnel.
@MainActor
final class LoopwayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-language", "en"] + arguments
        app.launch()
    }

    private func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }

    private func waitFor(headline: String, file: StaticString = #filePath, line: UInt = #line) {
        let text = app.staticTexts["headline"]
        let isThere = expectation(for: NSPredicate(format: "label == %@", headline), evaluatedWith: text)
        XCTAssertEqual(XCTWaiter.wait(for: [isThere], timeout: 20), .completed, "says \(text.exists ? text.label : "nothing")", file: file, line: line)
    }

    private func waitFor(_ element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let isSo = expectation(for: NSPredicate(format: what), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter.wait(for: [isSo], timeout: 10), .completed, "\(what)\n\(app.debugDescription)", file: file, line: line)
    }

    private func flip(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let one = app.switches[id].firstMatch
        XCTAssertTrue(one.waitForExistence(timeout: 10), "\(id) is missing\n\(app.debugDescription)", file: file, line: line)
        for _ in 0..<8 where one.frame.midY > app.frame.maxY - 60 { app.swipeUp(velocity: .slow) }
        one.tap()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let one = button(id)
        XCTAssertTrue(one.waitForExistence(timeout: 10), "\(id) is missing\n\(app.debugDescription)", file: file, line: line)
        for _ in 0..<8 where !one.isHittable || isBehindTabs(one, id) { app.swipeUp(velocity: .slow) }
        one.tap()
    }

    /// The list runs on behind the bar at the bottom. XCTest calls a row there hittable, but the
    /// tap goes to the bar.
    private func isBehindTabs(_ one: XCUIElement, _ id: String) -> Bool {
        let tab = button("tab.home")
        guard !id.hasPrefix("tab."), tab.exists, tab.isHittable else { return false }
        return one.frame.midY > tab.frame.minY - 10
    }

    func testFirstLaunch() {
        launch("-state", "welcome")
        tap("how")
        tap("closeHow")
        tap("import")
        tap("allow")
        tap("connect")
        XCTAssertTrue(button("tab.home").waitForExistence(timeout: 20))
        waitFor(headline: "Connected")
    }

    func testOnlyTheLoopback() {
        launch("-state", "welcome")
        tap("justLoopback")
        tap("allow")
        tap("later")
        waitFor(headline: "Not connected")
        tap("connect")
        waitFor(headline: "Connected")
    }

    /// Without a file, and Home never lets it look like a VPN.
    func testOnlyADNS() {
        launch("-state", "welcome")
        tap("justDNS")
        tap("allow")
        tap("connect")
        XCTAssertTrue(button("tab.home").waitForExistence(timeout: 20))
        waitFor(headline: "Connected")
        waitFor(button("dns"), "label CONTAINS 'DNS only: Quad9' AND label CONTAINS 'no VPN'")
        XCTAssertFalse(button("place").exists)
        XCTAssertFalse(app.staticTexts["whereabouts"].exists)
        // A tap leads to where another one is chosen. There is nothing to override.
        tap("dns")
        tap("dns.cloudflare")
        waitFor(button("dns.cloudflare"), "selected == true")
        XCTAssertFalse(app.switches["dns.override"].exists)
        tap("close")
        tap("tab.home")
        waitFor(button("dns"), "label CONTAINS 'DNS only: Cloudflare'")
    }

    func testNewsAboutTheServer() {
        launch("-state", "connected", "-tab", "settings")
        waitFor(button("settings.news"), "label CONTAINS 'Off'")
        tap("settings.news")
        flip("news.use")
        waitFor(app.switches["news.use"].firstMatch, "value == '1'")
        tap("close")
        waitFor(button("settings.news"), "label CONTAINS 'When the server changes'")
    }

    func testNewsThatIsNotAllowed() {
        launch("-state", "connected", "-tab", "settings", "-page", "news", "-news", "denied")
        flip("news.use")
        waitFor(app.switches["news.use"].firstMatch, "value == '0'")
        waitFor(button("news.settings"), "label CONTAINS 'notifications'")
    }

    func testATappedNotificationOpensItsCity() {
        launch("-state", "connected", "-opened", "us-lax")
        openCity()
    }

    /// What went wrong lies on top, and the city is there below it.
    func testATappedNotificationWithATroubleOnTop() {
        launch("-state", "noEntitlement", "-opened", "us-lax")
        tap("closeTrouble")
        openCity()
    }

    func testATappedNotificationOfACityThatIsGone() {
        launch("-state", "connected", "-opened", "zz-gone")
        waitFor(button("tab.servers"), "selected == true")
        XCTAssertFalse(button("choose").exists)
    }

    /// Los Angeles is open. The bar at the bottom can't be seen by anyone until it is closed.
    private func openCity(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button("choose").waitForExistence(timeout: 10), app.debugDescription, file: file, line: line)
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Los Angeles'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription, file: file, line: line)
        tap("close", file: file, line: line)
        waitFor(button("tab.servers"), "selected == true", file: file, line: line)
    }

    func testConnectionPage() {
        launch("-state", "off", "-tab", "settings")
        tap("settings.mode")
        tap("way.dns")
        waitFor(button("way.dns"), "selected == true")
        flip("way.switch")
        waitFor(app.switches["way.switch"].firstMatch, "value == '0'")
        tap("close")
        waitFor(button("settings.mode"), "label CONTAINS 'DNS only'")
        waitFor(button("settings.location"), "label CONTAINS 'Only with the VPN'")
        tap("settings.mode")
        // Alone it is always on.
        tap("way.loopback")
        waitFor(app.switches["way.switch"].firstMatch, "value == '1'")
        tap("way.vpn")
        waitFor(button("way.vpn"), "selected == true")
        tap("close")
        waitFor(button("settings.mode"), "label CONTAINS 'VPN and loopback'")
    }

    func testNextDNSInTheBar() {
        // What was switched off is remembered, also for the next start.
        launch("-state", "connected", "-nextdns", "key", "-nextdns.tab", "true")
        tap("tab.nextdns")
        tap("nextdns.part.log")
        waitFor(button("nextdns.log.live"), "label == 'Pause the log'")
        tap("nextdns.log.live")
        waitFor(button("nextdns.log.live"), "label == 'Go on with the log'")
        tap("nextdns.part.dashboard")
        XCTAssertTrue(button("nextdns.range.week").waitForExistence(timeout: 5))
        tap("tab.settings")
        tap("settings.nextdns")
        flip("nextdns.tab")
        tap("close")
        XCTAssertTrue(button("tab.nextdns").waitForNonExistence(timeout: 5))
        tap("settings.nextdns")
        flip("nextdns.tab")
        tap("close")
        XCTAssertTrue(button("tab.nextdns").waitForExistence(timeout: 5))
    }

    func testConnectChooseAndDisconnect() {
        launch("-state", "off")
        waitFor(headline: "Not connected")
        tap("connect")
        waitFor(headline: "Connected")
        XCTAssertTrue(button("place").label.contains("Los Angeles"), button("place").label)
        tap("tab.servers")
        tap("country:ca")
        tap("tab.home")
        waitFor(headline: "Connected")
        XCTAssertTrue(button("place").label.contains("Vancouver"), button("place").label)
        tap("tab.servers")
        tap("city:us-sjc")
        tap("choose")
        tap("close")
        tap("tab.home")
        waitFor(headline: "Connected")
        XCTAssertTrue(button("place").label.contains("San Jose"), button("place").label)
        app.switches["loopback"].firstMatch.tap()
        waitFor(headline: "Connected")
        tap("connect")
        waitFor(headline: "Not connected")
    }

    func testPagesCanBeInterrupted() {
        launch("-state", "off", "-tab", "settings")
        for page in ["mode", "location", "auto", "protection", "news", "dns", "nextdns", "look", "profiles", "files", "log", "about"] {
            tap("settings.\(page)")
            tap("close")
        }
        // Pull a page down with a finger, and open it again before it is gone.
        for _ in 0..<3 {
            tap("settings.mode")
            XCTAssertTrue(button("close").waitForExistence(timeout: 5))
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.1))
            top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)))
        }
        XCTAssertTrue(button("settings.mode").waitForExistence(timeout: 5))
        XCTAssertTrue(button("settings.mode").isHittable)
    }

    func testSearchFindsBothLanguages() {
        launch("-state", "off", "-tab", "servers", "-search", "Londres")
        XCTAssertTrue(button("city:gb-lon").waitForExistence(timeout: 10))
    }

    func testLocationCanBeCheckedAgainAndTurnedOff() {
        launch("-state", "off", "-place", "near")
        let words = app.staticTexts["whereabouts"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), app.debugDescription)
        tap("place.refresh")
        waitFor(words, "label BEGINSWITH 'Nearest server'")
        tap("tab.settings")
        tap("settings.location")
        flip("location.use")
        tap("close")
        tap("tab.home")
        waitFor(words, "label == 'Using your time zone'")
        XCTAssertFalse(button("place.refresh").exists)
        // The place only matters while Loopway may choose.
        tap("tab.servers")
        tap("city:us-sjc")
        tap("choose")
        tap("close")
        tap("tab.home")
        XCTAssertTrue(button("place").waitForExistence(timeout: 5))
        XCTAssertFalse(words.exists)
    }

    func testAnotherDNSAndBack() {
        launch("-state", "connected", "-tab", "settings", "-page", "dns")
        flip("dns.override")
        tap("dns.cloudflare")
        waitFor(button("dns.cloudflare"), "selected == true")
        tap("dns.way.tls")
        waitFor(button("dns.way.tls"), "selected == true")
        // Opens a field, but changes nothing yet.
        tap("dns.own")
        tap("close")
        waitFor(button("settings.dns"), "label CONTAINS 'Cloudflare'")
        tap("settings.dns")
        flip("dns.override")
        XCTAssertTrue(app.switches["Ads"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        tap("close")
        waitFor(button("settings.dns"), "label CONTAINS 'Your VPN’s DNS'")
    }

    func testDNSThatFailsCanBeLeftFromHome() {
        launch("-state", "connected", "-dns", "quad9", "-dnsstate", "fails")
        tap("dns.back")
        XCTAssertTrue(button("dns.back").waitForNonExistence(timeout: 10))
    }

    func testNextDNSNumbers() {
        launch("-state", "connected", "-tab", "settings", "-page", "nextdns", "-nextdns", "key")
        tap("nextdns.range.week")
        waitFor(button("nextdns.range.week"), "selected == true")
        tap("nextdns.refresh")
        tap("Disconnect NextDNS account")
        tap("Yes, disconnect")
        XCTAssertTrue(button("nextdns.connect").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(button("nextdns.connect").isEnabled)
    }

    /// A check that failed says so. It never says that NextDNS isn't used.
    func testNextDNSThatCannotBeChecked() {
        launch("-state", "connected", "-tab", "settings", "-page", "nextdns", "-dns", "nextdns", "-nextdns", "unclear")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Couldn’t check'")).firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'doesn’t use'")).firstMatch.exists)
    }

    func testDeleteEverything() {
        launch("-state", "connected", "-tab", "settings", "-page", "files")
        tap("Delete everything")
        tap("Yes, delete everything")
        XCTAssertTrue(button("import").waitForExistence(timeout: 10), app.debugDescription)
        // Once more from the beginning: the wrong way first, and it ends at home, not in Settings.
        tap("justLoopback")
        tap("back")
        tap("import")
        tap("allow")
        tap("later")
        waitFor(headline: "Not connected")
    }

    /// Servers that want a login: asked for after the import, and again when it is still missing.
    func testLogin() {
        launch("-state", "off", "-tab", "settings", "-page", "files", "-servers", "openvpn")
        tap("login:openvpn.zip")
        XCTAssertTrue(app.staticTexts["login"].waitForExistence(timeout: 5))
        XCTAssertFalse(button("login.save").isEnabled)
        tap("login.later")
        XCTAssertTrue(app.staticTexts["login"].waitForNonExistence(timeout: 5))
        // Nobody can connect without it, so it is asked for.
        tap("close")
        tap("tab.home")
        tap("connect")
        XCTAssertTrue(app.staticTexts["login"].waitForExistence(timeout: 5))
        type("made.up", into: app.textFields["login.user"])
        type("up word", into: app.secureTextFields["login.password"])
        tap("login.save")
        waitFor(headline: "Connected")
    }

    private func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
    }

    private var result: XCUIElement { app.descendants(matching: .any)["result"].firstMatch }

    /// Each kind has its own steps and button. What was left out stays on the page.
    func testFilesByKind() {
        launch("-state", "off", "-tab", "settings", "-page", "files")
        tap("kind.openVPN")
        XCTAssertTrue(button("choose.openVPN").waitForExistence(timeout: 5))
        tap("kind.configuration")
        waitFor(button("kind.configuration"), "value == 'Open'")
        waitFor(button("kind.openVPN"), "value == 'Closed'")
        tap("choose.configuration")
        waitFor(result, "label CONTAINS '16 servers imported'")
        for words in ["Left out", "3 vmess", "312 rules", "6 groups"] { XCTAssertTrue(result.label.contains(words), result.label) }
        // Longer than any bar stays.
        Thread.sleep(forTimeInterval: 11)
        XCTAssertTrue(result.exists)
        // Asked once, and "Cancel" keeps it.
        tap("remove:home.yaml")
        tap("Cancel")
        XCTAssertTrue(button("remove:home.yaml").waitForExistence(timeout: 5))
        tap("remove:home.yaml")
        tap("Remove")
        XCTAssertTrue(button("remove:home.yaml").waitForNonExistence(timeout: 10))
        XCTAssertTrue(button("remove:servers.zip").exists)
        XCTAssertFalse(result.exists)
    }

    /// The pill on Home: another profile while connected, and a new one.
    func testProfiles() {
        launch("-state", "connected", "-servers", "mixed")
        XCTAssertTrue(button("profiles").waitForExistence(timeout: 10))
        XCTAssertEqual(button("profiles").label, "Profile: All files")
        // Only as wide as its name.
        XCTAssertLessThan(button("profiles").frame.width, 220)
        tap("profiles")
        XCTAssertTrue(button("profile:home").waitForExistence(timeout: 5))
        XCTAssertTrue(button("profile:All files").isSelected)
        tap("profile:home")
        XCTAssertTrue(button("profile:home").waitForNonExistence(timeout: 5))
        waitFor(button("profiles"), "label == 'Profile: home'")
        waitFor(headline: "Connected")
        // Closes without a choice as well.
        tap("profiles")
        XCTAssertTrue(button("profiles.close").waitForExistence(timeout: 5))
        tap("profiles.close")
        XCTAssertTrue(button("profiles.close").waitForNonExistence(timeout: 5))
        tap("profiles")
        tap("profile.new")
        XCTAssertTrue(app.staticTexts["profile"].waitForExistence(timeout: 5))
        XCTAssertFalse(button("profile.save").isEnabled)
        tap("profile.way.dns")
        type("Cafe", into: app.textFields["profile.name"])
        tap("profile.save")
        waitFor(button("profiles"), "label == 'Profile: Cafe'")
        waitFor(headline: "Connected")
        XCTAssertTrue(button("dns").waitForExistence(timeout: 5))
    }

    /// The page in Settings and the list of files say the same.
    func testAFileIsItsProfile() {
        launch("-state", "off", "-tab", "settings", "-page", "files", "-servers", "mixed")
        XCTAssertTrue(button("use:home.yaml").waitForExistence(timeout: 10))
        XCTAssertTrue(button("use:home.yaml").isSelected)
        tap("use:servers.zip")
        waitFor(button("use:home.yaml"), "selected == false")
        XCTAssertTrue(button("use:servers.zip").isSelected)
        tap("close")
        tap("settings.profiles")
        XCTAssertTrue(button("use.profile:servers").waitForExistence(timeout: 5))
        XCTAssertTrue(button("use.profile:servers").isSelected)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'use.profile:'")).count, 3)
        tap("edit:servers")
        XCTAssertTrue(button("profile.save").waitForExistence(timeout: 5))
        tap("Delete profile")
        tap("Delete")
        XCTAssertTrue(button("use.profile:servers").waitForNonExistence(timeout: 5))
        XCTAssertTrue(button("use.profile:home").isSelected || button("use.profile:All files").isSelected)
    }

    func testTheLastFileStartsAgain() {
        launch("-state", "connected", "-tab", "settings", "-page", "files", "-servers", "old")
        tap("remove:Earlier import")
        tap("Remove")
        XCTAssertTrue(button("import").waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(button("justLoopback").exists)
    }

    func testAFileThatFailsInTheFirstLaunch() {
        launch("-state", "welcome", "-import", "damaged")
        waitFor(result, "label CONTAINS 'damaged'")
        tap("import")
        XCTAssertTrue(button("allow").waitForExistence(timeout: 10))
        // The result lies on top, so the button can be tapped at once.
        XCTAssertTrue(button("allow").isHittable)
        tap("allow")
        XCTAssertTrue(button("later").waitForExistence(timeout: 10))
    }

    func testServersWithoutAPlace() {
        launch("-state", "off", "-tab", "servers", "-servers", "many", "-search", "relay 07")
        tap("server:relay-07")
        waitFor(button("server:relay-07"), "selected == true")
        tap("tab.home")
        XCTAssertTrue(button("place").waitForExistence(timeout: 5))
        XCTAssertTrue(button("place").label.contains("Relay 07"), button("place").label)
        tap("connect")
        waitFor(headline: "Connected")
        XCTAssertTrue(button("place").label.contains("Relay 07"), button("place").label)
    }

    func testHundredsOfServersScroll() {
        launch("-state", "off", "-tab", "servers", "-servers", "many", "-area", "all")
        XCTAssertTrue(button("tab.servers").waitForExistence(timeout: 10))
        for _ in 0..<12 { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'server:relay-'")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'XXX'")).firstMatch.exists)
    }

    /// The VPN was chosen, but no file is there: every screen says where to go.
    func testWithoutAFile() {
        launch("-state", "off", "-servers", "none")
        XCTAssertTrue(button("connect").waitForExistence(timeout: 10))
        XCTAssertFalse(button("connect").isEnabled)
        tap("place")
        XCTAssertTrue(button("kind.wireGuard").waitForExistence(timeout: 10), app.debugDescription)
        tap("close")
        tap("tab.servers")
        tap("openFiles")
        XCTAssertTrue(button("kind.wireGuard").waitForExistence(timeout: 10))
    }

    /// For the film of tools/taps.sh: opens and closes pages with pauses in between.
    func testFilm() {
        launch("-state", "connected", "-tab", "settings", "-mode", "light", "-servers", "mixed")
        XCTAssertTrue(button("settings.mode").waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        for page in ["mode", "look", "dns"] {
            button("settings.\(page)").tap()
            Thread.sleep(forTimeInterval: 1.5)
            button("close").tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        tap("tab.home")
        Thread.sleep(forTimeInterval: 1)
        for name in ["home", "servers"] {
            button("profiles").tap()
            Thread.sleep(forTimeInterval: 1.5)
            button("profile:\(name)").tap()
            Thread.sleep(forTimeInterval: 3)
        }
        button("profiles").tap()
        Thread.sleep(forTimeInterval: 1)
        button("profiles.close").tap()
        Thread.sleep(forTimeInterval: 1)
        tap("tab.servers")
        Thread.sleep(forTimeInterval: 1)
        tap("city:ca-mtr")
        Thread.sleep(forTimeInterval: 1.5)
        tap("close")
        Thread.sleep(forTimeInterval: 1)
        tap("tab.home")
        Thread.sleep(forTimeInterval: 1)
        tap("connect")
        Thread.sleep(forTimeInterval: 1.5)
        tap("connect")
        waitFor(headline: "Connected")
        Thread.sleep(forTimeInterval: 1)
    }

    /// Apple's own check for names, contrast, sizes and cut off text.
    // Apart from each other, because each takes many minutes.
    func testAccessibilityLight() throws { try audit("light") }
    /// Only the colours are different there.
    func testAccessibilityDark() throws { try audit("dark", for: .contrast) }

    private func audit(_ mode: String, for types: XCUIAccessibilityAuditType = .all) throws {
        continueAfterFailure = true
        let screens: [[String]] = [
            ["-state", "welcome"], ["-state", "off"], ["-state", "connected"], ["-state", "connected", "-tab", "servers"],
            ["-state", "connected", "-tab", "servers", "-page", "city:us-lax"], ["-state", "off", "-tab", "settings"],
            ["-state", "off", "-tab", "settings", "-page", "mode"], ["-state", "off", "-tab", "settings", "-page", "protection"],
            ["-state", "off", "-tab", "settings", "-page", "look"], ["-state", "off", "-tab", "settings", "-page", "news", "-news", "denied"], ["-state", "noEntitlement"],
            ["-state", "dns"], ["-state", "connected", "-tab", "nextdns", "-nextdns", "key"],
            ["-state", "off", "-place", "denied"], ["-state", "connected", "-dns", "quad9", "-dnsstate", "fails"],
            ["-state", "connected", "-tab", "settings", "-page", "location"], ["-state", "connected", "-tab", "settings", "-page", "dns", "-dns", "quad9"],
            ["-state", "off", "-tab", "settings", "-page", "files", "-servers", "mixed", "-open", "configuration"],
            ["-state", "off", "-tab", "settings", "-page", "files", "-import", "left"], ["-state", "off", "-tab", "settings", "-page", "files", "-import", "missing"],
            ["-state", "off", "-tab", "settings", "-page", "files", "-servers", "login"], ["-state", "off", "-tab", "settings", "-page", "files", "-servers", "openvpn", "-login", "new"],
            ["-state", "off", "-servers", "login", "-login", "refused"],
            ["-state", "connected", "-servers", "mixed", "-profiles", "long", "-menu", "home"], ["-state", "off", "-tab", "settings", "-page", "profiles", "-servers", "mixed"],
            ["-state", "off", "-servers", "mixed", "-edit", "new"],
            ["-state", "off", "-tab", "servers", "-servers", "mixed", "-search", "relay"], ["-state", "welcome", "-import", "damaged"], ["-state", "off", "-servers", "none"],
            ["-state", "connected", "-tab", "settings", "-page", "nextdns"], ["-state", "connected", "-tab", "settings", "-page", "nextdns", "-nextdns", "key"],
        ]
        for screen in screens {
            do { try audit(screen, mode, for: types) } catch let error as NSError where error.domain.hasSuffix("accessibilityAudit") {
                // A busy Mac doesn't always finish in time, and then the other screens would never be looked at.
                print("AUDIT \(mode) \(screen.joined(separator: " ")): again, \(error.localizedDescription)")
                try audit(screen, mode, for: types)
            }
        }
    }

    private func audit(_ screen: [String], _ mode: String, for types: XCUIAccessibilityAuditType) throws {
        app = XCUIApplication()
        app.launchArguments = ["-language", "en", "-mode", mode] + screen
        app.launch()
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        try app.performAccessibilityAudit(for: types) { issue in
            let element = issue.element.map { "\($0.elementType.rawValue) “\($0.label)” \($0.identifier) \($0.frame)" } ?? "nothing named"
            print("AUDIT \(mode) \(screen.joined(separator: " ")): \(issue.compactDescription) | \(element)")
            return self.isKnown(issue)
        }
    }

    /// Decided on purpose, or not what it looks like.
    private func isKnown(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        // What can still be seen around the open list of profiles is out of reach until that closes.
        if issue.auditType == .elementDetection, app.launchArguments.contains("-menu") { return true }
        guard let element = issue.element, element.exists else { return false }
        let screen = app.windows.firstMatch.frame
        // The bar at the bottom stops growing and shows itself large under a finger, as
        // Apple's does. What lies behind it, or slides there when the text grows, is measured
        // half covered. tools/pictures.sh has pictures with very large text.
        if element.frame.maxY > screen.maxY - 190, issue.auditType == .dynamicType || issue.auditType == .contrast { return true }
        switch issue.auditType {
        case .contrast:
            // A button that can't be used yet is pale on purpose. WCAG asks no contrast of those.
            return !element.isEnabled
        case .textClipped:
            // The f and the last bracket of this font lean a little out of their box, with room on
            // all sides. The hint in the search field stays on one line, as in any field, and
            // VoiceOver reads it whole. The pictures with large text show all three.
            // A long name of a profile loses its middle in the pill, and the list below it has all of it.
            return element.label == "Off" || element.label.hasSuffix(")") || element.identifier == "search" || ["profiles", "profiles.close"].contains(element.identifier)
        case .dynamicType:
            // The clock has to fit into the button, and says nothing VoiceOver needs.
            if element.label.contains(":") { return true }
            // Below the card of an import, which pushes them out of sight when the text grows.
            if app.launchArguments.contains("left"), ["home.yaml", "servers.zip"].contains(where: element.label.hasPrefix) { return true }
            // The names of the colours grow, the shapes above them don't.
            return ["Lagoon", "Sky", "Fern", "Iris", "Rose", "Ember", "Honey", "Mocha"].contains(element.label)
        default: return false
        }
    }
}
