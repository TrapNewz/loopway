import LoopwayCore

/// A new server in words.
struct NewsText: Equatable {
    static let identifier = "server"
    static let cityKey = "city"

    var title: String
    var body: String

    init(_ news: ServerNews) {
        let (old, new) = (news.old.server, news.new.server)
        // In the same city its name says nothing, and where nobody knows the city there is none.
        let isNear = old.city == new.city
        let name = { (server: Server) in isNear ? Names.server(server) : Names.place(server) }
        title = t("news.title", name(new))
        var lines = [[name(new) == Names.server(new) ? nil : Names.server(new), Self.time(news.new)].compactMap(\.self).joined(separator: ", ")]
        lines.append(t("news.before", [name(old), Self.time(news.old)].compactMap(\.self).joined(separator: ", ")))
        switch news.cause {
        case .faster: lines.append(t("news.faster"))
        case .silent: lines.append(t("news.silent"))
        case nil: break
        }
        body = lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func time(_ stop: ServerNews.Stop) -> String? { stop.milliseconds.map { "\(Selection.shown($0)) ms" } }
}
