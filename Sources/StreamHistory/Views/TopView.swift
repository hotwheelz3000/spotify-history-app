import SwiftUI

struct TopView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var kind: TopKind = .songs
    @State private var sort: TopSort = .minutes
    @State private var items: [TopItem] = []

    var body: some View {
        NavigationStack {
            List(items) { item in
                Button {
                    if let url = item.link { openURL(url) }
                } label: {
                    TopRow(item: item, sort: sort, round: kind == .artists)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
            .listStyle(.plain)
            .overlay {
                if items.isEmpty {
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
            .navigationTitle("Top")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: "\(store.filterVersion)|\(kind.rawValue)|\(sort.rawValue)") {
                items = store.top(kind, by: sort)
            }
        }
    }
}

struct TopRow: View {
    let item: TopItem
    let sort: TopSort
    var round = false

    var body: some View {
        HStack(spacing: 12) {
            Text("\(item.rank)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(item.rank <= 3 ? Theme.accent : .secondary)
                .frame(minWidth: 28)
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
