import Foundation
import LoopwayCore
import UserNotifications

/// iOS's questions about notifications. The VPN part sends them, but only the app can ask.
@MainActor
protocol Posting: AnyObject {
    func permission() async -> PostPermission
    /// Shows iOS's question if it wasn't asked yet, and answers what came of it.
    func ask() async -> PostPermission
    /// Takes away what still stands in the Notification Centre.
    func clear()
    /// Someone tapped a notification. Gives the city of the new server.
    var opened: ((String) -> Void)? { get set }
}

enum PostPermission: Equatable, Sendable { case unasked, allowed, denied }

/// iOS's own. `LoopwayApp` makes it before the app has started, or a tap that starts it would get lost.
@MainActor
final class Postman: NSObject, Posting, UNUserNotificationCenterDelegate {
    static let shared = Postman()

    var opened: ((String) -> Void)? { didSet { deliver() } }
    private var waiting: String?

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func permission() async -> PostPermission {
        await withCheckedContinuation { done in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                switch settings.authorizationStatus {
                case .notDetermined: done.resume(returning: .unasked)
                case .denied: done.resume(returning: .denied)
                default: done.resume(returning: .allowed)
                }
            }
        }
    }

    func ask() async -> PostPermission {
        // Without a sound, so iOS isn't asked for one either.
        await withCheckedContinuation { done in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in done.resume() }
        }
        return await permission()
    }

    func clear() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }

    private func deliver() {
        guard let waiting, let opened else { return }
        self.waiting = nil
        opened(waiting)
    }

    // With a handler and not `async`: iOS wants its answer on the main thread. Nobody says on which
    // one it calls.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping @Sendable () -> Void
    ) {
        let city = response.notification.request.content.userInfo[NewsText.cityKey] as? String
        Task { @MainActor in
            if let city { waiting = city }
            deliver()
            done()
        }
    }
}

#if targetEnvironment(simulator)
    /// For pictures and tests: allows at once, unless it is posed otherwise.
    @MainActor
    final class DemoPostman: Posting {
        var state = PostPermission.unasked
        var answer = PostPermission.allowed
        var opened: ((String) -> Void)?
        private(set) var cleared = 0

        func permission() async -> PostPermission { state }
        func ask() async -> PostPermission {
            if state == .unasked { state = answer }
            return state
        }
        func clear() { cleared += 1 }
    }
#endif
