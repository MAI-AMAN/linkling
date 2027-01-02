import AppKit
import Combine
import SwiftUI

final class FloatingPanel: NSPanel {
    var onEscape: (() -> Void)?
    var localKey: ((NSEvent) -> Bool)?
    private let takesKeyboard: Bool

    init(size: CGSize, takesKeyboard: Bool) {
        self.takesKeyboard = takesKeyboard
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
    override var canBecomeKey: Bool { takesKeyboard }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, localKey?(event) == true { return }
        super.sendEvent(event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let library = Library(folder: ProcessInfo.processInfo.environment["DEWEY_DATA"].map { URL(filePath: $0) })
    private let key = SummonKey()
    let linkling = LinklingView(frame: CGRect(x: 0, y: 0, width: 138, height: 49))
    let stage = FloatingPanel(size: CGSize(width: 138, height: 49), takesKeyboard: false)
    let panel = FloatingPanel(size: CGSize(width: PanelView.width, height: 200), takesKeyboard: true)
    private var status: NSStatusItem?
    private var watchers: Set<AnyCancellable> = []
    private var clickMonitor: Any?
    private var sizeTimer: Timer?
    /// What to do once he is back at the notch.
    private var pendingWords: String?
    private var needsOwner = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = editMenu()
        stage.title = "Linkling"
        stage.acceptsMouseMovedEvents = true
        stage.ignoresMouseEvents = true
        stage.contentView = linkling
        linkling.onClick = { [weak self] in self?.togglePanel() }
        linkling.onHide = { [weak self] in self?.toggleHidden() }
        linkling.wantsHidden = ProcessInfo.processInfo.environment["DEWEY_DATA"] == nil && UserDefaults.standard.object(forKey: "hidden") as? Bool ?? true
        linkling.onLinks = { [weak self] urls, words in self?.save(urls, words) }
        linkling.onFinished = { [weak self] in self?.settle() }
        library.onAnswered = { [weak self] in if self?.library.fresh.isEmpty == true { self?.closePanel() } }
        panel.onEscape = { [weak self] in self?.closePanel() }

        key.trigger = { [weak self] in self?.eatClipboard() }
        key.install()
        panel.localKey = { [weak self] in self?.key.handleLocal($0) ?? false }
        linkling.shortcutName = key.name
        makeStatusItem()
        linkling.dock()
        stage.orderFrontRegardless()

        library.$mood.sink { [weak self] _ in DispatchQueue.main.async { self?.moodChanged() } }.store(in: &watchers)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.closePanel() } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.linkling.resetHome(); self?.settle() }
        }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in await self?.library.sync(quietly: true) } }
        Task { await library.sync(quietly: true) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel(takeFocus: true)
        return false
    }

    // MARK: Saving

    /// Saves every link and plays the chase for the first one.
    func save(_ urls: [URL], _ words: String, from cursor: CGPoint? = nil) {
        closePanel()
        if let first = urls.first { linkling.bite(first, at: cursor) }
        Task { await library.eat(urls, hint: words) }
    }

    /// The checks use their own, so the owner's clipboard is never touched.
    var board = NSPasteboard.general
    /// Which copy he ate last. Eating it again would mean the owner's new copy hasn't arrived, or never will.
    private var eaten: Int?
    private var waiting: Task<Void, Never>?

    func eatClipboard() {
        waiting?.cancel()
        var seen = copied()
        if eat(seen) { return }
        // A copy can land just after the shortcut, above all one coming from the phone.
        waiting = Task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                let now = copied()
                guard now != seen else { continue }
                seen = now
                if eat(now) { return }
            }
            // Said where the owner is looking.
            linkling.visit(NSEvent.mouseLocation)
            linkling.say(seen.count == eaten ? "Nothing new copied" : "Copy a link first")
        }
    }

    private struct Copied: Equatable { var count: Int, texts: [String] }
    private func copied() -> Copied { Copied(count: board.changeCount, texts: [.URL, .string].compactMap { board.string(forType: $0) }) }

    /// False when there is no link, or only the one he already ate and still has.
    private func eat(_ copy: Copied) -> Bool {
        guard let found = copy.texts.lazy.map(LinkText.parse).first(where: { !$0.urls.isEmpty }),
              copy.count != eaten || !found.urls.allSatisfy(library.has) else { return false }
        eaten = copy.count
        // Copied text can be a whole page. Only a short note next to the link is a section hint.
        save(found.urls, found.words.count <= 40 ? found.words : "", from: NSEvent.mouseLocation)
        return true
    }

    private func moodChanged() {
        switch library.mood {
        case .happy where !panel.isVisible: if let notice = library.notice { pendingWords = notice; library.notice = nil }
        case .asking: needsOwner = true
        // The reason stays in the panel for when the owner opens it. A hiccup must not open it by itself.
        case .sad where !panel.isVisible: pendingWords = library.trouble
        default: break
        }
        settle()
    }

    /// Results wait until he has finished eating.
    private func settle() {
        guard !linkling.isEating else { return }
        if let words = pendingWords { linkling.say(words); pendingWords = nil }
        if needsOwner { needsOwner = false; openPanel(takeFocus: false) }
    }

    // MARK: Panel

    private func togglePanel() { if panel.isVisible { closePanel() } else { openPanel(takeFocus: true) } }

    private func openPanel(takeFocus: Bool, settings: Bool = false) {
        if !panel.isVisible || settings {
            let view = PanelView(library: library, showsSettings: settings) { [weak self] urls, words in self?.save(urls, words) }
            panel.contentView = NSHostingView(rootView: view)
            // Sections made in Notion show up as soon as he is opened.
            Task { await library.sync(quietly: true) }
            panel.hasShadow = true
            // The panel's height follows its content, which also changes while typing.
            sizeTimer?.invalidate()
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.placePanel() } }
            RunLoop.main.add(timer, forMode: .common)
            sizeTimer = timer
        }
        linkling.isAttentive = true
        placePanel()
        if takeFocus { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }

    private func closePanel() {
        guard panel.isVisible, panel.attachedSheet == nil, !library.connecting else { return }
        sizeTimer?.invalidate()
        panel.orderOut(nil)
        linkling.isAttentive = false
        library.notice = nil
        library.stopAsking()
    }

    private func placePanel() {
        guard !linkling.isEating, let content = panel.contentView, let screen = stage.screen?.visibleFrame else { return }
        let size = CGSize(width: PanelView.width, height: content.fittingSize.height)
        let x = min(max(stage.frame.midX - size.width / 2, screen.minX + 12), screen.maxX - size.width - 12)
        let frame = CGRect(x: x, y: stage.frame.minY - 2 - size.height, width: size.width, height: size.height).integral
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: Menu bar

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "link.circle.fill", accessibilityDescription: "Linkling")
        image?.isTemplate = true
        item.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        linkling.menu = menu
        status = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector) { menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self }
        add("Save copied link    \(key.name)", #selector(saveCopied))
        add("My links", #selector(openLinks))
        if library.saved.notion?.url != nil { add("Open Notion", #selector(openNotion)) }
        add("Settings…", #selector(openSettings))
        menu.addItem(.separator())
        add(linkling.wantsHidden ? "Keep Linkling out" : "Hide Linkling", #selector(toggleHidden))
        menu.addItem(withTitle: "Quit Linkling", action: #selector(NSApplication.terminate), keyEquivalent: "")
    }
    @objc private func saveCopied() { eatClipboard() }
    @objc private func openLinks() { openPanel(takeFocus: true) }
    @objc private func openSettings() { openPanel(takeFocus: true, settings: true) }
    @objc private func openNotion() { if let url = library.saved.notion?.url { NSWorkspace.shared.open(url) } }
    @objc private func toggleHidden() {
        if !linkling.wantsHidden { closePanel() }
        linkling.wantsHidden.toggle()
        // Test runs must not change the owner's setting.
        if ProcessInfo.processInfo.environment["DEWEY_DATA"] == nil { UserDefaults.standard.set(linkling.wantsHidden, forKey: "hidden") }
    }

    /// Without an Edit menu, Command-V does nothing in the text fields.
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(item)
        return main
    }
}
