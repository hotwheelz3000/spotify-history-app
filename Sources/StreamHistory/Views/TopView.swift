import SwiftUI

struct TopView: View {
    @Environment(HistoryStore.self) private var store
    @State private var kind: TopKind = .songs
    @State private var sort: TopSort = .minutes
    @State private var items: [TopItem] = []
    @State private var search = ""
    @State private var ready = false

    private var shown: [TopItem] {
        let words = Prep.fold(search).split(separator: " ")
        guard !words.isEmpty else { return items }
        return items.filter { item in words.allSatisfy { item.searchKey.contains($0) } }
    }

    var body: some View {
        NavigationStack {
            let shown = shown
            List(shown) { item in
                NavigationLink(value: item.detail) {
                    TopRow(item: item, sort: sort, round: kind == .artists)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .contextMenu { FavoriteButton(detail: item.detail) }
            }
            .listStyle(.plain)
            .id("\(kind.rawValue)|\(sort.rawValue)")  // a new list starts at the top
            .overlay {
                if ready && shown.isEmpty && !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if ready && items.isEmpty {
                    ContentUnavailableView("No plays", systemImage: "music.note",
                                           description: Text("Nothing played in \(store.filter.title)."))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                TopBar {
                    Picker("Show", selection: $kind) {
                        ForEach(TopKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    Picker("Rank by", selection: $sort) {
                        ForEach(TopSort.allCases) { Text("By \($0.rawValue.lowercased())").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search \(kind.rawValue.lowercased())")
            .detailPages()
            .navigationTitle("Top")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: "\(store.filterVersion)|\(kind.rawValue)|\(sort.rawValue)") {
                let found = await store.top(kind, by: sort)
                if Task.isCancelled { return }
                items = found
                ready = true
            }
        }
    }
}

struct TopRow: View {
    let item: TopItem
    let sort: TopSort
    var round = false
    var showRank = true
    @Environment(HistoryStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            if showRank {
                Text("\(item.rank)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(item.rank <= 3 ? Theme.accent : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 34)
            }
            ArtView(uri: item.artURI, size: 52, corner: round ? 26 : 6)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if showRank && store.isFavorite(item.detail) { FavoriteMark() }
            VStack(alignment: .trailing, spacing: 3) {
                Text(sort == .minutes ? Fmt.minutes(item.ms) : Fmt.plays(item.count))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text(sort == .minutes ? Fmt.plays(item.count) : Fmt.minutes(item.ms))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

/// A small heart on rows that are favorites.
struct FavoriteMark: View {
    var body: some View {
        Image(systemName: "heart.fill")
            .font(.caption)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Favorite")
    }
}
