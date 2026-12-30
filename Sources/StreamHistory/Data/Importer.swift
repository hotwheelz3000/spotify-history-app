import CryptoKit
import Foundation

enum ImportError: LocalizedError {
    case noHistory
    case empty(String)
    case notHistory(String, size: Int)
    case cutOff(String, size: Int)

    var errorDescription: String? {
        switch self {
        case .noHistory:
            return "No listening history found. Pick my_spotify_data.zip or the Streaming_History JSON files "
                + "from Spotify's extended streaming history."
        case .empty(let name):
            return "\(name) is empty (0 bytes). Download it again from Spotify's email."
        case .notHistory(let name, let size):
            return "\(name) (\(Self.sizeText(size))) isn't a zip or a history file. It may be a web page saved "
                + "with the wrong name. Download it again from Spotify's email."
        case .cutOff(let name, let size):
            return "\(name) (\(Self.sizeText(size))) was cut off and nothing in it could be read. "
                + "Download it again and let it finish."
        }
    }

    private static func sizeText(_ size: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

/// One entry from either export. Extended history uses snake_case keys
/// (ts, ms_played, master_metadata_*); the basic export uses endTime, msPlayed.
/// Every field is read on its own, so an odd value never drops the play.
struct RawEntry: Decodable {
    var ts: String?
    var ms = 0
    var kind: Track.Kind = .unknown
    var name = "Unknown title"
    var artist = "No title in Spotify's file"
    var album = ""
    var uri: String?

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: Key.self) else { return }
        func text(_ keys: String...) -> String? {
            for key in keys {
                if let s = try? c.decodeIfPresent(String.self, forKey: Key(key)), !s.isEmpty { return s }
            }
            return nil
        }
        ts = text("ts", "endTime")
        for key in ["ms_played", "msPlayed"] {
            if let v = try? c.decodeIfPresent(Double.self, forKey: Key(key)) {
                ms = Int(min(max(v, 0), Double(Int32.max)))
                break
            }
        }
        if let title = text("master_metadata_track_name", "trackName") {
            kind = .music
            name = title
            artist = text("master_metadata_album_artist_name", "artistName") ?? "Unknown artist"
            album = text("master_metadata_album_album_name") ?? ""
            uri = text("spotify_track_uri")
        } else if let title = text("episode_name", "episodeName") {
            kind = .podcast
            name = title
            artist = text("episode_show_name", "podcastName") ?? "Podcast"
            uri = text("spotify_episode_uri")
        } else if let book = text("audiobook_title") {
            kind = .audiobook
            name = text("audiobook_chapter_title") ?? book
            artist = book
            uri = text("audiobook_chapter_uri", "audiobook_uri")
        }
    }
}

/// What one file held, for the summary after an import.
struct FileReport: Codable, Sendable, Identifiable {
    var id = UUID()
    var name: String
    var plays = 0
    var unreadable = 0
    /// Podcasts, audiobooks and plays with no title.
    var notSongs = 0
    var firstTs: Int64?
    var lastTs: Int64?
    var problem: String?
}

struct ImportReport: Codable, Sendable, Identifiable {
    var id = UUID()
    var files: [FileReport] = []
    /// Plays in the picked files, plays that were new, and the totals afterwards.
    var read = 0
    var added = 0
    var totalPlays = 0
    var totalDays = 0
    var cutOff = false

    var notSongs: Int { files.reduce(0) { $0 + $1.notSongs } }
    var alreadyHad: Int { read - added }
    var hasProblem: Bool { cutOff || files.contains { $0.problem != nil || $0.unreadable > 0 } }
}

enum Importer {
    /// Adds the picked files to `existing`. Every song play is kept, short ones and
    /// music videos too. Podcasts, audiobooks and plays with no title are left out.
    static func build(from urls: [URL], into existing: Library?) throws -> (Library, ImportReport) {
        var builder = LibraryBuilder(existing ?? Library())
        var report = ImportReport()
        var firstError: ImportError?
        var seen: Set<Data> = []  // the same loose file picked twice

        builder.beginSource()
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                try FileReader.read(url) { source in
                    switch source {
                    case .zip(let archive):
                        builder.beginSource()
                        archive.forEachFile { name, data, complete in
                            if !complete { report.cutOff = true }
                            report.files.append(add(data, name: name, complete: complete, to: &builder))
                        }
                        if archive.cutOff { report.cutOff = true }
                        builder.beginSource()
                    case .json(let data):
                        guard seen.insert(Data(SHA256.hash(data: data))).inserted else { return }
                        report.files.append(add(data, name: url.lastPathComponent, complete: true, to: &builder))
                    }
                }
            } catch let error as ImportError {
                firstError = firstError ?? error
                report.files.append(FileReport(name: url.lastPathComponent, problem: error.localizedDescription))
            }
        }

        report.read = builder.read
        report.added = builder.added
        guard report.read > 0 else { throw firstError ?? .noHistory }
        let library = builder.finish()
        report.totalPlays = library.ts.count
        report.totalDays = Set(library.day).count
        return (library, report)
    }

    private static func add(
        _ data: Data, name: String, complete: Bool, to builder: inout LibraryBuilder
    ) -> FileReport {
        var file = FileReport(name: name)
        guard let (entries, whole) = parse(data) else {
            file.problem = "This file couldn't be read."
            return file
        }
        if !whole || !complete { file.problem = "This file is cut off. Later plays are missing." }
        for e in entries {
            guard e.kind == .music else {
                file.notSongs += 1
                continue
            }
            guard let ts = e.ts.flatMap(parseDate) else {
                file.unreadable += 1
                continue
            }
            builder.add(e, ts: ts)
            file.plays += 1
            file.firstTs = min(file.firstTs ?? ts, ts)
            file.lastTs = max(file.lastTs ?? ts, ts)
        }
        return file
    }

    /// The entries in a history file, and whether the file was whole. A cut-off file
    /// gives every entry before the cut.
    static func parse(_ data: Data) -> (entries: [RawEntry], whole: Bool)? {
        let decoder = JSONDecoder()
        if let all = try? decoder.decode([RawEntry].self, from: data) { return (all, true) }
        var end = data.endIndex
        for _ in 0..<20 {
            guard let brace = data[..<end].lastIndex(of: UInt8(ascii: "}")) else { return nil }
            var part = Data(data[...brace])
            part.append(UInt8(ascii: "]"))
            if let some = try? decoder.decode([RawEntry].self, from: part) { return (some, false) }
            end = brace
        }
        return nil
    }

    /// "2023-04-01T18:22:05Z" (extended) or "2023-04-01 18:22" (basic), both UTC.
    static func parseDate(_ s: String) -> Int64? {
        let b = Array(s.utf8)
        guard b.count >= 16 else { return nil }
        func num(_ start: Int, _ len: Int) -> Int? {
            var v = 0
            for k in start..<(start + len) {
                let c = Int(b[k]) - 48
                guard (0...9).contains(c) else { return nil }
                v = v * 10 + c
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
              let h = num(11, 2), let mi = num(14, 2) else { return nil }
        let sec = b.count >= 19 ? (num(17, 2) ?? 0) : 0
        return daysFromCivil(y, mo, d) * 86_400 + Int64(h * 3600 + mi * 60 + sec)
    }

    /// Days since 1970-01-01 for a Gregorian date.
    static func daysFromCivil(_ year: Int, _ m: Int, _ d: Int) -> Int64 {
        let y = m <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return Int64(era * 146_097 + doe - 719_468)
    }
}

/// Collects plays and merges them with the ones already there.
///
/// A source is one zip, or the loose JSON files picked together. Inside a source every
/// row counts, even two identical ones. Between sources (or with the saved history) a
/// play that's already there isn't added again, so importing the same export twice
/// changes nothing.
struct LibraryBuilder {
    private struct Row {
        let ts: Int64
        let ms: Int32
        let track: Int32
    }
    /// Matched to the minute, because the basic export has no seconds.
    private struct RowKey: Hashable {
        let minute: Int64
        let ms: Int32
        let track: Int32
    }

    private var tracks: [Track]
    private var index: [String: Int32] = [:]
    private var rows: [Row] = []
    private var unmatched: [RowKey: Int] = [:]
    private(set) var read = 0
    private(set) var added = 0

    init(_ library: Library) {
        tracks = library.tracks
        for (i, t) in tracks.enumerated() { index[Self.key(t.kind ?? .music, t.name, t.artist)] = Int32(i) }
        rows = library.ts.indices.map { Row(ts: library.ts[$0], ms: library.ms[$0], track: library.track[$0]) }
    }

    private static func key(_ kind: Track.Kind, _ name: String, _ artist: String) -> String {
        kind.rawValue + "\u{1F}" + name.lowercased() + "\u{1F}" + artist.lowercased()
    }

    /// From here on, plays are compared with everything collected so far.
    mutating func beginSource() {
        unmatched = [:]
        unmatched.reserveCapacity(rows.count)
        for r in rows { unmatched[RowKey(minute: r.ts / 60, ms: r.ms, track: r.track), default: 0] += 1 }
    }

    mutating func add(_ e: RawEntry, ts: Int64) {
        read += 1
        let track = trackID(kind: e.kind, name: e.name, artist: e.artist, album: e.album, uri: e.uri)
        let ms = Int32(clamping: e.ms)
        let key = RowKey(minute: ts / 60, ms: ms, track: track)
        if let n = unmatched[key], n > 0 {
            unmatched[key] = n - 1
            return
        }
        rows.append(Row(ts: ts, ms: ms, track: track))
        added += 1
    }

    /// A play from Last.fm. `LastFM.merge` has already left out the ones that are here.
    /// `cover` is Last.fm's picture address for a song Spotify's files don't have; it goes
    /// where the Spotify address would, and the art loader knows the difference.
    mutating func append(name: String, artist: String, album: String, ts: Int64, ms: Int32, cover: String? = nil) {
        let track = trackID(kind: .music, name: name, artist: artist, album: album, uri: cover)
        rows.append(Row(ts: ts, ms: ms, track: track))
        added += 1
    }

    private mutating func trackID(
        kind: Track.Kind, name: String, artist: String, album: String, uri: String?
    ) -> Int32 {
        let key = Self.key(kind, name, artist)
        if let existing = index[key] {
            let i = Int(existing)
            if tracks[i].uri == nil, let uri { tracks[i].uri = uri }
            if tracks[i].album.isEmpty, !album.isEmpty { tracks[i].album = album }
            return existing
        }
        let id = Int32(tracks.count)
        index[key] = id
        tracks.append(Track(name: name, artist: artist, album: album, uri: uri, kind: kind))
        return id
    }

    func finish() -> Library {
        let sorted = rows.sorted { $0.ts != $1.ts ? $0.ts < $1.ts : $0.track < $1.track }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        var bucketDay: [Int64: Int32] = [:]  // 15-minute buckets -> local day

        var lib = Library()
        lib.tracks = tracks
        lib.ts = sorted.map(\.ts)
        lib.ms = sorted.map(\.ms)
        lib.track = sorted.map(\.track)
        lib.day = sorted.map { row in
            let bucket = row.ts / 900
            if let d = bucketDay[bucket] { return d }
            let date = Date(timeIntervalSince1970: TimeInterval(row.ts))
            let c = cal.dateComponents([.year, .month, .day], from: date)
            let d = Int32((c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0))
            bucketDay[bucket] = d
            return d
        }
        return lib
    }
}
