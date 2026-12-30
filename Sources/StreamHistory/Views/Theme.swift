import SwiftUI
import UIKit

extension Color {
    init(_ rgb: RGB) { self.init(red: rgb.r, green: rgb.g, blue: rgb.b) }

    var rgb: RGB {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGB(r: Double(r), g: Double(g), b: Double(b))
    }
}

/// The picked theme, or the colours picked by hand. Saved on this phone.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var name: String = UserDefaults.standard.string(forKey: "theme") ?? "Lime" {
        didSet { UserDefaults.standard.set(name, forKey: "theme") }
    }
    /// Colours picked by hand, starting from a theme. Nil uses the theme as it is.
    var custom: ThemeColors? = ThemeStore.loadCustom() {
        didSet {
            if let custom, let data = try? JSONEncoder().encode(custom) {
                UserDefaults.standard.set(data, forKey: "customTheme")
            } else {
                UserDefaults.standard.removeObject(forKey: "customTheme")
            }
        }
    }

    var colors: ThemeColors { custom ?? ThemeColors.preset(name) }

    func pick(_ preset: String) {
        name = preset
        custom = nil
    }

    private static func loadCustom() -> ThemeColors? {
        guard let data = UserDefaults.standard.data(forKey: "customTheme") else { return nil }
        return try? JSONDecoder().decode(ThemeColors.self, from: data)
    }
}

/// The current theme's colours. Reading one in a view redraws it when the theme changes.
@MainActor
enum Theme {
    static var colors: ThemeColors { ThemeStore.shared.colors }
    static var bg: Color { Color(colors.bgRGB) }
    static var surface: Color { Color(colors.surfaceRGB) }
    static var row: Color { Color(colors.row) }
    static var line: Color { Color(colors.line) }
    static var text: Color { Color(colors.text) }
    static var muted: Color { Color(colors.muted) }
    static var accent: Color { Color(colors.accentRGB) }
    static var onAccent: Color { Color(colors.onAccent) }
    static var accent2: Color { Color(colors.accent2RGB) }
    static var onAccent2: Color { Color(colors.onAccent2) }
    static var scheme: ColorScheme { colors.isLight ? .light : .dark }
    static func heat(_ level: Int) -> Color { Color(colors.heat(level)) }
    static func heatInk(_ level: Int) -> Color { Color(colors.heatInk(level)) }
}

extension Font {
    /// Compact Helvetica Neue that still grows with the phone's text size.
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Helvetica Neue", size: size, relativeTo: size >= 22 ? .title2 : size >= 17 ? .headline : size >= 15 ? .body : size >= 13 ? .subheadline : .caption).weight(weight)
    }
}

extension View {
    /// A screen's background and bars in the theme.
    @MainActor
    func themedScreen() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    /// A card: the theme's card colour, 8 point corners and a soft shadow, no border.
    @MainActor
    func card(padding: CGFloat = 12, shadow: Bool = true) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.surface))
            .shadow(color: .black.opacity(shadow ? 0.3 : 0), radius: 8, y: 8)
    }

    /// A section title: bold and compact.
    @MainActor
    func sectionTitle() -> some View {
        font(.app(22, .bold)).foregroundStyle(Theme.text)
    }
}

/// An outlined pill with an uppercase label, like SPOTIFY.
struct PillButtonStyle: ButtonStyle {
    var onArt = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(12, .bold))
            .tracking(1.4)
            .textCase(.uppercase)
            .lineLimit(1)
            .foregroundStyle(onArt ? Color.white : Theme.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(Capsule().strokeBorder(onArt ? Color.white.opacity(0.6) : Theme.muted, lineWidth: 1))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A filled pill, for chips: the accent when on, the card colour when off.
struct ChipStyle: ButtonStyle {
    var on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(14, on ? .bold : .regular))
            .lineLimit(1)
            .foregroundStyle(on ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(Capsule().fill(on ? Theme.accent : Theme.surface))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The round play button, filled with the accent.
struct PlayCircle: View {
    var size: CGFloat = 56
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .offset(x: size * 0.03)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.accent))
                .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Settings › Theme: the 20 themes, and colours of your own.
struct ThemeView: View {
    @Bindable private var themes = ThemeStore.shared

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ThemeColors.presets, id: \.name) { preset in
                        Button {
                            themes.pick(preset.name)
                        } label: {
                            ThemeSwatch(name: preset.name, colors: preset.colors,
                                        selected: themes.custom == nil && themes.name == preset.name)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(themes.custom == nil && themes.name == preset.name ? .isSelected : [])
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Your own colors").sectionTitle()
                    Toggle("Use my own colors", isOn: Binding(
                        get: { themes.custom != nil },
                        set: { themes.custom = $0 ? ThemeColors.preset(themes.name) : nil }))
                        .font(.app(16))
                        .tint(Theme.accent)
                    if themes.custom != nil {
                        VStack(spacing: 4) {
                            colorRow("Background", \.bg)
                            colorRow("Cards", \.surface)
                            colorRow("Accent", \.accent)
                            colorRow("Accent 2", \.accent2)
                        }
                        .card(padding: 12, shadow: false)
                        Button("Start again from \(themes.name)") { themes.custom = ThemeColors.preset(themes.name) }
                            .buttonStyle(PillButtonStyle())
                    }
                    Text("Starts from the theme you picked. Text and grey labels pick light or dark by themselves, so they stay readable on any colors.")
                        .font(.app(14))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
        }
        .themedScreen()
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func colorRow(_ label: String, _ key: WritableKeyPath<ThemeColors, String>) -> some View {
        ColorPicker(selection: Binding(
            get: { Color(RGB(hex: themes.colors[keyPath: key])) },
            set: { new in
                var c = themes.custom ?? ThemeColors.preset(themes.name)
                c[keyPath: key] = new.rgb.hex
                themes.custom = c
            }), supportsOpacity: false) {
            Text(label).font(.app(16)).foregroundStyle(Theme.text)
        }
        .frame(minHeight: 44)
    }
}

/// A small picture of a theme: its background, a card, and the two accents.
struct ThemeSwatch: View {
    let name: String
    let colors: ThemeColors
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(Color(colors.accentRGB)).frame(width: 56, height: 14)
                RoundedRectangle(cornerRadius: 4).fill(Color(colors.surfaceRGB)).frame(height: 22)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color(colors.muted)).frame(width: 40, height: 5).padding(.leading, 8)
                    }
                HStack(spacing: 6) {
                    Circle().fill(Color(colors.accentRGB)).frame(width: 14, height: 14)
                    Circle().fill(Color(colors.accent2RGB)).frame(width: 14, height: 14)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(colors.bgRGB)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.accent : Theme.line, lineWidth: selected ? 3 : 1))
            HStack(spacing: 4) {
                Text(name).font(.app(14, selected ? .bold : .regular)).foregroundStyle(Theme.text)
                if selected { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.accent) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) theme")
    }
}
