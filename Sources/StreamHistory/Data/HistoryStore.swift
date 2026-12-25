import Foundation
import Observation

struct AlbumKey: Sendable {
    let name: String
    let artist: String
}

/// Everything the screens need, worked out off the main thread after a load or import.
struct Prepared: Sendable {
    var tracks: [Track]
    var plays: [Play]
    var artistOf: [Int32]
    var artists: [String]
    var albumOf: [Int32]  // -1 when the export has no album
    var albums: [AlbumKey]
    var searchKeys: [String]
    var years: [Int]
    var monthsByYear: [Int: [Int]]
}

enum Prep {
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    static func prepare(_ lib: Library) -> Prepared {
        let plays = lib.plays
        var artistIndex: [String: Int32] = [:]
        var artists: [String] = []
        var albumIndex: [String: Int32] = [:]
        var albums: [AlbumKey] = []
        var artistOf: [Int32] = []
        var albumOf: [Int32] = []
        var keys: [String] = []
        artistOf.reserveCapacity(lib.tracks.count)
        albumOf.reserveCapacity(lib.tracks.count)
        keys.reserveCapacity(lib.tracks.count)

        for t in lib.tracks {
            let ak = t.artist.lowercased()
            if let a = artistIndex[ak] {
                artistOf.append(a)
            } else {
                let a = Int32(artists.count)
                artistIndex[ak] = a
                artists.append(t.artist)
                artistOf.append(a)
            }
            if t.album.isEmpty {
                albumOf.append(-1)
            } else {
                let key = t.album.lowercased() + "\u{1F}" + ak
                if let al = albumIndex[key] {
                    albumOf.append(al)
                } else {
                    let al = Int32(albums.count)
                    albumIndex[key] = al
                    albums.append(AlbumKey(name: t.album, artist: t.artist))
                    albumOf.append(al)
                }
            }
            keys.append(fold(t.name + " " + t.artist + " " + t.album))
        }

        var months: [Int: Set<Int>] = [:]
        var lastDay: Int32 = -1
        for p in plays where p.day != lastDay {
            lastDay = p.day
            months[p.year, default: []].insert(p.month)
        }
        return Prepared(
            tracks: lib.tracks, plays: plays, artistOf: artistOf, artists: artists,
            albumOf: albumOf, albums: albums, searchKeys: keys,
            years: months.keys.sorted(),
            monthsByYear: months.mapValues { $0.sorted() })
    }
}

@MainActor
@Observable
final class HistoryStore {
    enum Phase { case loading, empty, importing, ready }

    var phase: Phase = .loading
    var errorMessage: String?
    var showError: Bool {
        get { errorMessage != nil }
        set { if !newValue { errorMessage = nil } }
    }

    /// The summary shown right after an import.
    var report: ImportReport?
    /// The last import's summary, for Settings.
    private(set) var lastReport: ImportReport? = nil {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(lastReport), forKey: "lastReport") }
    }

    private(set) var data = Prepared(
        tracks: [], plays: [], artistOf: [], artists: [], albumOf: [], albums: [],
        searchKeys: [], years: [], monthsByYear: [:])
    private(set) var filtered: [Play] = []
    /// Bumps whenever `filtered` changes, so screens know to recompute.
    private(set) var filterVersion = 0

    var filter = PeriodFilter() {
        didSet { if filter != oldValue { applyFilter() } }
    }

    var hideShort: Bool = UserDefaults.standard.object(forKey: "hideShortPlays") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(hideShort, forKey: "hideShortPlays")
            applyFilter()
        }
    }

    var tracks: [Track] { data.tracks }
    var years: [Int] { data.years }
    var monthsByYear: [Int: [Int]] { data.monthsByYear }

    func track(_ play: Play) -> Track { data.tracks[Int(play.track)] }

    // MARK: Loading and importing

    func load() async {
        if let saved = UserDefaults.standard.data(forKey: "lastReport") {
            lastReport = try? JSONDecoder().decode(ImportReport.self, from: saved)
        }
        let prepared = await Task.detached(priority: .userInitiated) {
            Library.load().map(Prep.prepare)
        }.value
        if let prepared {
            install(prepared)
        } else {
            phase = .empty
        }
    }

    private var checkingFolder = false

    /// Reads what's in the Import folder. By itself (`force` off) it only reads files it
    /// hasn't read before; the button (`force` on) reads everything there.
    func checkImportFolder(force: Bool) async {
        ImportFolder.create()
        guard !checkingFolder, phase == .ready || phase == .empty else { return }
        checkingFolder = true
        defer { checkingFolder = false }

        let done = Set(UserDefaults.standard.stringArray(forKey: "importedMarks") ?? [])
        if !force, ImportFolder.items().allSatisfy({ done.contains($0.mark) }) { return }
        let all = await ImportFolder.settledItems()
        let picked = force ? all : all.filter { !done.contains($0.mark) }
        guard phase == .ready || phase == .empty else { return }
        guard !picked.isEmpty else {
            if force {
                errorMessage = "The Import folder is empty. In the Files app, put my_spotify_data.zip in "
                    + "On My iPhone > Stream History > Import."
            }
            return
        }
        await importFiles(picked.map(\.url))
        UserDefaults.standard.set(all.map(\.mark), forKey: "importedMarks")
    }

    func importFiles(_ urls: [URL]) async {
        let previous: Phase = phase == .importing ? .empty : phase
        phase = .importing
        do {
            let (prepared, summary) = try await Task.detached(priority: .userInitiated) {
                let (lib, summary) = try Importer.build(from: urls, into: Library.load())
                try lib.save()
                return (Prep.prepare(lib), summary)
            }.value
            filter = PeriodFilter()
            install(prepared)
            lastReport = summary
            report = summary
        } catch {
            errorMessage = error.localizedDescription
            phase = previous
        }
    }

    func deleteAll() {
        Library.delete()
        report = nil
        lastReport = nil
        data = Prepared(
            tracks: [], plays: [], artistOf: [], artists: [], albumOf: [], albums: [],
            searchKeys: [], years: [], monthsByYear: [:])
        filter = PeriodFilter()
        applyFilter()
        phase = .empty
    }

    private func install(_ prepared: Prepared) {
        data = prepared
        applyFilter()
        phase = .ready
    }

    // MARK: Filtering

    private func firstIndex(dayAtLeast d: Int32) -> Int {
        var lo = 0
        var hi = data.plays.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if data.plays[mid].day < d { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private func applyFilter() {
        var range = 0..<data.plays.count
        if let y = filter.year {
            let lo: Int32
            let hi: Int32
            if let m = filter.month {
                lo = Int32(y * 10_000 + m * 100)
                hi = lo + 99
            } else {
                lo = Int32(y * 10_000)
                hi = lo + 9_999
            }
            range = firstIndex(dayAtLeast: lo)..<firstIndex(dayAtLeast: hi + 1)
        }
        let slice = data.plays[range]
        filtered = hideShort ? slice.filter { $0.ms >= 30_000 } : Array(slice)
        filterVersion += 1
    }

    /// Periods next to the current one, for the ‹ › buttons.
    func neighbor(_ step: Int) -> PeriodFilter? {
        guard let y = filter.year else { return nil }
        if let m = filter.month {
            let all = years.flatMap { yy in (monthsByYear[yy] ?? []).map { (yy, $0) } }
            guard let i = all.firstIndex(where: { $0.0 == y && $0.1 == m }),
                  all.indices.contains(i + step) else { return nil }
            return PeriodFilter(year: all[i + step].0, month: all[i + step].1)
        }
        guard let i = years.firstIndex(of: y), years.indices.contains(i + step) else { return nil }
        return PeriodFilter(year: years[i + step])
    }

    // MARK: History

    func historySections(search: String) -> [DaySection] {
        let words = Prep.fold(search).split(separator: " ").map(String.init)
        var matches: [Bool]?
        if !words.isEmpty {
            matches = data.searchKeys.map { key in words.allSatisfy { key.contains($0) } }
        }
        var sections: [DaySection] = []
        var current: [Play] = []
        var currentDay: Int32 = -1
        for p in filtered.reversed() {
            if let matches, !matches[Int(p.track)] { continue }
            if p.day != currentDay {
                if !current.isEmpty { sections.append(DaySection(day: currentDay, plays: current)) }
                current = []
                currentDay = p.day
            }
            current.append(p)
        }
        if !current.isEmpty { sections.append(DaySection(day: currentDay, plays: current)) }
        return sections
    }

    // MARK: Top lists

    func top(_ kind: TopKind, by sort: TopSort, limit: Int = 200) -> [TopItem] {
        let trackCount = data.tracks.count
        var songMs = [Int64](repeating: 0, count: trackCount)
        var songCount = [Int](repeating: 0, count: trackCount)
        for p in filtered {
            songMs[Int(p.track)] += Int64(p.ms)
            songCount[Int(p.track)] += 1
        }

        var ms: [Int64]
        var count: [Int]
        var bestTrack: [Int]  // the most played song of each group, for its cover
        switch kind {
        case .songs:
            ms = songMs
            count = songCount
            bestTrack = Array(0..<trackCount)
        case .artists, .albums:
            let groups = kind == .albums ? data.albums.count : data.artists.count
            let groupOf = kind == .albums ? data.albumOf : data.artistOf
            ms = [Int64](repeating: 0, count: groups)
            count = [Int](repeating: 0, count: groups)
            bestTrack = [Int](repeating: -1, count: groups)
            for t in 0..<trackCount where songCount[t] > 0 {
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
            let best = bestTrack[i] >= 0 ? data.tracks[bestTrack[i]] : nil
            let title: String
            let subtitle: String
            let link: URL?
            switch kind {
            case .songs:
                let t = data.tracks[i]
                title = t.name
                subtitle = t.artist
                link = SpotifyLink.url(for: t)
            case .artists:
                title = data.artists[i]
                subtitle = best.map { "Top song: \($0.name)" } ?? ""
                link = SpotifyLink.search(data.artists[i])
            case .albums:
                title = data.albums[i].name
                subtitle = data.albums[i].artist
                link = SpotifyLink.search(data.albums[i].name + " " + data.albums[i].artist)
            }
            return TopItem(
                id: i, rank: rank + 1, title: title, subtitle: subtitle,
                artURI: best?.uri, link: link, ms: ms[i], count: count[i])
        }
    }

    // MARK: Overview

    func stats() -> Stats {
        var s = Stats()
        var seenTrack = [Bool](repeating: false, count: data.tracks.count)
        var seenArtist = [Bool](repeating: false, count: data.artists.count)
        var day: Int32 = -1
        var dayMs: Int64 = 0
        func closeDay() {
            if day >= 0, dayMs > s.busiestDayMs {
                s.busiestDayMs = dayMs
                s.busiestDay = day
            }
        }
        for p in filtered {
            s.totalMs += Int64(p.ms)
            let t = Int(p.track)
            if !seenTrack[t] {
                seenTrack[t] = true
                s.songs += 1
                let a = Int(data.artistOf[t])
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
        s.plays = filtered.count
        s.firstTs = filtered.first?.ts
        s.lastTs = filtered.last?.ts
        s.topSong = top(.songs, by: .minutes, limit: 1).first
        s.topArtist = top(.artists, by: .minutes, limit: 1).first
        return s
    }
}
