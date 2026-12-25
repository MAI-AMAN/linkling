import AppKit
import SwiftUI

enum Theme {
    /// Linkling's mint, for fills. `deep` is its darker partner, readable on light surfaces.
    static let brand = Color(hex: 0x69E8B8)
    static let deep = Color(hex: 0x269178)
    static let onBrand = Color(hex: 0x11171B)
    static let panel = adaptive(0xF4F4F4, 0x1F1F1F)
    static let surface = adaptive(0xFFFFFF, 0x2A2A2A)
    static let hover = adaptive(0xF1F1F1, 0x353535)
    static let field = adaptive(0xEAEAEA, 0x303030)
    static let text = adaptive(0x171717, 0xF2F2F2)
    static let quiet = adaptive(0x6B6B6B, 0xA3A3A3)
    static let edge = adaptive(0xDCDCDC, 0x3A3A3A)

    static let panelRadius: CGFloat = 22
    static let gap: CGFloat = 8
    static let innerRadius = panelRadius - gap

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Figtree", size: size).weight(weight) }

    private static let swatches: [UInt32] = [0x4C6FFF, 0x12A594, 0xF5A524, 0xE5487A, 0x8A8A8A, 0x8E6CEF, 0x3FA34D, 0xC8643C]
    static func swatch(_ section: String, in sections: [String]) -> Color {
        Color(hex: swatches[(sections.firstIndex(of: section) ?? 4) % swatches.count])
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(Color(hex: dark)) : NSColor(Color(hex: light)) })
    }

    static var resources: URL {
        let bundled = Bundle.main.bundleURL.appending(path: "Contents/Resources")
        return FileManager.default.fileExists(atPath: bundled.appending(path: "Figtree.ttf").path) ? bundled : URL(filePath: "Resources")
    }
    static func registerFont() { CTFontManagerRegisterFontsForURL(resources.appending(path: "Figtree.ttf") as CFURL, .process, nil) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Phosphor icons, tinted by the current foreground colour.
struct Icon: View {
    var name: String
    var size: CGFloat = 16
    var body: some View {
        if let image = NSImage(contentsOf: Theme.resources.appending(path: "\(name).svg")) {
            Image(nsImage: image.asTemplate).resizable().frame(width: size, height: size)
        }
    }
}

private extension NSImage {
    var asTemplate: NSImage { isTemplate = true; return self }
}
