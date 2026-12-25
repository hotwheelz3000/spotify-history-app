import Photos
import SwiftUI

/// A year's top songs, artists and hours, drawn as an image to save or share.
struct RecapView: View {
    @Environment(HistoryStore.self) private var store
    @State private var year: Int?
    @State private var image: UIImage?
    @State private var saving = false
    @State private var message: String?

    private var selected: Int { year ?? store.filter.year ?? store.years.last ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("Recap of \(String(selected))")
                    Button {
                        save(image)
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                    ShareLink(item: Image(uiImage: image),
                              preview: SharePreview("My \(String(selected))", image: Image(uiImage: image)))
                } else {
                    ProgressView("Making your recap…").padding(.top, 120)
                }
            }
            .padding()
        }
        .navigationTitle("Year recap")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(store.years.reversed(), id: \.self) { y in
                        Button(String(y)) { year = y }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(String(selected)).fontWeight(.semibold)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold))
                    }
                }
            }
        }
        .task(id: selected) { await draw(selected) }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func draw(_ year: Int) async {
        image = nil
        let recap = await store.recap(year)
        var covers: [String: UIImage] = [:]
        for uri in (recap.songs + recap.artists).compactMap(\.artURI) where covers[uri] == nil {
            covers[uri] = await ArtImages.shared.image(for: uri)
            if Task.isCancelled { return }
        }
        let renderer = ImageRenderer(content: RecapCard(recap: recap, covers: covers))
        renderer.scale = 3
        renderer.isOpaque = true
        image = renderer.uiImage
    }

    private func save(_ image: UIImage) {
        guard let png = image.pngData() else { return }
        saving = true
        Task {
            message = await PhotoSaver.save(png)
            saving = false
        }
    }
}

/// Photos calls back on its own thread, so this stays off the main actor.
enum PhotoSaver {
    static func save(_ png: Data) async -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return "Stream History can't add to Photos. Turn it on in Settings > Privacy & Security > Photos."
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            return "Saved to Photos"
        } catch {
            return "Couldn't save the image. \(error.localizedDescription)"
        }
    }
}

/// 360 x 640 points, drawn at 3x (1080 x 1920).
struct RecapCard: View {
    let recap: Recap
    let covers: [String: UIImage]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("My year in music")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(String(recap.year))
                .font(.system(size: 52, weight: .heavy))
                .foregroundStyle(.white)
            HStack(alignment: .top) {
                number(Fmt.listening(recap.stats.totalMs), "listened")
                number(recap.stats.plays.formatted(), "plays")
                number(recap.stats.songs.formatted(), "songs")
                number(recap.stats.artists.formatted(), "artists")
            }
            .padding(.bottom, 14)
            list("Top songs", recap.songs, corner: 5, subtitles: true)
            Spacer(minLength: 10)
            list("Top artists", recap.artists, corner: 16, subtitles: false)
            Spacer(minLength: 8)
            Text("Stream History")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(20)
        .frame(width: 360, height: 640, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(red: 0.04, green: 0.22, blue: 0.14), .black],
                                   startPoint: .top, endPoint: .center))
        .environment(\.colorScheme, .dark)
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ title: String, _ items: [TopItem], corner: CGFloat, subtitles: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.accent)
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Text("\(item.rank)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 12)
                    cover(item, corner: corner)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        if subtitles {
                            Text(item.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(Fmt.minutes(item.ms)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                }
            }
        }
    }

    private func cover(_ item: TopItem, corner: CGFloat) -> some View {
        ZStack {
            Color.white.opacity(0.1)
            if let art = item.artURI.flatMap({ covers[$0] }) {
                Image(uiImage: art).resizable().scaledToFill()
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }
}
