import Foundation

enum Mood: Equatable { case idle, chewing, happy, asking, sad }

/// Everything Linkling knows. The file on this Mac is the original; Notion gets a copy.
@MainActor
final class Library: ObservableObject {
    struct Saved: Codable {
        var links: [SavedLink] = []
        var sections = ["Design", "AI", "Recipes", "Fitness"]
        var notion: NotionTarget?
        /// Notion's sections at the last sync, by id. Shows which side added or renamed one since.
        var notionSections: [String: String]?
    }

    /// What is typed in the Notion fields. The panel closes when the owner goes to copy the next one, so it is kept here, never on disk.
    @Published var draftToken = ""
    @Published var draftPage = ""
    @Published private(set) var saved = Saved()
    @Published var mood = Mood.idle
    @Published var notice: String?
    @Published private(set) var reading: Set<UUID> = []
    @Published private(set) var connecting = false

    private let file: URL
    private var token: String?
    private var syncing = false
    private var syncAgain = false
    private var moodReset: Task<Void, Never>?

    init(folder: URL? = nil) {
        // The folder keeps the app's first name, so links saved back then stay.
        let folder = folder ?? URL.applicationSupportDirectory.appending(path: "Dewey")
        file = folder.appending(path: "library.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: file.path) {
            if let data = try? Data(contentsOf: file), let loaded = try? JSONDecoder().decode(Saved.self, from: data) {
                saved = loaded
            } else {
                // Never overwrite a library that can't be read.
                try? FileManager.default.moveItem(at: file, to: folder.appending(path: "library-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
                notice = "I couldn't read your library, so I set it aside and started a new one."
            }
        }
        if saved.notion != nil { token = Keychain.read() }
    }

    var links: [SavedLink] { saved.links }
    var sections: [String] { saved.sections }
    var isConnected: Bool { saved.notion != nil && token != nil }
    /// Links from the latest save that he couldn't place. Only these may open the panel; older ones wait until the owner does.
    private(set) var fresh: Set<UUID> = []
    /// Called when the owner has answered a question, before the result is announced.
    var onAnswered: () -> Void = {}
    /// The next link waiting for the owner to pick a section: the one just saved, then the newest of the older ones.
    var question: SavedLink? {
        let waiting = links.filter { $0.section == nil && !reading.contains($0.id) }
        return waiting.first { fresh.contains($0.id) } ?? waiting.last
    }
    func stopAsking() { fresh = [] }
    func has(_ url: URL) -> Bool { links.contains { $0.url == LinkText.clean(url) } }

    /// The owner picked a section for the link he asked about.
    func answer(_ id: UUID, with section: String) async {
        fresh.remove(id)
        onAnswered()
        await move(id, to: section)
    }

    func find(_ words: String) -> [SavedLink] {
        let terms = words.lowercased().split(separator: " ")
        let newest = Array(links.reversed())
        guard !terms.isEmpty else { return newest }
        return newest.filter { link in
            let text = "\(link.title) \(link.section ?? "") \(link.source) \(link.url.absoluteString)".lowercased()
            return terms.allSatisfy { text.contains($0) }
        }
    }

    // MARK: Saving

    func eat(_ urls: [URL], hint: String = "") async {
        notice = nil
        for url in urls { await eat(url, hint: hint) }
    }

    private func eat(_ rawURL: URL, hint: String) async {
        let url = LinkText.clean(rawURL)
        if let known = links.first(where: { $0.url == url }) {
            // Never got a section, so giving it again is a chance to pick one.
            if known.section == nil, !reading.contains(known.id) { fresh.insert(known.id); return feel(.asking) }
            notice = known.section.map { "Already in \($0)" } ?? "You already gave me that one"
            return feel(.happy)
        }
        let link = SavedLink(url: url, title: LinkReader.fallbackTitle(url))
        // Saved before anything slow, so quitting now can't lose it.
        saved.links.append(link)
        reading.insert(link.id)
        store()
        feel(.chewing)
        let text = await LinkReader.read(url)
        let section = await Sorter.pick(text: text, hint: hint, sections: sections)
        reading.remove(link.id)
        change(link.id) {
            if let text { $0.title = String(text.prefix(140)) }
            // The owner may have moved it while Linkling was reading.
            if $0.section == nil { $0.section = section }
        }
        if let section = links.first(where: { $0.id == link.id })?.section {
            announce(section, .happy)
        } else if links.contains(where: { $0.id == link.id }) {
            fresh.insert(link.id)
            feel(.asking)
        }
        await sync()
    }

    func move(_ id: UUID, to section: String) async {
        fresh.remove(id)
        change(id) { $0.section = section }
        announce(section, fresh.isEmpty ? .happy : .asking)
        await sync()
    }

    func remove(_ link: SavedLink) async {
        do {
            if let page = link.notionPageID, let token {
                // A row that is already gone from Notion must not keep the link stuck here.
                do { try await Notion(token: token).trash(page: page) } catch let error as NotionError where error.status == 404 {}
            }
            saved.links.removeAll { $0.id == link.id }
            fresh.remove(link.id)
            store()
            feel(.idle)
        } catch { fail(error) }
    }

    /// Adds a section here and in Notion. Returns its name, or the matching one that already exists.
    @discardableResult
    func addSection(_ name: String) -> String? {
        // Notion does not allow commas in option names.
        let name = String(name.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty, name.lowercased() != "unsure" else { return nil }
        if let known = sections.first(where: { $0.lowercased() == name.lowercased() }) { return known }
        saved.sections.append(name)
        store()
        Task { await sync() }
        return name
    }

    /// Only stops offering it here. Notion keeps it, because deleting it there would empty that field on its rows.
    func removeSection(_ name: String) {
        saved.sections.removeAll { $0 == name }
        store()
    }

    /// Takes in what changed in Notion. Returns the sections Notion doesn't have yet.
    private func merge(_ remote: [Notion.Section]) -> [String] {
        let before = saved.notionSections ?? [:]
        func rename(_ old: String, _ new: String) {
            for index in saved.links.indices where saved.links[index].section == old { saved.links[index].section = new }
            guard let index = saved.sections.firstIndex(of: old) else { return }
            if saved.sections.contains(new) { saved.sections.remove(at: index) } else { saved.sections[index] = new }
        }
        for section in remote {
            if let old = before[section.id] {
                if old != section.name { rename(old, section.name) }
            } else if let same = sections.first(where: { $0.lowercased() == section.name.lowercased() }) {
                if same != section.name { rename(same, section.name) }
            } else {
                saved.sections.append(section.name)
            }
        }
        for (id, name) in before where !remote.contains(where: { $0.id == id || $0.name == name }) { saved.sections.removeAll { $0 == name } }
        remember(remote)
        return sections.filter { name in !remote.contains { $0.name.lowercased() == name.lowercased() } }
    }
    private func remember(_ remote: [Notion.Section]) {
        saved.notionSections = Dictionary(remote.map { ($0.id, $0.name) }) { $1 }
        store()
    }

    // MARK: Notion

    func connect(token: String, page: String) async -> Bool {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pageID = Notion.pageID(from: page) else {
            notice = "That doesn't look like a Notion page link."
            feel(.sad)
            return false
        }
        connecting = true
        defer { connecting = false }
        do {
            let made = try await Notion(token: token).createDatabase(inPage: pageID, sections: sections)
            guard Keychain.write(token) else { throw NotionError(message: "I couldn't store the token in your Keychain.") }
            self.token = token
            draftToken = ""
            draftPage = ""
            saved.notion = made.target
            saved.notionSections = nil
            for index in saved.links.indices { saved.links[index].notionPageID = nil; saved.links[index].needsSync = true }
            store()
            notice = made.grouped ? "Notion is connected" : "Connected. In Notion, group the table by Section."
            feel(.happy)
            await sync()
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func disconnect() {
        Keychain.clear()
        token = nil
        saved.notion = nil
        saved.notionSections = nil
        store()
    }

    /// Matches sections with Notion, then sends every waiting link, one at a time.
    /// Failures stay waiting for the next try. Checks he makes on his own fail quietly.
    func sync(quietly: Bool = false) async {
        guard let target = saved.notion, let token else { return }
        if syncing { syncAgain = true; return }
        syncing = true
        defer { syncing = false }
        var refused: Error?
        repeat {
            syncAgain = false
            refused = nil
            do {
                let notion = Notion(token: token), remote = try await notion.sections(in: target)
                guard saved.notion == target else { return }
                let missing = merge(remote)
                if !missing.isEmpty { remember(try await notion.add(missing, to: remote, in: target)) }
            } catch { return quietly ? () : fail(error) }
            for link in links where link.needsSync && link.section != nil {
                do {
                    let page = try await Notion(token: token).save(link, to: target)
                    guard let index = saved.links.firstIndex(where: { $0.id == link.id }) else {
                        // Removed here while it was being sent.
                        try? await Notion(token: token).trash(page: page)
                        continue
                    }
                    saved.links[index].notionPageID = page
                    if saved.links[index].section == link.section { saved.links[index].needsSync = false } else { syncAgain = true }
                    store()
                } catch let error as NotionError where [400, 404, 409].contains(error.status) {
                    // Notion refused this one link. The others still go.
                    refused = error
                } catch { return quietly ? () : fail(error) }
            }
        } while syncAgain
        if let refused, !quietly { fail(refused) }
    }

    // MARK: Helpers

    func feel(_ mood: Mood) {
        moodReset?.cancel()
        self.mood = mood
        guard mood == .happy || mood == .sad else { return }
        moodReset = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self.mood = .idle
        }
    }

    private func change(_ id: UUID, _ edit: (inout SavedLink) -> Void) {
        guard let index = saved.links.firstIndex(where: { $0.id == id }) else { return }
        edit(&saved.links[index])
        saved.links[index].needsSync = true
        store()
    }

    /// Says where a link went, unless it never reached the disk.
    private func announce(_ section: String, _ mood: Mood) {
        guard storeFailed else { notice = "Saved to \(section)"; return feel(mood) }
        notice = Self.diskTrouble
        trouble = "Couldn't save it"
        feel(.sad)
    }

    /// The few words he says when something goes wrong while the panel is closed.
    private(set) var trouble = "Couldn't update Notion"
    private var storeFailed = false
    private static let diskTrouble = "I couldn't save to this Mac. Check your disk space."

    private func fail(_ error: Error) {
        trouble = "Couldn't update Notion"
        notice = (error as? NotionError)?.message ?? "Something went wrong. Your links are safe here."
        feel(.sad)
    }

    private func store() {
        do { try JSONEncoder().encode(saved).write(to: file, options: .atomic); storeFailed = false }
        catch { notice = Self.diskTrouble; storeFailed = true }
    }
}
