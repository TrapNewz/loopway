import CoreLocation
import Foundation
import LoopwayCore

/// Asks iOS where the phone is, once and only roughly.
@MainActor
protocol Locating: AnyObject {
    var permission: LocatorPermission { get }
    /// Shows iOS's question if it wasn't asked yet, and answers what came of it.
    func ask() async -> LocatorPermission
    /// One rough position, or nothing after a few seconds.
    func find() async -> Position?
}

enum LocatorPermission: Equatable { case unasked, allowed, denied }

/// iOS's own. Whoever comes while a question is open waits for the same answer, so iOS is
/// only asked once at a time.
@MainActor
final class Locator: NSObject, Locating {
    /// iOS doesn't always say that it found nothing.
    private static let longestSearch = Duration.seconds(10)
    /// iOS may hand out what it found before, even hours ago in another city.
    private nonisolated static let oldest: TimeInterval = 3600
    /// Time to read the question. Without a limit nobody would notice if iOS never showed it.
    private static let longestQuestion = Duration.seconds(60)

    // iOS calls the delegate on the thread that made the manager. That is the main one.
    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
        return manager
    }()

    private var askers: [CheckedContinuation<LocatorPermission, Never>] = []
    private var finders: [CheckedContinuation<Position?, Never>] = []
    private var questionLimit: Task<Void, Never>?
    private var searchLimit: Task<Void, Never>?

    var permission: LocatorPermission {
        switch manager.authorizationStatus {
        case .notDetermined: .unasked
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        // Also when a rule of the phone forbids it.
        default: .denied
        }
    }

    func ask() async -> LocatorPermission {
        guard permission == .unasked else { return permission }
        return await withCheckedContinuation { done in
            askers.append(done)
            guard askers.count == 1 else { return }
            questionLimit = Task { [weak self] in
                try? await Task.sleep(for: Self.longestQuestion)
                if !Task.isCancelled { self?.endQuestion() }
            }
            manager.requestWhenInUseAuthorization()
        }
    }

    func find() async -> Position? {
        guard permission == .allowed else { return nil }
        return await withCheckedContinuation { done in
            finders.append(done)
            guard finders.count == 1 else { return }
            searchLimit = Task { [weak self] in
                try? await Task.sleep(for: Self.longestSearch)
                if !Task.isCancelled { self?.endSearch(nil) }
            }
            manager.requestLocation()
        }
    }

    // Both empty the list before they answer, so nobody hears twice.

    private func endQuestion() {
        questionLimit?.cancel()
        let (waiting, answer) = (askers, permission)
        askers = []
        for one in waiting { one.resume(returning: answer) }
    }

    private func endSearch(_ found: Position?) {
        searchLimit?.cancel()
        let waiting = finders
        guard !waiting.isEmpty else { return }
        finders = []
        // Otherwise a late answer would end the next search.
        manager.stopUpdatingLocation()
        let answer = found ?? lastKnown
        for one in waiting { one.resume(returning: answer) }
    }

    /// What iOS found for another app a moment ago is better than nothing.
    private var lastKnown: Position? {
        guard permission == .allowed, let last = manager.location, abs(last.timestamp.timeIntervalSinceNow) < Position.fresh else { return nil }
        return Self.position(last)
    }

    private nonisolated static func position(_ location: CLLocation) -> Position? {
        // Less than zero is iOS's way to say that it doesn't know.
        guard location.horizontalAccuracy >= 0, abs(location.timestamp.timeIntervalSinceNow) < oldest else { return nil }
        return Position(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, at: .now)
    }
}

extension Locator: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            // iOS also calls this once in the beginning, before anyone has answered.
            if permission != .unasked { endQuestion() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let found = locations.last.flatMap(Self.position)
        MainActor.assumeIsolated { endSearch(found) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { endSearch(nil) }
    }
}

/// The last position, in a file of its own. The settings of an app go into backups, and with
/// them the place would leave the phone.
enum PlaceFile {
    private static var file: URL { URL.applicationSupportDirectory.appending(path: "place.json") }

    static func load() -> Position? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Position.self, from: $0) }
    }

    /// If it can't be saved, it is only looked up again next time.
    static func save(_ position: Position) {
        guard let data = try? JSONEncoder().encode(position) else { return }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            var place = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try place.setResourceValues(values)
        } catch { try? delete() }
    }

    static func delete() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }
}

#if targetEnvironment(simulator)
    /// Somewhere near Los Angeles, made up. It never shows iOS's question: tests and pictures
    /// would wait for it forever.
    @MainActor
    final class DemoLocator: Locating {
        var permission = LocatorPermission.unasked
        /// What comes of the question.
        var answer = LocatorPermission.allowed
        /// How long it takes. Pictures don't want to wait.
        var pace = 1.0
        var findsNothing = false

        static var made: Position { Position(latitude: 33.7, longitude: -117.9, at: .now)! }

        func ask() async -> LocatorPermission {
            if permission == .unasked { permission = answer }
            return permission
        }

        func find() async -> Position? {
            try? await Task.sleep(for: .seconds(0.7 * pace))
            return findsNothing || permission != .allowed ? nil : Self.made
        }
    }
#endif
