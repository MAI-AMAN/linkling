import Foundation
import Security

struct NotionError: Error { var message: String; var status: Int? }

struct NotionTarget: Codable, Equatable {
    var databaseID: String
    var dataSourceID: String
    var url: URL?
}

struct Notion {
    var token: String
    private static let base = ProcessInfo.processInfo.environment["DEWEY_NOTION_BASE"] ?? "https://api.notion.com"

    /// A Notion page link ends in its 32-character id.
    static func pageID(from link: String) -> String? {
        let path = (URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines))?.path ?? link).replacingOccurrences(of: "-", with: "")
        guard let range = path.range(of: "[0-9a-fA-F]{32}$", options: .regularExpression) else { return nil }
        return path[range].lowercased()
    }

    func createDatabase(inPage pageID: String, sections: [String]) async throws -> (target: NotionTarget, grouped: Bool) {
        let properties: [String: Any] = [
            "Title": ["title": [:]],
            "Section": ["select": ["options": sections.map { ["name": $0] }]],
            "Link": ["url": [:]],
            "Source": ["select": ["options": ["X", "Instagram", "Web"].map { ["name": $0] }]],
            "Saved": ["date": [:]],
        ]
        let database = try await send("POST", "/v1/databases", [
            "parent": ["type": "page_id", "page_id": pageID],
            "title": [["type": "text", "text": ["content": "Saved links"]]],
            "initial_data_source": ["properties": properties],
        ])
        guard let id = database["id"] as? String,
              let source = (database["data_sources"] as? [[String: Any]])?.first?["id"] as? String
        else { throw NotionError(message: "Notion's reply was not what I expected. Try again in a minute.") }
        let target = NotionTarget(databaseID: id, dataSourceID: source, url: (database["url"] as? String).flatMap(URL.init))
        // The database works without grouping, so a failure here must not lose it.
        let grouped = (try? await groupBySection(target)) != nil
        return (target, grouped)
    }

    private func groupBySection(_ target: NotionTarget) async throws {
        let source = try await send("GET", "/v1/data_sources/\(target.dataSourceID)")
        let views = try await send("GET", "/v1/views?database_id=\(target.databaseID)")
        guard let section = ((source["properties"] as? [String: Any])?["Section"] as? [String: Any])?["id"] as? String,
              let view = (views["results"] as? [[String: Any]])?.first?["id"] as? String
        else { throw NotionError(message: "No view to group") }
        _ = try await send("PATCH", "/v1/views/\(view)", [
            "name": "By section",
            "configuration": ["type": "table", "group_by": ["type": "select", "property_id": section, "sort": ["type": "manual"], "hide_empty_groups": false]],
        ])
    }

    struct Section { var id: String, name: String }

    private static func sections(_ source: [String: Any]) throws -> [Section] {
        guard let select = ((source["properties"] as? [String: Any])?["Section"] as? [String: Any])?["select"] as? [String: Any], let options = select["options"] as? [[String: Any]]
        else { throw NotionError(message: "I can't find the Section column in Notion. Was it renamed?") }
        return options.compactMap { option in (option["id"] as? String).flatMap { id in (option["name"] as? String).map { Section(id: id, name: $0) } } }
    }
    func sections(in target: NotionTarget) async throws -> [Section] {
        try Self.sections(await send("GET", "/v1/data_sources/\(target.dataSourceID)"))
    }
    /// Notion deletes every option left out of an update, so the existing ones always go back with the new ones.
    func add(_ names: [String], to existing: [Section], in target: NotionTarget) async throws -> [Section] {
        let options = existing.map { ["id": $0.id] } + names.map { ["name": $0] }
        return try Self.sections(await send("PATCH", "/v1/data_sources/\(target.dataSourceID)", ["properties": ["Section": ["select": ["options": options]]]]))
    }

    /// Creates the link's row, or updates it if it has one. Returns the row's id.
    func save(_ link: SavedLink, to target: NotionTarget) async throws -> String {
        let properties: [String: Any] = [
            "Title": ["title": [["type": "text", "text": ["content": String(link.title.prefix(300))]]]],
            "Section": ["select": link.section.map { ["name": $0] } as Any? ?? NSNull()],
            "Link": ["url": link.url.absoluteString],
            "Source": ["select": ["name": link.source]],
            "Saved": ["date": ["start": link.date.ISO8601Format()]],
        ]
        if let page = link.notionPageID {
            _ = try await send("PATCH", "/v1/pages/\(page)", ["properties": properties])
            return page
        }
        let page = try await send("POST", "/v1/pages", ["parent": ["type": "data_source_id", "data_source_id": target.dataSourceID], "properties": properties])
        guard let id = page["id"] as? String else { throw NotionError(message: "Notion did not confirm the save.") }
        return id
    }

    func trash(page: String) async throws {
        _ = try await send("PATCH", "/v1/pages/\(page)", ["in_trash": true])
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: Self.base + path)!, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2026-03-11", forHTTPHeaderField: "Notion-Version")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw NotionError(message: "I can't reach Notion. Your links are safe here and I'll try again.") }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        case 401: throw NotionError(message: "Notion didn't accept that token. Copy it again.")
        case 403: throw NotionError(message: "This token can't add content. Give it read, insert and update access.")
        case 404: throw NotionError(message: "I can't open that page. Check the link and the token's access to it.", status: status)
        case 429: throw NotionError(message: "Notion asked me to slow down. I'll try again soon.")
        default: throw NotionError(message: "Notion had a problem (\(status)). I'll try again soon.", status: status)
        }
    }
}

enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.dewey.librarian.notion", kSecAttrAccount as String: "token"]

    static func read() -> String? {
        if let token = ProcessInfo.processInfo.environment["DEWEY_TEST_TOKEN"] { return token }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        return status == errSecSuccess ? (result as? Data).map { String(decoding: $0, as: UTF8.self) } : nil
    }

    static func write(_ token: String) -> Bool {
        if ProcessInfo.processInfo.environment["DEWEY_TEST_TOKEN"] != nil { return true }
        let value = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess }
        return status == errSecSuccess
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}
