import SwiftUI
import UniformTypeIdentifiers

/// Opens the Files picker for Spotify's zip or JSON files.
struct ImportButton<Label: View>: View {
    @Environment(HistoryStore.self) private var store
    @State private var picking = false
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button { picking = true } label: { label() }
            .fileImporter(
                isPresented: $picking,
                allowedContentTypes: [.zip, .json],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result, !urls.isEmpty {
                    Task { await store.importFiles(urls) }
                }
            }
    }
}

struct ImportView: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(L10n.appName)
                .font(.largeTitle.bold())

            if store.phase == .importing {
                ProgressView("Reading every song…")
                    .padding(.top, 8)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "On spotify.com, open Account → Privacy settings.")
                    step(2, "Request **Extended streaming history**. Spotify emails it to you, which can take a few weeks.")
                    step(3, "In the Files app, put **my_spotify_data.zip** in On My iPhone → Stream History → **Import**, then come back here.")
                }
                .padding(.horizontal, 28)

                VStack(spacing: 14) {
                    Button {
                        Task { await store.checkImportFolder(force: true) }
                    } label: {
                        Text("Import from folder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Open the Import folder") {
                        if let link = ImportFolder.filesLink { openURL(link) }
                    }
                    ImportButton { Text("Pick a file instead") }
                }
                .padding(.horizontal, 28)
                .padding(.top, 6)
            }
            Spacer()
            Text("Unofficial. Your history stays on your phone.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .padding(.bottom, 8)
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.bold())
                .frame(width: 26, height: 26)
                .background(Circle().fill(Theme.accent.opacity(0.2)))
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
