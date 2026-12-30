import SwiftUI

/// The pages Overview links to.
enum ExplorePage: Hashable {
    case onThisDay, newFinds, forgotten, recap
}

extension View {
    func explorePages() -> some View {
        detailPages()
            .navigationDestination(for: ExplorePage.self) { page in
                switch page {
                case .onThisDay: OnThisDayView()
                case .newFinds: NewFindsView()
                case .forgotten: ForgottenView()
                case .recap: RecapView()
                }
            }
            .navigationDestination(for: TopListLink.self) { TopListPage(kind: $0.kind) }
    }
}

struct ExploreRow: View {
    let icon: String
    let title: String
    let detail: String
    let page: ExplorePage

    var body: some View {
        NavigationLink(value: page) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.row))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.app(16, .bold)).foregroundStyle(Theme.text)
                    Text(detail).font(.app(14)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// What was playing on this date in every year.
struct OnThisDayView: View {
    @Environment(HistoryStore.self) private var store
    @State private var date = Date.now
    @State private var days: [DaySection] = []
    @State private var ready = false

    var body: some View {
        List {
            ForEach(days) { day in
                Section {
                    ForEach(day.plays) { play in
                        NavigationLink(value: Detail.song(Int(play.track))) {
                            PlayRow(track: store.track(play), play: play)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                        .listRowBackground(Color.clear)
                    }
                } header: {
                    Text("\(String(day.day / 10_000)) · \(Fmt.plays(day.plays.count))")
                }
            }
        }
        .listStyle(.plain)
        .themedScreen()
        .overlay {
            if ready && days.isEmpty {
                ContentUnavailableView("No plays", systemImage: "calendar",
                                       description: Text("You haven't played anything on this date."))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                step(-1, "chevron.left", "Day before")
                Spacer()
                Text(date.formatted(.dateTime.month(.wide).day())).fontWeight(.semibold)
                Spacer()
                step(1, "chevron.right", "Day after")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Theme.bg)
        }
        .navigationTitle("On This Day")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: date) {
            let found = await store.onThisDay(date)
            if Task.isCancelled { return }
            days = found
            ready = true
        }
    }

    private func step(_ by: Int, _ icon: String, _ label: String) -> some View {
        Button {
            date = Calendar.current.date(byAdding: .day, value: by, to: date) ?? date
        } label: {
            Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 44, height: 36)
        }
        .accessibilityLabel(label)
    }
}

/// Songs and artists first played in the period on the bar.
struct NewFindsView: View {
    @Environment(HistoryStore.self) private var store
    @State private var finds = NewFinds()
    @State private var showArtists = false
    @State private var ready = false

    var body: some View {
        let list = showArtists ? finds.artists : finds.songs
        List(list) { find in
            NavigationLink(value: find.item.detail) {
                HStack(spacing: 12) {
                    ArtView(uri: find.item.artURI, size: 52, corner: showArtists ? 26 : 6)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(find.item.title).font(.body.weight(.semibold)).lineLimit(1)
                        Text(find.item.subtitle).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                        Text("First played \(Fmt.date(find.firstTs))").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    Text(Fmt.plays(find.item.count)).font(.subheadline.monospacedDigit())
                }
            }
        }
        .listStyle(.plain)
        .themedScreen()
        .id(showArtists)
        .overlay {
            if store.filter.year == nil {
                ContentUnavailableView("Pick a month or year", systemImage: "sparkles",
                                       description: Text("Tap All time above to see what you first played then."))
            } else if ready && list.isEmpty {
                ContentUnavailableView("Nothing new", systemImage: "sparkles",
                                       description: Text("No first listens in \(store.filter.title)."))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            TopBar {
                Picker("Show", selection: $showArtists) {
                    Text("Songs (\(finds.songs.count.formatted()))").tag(false)
                    Text("Artists (\(finds.artists.count.formatted()))").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }
        }
        .navigationTitle("New finds")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.filterVersion) {
            let found = await store.newFinds()
            if Task.isCancelled { return }
            finds = found
            ready = true
        }
    }
}

/// Songs played a lot that haven't come up in six months or more.
struct ForgottenView: View {
    @Environment(HistoryStore.self) private var store
    @State private var songs: [Forgotten] = []
    @State private var ready = false

    var body: some View {
        List(songs) { song in
            NavigationLink(value: song.item.detail) {
                HStack(spacing: 12) {
                    ArtView(uri: song.item.artURI, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.item.title).font(.body.weight(.semibold)).lineLimit(1)
                        Text(song.item.subtitle).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                        Text("Last played \(Fmt.date(song.lastTs))").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    Text(Fmt.plays(song.item.count)).font(.subheadline.monospacedDigit())
                }
            }
            .contextMenu { FavoriteButton(detail: song.item.detail) }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .themedScreen()
        .overlay {
            if ready && songs.isEmpty {
                ContentUnavailableView("Nothing forgotten", systemImage: "arrow.uturn.backward",
                                       description: Text("Songs you played 10+ times and not in 6 months show up here."))
            } else if !ready {
                ProgressView()
            }
        }
        .navigationTitle("Forgotten favorites")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.filterVersion) {
            let found = await store.forgotten()
            if Task.isCancelled { return }
            songs = found
            ready = true
        }
    }
}
