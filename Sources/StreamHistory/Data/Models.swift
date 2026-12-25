import Foundation

/// One song (same title + artist counts as one song, even across album releases).
struct Track: Codable, Sendable, Hashable {
    /// Only music is kept. The others can be in a history saved by build 2.
    enum Kind: String, Codable, Sendable {
        case music, podcast, audiobook
        /// Spotify logged a play but gave no title for it.
        case unknown
    }

    var name: String
    var artist: String
    var album: String
    /// spotify:track:ID, when the export has one (the basic export doesn't).
    var uri: String?
    /// Missing in histories saved by the first version, which only had music.
    var kind: Kind?

    var isMusic: Bool { (kind ?? .music) == .music }
}

/// One play from the history.
struct Play: Sendable, Hashable {
    /// When the play ended, in seconds since 1970 (UTC).
    var ts: Int64
    var ms: Int32
    var track: Int32
    /// Local calendar day as yyyymmdd.
    var day: Int32

    var year: Int { Int(day) / 10_000 }
    var month: Int { Int(day) / 100 % 100 }
}

/// The saved history, stored as columns so it saves and loads quickly.
struct Library: Codable, Sendable {
    var tracks: [Track] = []
    var ts: [Int64] = []
    var ms: [Int32] = []
    var track: [Int32] = []
    var day: [Int32] = []

    var plays: [Play] {
        (0..<ts.count).map { Play(ts: ts[$0], ms: ms[$0], track: track[$0], day: day[$0]) }
    }

    static let fileURL = URL.applicationSupportDirectory.appending(path: "library.json")

    static func load() -> Library? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return (try? JSONDecoder().decode(Library.self, from: data))?.songsOnly()
    }

    /// Without the podcasts, audiobooks and untitled plays that build 2 saved.
    func songsOnly() -> Library {
        guard tracks.contains(where: { !$0.isMusic }) else { return self }
        let keep = ts.indices.filter { tracks[Int(track[$0])].isMusic }
        var songs = self
        songs.ts = keep.map { ts[$0] }
        songs.ms = keep.map { ms[$0] }
        songs.track = keep.map { track[$0] }
        songs.day = keep.map { day[$0] }
        return songs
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

/// A month, a year, or all time.
struct PeriodFilter: Equatable, Sendable {
    var year: Int?
    var month: Int?

    var title: String {
        guard let year else { return "All time" }
        guard let month else { return String(year) }
        return "\(Fmt.monthName(month)) \(String(year))"
    }
}

enum TopKind: String, CaseIterable, Identifiable, Sendable {
    case songs = "Songs", artists = "Artists", albums = "Albums"
    var id: Self { self }
}

enum TopSort: String, CaseIterable, Identifiable, Sendable {
    case minutes = "Minutes", plays = "Plays"
    var id: Self { self }
}

struct TopItem: Identifiable, Sendable {
    let id: Int
    let rank: Int
    let title: String
    let subtitle: String
    let artURI: String?
    let link: URL?
    let ms: Int64
    let count: Int
}

/// One row in History. The id is unique across the whole list, not just its day:
/// SwiftUI mixes up rows (blank days, songs under the wrong day) when ids repeat.
struct HistoryRow: Identifiable, Sendable {
    let id: Int
    let play: Play
}

struct DaySection: Identifiable, Sendable {
    let day: Int32
    let rows: [HistoryRow]
    var id: Int32 { day }

    /// Days with the newest first, from plays in time order.
    static func build(_ plays: [Play], where matches: (Play) -> Bool) -> [DaySection] {
        var sections: [DaySection] = []
        var current: [HistoryRow] = []
        for i in plays.indices.reversed() where matches(plays[i]) {
            if let day = current.last?.play.day, day != plays[i].day {
                sections.append(DaySection(day: day, rows: current))
                current = []
            }
            current.append(HistoryRow(id: i, play: plays[i]))
        }
        if let day = current.last?.play.day { sections.append(DaySection(day: day, rows: current)) }
        return sections
    }
}

struct Stats: Sendable {
    var totalMs: Int64 = 0
    var plays = 0
    var songs = 0
    var artists = 0
    var firstTs: Int64?
    var lastTs: Int64?
    var busiestDay: Int32?
    var busiestDayMs: Int64 = 0
    var topSong: TopItem?
    var topArtist: TopItem?
}
