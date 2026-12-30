import SwiftUI

/// The heart: adds or removes a song, artist or album.
struct FavoriteButton: View {
    let detail: Detail
    @Environment(HistoryStore.self) private var store

    var body: some View {
        let on = store.isFavorite(detail)
        Button {
            store.toggleFavorite(detail)
        } label: {
            Label(on ? "Remove from Favorites" : "Add to Favorites", systemImage: on ? "heart.fill" : "heart")
        }
        .sensoryFeedback(.selection, trigger: on)
    }
}

/// Favorite songs, artists and albums, newest first.
struct FavoritesView: View {
    @Environment(HistoryStore.self) private var store
    @State private var kind: TopKind = .songs
    @State private var items: [TopItem] = []
    @State private var ready = false

    var body: some View {
        NavigationStack {
            List(items) { item in
                NavigationLink(value: item.detail) {
                    TopRow(item: item, sort: .plays, round: kind == .artists, showRank: false)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions {
                    Button("Remove", systemImage: "heart.slash", role: .destructive) {
                        store.toggleFavorite(item.detail)
                    }
                }
            }
            .listStyle(.plain)
            .themedScreen()
            .id(kind)
            .overlay {
                if ready && items.isEmpty {
                    ContentUnavailableView("No favorite \(kind.rawValue.lowercased())", systemImage: "heart",
                                           description: Text("Open one and tap the heart, or touch and hold it in Top or History."))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Show", selection: $kind) {
                    ForEach(TopKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Theme.bg)
            }
            .detailPages()
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: "\(store.filterVersion)|\(kind.rawValue)|\(store.favorites.hashValue)") {
                let found = await store.favoriteItems(kind)
                if Task.isCancelled { return }
                items = found
                ready = true
            }
        }
    }
}
