import Charts
import SwiftUI

extension View {
    /// Song, artist and album pages, for a screen's NavigationStack.
    func detailPages() -> some View {
        navigationDestination(for: Detail.self) { DetailView(detail: $0) }
            .navigationDestination(for: DayLink.self) { DayView(link: $0) }
    }
}

/// A song, artist or album: totals, plays by year, and every date it was played.
struct DetailView: View {
    let detail: Detail
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var info: DetailInfo?
    @State private var ready = false
    @State private var findingSong = false
    /// Only show the dates in one year, or nil for all of them.
    @State private var year: Int?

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
                if info.plays >= 3 { clock(info) }
                if !info.songs.isEmpty { topSongs(info) }
                datesHeader(info)
                ForEach(info.days.filter { year == nil || Int($0.day) / 10_000 == year }) { day in
                    Section {
                        ForEach(day.plays) { play in row(play) }
                    } header: {
                        NavigationLink(value: dayLink(day.day)) {
                            HStack(spacing: 4) {
                                Text("\(Fmt.dayTitle(day.day)) · \(Fmt.plays(day.plays.count))")
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                            }
                        }
                        .accessibilityHint("Shows everything you played that day")
                    }
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .listStyle(.insetGrouped)
        .themedScreen()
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

    /// Songs go straight to the match; artists, albums and songs with no match open a search.
    private func openYouTubeMusic(_ info: DetailInfo) {
        let search = YouTubeMusic.searchURL("\(info.title) \(info.subtitle)")
        guard isSong else {
            if let search { openURL(search) }
            return
        }
        findingSong = true
        Task {
            let song = await store.youTubeMusicURL(detail, title: info.title, artist: info.subtitle)
            findingSong = false
            if let url = song ?? search { openURL(url) }
        }
    }

    private func header(_ info: DetailInfo) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                ArtView(uri: info.artURI, size: 200, corner: isArtist ? 100 : 6)
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.title)
                        .font(.app(24, .bold))
                        .foregroundStyle(Theme.text)
                    if !info.subtitle.isEmpty {
                        Text(info.subtitle).font(.app(14)).foregroundStyle(Theme.muted)
                    }
                }
                HStack(spacing: 10) {
                    if let link = info.link {
                        Button("Spotify") { openURL(link) }
                            .accessibilityLabel("Open in Spotify")
                    }
                    Button {
                        openYouTubeMusic(info)
                    } label: {
                        if findingSong {
                            ProgressView()
                        } else {
                            Text("YouTube Music")
                        }
                    }
                    .disabled(findingSong)
                    .accessibilityLabel("Open in YouTube Music")
                }
                .lineLimit(1)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }

    private func totals(_ info: DetailInfo) -> some View {
        Group {
            Section {
                HStack(spacing: 8) {
                    tile("Plays", info.plays.formatted())
                    tile("Listening", Fmt.listening(info.ms))
                    if info.streak.current >= 2 {
                        tile("Streak", Fmt.days(info.streak.current), flame: true)
                    } else {
                        tile("Best streak", Fmt.days(max(info.streak.longest, 1)))
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))

            Section {
                LabeledContent("First play", value: Fmt.date(info.firstTs))
                LabeledContent("Last play") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Fmt.date(info.lastTs))
                        Text(Fmt.ago(info.lastTs)).font(.app(12))
                    }
                }
                if info.streak.longest >= 2 {
                    LabeledContent("Longest streak") {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.days(info.streak.longest))
                            if let end = info.streak.longestEnd {
                                Text("Ended \(Fmt.date(fromDay: end).formatted(date: .abbreviated, time: .omitted))")
                                    .font(.app(12))
                            }
                        }
                    }
                }
                if let artist = info.artist {
                    NavigationLink(value: artist) { Text("Go to artist") }
                }
            }
            .listRowBackground(Theme.surface)
        }
    }

    private func tile(_ label: String, _ value: String, flame: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.app(12)).foregroundStyle(Theme.muted)
            HStack(spacing: 4) {
                if flame {
                    Image(systemName: "flame.fill").font(.caption).foregroundStyle(Theme.accent2)
                }
                Text(value)
                    .font(.app(18, .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .card(padding: 12, shadow: false)
        .accessibilityElement(children: .combine)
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
        .listRowBackground(Theme.surface)
    }

    private static let hourLabels = ["12a", "1a", "2a", "3a", "4a", "5a", "6a", "7a", "8a", "9a", "10a", "11a",
                                     "12p", "1p", "2p", "3p", "4p", "5p", "6p", "7p", "8p", "9p", "10p", "11p"]
    private static let dayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    /// "6 PM"
    private static func hourName(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour())
    }

    /// "Friday", from Monday = 0.
    private static func dayName(_ day: Int) -> String {
        Calendar.current.weekdaySymbols[(day + 1) % 7]
    }

    /// When it gets played: by hour, then by weekday.
    private func clock(_ info: DetailInfo) -> some View {
        Section {
            Chart(Array(info.hours.enumerated()), id: \.offset) { item in
                BarMark(x: .value("Hour", Self.hourLabels[item.offset]), y: .value("Plays", item.element))
                    .foregroundStyle(Theme.accent)
                    .cornerRadius(2)
                    .accessibilityLabel(Self.hourName(item.offset))
                    .accessibilityValue(Fmt.plays(item.element))
            }
            .chartXAxis {
                AxisMarks(values: ["12a", "6a", "12p", "6p"]) { _ in AxisValueLabel() }
            }
            .frame(height: 120)
            .padding(.vertical, 6)
            Chart(Array(info.weekdays.enumerated()), id: \.offset) { item in
                BarMark(x: .value("Day", Self.dayLabels[item.offset]), y: .value("Plays", item.element))
                    .foregroundStyle(Theme.accent.opacity(0.8))
                    .cornerRadius(3)
                    .accessibilityLabel(Self.dayName(item.offset))
                    .accessibilityValue(Fmt.plays(item.element))
            }
            .frame(height: 120)
            .padding(.vertical, 6)
        } header: {
            Text("When you play it")
        } footer: {
            if let hour = info.hours.indices.max(by: { info.hours[$0] < info.hours[$1] }),
               let day = info.weekdays.indices.max(by: { info.weekdays[$0] < info.weekdays[$1] }) {
                Text("Most often around \(Self.hourName(hour)), and on \(Self.dayName(day))s.")
            }
        }
        .listRowBackground(Theme.surface)
    }

    /// "Every date" with a year menu when there's more than one year.
    @ViewBuilder
    private func datesHeader(_ info: DetailInfo) -> some View {
        let years = info.years.filter { $0.plays > 0 }.map(\.year).reversed()
        Section {
            if years.count > 1 {
                Picker("Show", selection: $year) {
                    Text("Every year").tag(Int?.none)
                    ForEach(Array(years), id: \.self) { y in
                        Text(String(y)).tag(Int?.some(y))
                    }
                }
            }
        } header: {
            Text("Every date")
        } footer: {
            Text("Tap a date to see everything you played that day.")
        }
        .listRowBackground(Theme.surface)
    }

    private func dayLink(_ day: Int32) -> DayLink {
        if case .song(let i) = detail { return DayLink(day: day, track: Int32(i)) }
        return DayLink(day: day)
    }

    private func topSongs(_ info: DetailInfo) -> some View {
        Section("Most played songs") {
            ForEach(info.songs) { song in
                NavigationLink(value: song.detail) { TopRow(item: song, sort: .plays) }
            }
        }
        .listRowBackground(Theme.surface)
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
                        .font(.app(12).monospacedDigit())
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

/// Everything played on one day, with the song you came from marked.
struct DayView: View {
    let link: DayLink
    @Environment(HistoryStore.self) private var store
    @State private var section: DaySection?
    @State private var ready = false

    var body: some View {
        List {
            if let section {
                Section {
                    ForEach(section.plays) { play in
                        NavigationLink(value: Detail.song(Int(play.track))) {
                            PlayRow(track: store.track(play), play: play)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                        .listRowBackground(play.track == link.track ? Theme.accent.opacity(0.18) : Color.clear)
                    }
                } header: {
                    Text(Fmt.plays(section.plays.count))
                }
            }
        }
        .listStyle(.plain)
        .themedScreen()
        .overlay {
            if ready && section == nil {
                ContentUnavailableView("No plays", systemImage: "calendar",
                                       description: Text("Plays under 30 seconds may be hidden in Settings."))
            } else if !ready {
                ProgressView()
            }
        }
        .navigationTitle(Fmt.dayTitle(link.day))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.filterVersion) {
            section = await store.day(link.day)
            ready = true
        }
    }
}
