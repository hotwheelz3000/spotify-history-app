import Charts
import SwiftUI

extension View {
    /// Song, artist and album pages, for a screen's NavigationStack.
    func detailPages() -> some View {
        navigationDestination(for: Detail.self) { DetailView(detail: $0) }
    }
}

/// A song, artist or album: totals, plays by year, and every date it was played.
struct DetailView: View {
    let detail: Detail
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var info: DetailInfo?
    @State private var ready = false

    private var isSong: Bool {
        if case .song = detail { return true }
        return false
    }

    private var isArtist: Bool {
        if case .artist = detail { return true }
        return false
    }

    var body: some View {
        List {
            if let info {
                header(info)
                totals(info)
                chart(info)
                if !info.songs.isEmpty { topSongs(info) }
                ForEach(info.days) { day in
                    Section {
                        ForEach(day.plays) { play in row(play) }
                    } header: {
                        Text("\(Fmt.dayTitle(day.day)) · \(Fmt.plays(day.plays.count))")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if ready && info == nil {
                ContentUnavailableView("No plays", systemImage: "music.note",
                                       description: Text("Plays under 30 seconds may be hidden in Settings."))
            } else if !ready {
                ProgressView()
            }
        }
        .navigationTitle(isSong ? "Song" : isArtist ? "Artist" : "Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FavoriteButton(detail: detail).labelStyle(.iconOnly) }
        }
        .task(id: store.filterVersion) {
            info = await store.info(detail)
            ready = true
        }
    }

    private func header(_ info: DetailInfo) -> some View {
        Section {
            VStack(spacing: 10) {
                ArtView(uri: info.artURI, size: 150, corner: isArtist ? 75 : 12)
                Text(info.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if !info.subtitle.isEmpty {
                    Text(info.subtitle).foregroundStyle(.secondary)
                }
                Group {
                    if let link = info.link {
                        Button("Open in Spotify") { openURL(link) }
                    }
                    if let link = YouTubeMusicLink.search("\(info.title) \(info.subtitle)") {
                        Button("Open in YouTube Music") { openURL(link) }
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
    }

    private func totals(_ info: DetailInfo) -> some View {
        Section {
            LabeledContent("Plays", value: info.plays.formatted())
            LabeledContent("Listening time", value: Fmt.listening(info.ms))
            LabeledContent("First play", value: Fmt.date(info.firstTs))
            LabeledContent("Last play", value: Fmt.date(info.lastTs))
            if let artist = info.artist {
                NavigationLink(value: artist) { Text("Go to artist") }
            }
        }
    }

    private func chart(_ info: DetailInfo) -> some View {
        Section("Plays by year") {
            Chart(info.years) { y in
                BarMark(x: .value("Year", "’" + String(y.year).suffix(2)), y: .value("Plays", y.plays))
                    .foregroundStyle(Theme.accent)
                    .cornerRadius(3)
                    .accessibilityLabel(String(y.year))
                    .accessibilityValue(Fmt.plays(y.plays))
            }
            .frame(height: 160)
            .padding(.vertical, 6)
        }
    }

    private func topSongs(_ info: DetailInfo) -> some View {
        Section("Most played songs") {
            ForEach(info.songs) { song in
                NavigationLink(value: song.detail) { TopRow(item: song, sort: .plays) }
            }
        }
    }

    @ViewBuilder
    private func row(_ play: Play) -> some View {
        if isSong {
            LabeledContent(Fmt.time(play.ts), value: Fmt.duration(play.ms))
                .monospacedDigit()
        } else {
            NavigationLink(value: Detail.song(Int(play.track))) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.track(play).name).lineLimit(1)
                    Text("\(Fmt.time(play.ts)) · \(Fmt.duration(play.ms))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
