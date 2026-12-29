import Foundation

/// One play from Last.fm's recent tracks.
struct Scrobble: Codable, Sendable, Hashable {
    var name: String
    var artist: String
    var album: String
    /// When the play started, in seconds since 1970 (UTC). Spotify's files give the end.
    var start: Int64

    /// Same song at the same second.
    var key: String { "\(start)\u{1F}\(name.lowercased())\u{1F}\(artist.lowercased())" }
}

/// The Last.fm plays, kept apart from Spotify's files. They're mixed in when the app
/// loads, so a newer Spotify export always wins where the two overlap.
struct ScrobbleStore: Codable, Sendable {
    var items: [Scrobble] = []

    static let fileURL = URL.applicationSupportDirectory.appending(path: "lastfm.json")

    static func load() -> ScrobbleStore {
        guard let data = try? Data(contentsOf: fileURL) else { return ScrobbleStore() }
        return (try? JSONDecoder().decode(ScrobbleStore.self, from: data)) ?? ScrobbleStore()
    }

    /// Adds the ones it doesn't have. Returns how many were new.
    @discardableResult
    mutating func add(_ new: [Scrobble]) -> Int {
        var have = Set(items.map(\.key))
        let before = items.count
        for s in new where have.insert(s.key).inserted { items.append(s) }
        items.sort { $0.start < $1.start }
        return items.count - before
    }

    func save() throws {
        try FileManager.default.createDirectory(
            at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.fileURL, options: .atomic)
    }

    static func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

enum LastFM {
    enum SyncError: LocalizedError {
        case badKey, noUser(String), privateProfile, busy, offline, other(String)

        var errorDescription: String? {
            switch self {
            case .badKey: return "Last.fm didn't accept that API key. Check it in Settings."
            case .noUser(let name): return "Last.fm has no user named \(name)."
            case .privateProfile: return "That Last.fm profile keeps its recent plays private."
            case .busy: return "Last.fm is busy. Try again in a minute."
            case .offline: return "Couldn't reach Last.fm. Check your connection."
            case .other(let text): return "Last.fm: \(text)"
            }
        }
    }

    struct Page: Sendable {
        var scrobbles: [Scrobble]
        var totalPages: Int
    }

    /// Plays are matched to Spotify's when the same song starts within this many seconds.
    static let sameStart: Int64 = 120
    /// Listening time for a song only known from Last.fm.
    static let usualLength: Int32 = 210_000

    static func url(user: String, key: String, from: Int64, page: Int) -> URL? {
        var c = URLComponents(string: "https://ws.audioscrobbler.com/2.0/")
        c?.queryItems = [
            URLQueryItem(name: "method", value: "user.getrecenttracks"),
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "api_key", value: key),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: "200"),
            URLQueryItem(name: "from", value: String(max(from, 0))),
            URLQueryItem(name: "page", value: String(page)),
        ]
        return c?.url
    }

    /// Reads one page. The song playing right now has no date yet, so it's left out.
    static func parse(_ data: Data, user: String = "") throws -> Page {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SyncError.other("an answer that couldn't be read.")
        }
        if let code = root["error"] as? Int {
            switch code {
            case 10, 26: throw SyncError.badKey
            case 6: throw SyncError.noUser(user)
            case 17: throw SyncError.privateProfile
            case 8, 11, 16, 29: throw SyncError.busy
            default: throw SyncError.other(root["message"] as? String ?? "error \(code)")
            }
        }
        guard let recent = root["recenttracks"] as? [String: Any] else {
            throw SyncError.other("an answer with no plays in it.")
        }
        let attr = recent["@attr"] as? [String: Any]
        let total = Int(text(attr?["totalPages"]) ?? "") ?? 1

        // One play comes as an object, more as a list.
        let rows: [[String: Any]]
        if let list = recent["track"] as? [[String: Any]] {
            rows = list
        } else if let one = recent["track"] as? [String: Any] {
            rows = [one]
        } else {
            rows = []
        }
        let scrobbles = rows.compactMap { row -> Scrobble? in
            guard let date = row["date"] as? [String: Any], let uts = text(date["uts"]).flatMap({ Int64($0) }),
                  let name = text(row["name"]), !name.isEmpty else { return nil }
            let artist = row["artist"] as? [String: Any]
            let album = row["album"] as? [String: Any]
            return Scrobble(
                name: name,
                artist: text(artist?["#text"]) ?? text(artist?["name"]) ?? "Unknown artist",
                album: text(album?["#text"]) ?? "",
                start: uts)
        }
        return Page(scrobbles: scrobbles, totalPages: max(total, 1))
    }

    private static func text(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    /// Every play since `from`, a page of 200 at a time.
    static func fetch(
        user: String, key: String, from: Int64,
        progress: @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> [Scrobble] {
        var all: [Scrobble] = []
        var page = 1
        var total = 1
        repeat {
            guard let url = url(user: user, key: key, from: from, page: page) else { throw SyncError.badKey }
            let data: Data
            do {
                (data, _) = try await URLSession.shared.data(from: url)
            } catch {
                throw SyncError.offline
            }
            let got = try parse(data, user: user)
            all += got.scrobbles
            total = got.totalPages
            await progress(page, total)
            page += 1
            if page <= total { try? await Task.sleep(for: .milliseconds(220)) }
        } while page <= total && page <= 1_000
        return all
    }

    /// Spotify's plays with the Last.fm ones mixed in. A Last.fm play of a song that
    /// Spotify's files already have, starting within two minutes, is the same play and
    /// is left out. Listening time for the rest is the song's usual length.
    static func merge(_ scrobbles: [Scrobble], into lib: Library) -> Library {
        guard !scrobbles.isEmpty else { return lib }
        func key(_ name: String, _ artist: String) -> String {
            name.lowercased() + "\u{1F}" + artist.lowercased()
        }
        let earliest = (scrobbles.map(\.start).min() ?? 0) - 900
        var starts: [String: [Int64]] = [:]
        var lengths: [String: (sum: Int64, count: Int64)] = [:]
        for i in lib.ts.indices {
            let t = lib.tracks[Int(lib.track[i])]
            let k = key(t.name, t.artist)
            let ms = lib.ms[i]
            if ms >= 30_000 {
                lengths[k, default: (0, 0)].sum += Int64(ms)
                lengths[k, default: (0, 0)].count += 1
            }
            if lib.ts[i] >= earliest { starts[k, default: []].append(lib.ts[i] - Int64(ms) / 1000) }
        }

        var builder = LibraryBuilder(lib)
        for s in scrobbles.sorted(by: { $0.start < $1.start }) {
            let k = key(s.name, s.artist)
            if starts[k, default: []].contains(where: { abs($0 - s.start) <= sameStart }) { continue }
            let ms = lengths[k].map { Int32(clamping: $0.sum / $0.count) } ?? usualLength
            builder.append(name: s.name, artist: s.artist, album: s.album,
                           ts: s.start + Int64(ms) / 1000, ms: ms)
            starts[k, default: []].append(s.start)
        }
        return builder.finish()
    }
}
