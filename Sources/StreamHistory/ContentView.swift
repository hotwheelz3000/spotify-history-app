import SwiftUI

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
                        .tabItem { Label("Overview", systemImage: "house.fill") }
                        .themedTabBar()
                    TopView()
                        .tabItem { Label("Top", systemImage: "chart.bar.fill") }
                        .themedTabBar()
                    HistoryView()
                        .tabItem { Label("History", systemImage: "clock.fill") }
                        .themedTabBar()
                    FavoritesView()
                        .tabItem { Label("Favorites", systemImage: "heart.fill") }
                        .themedTabBar()
                }
            }
        }
        .environment(store)
        .font(.app(16))
        .foregroundStyle(Theme.text)
        .background(Theme.bg.ignoresSafeArea())
        .tint(Theme.accent)
        .preferredColorScheme(Theme.scheme)
        .task {
            await store.load()
            await store.checkImportFolder(force: false)
            await store.syncLastFM(manual: false)
        }
        .task(id: scenePhase == .active) {
            // While the app is open, check Last.fm's Now playing every 30 seconds.
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.refreshNowPlaying()
                try? await Task.sleep(for: .seconds(30))
            }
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

extension View {
    /// The tab bar in the theme's background, with a heavy shadow above it.
    @MainActor
    func themedTabBar() -> some View {
        toolbarBackground(Theme.bg, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}
