import AppKit
import SwiftUI

/// Run with `Linkling --check`. Set DEWEY_NOTION_BASE to a stand-in server to include the Notion steps,
/// and DEWEY_SHOTS to a folder to save pictures of each screen.
@MainActor
enum Checks {
    static var failures = 0

    static func expect<T: Equatable>(_ name: String, _ got: T, _ want: T) {
        if got == want { print("ok    \(name)") } else { failures += 1; print("FAIL  \(name): got \(got), want \(want)") }
    }

    static func run() async {
        let environment = ProcessInfo.processInfo.environment
        func clean(_ s: String) -> String { LinkText.clean(URL(string: s)!).absoluteString }
        expect("x link", clean("https://twitter.com/jack/status/20?s=46&t=abc"), "https://x.com/jack/status/20")
        expect("instagram link", clean("https://www.instagram.com/reel/ABC/?igsh=zz"), "https://instagram.com/reel/ABC")
        expect("web link keeps its query", clean("https://www.example.com/a?id=4&utm_source=x"), "https://www.example.com/a?id=4")
        expect("x search keeps its words", clean("https://x.com/search?q=cats&src=typed_query"), "https://x.com/search?q=cats")
        expect("x profile", clean("https://x.com/jack?s=21&t=q"), "https://x.com/jack")
        expect("signed link is untouched", clean("https://example.com/f?sig=a%2Bb%2Fc&n=1"), "https://example.com/f?sig=a%2Bb%2Fc&n=1")
        expect("typed link and word", LinkText.parse("https://x.com/a/status/1 recipes").words, "recipes")
        expect("no link", LinkText.parse("pasta").urls.count, 0)
        expect("instagram caption", LinkReader.pageTitle(#"<meta property="og:title" content="Mia on Instagram: &quot;Pasta &#x26; peas &#064;home&quot;" />"#), "Pasta & peas @home")
        expect("instagram hidden", LinkReader.pageTitle("<title>Instagram</title>"), nil)
        expect("x text", LinkReader.postText(embed: "<blockquote><p lang=\"en\">Hi &amp; bye <a href=\"q\">https://t.co/abc</a></p>&mdash; x</blockquote>"), "Hi & bye")
        let sections = ["Design", "AI", "Recipes", "Fitness", "Read later"]
        expect("hint finds section", Sorter.named(in: "recipe", sections: sections), "Recipes")
        expect("short hint", Sorter.named(in: "ai", sections: sections), "AI")
        expect("unknown hint", Sorter.named(in: "cars", sections: sections), nil)
        expect("keyword", Sorter.byKeywords("15 minute pasta with garlic", sections: sections), "Recipes")
        expect("two matches asks", Sorter.byKeywords("AI pasta recipe", sections: sections), nil)
        expect("whole words only", Sorter.byKeywords("I said maintain", sections: sections), nil)
        expect("page id", Notion.pageID(from: "https://www.notion.so/me/Links-0123456789abcdef0123456789abcdef?pvs=4"), "0123456789abcdef0123456789abcdef")
        expect("not a page", Notion.pageID(from: "https://notion.so"), nil)

        let folder = FileManager.default.temporaryDirectory.appending(path: "dewey-check-\(UUID().uuidString)")
        let library = Library(folder: folder)
        if environment["DEWEY_PART"] == nil || environment["DEWEY_PART"] == "clipboard" { await safeKeeping() }
        if environment["DEWEY_NOTION_BASE"] != nil {
            await library.eat([URL(string: "https://x.com/jack/status/20")!], hint: "design")
            expect("saved before Notion", library.links.first?.section, "Design")
            expect("title read from X", library.links.first?.title, "just setting up my twttr")
            expect("bad token refused", await library.connect(token: "bad", page: "0123456789abcdef0123456789abcdef"), false)
            library.draftToken = "good"
            expect("connects", await library.connect(token: "good", page: "0123456789abcdef0123456789abcdef"), true)
            expect("typed token is cleared", library.draftToken, "")
            expect("earlier link sent", library.links.first?.needsSync, false)
            await library.eat([URL(string: "https://twitter.com/jack/status/20?s=1")!])
            expect("no duplicate", library.links.count, 1)
            await library.move(library.links[0].id, to: "AI")
            expect("move sent", library.links[0].needsSync, false)
            await library.eat([URL(string: "https://nowhere.invalid/post")!])
            expect("unreadable link asks", library.question?.url.host(), "nowhere.invalid")
            await library.remove(library.links[0])
            expect("removed", library.links.count, 1)
            await sectionSync(library, server: environment["DEWEY_NOTION_BASE"]!)
            await stubborn(library, server: environment["DEWEY_NOTION_BASE"]!)
            let reopened = Library(folder: folder)
            expect("survives restart", reopened.links, library.links)
        }
        if environment["DEWEY_DATA"] != nil { await wholeApp() }
        if let shots = environment["DEWEY_SHOTS"] { await pictures(to: URL(filePath: shots)) }
        print(failures == 0 ? "All checks passed" : "\(failures) failed")
    }

    /// Things that go wrong on this Mac.
    private static func safeKeeping() async {
        let files = FileManager.default, folder = files.temporaryDirectory.appending(path: "dewey-safe-\(UUID().uuidString)")
        let library = Library(folder: folder), url = URL(string: "https://nowhere.invalid/a")!
        await library.eat([url])
        library.stopAsking()
        library.feel(.idle)
        await library.eat([url])
        expect("giving an unsorted link again asks again", library.mood == .asking && library.fresh.count == 1 && library.links.count == 1, true)
        let file = folder.appending(path: "library.json")
        try? files.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        _ = Library(folder: folder).addSection("New")
        let kept = (try? files.contentsOfDirectory(atPath: folder.path))?.contains { $0.hasPrefix("library-unreadable") }
        expect("a locked library is set aside, not overwritten", kept, true)
        try? files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        await library.eat([URL(string: "https://nowhere.invalid/b")!], hint: "AI")
        expect("never says saved when the disk refuses", library.mood == .sad && library.trouble == "Couldn't save it", true)
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        await library.eat([URL(string: "https://nowhere.invalid/c")!], hint: "AI")
        expect("and saves once it can", Library(folder: folder).links.count, 3)
    }

    /// Links Notion refuses, rows already gone there, and pages that aren't pages.
    private static func stubborn(_ library: Library, server: String) async {
        for name in ["refused", "fine"] { await library.eat([URL(string: "https://nowhere.invalid/\(name)")!], hint: "AI") }
        expect("one refused link doesn't block the next", library.links.suffix(2).map(\.needsSync), [true, false])
        await library.eat([URL(string: "https://nowhere.invalid/gone")!], hint: "AI")
        await library.remove(library.links.last!)
        expect("a row gone from Notion can still be removed", library.has(URL(string: "https://nowhere.invalid/gone")!), false)
        await library.remove(library.links[library.links.count - 2])
        let clock = Date()
        let film = await LinkReader.read(URL(string: server + "/film")!)
        expect("a film isn't downloaded", film == nil && Date().timeIntervalSince(clock) < 2, true)
        expect("a normal page is read", await LinkReader.read(URL(string: server + "/page")!), "Hello")
        expect("an endless page still ends", await LinkReader.read(URL(string: server + "/endless")!), "Endless")
        expect("and quickly", Date().timeIntervalSince(clock) < 6, true)
    }

    /// The shortcut, with a clipboard of its own.
    private static func clipboard(_ app: AppDelegate) async {
        func check(_ name: String, _ passed: Bool) { expect(name, passed, true) }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        app.board = board
        func copy(_ text: String) { board.clearContents(); board.setString(text, forType: .string) }
        func has(_ name: String) -> Bool { app.library.has(URL(string: "https://nowhere.invalid/\(name)")!) }
        func done() async {
            for _ in 0..<100 where app.linkling.isEating { await wait(100) }
            await wait(3000)
        }
        app.eatClipboard(); await wait(1300)
        check("empty clipboard: asks for a link", app.linkling.words == "Copy a link first" && !app.linkling.isEating)
        copy("https://nowhere.invalid/one AI")
        app.eatClipboard()
        check("a new link is eaten at once", app.linkling.isEating)
        await done()
        check("and saved", has("one"))
        app.eatClipboard(); await wait(500)
        check("the old link isn't eaten again", !app.linkling.isEating)
        await wait(800)
        check("he says nothing new was copied", app.linkling.words == "Nothing new copied" && !app.linkling.isEating)
        app.eatClipboard(); await wait(300)
        copy("https://nowhere.invalid/two AI"); await wait(300)
        check("a copy that lands late is the one he eats", app.linkling.isEating && has("two"))
        app.eatClipboard(); app.eatClipboard(); await wait(1200)
        check("pressing again and again adds nothing", app.library.links.filter { $0.url.host() == "nowhere.invalid" }.count == 2)
        await done()
        // Some apps empty the clipboard a moment before they fill it.
        board.clearContents()
        app.eatClipboard(); await wait(200)
        board.setString("https://nowhere.invalid/three AI", forType: .string); await wait(300)
        check("a clipboard caught half way", app.linkling.isEating && has("three"))
        await done()
        copy("just words"); app.eatClipboard(); await wait(1300)
        check("words without a link", app.linkling.words == "Copy a link first" && !app.linkling.isEating)
        copy("https://nowhere.invalid/three AI"); app.eatClipboard()
        await done()
        check("copying a saved link again adds nothing", app.library.links.filter { $0.url.path() == "/three" }.count == 1)
        if let link = app.library.links.first(where: { $0.url.path() == "/three" }) { await app.library.remove(link) }
        app.eatClipboard(); await wait(300)
        check("a removed link can be eaten again", app.linkling.isEating && has("three"))
        await done()
        // Two results straight after each other: both are said.
        for name in ["one", "two"] {
            app.linkling.resetHome()
            await app.library.eat([URL(string: "https://nowhere.invalid/\(name)")!]); await wait(200)
            check("\(name): says it is already there", app.linkling.words == "Already in AI")
        }
    }

    /// Sections made, renamed or removed on either side. `/test` on the stand-in server plays the owner in Notion.
    private static func sectionSync(_ library: Library, server: String) async {
        func inNotion(_ change: [String: String]) async -> [String] {
            var request = URLRequest(url: URL(string: server + "/test")!)
            request.httpMethod = "POST"
            request.httpBody = try? JSONSerialization.data(withJSONObject: change)
            guard let data = try? await URLSession.shared.data(for: request).0 else { return [] }
            return (try? JSONDecoder().decode([String: [String]].self, from: data))?["names"] ?? []
        }
        let four = ["Design", "AI", "Recipes", "Fitness"]
        expect("starts with four", library.sections, four)
        expect("new section returns its name", library.addSection(" Travel "), "Travel")
        expect("same name isn't added twice", library.addSection("travel"), "Travel")
        try? await Task.sleep(for: .milliseconds(400))
        expect("made here, shows in Notion", await inNotion([:]), four + ["Travel"])
        _ = await inNotion(["add": "Music"])
        await library.sync(quietly: true)
        expect("made in Notion, shows here", library.sections, four + ["Travel", "Music"])
        await library.move(library.links[0].id, to: "Music")
        _ = await inNotion(["rename": "Music", "to": "Songs"])
        await library.sync(quietly: true)
        expect("renamed in Notion", library.sections.last, "Songs")
        expect("its links follow", library.links[0].section, "Songs")
        library.removeSection("Travel")
        await library.sync()
        expect("removed here stays removed", library.sections, four + ["Songs"])
        expect("and Notion keeps it", await inNotion([:]), four + ["Travel", "Songs"])
        library.addSection("Books")
        try? await Task.sleep(for: .milliseconds(400))
        expect("adding keeps every Notion section", await inNotion([:]), four + ["Travel", "Songs", "Books"])
        _ = await inNotion(["delete": "Books"])
        await library.sync(quietly: true)
        expect("deleted in Notion, gone here", library.sections, four + ["Songs"])
    }

    private static func pictures(to folder: URL) async {
        let data = FileManager.default.temporaryDirectory.appending(path: "dewey-shots-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        func link(_ url: String, _ title: String, _ section: String?) -> SavedLink { SavedLink(url: URL(string: url)!, title: title, section: section) }
        var saved = Library.Saved()
        saved.links = [
            link("https://x.com/a/status/1", "A field guide to variable fonts", "Design"),
            link("https://instagram.com/reel/2", "Ten minute hip mobility for desk days", "Fitness"),
            link("https://x.com/a/status/3", "What small models are surprisingly good at", "AI"),
            link("https://instagram.com/reel/4", "Garlic butter gnocchi in one pan, no draining needed", "Recipes"),
        ]
        func library(_ saved: Library.Saved) -> Library {
            try? JSONEncoder().encode(saved).write(to: data.appending(path: "library.json"))
            return Library(folder: data)
        }
        let full = library(saved)
        var asking = saved
        asking.links.append(link("https://instagram.com/p/5", "Weekend in Lisbon: the tiled streets nobody tells you about", nil))
        let question = library(asking)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            await shoot(PanelView(library: full), "home-\(name)", look, folder)
            await shoot(PanelView(library: question), "asking-\(name)", look, folder)
            await shoot(QuestionView(library: question, link: asking.links.last!, adding: true).frame(width: 352).foregroundStyle(Theme.text).font(Theme.font(14)), "adding-\(name)", look, folder)
            await shoot(PanelView(library: full, showsSettings: true), "settings-\(name)", look, folder)
        }
        await shoot(PanelView(library: library(Library.Saved())), "empty-light", .aqua, folder)
        let post = URL(string: "https://www.instagram.com/reel/DKq83hsRtuL")!
        await shoot(perched { $0.stage() }, "linkling-idle", .aqua, folder)
        await shoot(perched { $0.stage(dropping: true) }, "linkling-drop", .aqua, folder)
        await shoot(perched { $0.stage(words: "Saved to Read later") }, "linkling-saved", .aqua, folder)
        await shoot(perched { $0.stage(hovering: true) }, "linkling-hover", .aqua, folder)
        await shoot(perched { $0.stage(hidden: true) }, "linkling-hidden", .aqua, folder)
        await shoot(perched { $0.stage(hovering: true, hidden: true) }, "linkling-hidden-hover", .aqua, folder)
        for (i, since) in [0.06, 0.14, 0.26, 0.5].enumerated() { await shoot(perched { $0.stage(since: since) }, "linkling-drop-in-\(i)", .aqua, folder) }
        // The whole meal, frame by frame.
        let view = LinklingView(frame: CGRect(x: 0, y: 0, width: 1000, height: 560))
        guard let meal = view.stageMeal(post, area: view.frame.size, at: 0) else { return }
        let frames = folder.appending(path: "meal")
        try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let clock = Date()
        for frame in 0..<Int(meal.end * 30) {
            view.stageMeal(post, area: view.frame.size, at: Double(frame) / 30)
            write(view, frames.appending(path: String(format: "%03d.png", frame)))
        }
        print("frames drawn and saved in \(Date().timeIntervalSince(clock))s for \(meal.end)s of motion")
        guard let context = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3024, pixelsHigh: 1300, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        view.frame.size = CGSize(width: 1512, height: 650)
        context.size = view.frame.size
        view.stageMeal(post, area: view.frame.size, at: meal.caught + 0.2)
        let draw = Date()
        for _ in 0..<30 { view.cacheDisplay(in: view.bounds, to: context) }
        let cost = Date().timeIntervalSince(draw) / 30
        print(String(format: "%.1f ms to draw one full-screen frame", cost * 1000))
        expect("fast enough for 60 a second", cost < 0.012, true)
    }

    /// The real windows, start to finish, on a throwaway folder: `DEWEY_DATA=<folder> Linkling --check`.
    private static func wholeApp() async {
        func check(_ name: String, _ passed: Bool) { expect(name, passed, true) }
        NSApp.setActivationPolicy(.accessory)
        let part = ProcessInfo.processInfo.environment["DEWEY_PART"]
        // An older link that never got a section, as after a restart.
        var earlier = Library.Saved()
        earlier.links = [SavedLink(url: URL(string: "https://example.com/older")!, title: "Older", section: nil)]
        if let folder = ProcessInfo.processInfo.environment["DEWEY_DATA"] { try? JSONEncoder().encode(earlier).write(to: URL(filePath: folder).appending(path: "library.json")) }
        let app = AppDelegate()
        // All but invisible, so the checks don't flash on the owner's screen.
        app.stage.alphaValue = 0.01
        app.panel.alphaValue = 0.01
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        // The checks move their own pointer, so the owner's mouse can't change the result.
        var pointer = CGPoint(x: -9000, y: -9000), pressed = false
        app.linkling.pointerNow = { (pointer, pressed) }
        let home = app.stage.frame
        expect("shortcut", app.linkling.shortcutName, "⌥X")
        check("hangs under the notch", app.stage.isVisible && abs(home.midX - (app.stage.screen?.frame.midX ?? 0)) < 20)

        if part == "pointer" {
            await outOfTheWay(app, home) { pointer = $0; pressed = $1 }
            return app.stage.orderOut(nil)
        }
        try? await Task.sleep(for: .seconds(1))
        check("starting up doesn't open the panel", !app.panel.isVisible && app.library.question?.title == "Older")

        if part == "naming" {
            await naming(app)
            return app.stage.orderOut(nil)
        }

        if part == "clipboard" {
            await clipboard(app)
            return app.stage.orderOut(nil)
        }
        if part == "monitors" {
            await monitors(app, home)
            return app.stage.orderOut(nil)
        }

        func drop(_ link: String, _ words: String) async -> String? {
            app.linkling.onLinks([URL(string: link)!], words)
            check("chases", app.linkling.isEating && app.stage.frame.width > home.width)
            for _ in 0..<150 where app.linkling.isEating { try? await Task.sleep(for: .milliseconds(100)) }
            for _ in 0..<100 {
                if app.panel.isVisible || app.linkling.words?.hasPrefix("Saved") == true { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return app.linkling.words
        }
        let said = await drop("https://example.com/one", "AI")
        check("says where it went", said == "Saved to AI" && !app.panel.isVisible)
        check("saved", app.library.saved.links.last?.section == "AI")
        try? await Task.sleep(for: .seconds(3))
        check("back home", app.stage.frame == home && app.linkling.words == nil)

        _ = await drop("https://example.com/two", "")
        check("panel asks below him", app.panel.isVisible && app.library.question != nil && app.panel.frame.maxY <= app.stage.frame.minY && app.panel.frame.height > 150)
        app.linkling.onClick()
        check("click closes it", !app.panel.isVisible)
        app.linkling.onClick()
        check("click opens it", app.panel.isVisible)
        app.linkling.onClick()

        try? await Task.sleep(for: .seconds(3))
        app.linkling.onHide()
        check("hides", app.linkling.wantsHidden && !app.linkling.isOut)
        app.linkling.onHide()
        check("comes back", !app.linkling.wantsHidden && app.linkling.isOut)
        app.linkling.onHide()
        let hiddenSaid = await drop("https://example.com/three", "AI")
        check("still saves while hidden", hiddenSaid == "Saved to AI")
        try? await Task.sleep(for: .seconds(3))
        check("then hides again", !app.linkling.isOut && app.linkling.words == nil)
        app.linkling.onHide()
        if part != "flow" { await monitors(app, home) }
        app.stage.orderOut(nil)
    }

    /// The shortcut pressed with the pointer on each connected monitor.
    private static func monitors(_ app: AppDelegate, _ home: CGRect) async {
        func check(_ name: String, _ passed: Bool) { expect(name, passed, true) }
        for (i, screen) in NSScreen.screens.enumerated() {
            let name = screen.localizedName
            app.save([URL(string: "https://example.com/monitor\(i)")!], "AI", from: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            check("\(name): eats on that monitor", app.linkling.isEating && screen.frame.contains(app.stage.frame))
            for _ in 0..<100 where app.linkling.words?.hasPrefix("Saved") != true { try? await Task.sleep(for: .milliseconds(100)) }
            check("\(name): says it there", app.linkling.words == "Saved to AI" && screen.frame.contains(app.stage.frame))
            check("\(name): saves the right link", app.library.links.last?.url.absoluteString == "https://example.com/monitor\(i)")
            try? await Task.sleep(for: .seconds(3.4))
            check("\(name): back at the notch", app.stage.frame == home && app.linkling.isOut)
        }
        if let screen = NSScreen.screens.last, NSScreen.screens.count > 1 {
            app.save([URL(string: "https://example.com/unsure")!], "", from: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            for _ in 0..<100 where !app.panel.isVisible { try? await Task.sleep(for: .milliseconds(100)) }
            check("asks on the same monitor", app.panel.isVisible && screen.frame.contains(app.panel.frame) && app.panel.frame.maxY <= app.stage.frame.minY)
            app.linkling.onClick()
            try? await Task.sleep(for: .seconds(2))
            check("then goes home", app.stage.frame == home && app.linkling.isOut)
        }
    }

    /// Names a new section for a link and presses Return in the real text field.
    private static func naming(_ app: AppDelegate) async {
        func check(_ name: String, _ passed: Bool) { expect(name, passed, true) }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func field(_ view: NSView?) -> NSTextField? { (view as? NSTextField) ?? view?.subviews.lazy.compactMap { field($0) }.first }
        func asked(_ urls: [String]) async {
            app.save(urls.map { URL(string: $0)! }, "")
            for _ in 0..<150 where !app.panel.isVisible || app.library.fresh.count < urls.count { await wait(100) }
        }
        func enter(_ name: String) async -> Bool {
            guard let link = app.library.question else { return false }
            app.panel.contentView = NSHostingView(rootView: QuestionView(library: app.library, link: link, adding: true).frame(width: PanelView.width))
            await wait(300)
            guard let field = field(app.panel.contentView), app.panel.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView else { return false }
            editor.insertText(name, replacementRange: editor.selectedRange())
            await wait(100)
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            await wait(300)
            return true
        }
        await asked(["https://example.com/named"])
        check("asks about the link just saved", app.library.question?.url.absoluteString == "https://example.com/named")
        let typed = await enter("Travel")
        check("types a name and presses Return", typed)
        check("panel closes by itself", !app.panel.isVisible)
        check("saved in the new section", app.library.links.last?.section == "Travel" && app.library.sections.last == "Travel")
        check("he says so", app.linkling.words == "Saved to Travel")
        await wait(3000)
        check("and stays closed", !app.panel.isVisible)
        expect("while an older link still waits", app.library.question?.title, "Older")

        await asked(["https://example.com/pair1", "https://example.com/pair2"])
        guard let first = app.library.question else { return check("asks about both", false) }
        await app.library.answer(first.id, with: "AI")
        await wait(200)
        check("two at once: asks about the second", app.panel.isVisible && app.library.question?.url.absoluteString == "https://example.com/pair2")
        if let second = app.library.question { await app.library.answer(second.id, with: "AI") }
        await wait(200)
        check("then closes", !app.panel.isVisible)
        await wait(3000)
        app.library.feel(.sad)
        await wait(300)
        check("a Notion hiccup doesn't open it", !app.panel.isVisible && app.linkling.words == "Couldn't update Notion")
    }

    /// A real window on the right half of the screen, whose three buttons sit right under him.
    private static func outOfTheWay(_ app: AppDelegate, _ home: CGRect, move: (CGPoint, Bool) -> Void) async {
        func check(_ name: String, _ passed: Bool) { expect(name, passed, true) }
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        guard let screen = app.stage.screen else { return check("has a screen", false) }
        let area = screen.visibleFrame, him = app.linkling
        func clicked(_ p: CGPoint) -> Int { NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) }
        let away = CGPoint(x: area.midX, y: area.minY + 200), body = CGPoint(x: home.midX, y: home.midY)
        let notch = CGPoint(x: home.midX, y: home.maxY + 10)

        move(away, false); await wait(900)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        window.setFrame(CGRect(x: home.midX, y: area.minY, width: area.maxX - home.midX, height: area.height), display: true)
        window.orderFrontRegardless()
        await wait(300)
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }.map { b -> CGPoint in
            let r = window.convertToScreen(b.convert(b.bounds, to: nil)); return CGPoint(x: r.midX, y: r.midY)
        }
        check("the window's buttons are under him", buttons.count == 3 && buttons.allSatisfy { home.contains($0) })
        for hidden in [false, true] {
            let mode = hidden ? "hidden" : "hanging"
            if him.wantsHidden != hidden { him.onHide() }
            move(away, false); await wait(900)
            check("\(mode): \(hidden ? "tucked away" : "hangs over the window")", him.isOut == !hidden)
            check("\(mode): clicks reach all three buttons at once", buttons.allSatisfy { clicked($0) == window.windowNumber })
            for (i, p) in buttons.enumerated() {
                move(p, false); await wait(200)
                check("\(mode): button \(i + 1) is clear and clickable", !him.isOut && !him.isHovering && clicked(p) == window.windowNumber)
            }
            move(notch, false); await wait(100)
            move(buttons[0], false); await wait(200)
            check("\(mode): passing the notch doesn't call him", clicked(buttons[0]) == window.windowNumber)
            move(notch, false); await wait(600)
            check("\(mode): resting on the notch calls him", him.isHovering && him.isOut)
            move(CGPoint(x: home.midX, y: home.maxY - 12), false); await wait(300)
            check("\(mode): then he can be clicked", clicked(CGPoint(x: home.midX, y: home.maxY - 12)) == app.stage.windowNumber)
            move(away, false); await wait(1200)
            check("\(mode): and lets go after", clicked(body) == window.windowNumber && him.isOut == !hidden)
        }
        // Still tucked in here: resting on the antenna itself is enough, even over a window.
        let antenna = CGPoint(x: home.midX, y: home.maxY - 6)
        move(antenna, false); await wait(700)
        check("resting on the antenna brings him out", him.isOut && him.isHovering && clicked(antenna) == app.stage.windowNumber)
        move(away, false); await wait(400)
        check("moving away tucks him in", !him.isOut && him.wantsHidden && clicked(antenna) == window.windowNumber)
        move(antenna, false); await wait(700)
        him.onClick(); await wait(300)
        check("clicking him opens the panel", app.panel.isVisible && him.isOut)
        move(away, false); him.onClick(); await wait(400)
        check("closing it tucks him in", !app.panel.isVisible && !him.isOut)
        // Hide, pressed for real while he is called out over a window.
        him.onHide(); await wait(200)
        move(notch, false); await wait(600)
        let hide = CGPoint(x: home.midX - 48, y: home.maxY - 26)
        move(hide, false); await wait(300)
        if let press = NSEvent.mouseEvent(with: .leftMouseDown, location: app.stage.convertPoint(fromScreen: hide), modifierFlags: [], timestamp: 0, windowNumber: app.stage.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { him.mouseDown(with: press) }
        await wait(500)
        check("Hide tucks him in with the pointer still there", him.wantsHidden && !him.isOut)
        move(away, false); await wait(900)
        him.onHide()
        // A link dragged towards him.
        move(away, false); await wait(300)
        let board = NSPasteboard(name: .drag)
        board.clearContents(); board.setString("https://example.com/drag", forType: .string)
        move(body, true); await wait(300)
        check("a dragged link can be dropped on him", clicked(body) == app.stage.windowNumber && him.isOut)
        move(away, false); await wait(300)
        move(body, true); await wait(300)
        check("dragging a window past him isn't", clicked(body) == window.windowNumber)
        // Saving with the pointer right there.
        move(buttons[0], false); await wait(300)
        app.save([URL(string: "https://example.com/near")!], "AI", from: buttons[0])
        check("still eats with the pointer on the buttons", him.isEating)
        for _ in 0..<100 where him.isEating { await wait(100) }
        await wait(300)
        check("then clears the buttons again", !him.isOut && clicked(buttons[0]) == window.windowNumber)
        check("and saved it", app.library.links.last?.section == "AI" && app.library.links.last?.url.absoluteString == "https://example.com/near")
        move(away, false); await wait(3000)
        window.orderOut(nil)
        await wait(300)
        him.isCovered = { _ in false }
        let tip = CGPoint(x: home.midX, y: home.maxY - 6)
        move(body, false); await wait(300)
        check("desktop: pointing at him works as before", him.isHovering && him.isOut && clicked(body) == app.stage.windowNumber)
        him.onHide(); move(away, false); await wait(900)
        check("desktop: tucked in", !him.isOut && clicked(tip) != app.stage.windowNumber)
        let beside = CGPoint(x: home.midX + 40, y: home.midY)
        move(beside, false); await wait(400)
        check("desktop: the space beside his antenna is free", !him.isOut && clicked(beside) != app.stage.windowNumber)
        move(tip, false); await wait(300)
        check("desktop: hovering his antenna brings him out", him.isOut && him.isHovering && clicked(tip) == app.stage.windowNumber)
        move(body, false); await wait(1000)
        check("desktop: he stays while the pointer is on him", him.isOut && him.isHovering)
        move(away, false); await wait(400)
        check("desktop: then tucks in and stays in", !him.isOut)
        await wait(1500)
        check("desktop: doesn't come out by himself", !him.isOut)
        him.onHide()
        move(away, false)
    }

    private struct Held: NSViewRepresentable {
        var view: LinklingView
        func makeNSView(context: Context) -> LinklingView { view }
        func updateNSView(_ view: LinklingView, context: Context) {}
    }
    private static func perched(_ set: (LinklingView) -> Void) -> some View {
        let view = LinklingView(frame: CGRect(x: 0, y: 0, width: 340, height: 49))
        set(view)
        return Held(view: view).frame(width: 340, height: 49)
    }
    private static func shoot(_ view: some View, _ name: String, _ appearance: NSAppearance.Name, _ folder: URL) async {
        let host = NSHostingView(rootView: view.padding(16).background(Color(hex: appearance == .aqua ? 0xC9CDD2 : 0x4A4E54)))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        try? await Task.sleep(for: .milliseconds(500))
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        write(host, folder.appending(path: "\(name).png"))
    }

    private static func write(_ view: NSView, _ file: URL) {
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
    }
}
