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

    /// Themes you saved, newest last.
    var saved: [SavedTheme] = ThemeStore.loadSaved() {
        didSet {
            if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: "savedThemes") }
        }
    }
    /// The saved theme in use (and being edited), if any.
    var savedName: String? = UserDefaults.standard.string(forKey: "savedThemeName") {
        didSet { UserDefaults.standard.set(savedName, forKey: "savedThemeName") }
    }

    var colors: ThemeColors { custom ?? ThemeColors.preset(name) }

    /// What Settings shows next to Theme.
    var label: String {
        if let savedName { return savedName }
        return custom == nil ? name : "Your own colors"
    }

    /// The saved theme in use has colour changes that aren't saved yet.
    var hasUnsavedChanges: Bool {
        guard let savedName, let theme = saved.first(where: { $0.name == savedName }) else { return false }
        return theme.colors != colors
    }

    func pick(_ preset: String) {
        name = preset
        custom = nil
        savedName = nil
    }

    func use(_ theme: SavedTheme) {
        custom = theme.colors
        savedName = theme.name
    }

    /// Saves the current colours under a new name. A name already taken gets a number.
    func saveAs(_ requested: String) {
        let base = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = base.isEmpty ? "My theme" : base
        var final = wanted
        var n = 2
        while saved.contains(where: { $0.name == final }) {
            final = "\(wanted) \(n)"
            n += 1
        }
        saved.append(SavedTheme(name: final, colors: colors))
        use(saved[saved.count - 1])
    }

    /// Saves the colour changes over the saved theme in use.
    func update() {
        guard let savedName, let i = saved.firstIndex(where: { $0.name == savedName }) else { return }
        saved[i].colors = colors
    }

    func rename(_ theme: SavedTheme, to requested: String) {
        let new = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, new != theme.name, !saved.contains(where: { $0.name == new }),
              let i = saved.firstIndex(where: { $0.name == theme.name }) else { return }
        saved[i].name = new
        if savedName == theme.name { savedName = new }
    }

    func delete(_ theme: SavedTheme) {
        saved.removeAll { $0.name == theme.name }
        if savedName == theme.name { savedName = nil }
    }

    private static func loadSaved() -> [SavedTheme] {
        guard let data = UserDefaults.standard.data(forKey: "savedThemes") else { return [] }
        return (try? JSONDecoder().decode([SavedTheme].self, from: data)) ?? []
    }

    private static func loadCustom() -> ThemeColors? {
        guard let data = UserDefaults.standard.data(forKey: "customTheme") else { return nil }
        return try? JSONDecoder().decode(ThemeColors.self, from: data)
    }
}

/// A theme you made and named.
struct SavedTheme: Codable, Equatable, Identifiable {
    var name: String
    var colors: ThemeColors
    var id: String { name }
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
    @State private var naming = false
    @State private var newName = ""
    @State private var renaming: SavedTheme?
    @State private var renameText = ""

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !themes.saved.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("My themes").sectionTitle()
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(themes.saved) { theme in
                                Button {
                                    themes.use(theme)
                                } label: {
                                    ThemeSwatch(name: theme.name, colors: theme.colors,
                                                selected: themes.savedName == theme.name)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(themes.savedName == theme.name ? .isSelected : [])
                                .accessibilityHint("Press and hold to rename or delete")
                                .contextMenu {
                                    Button {
                                        renameText = theme.name
                                        renaming = theme
                                    } label: {
                                        Label("Rename", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        themes.delete(theme)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }

                Text("Themes").sectionTitle()
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ThemeColors.presets, id: \.name) { preset in
                        Button {
                            themes.pick(preset.name)
                        } label: {
                            ThemeSwatch(name: preset.name, colors: preset.colors,
                                        selected: themes.custom == nil && themes.savedName == nil && themes.name == preset.name)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(themes.custom == nil && themes.name == preset.name ? .isSelected : [])
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Your own colors").sectionTitle()
                    Toggle("Use my own colors", isOn: Binding(
                        get: { themes.custom != nil },
                        set: { on in
                            themes.custom = on ? ThemeColors.preset(themes.name) : nil
                            if !on { themes.savedName = nil }
                        }))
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
                        HStack(spacing: 8) {
                            if themes.savedName != nil {
                                Button("Update") { themes.update() }
                                    .buttonStyle(ChipStyle(on: themes.hasUnsavedChanges))
                                    .disabled(!themes.hasUnsavedChanges)
                                    .accessibilityLabel("Update \(themes.savedName ?? "theme")")
                            }
                            Button(themes.savedName == nil ? "Save as theme" : "Save as new") {
                                newName = ""
                                naming = true
                            }
                            .buttonStyle(ChipStyle(on: themes.savedName == nil))
                        }
                        Button("Start again from \(themes.name)") {
                            themes.custom = ThemeColors.preset(themes.name)
                            themes.savedName = nil
                        }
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
        .alert("Save theme", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { themes.saveAs(newName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It goes under My themes, at the top.")
        }
        .alert("Rename theme", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let renaming { themes.rename(renaming, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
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
