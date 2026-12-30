import Foundation

// Everything worked out from the plays. None of it touches the screen, so the store
// runs it off the main thread and Checks/ can test it.

/// A page about one song, artist or album.
enum Detail: Hashable, Sendable {
    case song(Int), artist(Int), album(Int)
}

struct YearCount: Identifiable, Sendable {
    let year: Int
    let plays: Int
    var id: Int { year }
}

struct DetailInfo: Sendable {
    let title: String
    let subtitle: String
    let artURI: String?
    let link: URL?
    /// The song's or album's artist page.
    let artist: Detail?
    let plays: Int
    let ms: Int64
    let firstTs: Int64
    let lastTs: Int64
    let years: [YearCount]
    /// Most played songs, for artists and albums.
    let songs: [TopItem]
    let days: [DaySection]
    let streak: Streak
    /// Plays by the hour they started (0 is midnight) and by weekday (0 is Monday).
    let hours: [Int]
    let weekdays: [Int]
}

/// Days in a row with at least one play.
struct Streak: Sendable, Equatable {
    var longest = 0
    /// The last day of the longest streak.
    var longestEnd: Int32?
    /// The streak that reaches today or yesterday, or 0.
    var current = 0
}

/// A song played a lot that hasn't been played in a long time.
struct Forgotten: Identifiable, Sendable {
    let item: TopItem
    let lastTs: Int64
    var id: Int { item.id }
}

/// A day page, opened from a date on a song, artist or album page.
struct DayLink: Hashable, Sendable {
    let day: Int32
    /// The song to mark on the page.
    var track: Int32?
}

struct NewFind: Identifiable, Sendable {
    let item: TopItem
    let firstTs: Int64
    var id: Int { item.id }
}

struct NewFinds: Sendable {
    var songs: [NewFind] = []
    var artists: [NewFind] = []
}

struct Recap: Sendable {
    let year: Int
    let stats: Stats
    let songs: [TopItem]
    let artists: [TopItem]
}

extension Prepared {
    func artistName(_ track: Int) -> String { artists[Int(artistOf[track])] }

    /// Every play, or only the ones 30 seconds and up.
    func plays(hideShort: Bool) -> [Play] {
        hideShort ? plays.filter { $0.ms >= 30_000 || $0.ms == LastFM.unknownLength } : plays
    }

    // MARK: Top lists

    func top(_ kind: TopKind, by sort: TopSort, in plays: [Play], limit: Int = .max) -> [TopItem] {
        var songMs = [Int64](repeating: 0, count: tracks.count)
        var songCount = [Int](repeating: 0, count: tracks.count)
        for p in plays {
            songMs[Int(p.track)] += Int64(p.ms)
            songCount[Int(p.track)] += 1
        }

        var ms = songMs
        var count = songCount
        var bestTrack = Array(tracks.indices)  // the most played song of each group, for its cover
        if kind != .songs {
            let groups = kind == .artists ? artists.count : albums.count
            let groupOf = kind == .artists ? artistOf : albumOf
            ms = [Int64](repeating: 0, count: groups)
            count = [Int](repeating: 0, count: groups)
            bestTrack = [Int](repeating: -1, count: groups)
            for t in tracks.indices where songCount[t] > 0 {
                let g = Int(groupOf[t])
                guard g >= 0 else { continue }
                ms[g] += songMs[t]
                count[g] += songCount[t]
                if bestTrack[g] < 0 || songMs[t] > songMs[bestTrack[g]] { bestTrack[g] = t }
            }
        }

        let order = ms.indices.filter { count[$0] > 0 }.sorted { a, b in
            switch sort {
            case .minutes: return ms[a] != ms[b] ? ms[a] > ms[b] : count[a] > count[b]
            case .plays: return count[a] != count[b] ? count[a] > count[b] : ms[a] > ms[b]
            }
        }
        return order.prefix(limit).enumerated().map { rank, i in
            item(kind, i, rank: rank + 1, best: bestTrack[i], ms: ms[i], count: count[i])
        }
    }

    private func item(_ kind: TopKind, _ i: Int, rank: Int, best: Int, ms: Int64, count: Int) -> TopItem {
        let bestSong = best >= 0 ? tracks[best] : nil
        let title: String
        let subtitle: String
        let key: String
        let detail: Detail
        switch kind {
        case .songs:
            (title, subtitle, key, detail) = (tracks[i].name, tracks[i].artist, searchKeys[i], .song(i))
        case .artists:
            title = artists[i]
            subtitle = bestSong.map { "Top song: \($0.name)" } ?? ""
            (key, detail) = (Prep.fold(title), .artist(i))
        case .albums:
            (title, subtitle) = (albums[i].name, albums[i].artist)
            (key, detail) = (Prep.fold(title + " " + subtitle), .album(i))
        }
        return TopItem(id: i, rank: rank, title: title, subtitle: subtitle, searchKey: key,
                       artURI: bestSong?.uri, detail: detail, ms: ms, count: count)
    }

    // MARK: Favorites

    /// Saved by name rather than number, so favorites survive deleting and importing again.
    func favoriteKey(_ detail: Detail) -> String? {
        let parts: [String]
        switch detail {
        case .song(let i):
            guard tracks.indices.contains(i) else { return nil }
            parts = ["song", tracks[i].name, tracks[i].artist]
        case .artist(let i):
            guard artists.indices.contains(i) else { return nil }
            parts = ["artist", artists[i]]
        case .album(let i):
            guard albums.indices.contains(i) else { return nil }
            parts = ["album", albums[i].name, albums[i].artist]
        }
        return parts.joined(separator: "\u{1F}").lowercased()
    }

    /// The favorites of one kind, in the order of `keys`.
    func favorites(_ kind: TopKind, keys: [String], in plays: [Play]) -> [TopItem] {
        let place = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return top(kind, by: .plays, in: plays)
            .compactMap { item in favoriteKey(item.detail).flatMap { place[$0] }.map { (item, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    // MARK: Overview

    func stats(_ plays: [Play]) -> Stats {
        var s = Stats()
        var seenTrack = [Bool](repeating: false, count: tracks.count)
        var seenArtist = [Bool](repeating: false, count: artists.count)
        var day: Int32 = -1
        var dayMs: Int64 = 0
        func closeDay() {
            if day >= 0, dayMs > s.busiestDayMs {
                s.busiestDayMs = dayMs
                s.busiestDay = day
            }
        }
        for p in plays {
            s.totalMs += Int64(p.ms)
            let t = Int(p.track)
            if !seenTrack[t] {
                seenTrack[t] = true
                s.songs += 1
                let a = Int(artistOf[t])
                if !seenArtist[a] {
                    seenArtist[a] = true
                    s.artists += 1
                }
            }
            if p.day != day {
                closeDay()
                day = p.day
                dayMs = 0
            }
            dayMs += Int64(p.ms)
        }
        closeDay()
        s.plays = plays.count
        s.firstTs = plays.first?.ts
        s.lastTs = plays.last?.ts
        s.topSong = top(.songs, by: .minutes, in: plays, limit: 1).first
        s.topArtist = top(.artists, by: .minutes, in: plays, limit: 1).first
        return s
    }

    // MARK: History

    func sections(_ plays: [Play], search: String) -> [DaySection] {
        let words = Prep.fold(search).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return DaySection.build(plays) { _ in true } }
        let matches = searchKeys.map { key in words.allSatisfy { key.contains($0) } }
        return DaySection.build(plays) { matches[Int($0.track)] }
    }

    /// The same month and day in every year, newest year first.
    func onThisDay(month: Int, day: Int, in plays: [Play]) -> [DaySection] {
        let wanted = Int32(month * 100 + day)
        return DaySection.build(plays) { $0.day % 10_000 == wanted }
    }

    // MARK: Song, artist and album pages

    func info(_ detail: Detail, in all: [Play], today: Int32 = Fmt.dayNumber(.now)) -> DetailInfo? {
        let plays: [Play]
        let title: String
        var subtitle = ""
        var artist: Detail?
        var link: URL?
        switch detail {
        case .song(let i):
            guard tracks.indices.contains(i) else { return nil }
            plays = all.filter { Int($0.track) == i }
            title = tracks[i].name
            subtitle = tracks[i].artist
            artist = .artist(Int(artistOf[i]))
            link = SpotifyLink.url(for: tracks[i])
        case .artist(let i):
            guard artists.indices.contains(i) else { return nil }
            plays = all.filter { Int(artistOf[Int($0.track)]) == i }
            title = artists[i]
            link = SpotifyLink.search(title)
        case .album(let i):
            guard albums.indices.contains(i) else { return nil }
            plays = all.filter { Int(albumOf[Int($0.track)]) == i }
            title = albums[i].name
            subtitle = albums[i].artist
            artist = plays.first.map { .artist(Int(artistOf[Int($0.track)])) }
            link = SpotifyLink.search(title + " " + subtitle)
        }
        guard let first = plays.first, let last = plays.last else { return nil }

        var perYear: [Int: Int] = [:]
        for p in plays { perYear[p.year, default: 0] += 1 }
        let songs = top(.songs, by: .plays, in: plays, limit: 10)
        var isSong = false
        if case .song = detail { isSong = true }
        return DetailInfo(
            title: title, subtitle: subtitle, artURI: songs.first?.artURI, link: link, artist: artist,
            plays: plays.count, ms: plays.reduce(0) { $0 + Int64($1.ms) }, firstTs: first.ts, lastTs: last.ts,
            years: (first.year...max(first.year, last.year)).map { YearCount(year: $0, plays: perYear[$0] ?? 0) },
            songs: isSong ? [] : songs,
            days: DaySection.build(plays) { _ in true },
            streak: Self.streak(plays, today: today),
            hours: Self.hours(plays),
            weekdays: Self.weekdays(plays))
    }

    // MARK: Streaks and the listening clock

    /// Days since 1970 for a yyyymmdd.
    static func dayOrdinal(_ day: Int32) -> Int64 {
        Importer.daysFromCivil(Int(day) / 10_000, Int(day) / 100 % 100, Int(day) % 100)
    }

    static func streak(_ plays: [Play], today: Int32) -> Streak {
        let days = Set(plays.map { dayOrdinal($0.day) }).sorted()
        var s = Streak()
        var run = 0
        var previous: Int64?
        for d in days {
            run = previous == d - 1 ? run + 1 : 1
            previous = d
            if run > s.longest {
                s.longest = run
                s.longestEnd = Self.dayNumber(ordinal: d)
            }
        }
        if let last = days.last, dayOrdinal(today) - last <= 1 { s.current = run }
        return s
    }

    /// yyyymmdd for days since 1970.
    static func dayNumber(ordinal: Int64) -> Int32 {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return Int32(y * 10_000 + m * 100 + d)
    }

    /// Plays by the local hour they started.
    static func hours(_ plays: [Play], zone: TimeZone = .current) -> [Int] {
        var counts = [Int](repeating: 0, count: 24)
        for p in plays {
            let start = p.ts - Int64(p.ms) / 1000
            let local = start + Int64(zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(start))))
            counts[Int(((local % 86_400) + 86_400) % 86_400 / 3600)] += 1
        }
        return counts
    }

    /// Plays by weekday, Monday first.
    static func weekdays(_ plays: [Play]) -> [Int] {
        var counts = [Int](repeating: 0, count: 7)
        for p in plays {
            // 1970-01-01 was a Thursday.
            counts[Int(((dayOrdinal(p.day) + 3) % 7 + 7) % 7)] += 1
        }
        return counts
    }

    // MARK: Forgotten favorites and day pages

    /// Songs with at least `minPlays` plays and none in the last `months` months before
    /// the newest play, most played first.
    func forgotten(in all: [Play], minPlays: Int = 10, months: Int = 6) -> [Forgotten] {
        guard let newest = all.last?.ts else { return [] }
        let cutoff = newest - Int64(months) * 2_629_746
        var last = [Int64](repeating: 0, count: tracks.count)
        for p in all { last[Int(p.track)] = p.ts }
        return top(.songs, by: .plays, in: all)
            .filter { $0.count >= minPlays && last[$0.id] < cutoff }
            .prefix(300)
            .map { Forgotten(item: $0, lastTs: last[$0.id]) }
    }

    /// Everything played on one day, newest first.
    func day(_ day: Int32, in all: [Play]) -> DaySection? {
        DaySection.build(all) { $0.day == day }.first
    }

    // MARK: New finds and recap

    /// Songs and artists whose very first play is inside the period, most played first.
    func newFinds(in period: PeriodFilter, all: [Play]) -> NewFinds {
        guard period.year != nil else { return NewFinds() }
        var firstSong = [Int64](repeating: -1, count: tracks.count)
        var firstArtist = [Int64](repeating: -1, count: artists.count)
        var newSong = [Bool](repeating: false, count: tracks.count)
        var newArtist = [Bool](repeating: false, count: artists.count)
        for p in all {
            let t = Int(p.track)
            let a = Int(artistOf[t])
            if firstSong[t] < 0 {
                firstSong[t] = p.ts
                newSong[t] = period.contains(p.day)
            }
            if firstArtist[a] < 0 {
                firstArtist[a] = p.ts
                newArtist[a] = period.contains(p.day)
            }
        }
        let inside = all.filter { period.contains($0.day) }
        return NewFinds(
            songs: top(.songs, by: .plays, in: inside).filter { newSong[$0.id] }
                .map { NewFind(item: $0, firstTs: firstSong[$0.id]) },
            artists: top(.artists, by: .plays, in: inside).filter { newArtist[$0.id] }
                .map { NewFind(item: $0, firstTs: firstArtist[$0.id]) })
    }

    func recap(_ year: Int, in all: [Play]) -> Recap {
        let plays = all.filter { $0.year == year }
        return Recap(year: year, stats: stats(plays),
                     songs: top(.songs, by: .minutes, in: plays, limit: 5),
                     artists: top(.artists, by: .minutes, in: plays, limit: 5))
    }
}
