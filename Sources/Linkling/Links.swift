import Foundation

struct SavedLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    /// Nil until Linkling or the owner has picked one.
    var section: String?
    var date = Date()
    var notionPageID: String?
    var needsSync = true

    var source: String { LinkText.source(of: url) }
}

enum LinkText {
    static func source(of url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        if host == "x.com" { return "X" }
        if host == "instagram.com" { return "Instagram" }
        return "Web"
    }

    /// One address per post, so the same post shared twice is recognised.
    static func clean(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var host = (parts.host ?? "").lowercased()
        for prefix in ["www.", "mobile.", "m."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        if host == "twitter.com" { host = "x.com" }
        /// Works on the text as it was written, because rewriting %2B as + breaks signed links.
        func drop(_ names: Set<String>) {
            guard let items = parts.percentEncodedQueryItems else { return }
            let kept = items.filter { !$0.name.hasPrefix("utm_") && !names.contains($0.name) }
            if kept.count < items.count || kept.isEmpty { parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept }
        }
        let isSocial = host == "x.com" || host == "instagram.com"
        // Only the two known sites are safe to rewrite; other sites may need their www.
        if isSocial {
            parts.scheme = "https"
            parts.host = host
            parts.fragment = nil
            // A post is its path. A search is nothing without its words.
            let isPost = ["/status/", "/p/", "/reel/", "/reels/", "/tv/"].contains { parts.path.contains($0) }
            if isPost { parts.query = nil } else { drop(["s", "t", "ref_src", "ref_url", "src", "igsh", "igshid", "hl"]) }
            while parts.path.count > 1, parts.path.hasSuffix("/") { parts.path.removeLast() }
        } else { drop(["fbclid", "gclid", "igsh"]) }
        return parts.url ?? url
    }

    /// Splits "https://… recipes" into its links and the words around them.
    static func parse(_ text: String) -> (urls: [URL], words: String) {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return ([], text) }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var urls: [URL] = []
        var rest = text
        for match in matches.reversed() {
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased()), let range = Range(match.range, in: rest) else { continue }
            urls.insert(url, at: 0)
            rest.removeSubrange(range)
        }
        return (urls, rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func plain(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<br ?/?>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        while let range = text.range(of: "&#x?[0-9A-Fa-f]+;", options: .regularExpression) {
            let body = text[range].dropFirst(2).dropLast()
            let code = body.first == "x" ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            text.replaceSubrange(range, with: code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        for (entity, character) in [("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&mdash;", "—"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}

/// Reads what a post says. Returns nil when the site won't show it.
enum LinkReader {
    static func read(_ url: URL) async -> String? {
        let text = LinkText.source(of: url) == "X" ? await readX(url) : await readPage(url)
        guard let text, !text.isEmpty else { return nil }
        return String(text.prefix(600))
    }

    static func fallbackTitle(_ url: URL) -> String {
        switch LinkText.source(of: url) {
        case "X": "Post on X"
        case "Instagram": "Post on Instagram"
        default: url.host() ?? url.absoluteString
        }
    }

    private static func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        // Only pages have a title to read. A link to a film or a zip must not be downloaded.
        guard let (bytes, response) = try? await session.bytes(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType.map({ $0.contains("html") || $0.contains("xml") || $0.contains("json") || $0 == "text/plain" }) ?? true else { return nil }
        var data = Data()
        do { for try await byte in bytes { data.append(byte); if data.count >= 3_000_000 { break } } } catch { return nil }
        return data
    }
    /// Gives up on a page that keeps trickling in.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.default
        settings.timeoutIntervalForResource = 20
        return URLSession(configuration: settings)
    }()

    private static func readX(_ url: URL) async -> String? {
        var parts = URLComponents(string: "https://publish.x.com/oembed")!
        parts.queryItems = [.init(name: "omit_script", value: "1"), .init(name: "url", value: url.absoluteString)]
        struct Embed: Decodable { var html: String; var author_name: String? }
        guard let data = await get(parts.url!), let embed = try? JSONDecoder().decode(Embed.self, from: data) else { return nil }
        return postText(embed: embed.html) ?? embed.author_name.map { "Post by \($0)" }
    }

    static func postText(embed html: String) -> String? {
        guard let range = html.range(of: "(?s)<p[^>]*>.*?</p>", options: .regularExpression) else { return nil }
        let text = LinkText.plain(String(html[range]))
            .replacingOccurrences(of: "(https://t\\.co/|pic\\.twitter\\.com/)\\S+", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    private static func readPage(_ url: URL) async -> String? {
        guard let data = await get(url) else { return nil }
        return pageTitle(String(decoding: data, as: UTF8.self))
    }

    static func pageTitle(_ html: String) -> String? {
        for tag in html.matches(of: #/<meta\s[^>]*>/#).map({ String($0.output) }) where tag.contains("og:title") {
            if let match = tag.firstMatch(of: #/content="([^"]*)"/#) { return tidy(LinkText.plain(String(match.1))) }
            if let match = tag.firstMatch(of: #/content='([^']*)'/#) { return tidy(LinkText.plain(String(match.1))) }
        }
        guard let match = html.firstMatch(of: #/(?s)<title[^>]*>(.*?)</title>/#) else { return nil }
        return tidy(LinkText.plain(String(match.1)))
    }

    /// Instagram writes `Name on Instagram: "caption"`, and just "Instagram" when it hides the post.
    private static func tidy(_ title: String) -> String? {
        if ["", "Instagram", "Login • Instagram"].contains(title) { return nil }
        guard let range = title.range(of: " on Instagram: ") else { return title }
        let caption = title[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        return caption.isEmpty ? title : caption
    }
}
