import SwiftUI

struct OverviewView: View {
    @Environment(HistoryStore.self) private var store
    @State private var stats = Stats()
    @State private var showSettings = false
    @State private var ready = false
    @State private var finds = NewFinds()
    @State private var thisDay: [DaySection] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                              spacing: 12) {
                        StatCard(title: "Listening time", value: Fmt.listening(stats.totalMs), icon: "headphones")
                        StatCard(title: "Plays", value: stats.plays.formatted(), icon: "play.fill")
                        StatCard(title: "Songs", value: stats.songs.formatted(), icon: "music.note")
                        StatCard(title: "Artists", value: stats.artists.formatted(), icon: "music.mic")
                    }

                    if let song = stats.topSong {
                        highlight("Top song", item: song, round: false)
                    }
                    if let artist = stats.topArtist {
                        highlight("Top artist", item: artist, round: true)
                    }

                    VStack(spacing: 0) {
                        ExploreRow(icon: "calendar.badge.clock", title: "On This Day", detail: thisDayText,
                                   page: .onThisDay)
                        Divider().padding(.leading)
                        ExploreRow(icon: "sparkles", title: "New finds", detail: findsText, page: .newFinds)
                        Divider().padding(.leading)
                        ExploreRow(icon: "arrow.uturn.backward", title: "Forgotten favorites",
                                   detail: "Songs you loved and haven't played in 6+ months", page: .forgotten)
                        Divider().padding(.leading)
                        ExploreRow(icon: "photo.on.rectangle", title: "Year recap",
                                   detail: "Your year as an image to save", page: .recap)
                    }
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))

                    VStack(spacing: 0) {
                        if let day = stats.busiestDay {
                            infoRow("Busiest day", Fmt.dayTitle(day), detail: Fmt.listening(stats.busiestDayMs))
                            Divider().padding(.leading)
                        }
                        if let first = stats.firstTs {
                            infoRow("First play", Fmt.date(first))
                            Divider().padding(.leading)
                        }
                        if let last = stats.lastTs {
                            infoRow("Last play", Fmt.date(last))
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                }
                .padding()
            }
            .overlay {
                if ready && stats.plays == 0 {
                    ContentUnavailableView("No plays", systemImage: "music.note",
                                           description: Text("Nothing played in \(store.filter.title)."))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { TopBar() }
            .navigationTitle(L10n.appName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .explorePages()
            .task(id: store.filterVersion) {
                let found = await store.stats()
                if Task.isCancelled { return }
                stats = found
                ready = true
                let new = await store.newFinds()
                if Task.isCancelled { return }
                finds = new
                thisDay = await store.onThisDay(.now)
            }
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

    private func highlight(_ label: String, item: TopItem, round: Bool) -> some View {
        NavigationLink(value: item.detail) {
            HStack(spacing: 14) {
                ArtView(uri: item.artURI, size: 72, corner: round ? 36 : 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label.uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                    Text(item.title)
                        .font(.title3.weight(.bold))
                        .lineLimit(2)
                    Text("\(Fmt.minutes(item.ms)) · \(Fmt.plays(item.count))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func infoRow(_ label: String, _ value: String, detail: String? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).fontWeight(.semibold)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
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
                    Toggle("Hide plays under 30 seconds", isOn: $store.hideShort)
                } footer: {
                    Text("Off shows every play. On leaves skipped songs out of every screen, the way Spotify counts a stream.")
                }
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
                        Text(status).font(.footnote).foregroundStyle(.secondary)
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
                    Text("Adds plays scrobbled to Last.fm after your Spotify export ends, including from other apps. A play that's already in your export isn't added twice, and a newer export takes over where they overlap. Listening time for these plays is each song's usual length, and Last.fm doesn't log skips.")
                }
                Section {
                    Button("Delete history", role: .destructive) { confirmDelete = true }
                }
                Section {
                    LabeledContent("Version", value: BuildInfo.label)
                } footer: {
                    Text("Unofficial. Not made by or connected to Spotify. Album covers come from Spotify's public link previews.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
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
