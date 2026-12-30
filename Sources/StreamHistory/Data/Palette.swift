import Foundation

/// A colour as red, green and blue from 0 to 1.
struct RGB: Equatable, Sendable {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
    }

    /// "#1A2B3C" or "1A2B3C". Anything else is mid grey.
    init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let n = UInt32(digits, radix: 16) else {
            self.init(r: 0.5, g: 0.5, b: 0.5)
            return
        }
        self.init(r: Double((n >> 16) & 0xFF) / 255, g: Double((n >> 8) & 0xFF) / 255, b: Double(n & 0xFF) / 255)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast, 1 to 21.
    func contrast(_ other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `t` of the way to `other`.
    func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }
}

/// The four colours a theme is made of. Text, greys and borders are worked out from
/// them, so every theme, and any colours picked by hand, stay readable.
struct ThemeColors: Codable, Equatable, Sendable {
    var bg: String
    var surface: String
    var accent: String
    var accent2: String

    static let light = RGB(hex: "#F5F5F7")
    static let dark = RGB(hex: "#141418")

    var bgRGB: RGB { RGB(hex: bg) }
    var surfaceRGB: RGB { RGB(hex: surface) }
    var accentRGB: RGB { RGB(hex: accent) }
    var accent2RGB: RGB { RGB(hex: accent2) }

    /// A light background gets dark text and light system controls.
    var isLight: Bool { bgRGB.luminance > 0.35 }

    /// Main text: whichever of near-white or near-black reads better on both backgrounds.
    var text: RGB {
        let lightWorst = min(Self.light.contrast(bgRGB), Self.light.contrast(surfaceRGB))
        let darkWorst = min(Self.dark.contrast(bgRGB), Self.dark.contrast(surfaceRGB))
        return lightWorst >= darkWorst ? Self.light : Self.dark
    }

    /// Rows and sunken areas, between the background and the cards.
    var row: RGB { bgRGB.mix(surfaceRGB, 0.5) }

    /// Thin bars and empty chart cells.
    var line: RGB { surfaceRGB.mix(text, 0.14) }

    /// Secondary text: as soft as it can be while still 4.5:1 on every background.
    var muted: RGB {
        let backs = [bgRGB, surfaceRGB, row]
        var t = 0.45
        while t > 0 {
            let candidate = text.mix(surfaceRGB, t)
            if backs.allSatisfy({ candidate.contrast($0) >= 4.6 }) { return candidate }
            t -= 0.03
        }
        return text
    }

    /// Text and icons on an accent fill.
    var onAccent: RGB { Self.ink(on: accentRGB) }
    var onAccent2: RGB { Self.ink(on: accent2RGB) }

    static func ink(on fill: RGB) -> RGB {
        let black = RGB(hex: "#000000"), white = RGB(hex: "#FFFFFF")
        return black.contrast(fill) >= white.contrast(fill) ? black : white
    }

    /// Heat map shades, 0 (none) to 4 (most): from the row colour up to the accent.
    func heat(_ level: Int) -> RGB {
        level <= 0 ? row : surfaceRGB.mix(accentRGB, Double(min(level, 4)) / 4)
    }

    /// Text on a heat map cell.
    func heatInk(_ level: Int) -> RGB {
        let cell = heat(level)
        return text.contrast(cell) >= bgRGB.contrast(cell) ? text : bgRGB
    }

    static let presets: [(name: String, colors: ThemeColors)] = [
        ("Lime", ThemeColors(bg: "#0B0B0F", surface: "#17171D", accent: "#D4FF3A", accent2: "#FF7A59")),
        ("Ultraviolet", ThemeColors(bg: "#0E0A1A", surface: "#1A1430", accent: "#B79CFF", accent2: "#4BF0C0")),
        ("Ink", ThemeColors(bg: "#12122A", surface: "#1D1D3D", accent: "#8C8CFF", accent2: "#F0B3FF")),
        ("Mono", ThemeColors(bg: "#000000", surface: "#111111", accent: "#FFFFFF", accent2: "#8F8F8F")),
        ("Ember", ThemeColors(bg: "#170D09", surface: "#261611", accent: "#FF8A3D", accent2: "#FFD27A")),
        ("Ocean", ThemeColors(bg: "#07131C", surface: "#10222F", accent: "#3EC6FF", accent2: "#7CF2D0")),
        ("Rose", ThemeColors(bg: "#1A0F14", surface: "#2A1820", accent: "#FF8FB1", accent2: "#FFC86B")),
        ("Olive", ThemeColors(bg: "#D6CCB4", surface: "#C8BD9F", accent: "#2F4A2A", accent2: "#9E4524")),
        ("Paper", ThemeColors(bg: "#F6F3EC", surface: "#FFFFFF", accent: "#1F4FD8", accent2: "#C2410C")),
        ("Bloom", ThemeColors(bg: "#0B0A1F", surface: "#14112E", accent: "#3EE6FF", accent2: "#FF4FC4")),
        ("Midnight", ThemeColors(bg: "#060A18", surface: "#0A1024", accent: "#5AA8FF", accent2: "#8F7BFF")),
        ("Sunset", ThemeColors(bg: "#160A10", surface: "#22101A", accent: "#FFB347", accent2: "#FF5E78")),
        ("Forest", ThemeColors(bg: "#0A140F", surface: "#12201A", accent: "#A8C66C", accent2: "#E0B85A")),
        ("Neon", ThemeColors(bg: "#050507", surface: "#0B0B10", accent: "#2EA8FF", accent2: "#FF2EC4")),
        ("Vapor", ThemeColors(bg: "#160C22", surface: "#241634", accent: "#FF8AD8", accent2: "#7FF5D7")),
        ("Ice", ThemeColors(bg: "#111820", surface: "#1C2530", accent: "#9FDBFF", accent2: "#E8F4FF")),
        ("Grape", ThemeColors(bg: "#12081A", surface: "#1E1024", accent: "#B47CFF", accent2: "#FF7EB6")),
        ("Gold", ThemeColors(bg: "#0A0908", surface: "#121110", accent: "#E8C15A", accent2: "#C8955A")),
        ("Pastel", ThemeColors(bg: "#1C1F28", surface: "#2A2E3A", accent: "#FFC2A8", accent2: "#A8E6CF")),
        ("Lo-fi", ThemeColors(bg: "#1A1410", surface: "#2A211C", accent: "#D9C3A0", accent2: "#5FA8A0")),
    ]

    static func preset(_ name: String) -> ThemeColors {
        presets.first { $0.name == name }?.colors ?? presets[0].colors
    }
}
