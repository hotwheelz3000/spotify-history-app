import SwiftUI

struct OverviewView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var stats = Stats()
    @State private var showSettings = false
    @State private var ready = false
    @State private var finds = NewFinds()
    @State private var thisDay: [DaySection] = []
    @State private var artists: [TopItem] = []
    @State private var songs: [TopItem] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let playing = store.nowPlaying { NowPlayingRow(song: playing) }
                    hero
                    HStack(spacing: 8) {
                        tile("Plays", stats.plays.formatted())
                        tile("Songs", stats.songs.formatted())
                        tile("Artists", stats.artists.formatted())
                    }

                    if !artists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            sectionHeader("Top artists", kind: .artists)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 12) {
                                    ForEach(artists) { artist in
                                        NavigationLink(value: artist.detail) { ArtistBubble(item: artist) }
                                            .buttonStyle(.plain)
                                            .contextMenu { FavoriteButton(detail: artist.detail) }
                                    }
                                }
                            }
                            .scrollClipDisabled()
                        }
                    }

                    if !songs.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            sectionHeader("Top tracks", kind: .songs).padding(.bottom, 8)
                            ForEach(songs) { song in
                                NavigationLink(value: song.detail) { TopRow(item: song, sort: .plays) }
                                    .buttonStyle(.plain)
                                    .contextMenu { FavoriteButton(detail: song.detail) }
                            }
                        }
                    }

                    VStack(spacing: 0) {
                        ExploreRow(icon: "calendar.badge.clock", title: "On This Day", detail: thisDayText,
                                   page: .onThisDay)
                        ExploreRow(icon: "sparkles", title: "New finds", detail: findsText, page: .newFinds)
                        ExploreRow(icon: "arrow.uturn.backward", title: "Forgotten favorites",
                                   detail: "Songs you loved and haven't played in 6+ months", page: .forgotten)
                        ExploreRow(icon: "photo.on.rectangle", title: "Year recap",
                                   detail: "Your year as an image to save", page: .recap)
                    }
                    .card(padding: 0)

                    VStack(spacing: 12) {
                        if let day = stats.busiestDay {
                            infoRow("Busiest day", Fmt.dayTitle(day), detail: Fmt.listening(stats.busiestDayMs))
                        }
                        if let first = stats.firstTs { infoRow("First play", Fmt.date(first)) }
                        if let last = stats.lastTs { infoRow("Last play", Fmt.date(last), detail: Fmt.ago(last)) }
                    }
                    .padding(.bottom, 8)
                }
                .padding(16)
            }
            .themedScreen()
            .overlay {
                if ready && stats.plays == 0 {
                    ContentUnavailableView("No plays", systemImage: "music.note",
                                           description: Text("Nothing played in \(store.filter.title)."))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { TopBar() }
            .navigationTitle("Your stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SyncBadge() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .explorePages()
            .task(id: store.filterVersion) {
                let found = await store.stats()
                if Task.isCancelled { return }
                stats = found
                ready = true
                async let topArtists = store.top(.artists, by: .plays)
                async let topSongs = store.top(.songs, by: .plays)
                let (a, s) = await (topArtists, topSongs)
                if Task.isCancelled { return }
                artists = Array(a.prefix(10))
                songs = Array(s.prefix(5))
                let new = await store.newFinds()
                if Task.isCancelled { return }
                finds = new
                thisDay = await store.onThisDay(.now)
            }
        }
    }

    /// Listening time, with a play button for the top song.
    private var hero: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Listening time").font(.app(14)).foregroundStyle(Theme.muted)
                Text(Fmt.listening(stats.totalMs))
                    .font(.app(24, .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(store.filter.title).font(.app(12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if let song = stats.topSong, let path = SpotifyLink.path(song.artURI),
               let url = URL(string: "https://open.spotify.com/\(path)") {
                PlayCircle(label: "Play your top song, \(song.title), in Spotify") { openURL(url) }
            }
        }
        .card(padding: 16)
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.app(12)).foregroundStyle(Theme.muted)
            Text(value)
                .font(.app(18, .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .card(padding: 12, shadow: false)
        .accessibilityElement(children: .combine)
    }

    private func sectionHeader(_ title: String, kind: TopKind) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).sectionTitle()
            Spacer()
            NavigationLink(value: TopListLink(kind: kind)) {
                Text("Show all").font(.app(14, .bold)).foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show all \(title.lowercased())")
        }
    }

    private var thisDayText: String {
        let plays = thisDay.reduce(0) { $0 + $1.plays.count }
        let years = thisDay.count == 1 ? "1 year" : "\(thisDay.count) years"
        let today = Date.now.formatted(.dateTime.month(.wide).day())
        return thisDay.isEmpty ? "Nothing on \(today) yet" : "\(today): \(Fmt.plays(plays)) over \(years)"
    }

    private var findsText: String {
        guard store.filter.year != nil else { return "First listens in a month or year you pick" }
        return "\(finds.songs.count.formatted()) songs, \(finds.artists.count.formatted()) artists you hadn't played before"
    }

    private func infoRow(_ label: String, _ value: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.app(14)).foregroundStyle(Theme.muted)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.app(14)).foregroundStyle(Theme.text)
                if let detail {
                    Text(detail).font(.app(12)).foregroundStyle(Theme.muted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// An artist in a circle, with its rank and plays under the name.
struct ArtistBubble: View {
    let item: TopItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtView(uri: item.artURI, size: 88, corner: 44)
                .shadow(color: .black.opacity(0.3), radius: 8, y: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.app(14, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                Text("#\(item.rank) · \(Fmt.plays(item.count))").font(.app(12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .frame(width: 88, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "Synced 2m ago" when Last.fm sync is on.
struct SyncBadge: View {
    @Environment(HistoryStore.self) private var store

    var body: some View {
        if store.lastfmReady, let last = store.lastSync {
            HStack(spacing: 6) {
                Circle().fill(store.syncing ? Theme.accent2 : Theme.accent).frame(width: 7, height: 7)
                Text(store.syncing ? "Syncing" : "Synced \(Fmt.ago(Int64(last.timeIntervalSince1970)))")
                    .font(.app(12, .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.surface))
            .accessibilityElement(children: .combine)
        }
    }
}

/// "Show all" on Overview: the whole top list for the period.
struct TopListLink: Hashable {
    let kind: TopKind
}

struct TopListPage: View {
    let kind: TopKind
    @Environment(HistoryStore.self) private var store
    @State private var items: [TopItem] = []

    var body: some View {
        List(items) { item in
            NavigationLink(value: item.detail) { TopRow(item: item, sort: .plays, round: kind == .artists) }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .contextMenu { FavoriteButton(detail: item.detail) }
        }
        .listStyle(.plain)
        .themedScreen()
        .navigationTitle("Top \(kind.rawValue.lowercased())")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.filterVersion) { items = await store.top(kind, by: .plays) }
    }
}

struct SettingsView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ThemeView()
                    } label: {
                        HStack {
                            Label("Theme", systemImage: "paintpalette")
                            Spacer()
                            Text(ThemeStore.shared.label)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.surface)
                Section {
                    Toggle("Hide plays under 30 seconds", isOn: $store.hideShort)
                } footer: {
                    Text("Off shows every play. On leaves skipped songs out of every screen, the way Spotify counts a stream.")
                }
                .listRowBackground(Theme.surface)
                Section {
                    Button {
                        dismiss()
                        Task {
                            // Let this sheet close first, so a message can show.
                            try? await Task.sleep(for: .milliseconds(700))
                            await store.checkImportFolder(force: true)
                        }
                    } label: {
                        Label("Import from folder", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        if let link = ImportFolder.filesLink { openURL(link) }
                    } label: {
                        Label("Open the Import folder", systemImage: "folder")
                    }
                    ImportButton {
                        Label("Pick a file instead", systemImage: "doc")
                    }
                    if let last = store.lastReport {
                        NavigationLink("Last import") { ReportList(report: last) }
                    }
                } footer: {
                    Text("Put my_spotify_data.zip in On My iPhone → Stream History → Import, and it's read when you open the app. Imports add to what's here. Plays you already have aren't added twice.")
                }
                .listRowBackground(Theme.surface)
                Section {
                    TextField("Username", text: $store.lastfmUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                    TextField("API key", text: $store.lastfmKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                    Toggle("Sync when the app opens", isOn: $store.lastfmAuto)
                    Button {
                        Task { await store.syncLastFM(manual: true) }
                    } label: {
                        HStack {
                            Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if store.syncing { ProgressView() }
                        }
                    }
                    .disabled(store.syncing || !store.lastfmReady)
                    if let status = store.syncStatus {
                        Text(status).font(.footnote).foregroundStyle(Theme.muted)
                    }
                    if let last = store.lastSync {
                        LabeledContent("Last synced", value: Fmt.ago(Int64(last.timeIntervalSince1970)))
                    }
                    Button {
                        if let url = URL(string: "https://www.last.fm/api/accounts") { openURL(url) }
                    } label: {
                        Label("Find your API key", systemImage: "key")
                    }
                } header: {
                    Text("Last.fm")
                } footer: {
                    Text("Adds plays scrobbled to Last.fm after your Spotify export ends, including from other apps. A play that's already in your export isn't added twice, and a newer export takes over where they overlap. Lengths and covers for songs Spotify's files don't have come from Last.fm; when it has no length, the time is left blank. Last.fm doesn't log skips.")
                }
                .listRowBackground(Theme.surface)
                Section {
                    Button("Delete history", role: .destructive) { confirmDelete = true }
                }
                .listRowBackground(Theme.surface)
                Section {
                    LabeledContent("Version", value: BuildInfo.label)
                } footer: {
                    Text("Unofficial. Not made by or connected to Spotify. Album covers come from Spotify's public link previews.")
                }
                .listRowBackground(Theme.surface)
            }
            .themedScreen()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .preferredColorScheme(Theme.scheme)
            .tint(Theme.accent)
            .confirmationDialog("Delete your imported history and Last.fm plays from this phone?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete history", role: .destructive) {
                    store.deleteAll()
                    dismiss()
                }
            }
            .onChange(of: store.phase) { _, phase in
                if phase == .importing { dismiss() }
            }
        }
    }
}
