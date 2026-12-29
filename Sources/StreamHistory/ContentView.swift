import SwiftUI

enum Theme {
    static let accent = Color(red: 0.16, green: 0.84, blue: 0.50)
}

struct ContentView: View {
    @State private var store = HistoryStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var store = store
        Group {
            switch store.phase {
            case .loading:
                ProgressView()
            case .empty, .importing:
                ImportView()
            case .ready:
                TabView {
                    OverviewView()
                        .tabItem { Label("Overview", systemImage: "chart.bar.fill") }
                    TopView()
                        .tabItem { Label("Top", systemImage: "list.number") }
                    HistoryView()
                        .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                    FavoritesView()
                        .tabItem { Label("Favorites", systemImage: "heart.fill") }
                }
            }
        }
        .environment(store)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .task {
            await store.load()
            await store.checkImportFolder(force: false)
            await store.syncLastFM(manual: false)
        }
        .onChange(of: scenePhase) { _, now in
            if now == .active {
                Task {
                    await store.checkImportFolder(force: false)
                    await store.syncLastFM(manual: false)
                }
            }
        }
        .sheet(item: $store.report) { ReportView(report: $0) }
        .alert("Couldn't import", isPresented: $store.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}
