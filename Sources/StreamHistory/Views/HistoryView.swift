import SwiftUI

struct HistoryView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var search = ""
    @State private var sections: [DaySection] = []
    @State private var ready = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.plays.indices, id: \.self) { i in
                                let play = section.plays[i]
                                let track = store.track(play)
                                Button {
                                    if let url = SpotifyLink.url(for: track) { openURL(url) }
                                } label: {
                                    PlayRow(track: track, play: play)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            DayHeader(day: section.day, count: section.plays.count)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .overlay {
                if ready && sections.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView("No plays", systemImage: "music.note",
                                               description: Text("Nothing played in \(store.filter.title)."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { TopBar() }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Songs, artists, albums or podcasts")
            .task(id: "\(store.filterVersion)|\(search)") {
                if ready && !search.isEmpty {
                    try? await Task.sleep(for: .milliseconds(250))
                    if Task.isCancelled { return }
                }
                sections = store.historySections(search: search)
                ready = true
            }
        }
    }
}

struct DayHeader: View {
    let day: Int32
    let count: Int

    var body: some View {
        HStack {
            Text(Fmt.dayTitle(day))
                .font(.subheadline.weight(.bold))
            Spacer()
            Text(Fmt.plays(count))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct PlayRow: View {
    let track: Track
    let play: Play

    var body: some View {
        HStack(spacing: 12) {
            ArtView(uri: track.uri, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.time(play.ts))
                    .font(.subheadline.monospacedDigit())
                Text(Fmt.duration(play.ms))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
