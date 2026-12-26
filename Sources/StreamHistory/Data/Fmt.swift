import Foundation

enum Fmt {
    /// "3:21"
    static func duration(_ ms: Int32) -> String {
        let s = Int(ms) / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "45 min", "12.5 hrs", "1,204 hrs"
    static func listening(_ ms: Int64) -> String {
        let mins = ms / 60_000
        if mins < 60 { return "\(mins) min" }
        let hrs = Double(ms) / 3_600_000
        if hrs < 100 { return String(format: "%.1f hrs", hrs) }
        return "\(Int(hrs).formatted()) hrs"
    }

    /// "1,234 min"
    static func minutes(_ ms: Int64) -> String {
        "\((ms / 60_000).formatted()) min"
    }

    static func plays(_ n: Int) -> String {
        n == 1 ? "1 play" : "\(n.formatted()) plays"
    }

    static func time(_ ts: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(ts)).formatted(date: .omitted, time: .shortened)
    }

    static func date(_ ts: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(ts)).formatted(date: .abbreviated, time: .omitted)
    }

    static func date(fromDay day: Int32) -> Date {
        var c = DateComponents()
        c.year = Int(day) / 10_000
        c.month = Int(day) / 100 % 100
        c.day = Int(day) % 100
        return Calendar.current.date(from: c) ?? .now
    }

    /// "Mon, Mar 4, 2024"
    static func dayTitle(_ day: Int32) -> String {
        date(fromDay: day).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    /// yyyymmdd for a date on this phone's calendar.
    static func dayNumber(_ date: Date) -> Int32 {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return Int32((c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0))
    }

    static func monthName(_ m: Int) -> String {
        let names = Calendar.current.monthSymbols
        return names.indices.contains(m - 1) ? names[m - 1] : "\(m)"
    }
}

enum SpotifyLink {
    /// The part of open.spotify.com for a URI: "spotify:track:ID" -> "track/ID".
    static func path(_ uri: String?) -> String? {
        guard let parts = uri?.split(separator: ":"), parts.count == 3, parts[0] == "spotify",
              ["track", "episode", "show"].contains(parts[1]) else { return nil }
        return "\(parts[1])/\(parts[2])"
    }

    /// Opens the song or episode in the Spotify app (or the web if it isn't installed).
    static func url(for track: Track) -> URL? {
        if let path = path(track.uri) {
            return URL(string: "https://open.spotify.com/\(path)")
        }
        if track.kind == .unknown { return nil }
        return search(track.name + " " + track.artist)
    }

    static func search(_ text: String) -> URL? {
        let cleaned = text.replacingOccurrences(of: "/", with: " ")
        guard let q = cleaned.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://open.spotify.com/search/\(q)")
    }
}

enum YouTubeMusicLink {
    /// Opens a search in the YouTube Music app (or the web if it isn't installed).
    /// Spotify's history has no YouTube ids, so it can't go straight to the song.
    static func search(_ text: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?/")
        guard let q = text.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://music.youtube.com/search?q=\(q)")
    }
}
