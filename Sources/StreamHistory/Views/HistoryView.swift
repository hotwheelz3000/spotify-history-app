import SwiftUI

struct HistoryView: View {
    @Environment(HistoryStore.self) private var store
    @State private var search = ""
    @State private var sections: [DaySection] = []
    @State private var ready = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if search.isEmpty, let playing = store.nowPlaying {
                        NowPlayingRow(song: playing)
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                    }
                    if let year = store.filter.year, let month = store.filter.month, store.filter.day == nil,
                       search.isEmpty, !sections.isEmpty {
                        MonthCalendar(year: year, month: month,
                                      counts: Dictionary(sections.map { ($0.day, $0.plays.count) }, uniquingKeysWith: +))
                            .padding(16)
                    }
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.plays) { play in
                                let track = store.track(play)
                                NavigationLink(value: Detail.song(Int(play.track))) {
                                    PlayRow(track: track, play: play)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { FavoriteButton(detail: .song(Int(play.track))) }
                            }
                        } header: {
                            DayHeader(day: section.day, count: section.plays.count)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .id(store.filter)  // a new month starts at the top
            .themedScreen()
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
            .detailPages()
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Songs, artists or albums")
            .task(id: "\(store.filterVersion)|\(search)") {
                if ready && !search.isEmpty {
                    try? await Task.sleep(for: .milliseconds(250))
                    if Task.isCancelled { return }
                }
                let found = await store.historySections(search: search)
                if Task.isCancelled { return }
                sections = found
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
                .font(.app(16, .bold))
                .foregroundStyle(Theme.text)
            Spacer()
            Text(Fmt.plays(count))
                .font(.app(12))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }
}

struct PlayRow: View {
    let track: Track
    let play: Play
    @Environment(HistoryStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            ArtView(uri: track.uri, size: 48, corner: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.app(16))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.app(14))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if store.isFavorite(.song(Int(play.track))) { FavoriteMark() }
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.time(play.ts))
                    .font(.app(12).monospacedDigit())
                    .foregroundStyle(Theme.muted)
                Text(Fmt.duration(play.ms))
                    .font(.app(12).monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// The month as a heat map: brighter days had more plays. Tap a day to see it.
struct MonthCalendar: View {
    let year: Int
    let month: Int
    let counts: [Int32: Int]

    private static let heads = ["M", "T", "W", "T", "F", "S", "S"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private var first: Int32 { Int32(year * 10_000 + month * 100 + 1) }

    private var dayCount: Int {
        let next = month == 12 ? Int32((year + 1) * 10_000 + 101) : Int32(year * 10_000 + (month + 1) * 100 + 1)
        return max(Int(Prepared.dayOrdinal(next) - Prepared.dayOrdinal(first)), 1)
    }

    /// Empty cells before the 1st, so it lands on its weekday (Monday first).
    private var lead: Int {
        let start = Prepared.dayOrdinal(first)
        return Int(((start + 3) % 7 + 7) % 7)
    }

    private var total: Int { counts.values.reduce(0, +) }

    private func level(_ plays: Int) -> Int {
        let top = max(counts.values.max() ?? 1, 1)
        guard plays > 0 else { return 0 }
        let scaled = (Double(plays) / Double(top) * 4).rounded(.up)
        return min(4, max(1, Int(scaled)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            title
            grid
            legend
        }
        .card()
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(Fmt.monthName(month)) \(String(year))").font(.app(16, .bold)).foregroundStyle(Theme.text)
            Spacer()
            Text(Fmt.plays(total)).font(.app(12)).foregroundStyle(Theme.muted)
        }
    }

    private var grid: some View {
        let today = Fmt.dayNumber(.now)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(Self.heads.enumerated()), id: \.offset) { head in
                Text(head.element).font(.app(10)).foregroundStyle(Theme.muted)
            }
            ForEach(0..<lead, id: \.self) { _ in
                Color.clear.aspectRatio(1, contentMode: .fit)
            }
            ForEach(1...dayCount, id: \.self) { d in
                let day = first - 1 + Int32(d)
                let plays = counts[day] ?? 0
                CalendarDay(day: day, number: d, plays: plays, level: level(plays), isToday: day == today)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Spacer()
            Text("Less").font(.app(10)).foregroundStyle(Theme.muted)
            ForEach([0, 1, 3, 4], id: \.self) { l in
                RoundedRectangle(cornerRadius: 2).fill(Theme.heat(l)).frame(width: 10, height: 10)
            }
            Text("More").font(.app(10)).foregroundStyle(Theme.muted)
        }
        .accessibilityHidden(true)
    }
}

/// One day on the calendar; days with plays open that day.
struct CalendarDay: View {
    let day: Int32
    let number: Int
    let plays: Int
    let level: Int
    let isToday: Bool

    var body: some View {
        if plays > 0 {
            NavigationLink(value: DayLink(day: day)) { cell }
                .buttonStyle(.plain)
        } else {
            cell
        }
    }

    private var cell: some View {
        Text(String(number))
            .font(.app(12, isToday ? .bold : .regular))
            .foregroundStyle(Theme.heatInk(level))
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.heat(level)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.text, lineWidth: isToday ? 2 : 0))
            .accessibilityLabel("\(Fmt.dayTitle(day)), \(Fmt.plays(plays))")
    }
}

/// The song playing right now, from Last.fm, before it counts as a play.
struct NowPlayingRow: View {
    let song: NowPlaying
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let index = store.trackIndex(name: song.name, artist: song.artist)
        if let index {
            NavigationLink(value: Detail.song(index)) { content(art: store.tracks[index].uri ?? song.image) }
                .buttonStyle(.plain)
        } else {
            content(art: song.image)
        }
    }

    private func content(art: String?) -> some View {
        HStack(spacing: 12) {
            ArtView(uri: art, size: 48, corner: 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.accent)
                        .symbolEffect(.variableColor.iterative)
                    Text("Now playing")
                        .font(.app(11, .bold))
                        .tracking(1.4)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.text)
                }
                Text(song.name).font(.app(16)).foregroundStyle(Theme.text).lineLimit(1)
                Text(song.artist).font(.app(14)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Now playing: \(song.name) by \(song.artist)")
    }
}
