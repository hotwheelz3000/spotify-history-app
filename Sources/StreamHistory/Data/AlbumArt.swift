import SwiftUI
import UIKit

/// Album covers in memory, for the screens.
@MainActor
final class ArtImages {
    static let shared = ArtImages()
    private let cache = NSCache<NSString, UIImage>()

    func cached(_ uri: String?) -> UIImage? {
        if let uri, uri.hasPrefix("https://") { return cache.object(forKey: uri as NSString) }
        guard let id = SpotifyLink.path(uri) else { return nil }
        return cache.object(forKey: id as NSString)
    }

    func image(for uri: String?) async -> UIImage? {
        if let uri, uri.hasPrefix("https://"), let url = URL(string: uri) {
            if let img = cache.object(forKey: uri as NSString) { return img }
            guard let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) else { return nil }
            cache.setObject(img, forKey: uri as NSString)
            return img
        }
        guard let id = SpotifyLink.path(uri) else { return nil }
        if let img = cache.object(forKey: id as NSString) { return img }
        guard let data = await ArtFetcher.shared.data(for: id), let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: id as NSString)
        return img
    }
}

/// Gets covers from Spotify's public link preview (oEmbed, no login) and keeps them on disk.
actor ArtFetcher {
    static let shared = ArtFetcher()

    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var failed: Set<String> = []
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let maxRunning = 6
    private let dir: URL

    init() {
        dir = URL.cachesDirectory.appending(path: "art", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func data(for id: String) async -> Data? {
        if failed.contains(id) { return nil }
        if let task = inFlight[id] { return await task.value }
        let file = dir.appending(path: Self.fileName(id))
        let task = Task<Data?, Never> { await self.fetch(id: id, file: file) }
        inFlight[id] = task
        let result = await task.value
        inFlight[id] = nil
        if result == nil { failed.insert(id) }
        return result
    }

    /// "track/ID" -> "ID.jpg" (the name covers already saved on the phone have), "episode/ID" -> "episode-ID.jpg".
    private static func fileName(_ id: String) -> String {
        let name = id.hasPrefix("track/") ? String(id.dropFirst(6)) : id.replacingOccurrences(of: "/", with: "-")
        return name + ".jpg"
    }

    private func fetch(id: String, file: URL) async -> Data? {
        if let d = try? Data(contentsOf: file) { return d }
        await acquire()
        let d = await Self.download(id: id)
        release()
        if let d { try? d.write(to: file, options: .atomic) }
        return d
    }

    private func acquire() async {
        if running < maxRunning {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }

    private struct OEmbed: Decodable {
        let thumbnailURL: String?
        enum CodingKeys: String, CodingKey { case thumbnailURL = "thumbnail_url" }
    }

    private static func download(id: String) async -> Data? {
        guard let page = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/\(id)") else {
            return nil
        }
        do {
            let (json, r1) = try await URLSession.shared.data(from: page)
            guard (r1 as? HTTPURLResponse)?.statusCode == 200,
                  let thumb = try JSONDecoder().decode(OEmbed.self, from: json).thumbnailURL,
                  let url = URL(string: thumb) else { return nil }
            let (img, r2) = try await URLSession.shared.data(from: url)
            guard (r2 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return img
        } catch {
            return nil
        }
    }
}

/// A square album cover, or a music note until it loads.
struct ArtView: View {
    let uri: String?
    var size: CGFloat = 52
    var corner: CGFloat = 6

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner).fill(Theme.row)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .task(id: uri) {
            image = ArtImages.shared.cached(uri)
            if image == nil { image = await ArtImages.shared.image(for: uri) }
        }
    }
}
