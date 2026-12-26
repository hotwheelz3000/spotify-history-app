import Foundation

/// Finds a song on YouTube Music. Spotify's history has no YouTube ids, so this asks
/// YouTube Music's own search, the way its website does. That isn't an official API:
/// if it ever stops answering, the button opens a search instead.
enum YouTubeMusic {
    struct Match: Equatable, Sendable {
        let id: String
        let title: String
        let artist: String
    }

    /// Opens in the YouTube Music app, or on the web if it isn't installed.
    static func songURL(_ id: String) -> URL? { URL(string: "https://music.youtube.com/watch?v=\(id)") }

    static func searchURL(_ text: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?/")
        guard let q = text.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "https://music.youtube.com/search?q=\(q)")
    }

    /// The same song on YouTube Music, or nil if there's no good match or no answer.
    static func find(title: String, artist: String) async -> Match? {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20260101.01.00", "hl": "en"]],
            "query": "\(title) \(artist)",
            "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA==",  // the Songs filter
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return best(songs(in: data), title: title, artist: artist)
    }

    /// The songs in a search answer, in order.
    static func songs(in data: Data) -> [Match] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var found: [Match] = []
        func walk(_ node: Any) {
            if let list = node as? [Any] {
                list.forEach(walk)
            } else if let object = node as? [String: Any] {
                if let row = object["musicResponsiveListItemRenderer"] as? [String: Any] {
                    if let song = song(row) { found.append(song) }
                } else {
                    // Sorted, so the order is the same every time.
                    for key in object.keys.sorted() { object[key].map(walk) }
                }
            }
        }
        walk(json)
        return found
    }

    private static func song(_ row: [String: Any]) -> Match? {
        guard let id = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String,
              let columns = row["flexColumns"] as? [[String: Any]] else { return nil }
        let texts = columns.map { column -> String in
            let cell = column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
            let runs = (cell?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        guard texts.count >= 2, !id.isEmpty else { return nil }
        return Match(id: id, title: texts[0], artist: texts[1])  // "Artist & Artist • Album • 3:09"
    }

    /// The first song with the right title and artist. Other versions (live, remix…)
    /// only count when that's the version that was played.
    static func best(_ songs: [Match], title: String, artist: String) -> Match? {
        let wanted = plain(title)
        let by = letters(artist)
        guard !wanted.isEmpty else { return nil }
        return songs.first { song in
            let title2 = plain(song.title)
            return title2 == wanted && versions(song.title) == versions(title)
                && (by.isEmpty || letters(song.artist).contains(by))
        }
    }

    private static let versionWords: Set<String> = [
        "live", "remix", "acoustic", "instrumental", "karaoke", "sped", "slowed", "cover", "demo", "remaster",
        "remastered", "edit", "mix", "chopped", "screwed", "acapella",
    ]

    private static func words(_ text: String) -> [String] {
        Prep.fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func letters(_ text: String) -> String { words(text).joined() }

    /// Remasters are the same recording, so they don't count as another version.
    private static func versions(_ title: String) -> Set<String> {
        versionWords.intersection(words(title)).subtracting(["remaster", "remastered"])
    }

    /// The title without "(feat. X)", "[Remix]" or " - Live" parts.
    private static func plain(_ title: String) -> String {
        var out = ""
        var depth = 0
        for c in title {
            if "([".contains(c) { depth += 1 } else if ")]".contains(c) { depth = max(0, depth - 1) } else if depth == 0 { out.append(c) }
        }
        for mark in [" - ", " feat. ", " ft. "] {
            if let cut = out.range(of: mark, options: .caseInsensitive), cut.lowerBound > out.startIndex {
                out = String(out[..<cut.lowerBound])
            }
        }
        let short = letters(out)
        return short.isEmpty ? letters(title) : short
    }
}
