import Foundation
import ZIPFoundation

enum ImportError: LocalizedError {
    case noHistory

    var errorDescription: String? {
        "No listening history found. Pick my_spotify_data.zip or the Streaming_History_Audio JSON files from Spotify's extended streaming history."
    }
}

/// One entry from either export. Extended history uses snake_case keys
/// (ts, ms_played, master_metadata_*); the basic export uses endTime, msPlayed.
private struct RawEntry: Decodable {
    let ts: String?
    let msPlayed: Int?
    let track: String?
    let artist: String?
    let album: String?
    let uri: String?
    let endTime: String?
    let artistName: String?
    let trackName: String?
    let msPlayedBasic: Int?

    enum CodingKeys: String, CodingKey {
        case ts
        case msPlayed = "ms_played"
        case track = "master_metadata_track_name"
        case artist = "master_metadata_album_artist_name"
        case album = "master_metadata_album_album_name"
        case uri = "spotify_track_uri"
        case endTime, artistName, trackName
        case msPlayedBasic = "msPlayed"
    }
}

enum Importer {
    /// Music history files in Spotify's exports (podcast and video files are skipped).
    static func isHistoryFile(_ name: String) -> Bool {
        let n = name.lowercased()
        guard n.hasSuffix(".json") else { return false }
        if n.hasPrefix("streaming_history_audio") { return true }
        if n.hasPrefix("streaminghistory") && !n.contains("podcast") && !n.contains("video") { return true }
        return false
    }

    static func build(from urls: [URL]) throws -> Library {
        var blobs: [Data] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            switch url.pathExtension.lowercased() {
            case "zip":
                let archive = try Archive(url: url, accessMode: .read)
                for entry in archive where entry.type == .file {
                    let name = (entry.path as NSString).lastPathComponent
                    guard isHistoryFile(name) else { continue }
                    var data = Data()
                    _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
                    blobs.append(data)
                }
            case "json":
                blobs.append(try Data(contentsOf: url))
            default:
                continue
            }
        }

        let decoder = JSONDecoder()
        var tracks: [Track] = []
        var index: [String: Int32] = [:]
        var rows: [(ts: Int64, ms: Int32, track: Int32)] = []

        for data in blobs {
            guard let entries = try? decoder.decode([RawEntry].self, from: data) else { continue }
            rows.reserveCapacity(rows.count + entries.count)
            for e in entries {
                guard let name = e.track ?? e.trackName, !name.isEmpty,
                      let artist = e.artist ?? e.artistName else { continue }
                guard let ts = (e.ts ?? e.endTime).flatMap(parseDate) else { continue }
                let ms = Int32(clamping: e.msPlayed ?? e.msPlayedBasic ?? 0)
                let key = name.lowercased() + "\u{1F}" + artist.lowercased()
                let id: Int32
                if let existing = index[key] {
                    id = existing
                    let i = Int(id)
                    if tracks[i].uri == nil, let uri = e.uri { tracks[i].uri = uri }
                    if tracks[i].album.isEmpty, let album = e.album { tracks[i].album = album }
                } else {
                    id = Int32(tracks.count)
                    index[key] = id
                    tracks.append(Track(name: name, artist: artist, album: e.album ?? "", uri: e.uri))
                }
                rows.append((ts, ms, id))
            }
        }
        guard !rows.isEmpty else { throw ImportError.noHistory }

        rows.sort { $0.ts != $1.ts ? $0.ts < $1.ts : $0.track < $1.track }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        var bucketDay: [Int64: Int32] = [:]  // 15-minute buckets -> local day
        func dayKey(_ ts: Int64) -> Int32 {
            let bucket = ts / 900
            if let d = bucketDay[bucket] { return d }
            let c = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: TimeInterval(ts)))
            let d = Int32((c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0))
            bucketDay[bucket] = d
            return d
        }

        var lib = Library()
        lib.tracks = tracks
        lib.ts.reserveCapacity(rows.count)
        lib.ms.reserveCapacity(rows.count)
        lib.track.reserveCapacity(rows.count)
        lib.day.reserveCapacity(rows.count)
        var last: (ts: Int64, track: Int32)?
        for r in rows {
            // The same file picked twice: skip exact repeats.
            if let last, last.ts == r.ts, last.track == r.track { continue }
            last = (r.ts, r.track)
            lib.ts.append(r.ts)
            lib.ms.append(r.ms)
            lib.track.append(r.track)
            lib.day.append(dayKey(r.ts))
        }
        return lib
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
