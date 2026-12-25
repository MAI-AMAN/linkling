import ServiceManagement
import SwiftUI

struct PanelView: View {
    @ObservedObject var library: Library
    @State var showsSettings = false
    var save: ([URL], String) -> Void = { _, _ in }
    static let width: CGFloat = 368

    var body: some View {
        Group {
            if showsSettings { SettingsView(library: library) { showsSettings = false } }
            else { HomeView(library: library, save: save) { showsSettings = true } }
        }
        .padding(Theme.gap)
        .frame(width: Self.width)
        .background(Theme.panel, in: .rect(cornerRadius: Theme.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 0.5))
        .foregroundStyle(Theme.text)
        .font(Theme.font(14))
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct HomeView: View {
    @ObservedObject var library: Library
    var save: ([URL], String) -> Void
    var openSettings: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    private var input: (urls: [URL], words: String) { LinkText.parse(text) }
    private var results: [SavedLink] {
        library.find(input.urls.isEmpty ? text : "").filter { $0.section != nil }
    }

    var body: some View {
        VStack(spacing: Theme.gap) {
            composer
            if let link = library.question { QuestionView(library: library, link: link).id(link.id) }
            if !results.isEmpty { list } else if library.question == nil { empty }
            if let notice = library.notice {
                Text(notice).font(Theme.font(13)).foregroundStyle(Theme.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 2)
            }
        }
        .onAppear { focused = true }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(results) { LinkRow(library: library, link: $0) }
            }
            .padding(4)
        }
        .frame(height: min(CGFloat(results.count) * 38 + 8, 236))
        .scrollIndicators(.never)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))
    }

    private var empty: some View {
        Text(library.links.isEmpty ? "Drop a link on Linkling" : text.isEmpty ? "Reading…" : "Nothing found")
            .foregroundStyle(Theme.quiet)
            .frame(maxWidth: .infinity).frame(height: 84)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))
    }

    private var composer: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                TextField("", text: $text, prompt: Text("Paste a link or search").foregroundStyle(Theme.quiet))
                    .textFieldStyle(.plain).focused($focused).onSubmit(submit)
                if !input.urls.isEmpty {
                    Button(action: submit) { Icon(name: "arrow-up-bold", size: 14).foregroundStyle(Theme.onBrand).frame(width: 30, height: 30).background(Theme.brand, in: .rect(cornerRadius: 9, style: .continuous)) }
                        .buttonStyle(.plain).accessibilityLabel("Save link")
                }
            }
            .padding(.leading, 12).padding(.trailing, 5).frame(height: 40)
            .background(Theme.field, in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))
            IconButton(icon: "gear-six-fill", label: "Settings", action: openSettings)
                .overlay(alignment: .topTrailing) {
                    if !library.isConnected { Circle().fill(Theme.deep).frame(width: 7, height: 7).offset(x: -7, y: 7).allowsHitTesting(false) }
                }
                .help(library.isConnected ? "Settings" : "Connect Notion")
        }
    }

    private func submit() {
        let input = input
        guard !input.urls.isEmpty else { return }
        text = ""
        save(input.urls, input.words)
    }
}

struct QuestionView: View {
    @ObservedObject var library: Library
    var link: SavedLink
    @State var adding = false
    @State private var name = ""
    @FocusState private var focused: Bool

    private func add() {
        guard let section = library.addSection(name) else { adding = false; return }
        Task { await library.answer(link.id, with: section) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where does this go?").font(Theme.font(14, .semibold))
            Button { NSWorkspace.shared.open(link.url) } label: {
                Text(link.title).lineLimit(2).multilineTextAlignment(.leading).foregroundStyle(Theme.quiet)
            }
            .buttonStyle(.plain).help(link.url.absoluteString)
            FlowLayout(spacing: 6) {
                ForEach(library.sections, id: \.self) { section in
                    Chip(title: section, color: Theme.swatch(section, in: library.sections)) { Task { await library.answer(link.id, with: section) } }
                }
                if !adding { AddChip { adding = true } }
            }
            if adding {
                HStack(spacing: 6) {
                    TextField("", text: $name, prompt: Text("Name the section").foregroundStyle(Theme.quiet))
                        .textFieldStyle(.plain).focused($focused).onSubmit(add).onExitCommand { adding = false; name = "" }
                    Button(action: add) { Icon(name: "check-bold", size: 13).foregroundStyle(Theme.onBrand).frame(width: 28, height: 28).background(Theme.brand, in: .rect(cornerRadius: 8, style: .continuous)) }
                        .buttonStyle(.plain).accessibilityLabel("Add section and save here")
                }
                .padding(.leading, 10).padding(.trailing, 4).frame(height: 36)
                .background(Theme.hover, in: .rect(cornerRadius: 10, style: .continuous))
                .onAppear { focused = true }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))
    }
}

private struct LinkRow: View {
    @ObservedObject var library: Library
    var link: SavedLink
    @State private var hovering = false
    @State private var confirming = false

    var body: some View {
        Button { NSWorkspace.shared.open(link.url) } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Theme.swatch(link.section ?? "", in: library.sections)).frame(width: 9, height: 13)
                Text(link.title).lineLimit(1)
                Spacer(minLength: 0)
                if hovering { Icon(name: "arrow-up-right-bold", size: 12).foregroundStyle(Theme.quiet) }
                else { Text(link.section ?? "").font(Theme.font(13)).foregroundStyle(Theme.quiet).lineLimit(1).fixedSize() }
            }
            .padding(.horizontal, 10).frame(height: 38).contentShape(.rect)
            .background(hovering ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.innerRadius - 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(link.title)
        .contextMenu {
            Menu("Move to") {
                ForEach(library.sections.filter { $0 != link.section }, id: \.self) { section in
                    Button(section) { Task { await library.move(link.id, to: section) } }
                }
            }
            Button("Copy link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(link.url.absoluteString, forType: .string) }
            Button("Remove…", role: .destructive) { confirming = true }
        }
        .confirmationDialog("Remove this link?", isPresented: $confirming) {
            Button("Remove", role: .destructive) { Task { await library.remove(link) } }
        } message: { Text(link.notionPageID == nil ? "It will be deleted from Linkling." : "It will be deleted from Linkling and moved to Notion's trash.") }
    }
}

struct SettingsView: View {
    @ObservedObject var library: Library
    var back: () -> Void
    @State private var newSection = ""
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(spacing: Theme.gap) {
            HStack(spacing: 2) {
                IconButton(icon: "caret-left-bold", label: "Back", size: 32, action: back)
                Text("Settings").font(Theme.font(14, .semibold))
                Spacer()
            }
            notion
            sections
            Toggle(isOn: Binding(get: { opensAtLogin }, set: setLogin)) { Text("Open at login").frame(maxWidth: .infinity, alignment: .leading) }
                .toggleStyle(.switch).controlSize(.small).tint(Theme.deep)
                .card()
            if let notice = library.notice {
                Text(notice).font(Theme.font(13)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder private var notion: some View {
        if library.isConnected {
            HStack(spacing: 6) {
                Text("Notion").font(Theme.font(14, .semibold))
                Icon(name: "check-bold", size: 13).foregroundStyle(Theme.deep)
                Spacer()
                PlainButton(title: "Disconnect") { library.disconnect() }
                if let url = library.saved.notion?.url { PlainButton(title: "Open") { NSWorkspace.shared.open(url) } }
            }
            .card(vertical: 8)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Notion").font(Theme.font(14, .semibold))
                    Spacer()
                    PlainButton(title: "Get a token") { NSWorkspace.shared.open(URL(string: "https://app.notion.com/developers/connections")!) }
                }
                field { SecureField("", text: $library.draftToken, prompt: Text("Token").foregroundStyle(Theme.quiet)) }
                field { TextField("", text: $library.draftPage, prompt: Text("Link to a Notion page").foregroundStyle(Theme.quiet)).onSubmit(connect) }
                Button(action: connect) {
                    Text(library.connecting ? "Connecting…" : "Connect").font(Theme.font(14, .semibold)).foregroundStyle(canConnect ? Theme.onBrand : Theme.quiet)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(canConnect ? Theme.brand : Theme.field, in: .rect(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain).disabled(!canConnect)
            }
            .card()
        }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sections").font(Theme.font(14, .semibold))
            FlowLayout(spacing: 6) {
                ForEach(library.sections, id: \.self) { section in
                    Chip(title: section, color: Theme.swatch(section, in: library.sections), icon: "x-bold") { library.removeSection(section) }
                        .accessibilityLabel("Remove \(section)")
                }
            }
            field {
                TextField("", text: $newSection, prompt: Text("Add a section").foregroundStyle(Theme.quiet)).onSubmit { library.addSection(newSection); newSection = "" }
            }
        }
        .card()
    }

    private var canConnect: Bool { !library.draftToken.isEmpty && !library.draftPage.isEmpty && !library.connecting }

    private func connect() {
        guard canConnect else { return }
        Task { if await library.connect(token: library.draftToken, page: library.draftPage) { library.draftToken = ""; library.draftPage = "" } }
    }

    private func setLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        catch { library.notice = "macOS didn't allow that. Move Linkling to Applications and try again." }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func field(@ViewBuilder _ content: () -> some View) -> some View {
        content().textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 36).background(Theme.hover, in: .rect(cornerRadius: 10, style: .continuous))
    }
}

// MARK: Shared controls

private extension View {
    func card(vertical: CGFloat = 12) -> some View {
        padding(.horizontal, 12).padding(.vertical, vertical).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.innerRadius, style: .continuous))
    }
}

private struct IconButton: View {
    var icon: String, label: String
    var size: CGFloat = 40
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Icon(name: icon, size: size > 36 ? 18 : 14).foregroundStyle(Theme.quiet).frame(width: size, height: size)
                .background(hovering ? Theme.field : .clear, in: .rect(cornerRadius: size > 36 ? Theme.innerRadius : 10, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.accessibilityLabel(label)
    }
}

private struct PlainButton: View {
    var title: String
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.font(13, .medium)).padding(.horizontal, 10).frame(height: 28)
                .background(hovering ? Theme.field : Theme.hover, in: .rect(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
    }
}

private struct Chip: View {
    var title: String, color: Color
    var icon: String?
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color).frame(width: 8, height: 12)
                Text(title).font(Theme.font(13, .medium)).lineLimit(1)
                if let icon { Icon(name: icon, size: 9).foregroundStyle(Theme.quiet) }
            }
            .padding(.horizontal, 8).frame(height: 30)
            .background(hovering ? Theme.field : Theme.hover, in: .rect(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
    }
}

private struct AddChip: View {
    var action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Icon(name: "plus-bold", size: 12).frame(width: 34, height: 30)
                .background(hovering ? Theme.field : Theme.hover, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.help("Add a section").accessibilityLabel("Add a section")
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: place(subviews, width: width).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
    private func place(_ views: Subviews, width: CGFloat) -> (points: [CGPoint], height: CGFloat) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (points, y + row)
    }
}
