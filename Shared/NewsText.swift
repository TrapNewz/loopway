import LoopwayCore

/// A new server in words.
struct NewsText: Equatable {
    static let identifier = "server"
    static let cityKey = "city"

    var title: String
    var body: String

    init(_ news: ServerNews) {
        let (old, new) = (news.old.server, news.new.server)
        // Two files may both call a server "US 1". The live log tells them apart like this too.
        let called = { (server: Server) in Names.server(old) == Names.server(new) ? server.id : Names.server(server) }
        // In the same city its name says nothing, and where nobody knows the city there is none.
        // There is a Portland in Oregon and one in Maine.
        let (isNear, isTwin) = (old.city == new.city, Names.place(old) == Names.place(new))
        let name = { (server: Server) -> String in
            if isNear || Places.isUnknown(server.city) { return called(server) }
            return isTwin ? Names.whole(server.city) : Names.place(server)
        }
        title = t("news.title", name(new))
        var lines = [[name(new) == called(new) ? nil : called(new), Self.time(news.new)].compactMap(\.self).joined(separator: ", ")]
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
