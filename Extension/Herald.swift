import Foundation
import LoopwayCore
import UserNotifications

/// Tells about a new server when Loopway isn't open. iOS shows it as coming from the app, and
/// only if that was allowed there.
enum Herald {
    static func tell(_ news: ServerNews, in language: String, _ log: Log) {
        Words.use(Words.Language(rawValue: language) ?? .system)
        let text = NewsText(news)
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.userInfo) = (text.title, text.body, [NewsText.cityKey: news.new.server.city])
        // No sound. One soon after another only changes what stands there.
        content.interruptionLevel = news.isQuiet ? .passive : .active
        // Always the same name: the newest takes the place of the one before, so there is never a pile.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: NewsText.identifier, content: content, trigger: nil)) { problem in
            log.add(problem.map { "Could not tell about the new server: \($0.localizedDescription)" } ?? "Told about the new server", isError: problem != nil)
        }
    }
}
