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

    // MARK: Favorites

    /// Newest first.
    private(set) var favorites: [String] = UserDefaults.standard.stringArray(forKey: "favorites") ?? []

    func isFavorite(_ detail: Detail) -> Bool {
        guard !favorites.isEmpty, let key = data.favoriteKey(detail) else { return false }
        return favorites.contains(key)
    }

    func toggleFavorite(_ detail: Detail) {
        guard let key = data.favoriteKey(detail) else { return }
        if let i = favorites.firstIndex(of: key) {
            favorites.remove(at: i)
        } else {
            favorites.insert(key, at: 0)
        }
        UserDefaults.standard.set(favorites, forKey: "favorites")
    }

    func favoriteItems(_ kind: TopKind) async -> [TopItem] {
        let keys = favorites
        return await work(all: true) { $0.favorites(kind, keys: keys, in: $1) }
    }

    // MARK: YouTube Music

    /// The song's YouTube Music link. Found once, then remembered.
    func youTubeMusicURL(_ detail: Detail, title: String, artist: String) async -> URL? {
        guard let key = data.favoriteKey(detail) else { return nil }
        let saved = UserDefaults.standard.dictionary(forKey: "youTubeMusic") as? [String: String] ?? [:]
        if let id = saved[key] { return YouTubeMusic.songURL(id) }
        guard let match = await YouTubeMusic.find(title: title, artist: artist) else { return nil }
        var now = UserDefaults.standard.dictionary(forKey: "youTubeMusic") as? [String: String] ?? [:]
        now[key] = match.id
        UserDefaults.standard.set(now, forKey: "youTubeMusic")
        return YouTubeMusic.songURL(match.id)
    }

    // MARK: Last.fm

    var lastfmUser: String = UserDefaults.standard.string(forKey: "lastfmUser") ?? "" {
        didSet { UserDefaults.standard.set(lastfmUser, forKey: "lastfmUser") }
    }
    var lastfmKey: String = UserDefaults.standard.string(forKey: "lastfmKey") ?? "" {
        didSet { UserDefaults.standard.set(lastfmKey, forKey: "lastfmKey") }
    }
    var lastfmAuto: Bool = UserDefaults.standard.object(forKey: "lastfmAuto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(lastfmAuto, forKey: "lastfmAuto") }
    }
    private(set) var syncing = false
    /// What the last sync did, or how far along it is, for Settings.
    private(set) var syncStatus: String?
    private(set) var lastSync: Date? = UserDefaults.standard.object(forKey: "lastfmLastSync") as? Date {
        didSet { UserDefaults.standard.set(lastSync, forKey: "lastfmLastSync") }
    }
    private var lastAutoTry: Date?
    /// What Last.fm says is playing right now.
    private(set) var nowPlaying: NowPlaying?

    /// Checks what's playing. When the song changes, the last one has probably been
    /// counted, so it syncs straight away instead of waiting 15 minutes.
    func refreshNowPlaying() async {
        guard lastfmReady, phase == .ready else {
            nowPlaying = nil
            return
        }
        let user = lastfmUser.trimmingCharacters(in: .whitespaces)
        let key = lastfmKey.trimmingCharacters(in: .whitespaces)
        guard let playing = try? await LastFM.fetchNowPlaying(user: user, key: key) else { return }
        let changed = playing != nowPlaying
        let hadOne = nowPlaying != nil
        nowPlaying = playing
        if changed && hadOne && lastfmAuto && !syncing {
            lastAutoTry = nil
            await syncLastFM(manual: false)
        }
    }

    /// The song in the history with this name and artist, for opening its page.
    func trackIndex(name: String, artist: String) -> Int? {
        let n = name.lowercased(), a = artist.lowercased()
        return data.tracks.firstIndex { $0.kind == .music && $0.name.lowercased() == n && $0.artist.lowercased() == a }
    }

    var lastfmReady: Bool {
        !lastfmUser.trimmingCharacters(in: .whitespaces).isEmpty
            && !lastfmKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Adds plays scrobbled to Last.fm since the last sync (or since Spotify's export
    /// ends). By itself (`manual` off) it runs at most every 15 minutes.
    func syncLastFM(manual: Bool) async {
        guard phase == .ready, !syncing else { return }
        guard lastfmReady else {
            if manual { syncStatus = "Add your Last.fm username and API key first." }
            return
        }
        if !manual {
            guard lastfmAuto else { return }
            if let tried = lastAutoTry, Date.now.timeIntervalSince(tried) < 900 { return }
        }
        lastAutoTry = .now
        syncing = true
        defer { syncing = false }
        syncStatus = "Checking Last.fm…"

        let user = lastfmUser.trimmingCharacters(in: .whitespaces)
        let key = lastfmKey.trimmingCharacters(in: .whitespaces)
        let saved = (UserDefaults.standard.object(forKey: "lastfmNewest") as? NSNumber)?.int64Value
        let from = (saved ?? data.plays.last?.ts ?? 0) - 3600
        do {
            let fetched = try await LastFM.fetch(user: user, key: key, from: from) { [weak self] page, total in
                guard total > 1 else { return }
                await self?.setSyncStatus("Getting plays from Last.fm… \(page) of \(total)")
            }
            if let newest = fetched.map(\.start).max() {
                UserDefaults.standard.set(NSNumber(value: max(newest, saved ?? 0)), forKey: "lastfmNewest")
            }
            let before = data.plays.count
            // Save the new plays, then list songs only Last.fm knows that still need a length and cover.
            let (addedNew, needed) = try await Task.detached(priority: .userInitiated) { () throws -> (Bool, [Scrobble]) in
                var store = ScrobbleStore.load()
                let added = store.add(fetched) > 0
                if added { try store.save() }
                return (added, LastFM.needsLookup(store, library: Library.load()))
            }.value

            var found: [String: LastFMTrack] = [:]
            for (i, song) in needed.enumerated() {
                if Task.isCancelled { break }
                setSyncStatus("Getting song lengths and covers… \(i + 1) of \(needed.count)")
                if let info = try? await LastFM.fetchTrack(name: song.name, artist: song.artist, key: key) {
                    found[LastFM.key(song.name, song.artist)] = info
                }
                try? await Task.sleep(for: .milliseconds(220))
            }

            if addedNew || !found.isEmpty {
                let lookedUp = found
                let prepared = try await Task.detached(priority: .userInitiated) { () throws -> Prepared? in
                    var store = ScrobbleStore.load()
                    if !lookedUp.isEmpty {
                        store.tracks = store.trackInfo.merging(lookedUp) { _, new in new }
                        try store.save()
                    }
                    return Library.load().map { Prep.prepare(LastFM.merge(store.items, tracks: store.trackInfo, into: $0)) }
                }.value
                if let prepared, phase == .ready { install(prepared) }
            }
            lastSync = .now
            let added = data.plays.count - before
            var parts: [String] = []
            if added > 0 { parts.append("Added \(Fmt.plays(added)).") }
            if !found.isEmpty { parts.append("Filled in \(found.count.formatted()) \(found.count == 1 ? "song" : "songs").") }
            syncStatus = parts.isEmpty ? "Up to date." : parts.joined(separator: " ")
        } catch {
            syncStatus = error.localizedDescription
        }
    }

    private func setSyncStatus(_ text: String) {
        if syncing { syncStatus = text }
    }

    // MARK: Loading and importing

    func load() async {
        if let saved = UserDefaults.standard.data(forKey: "lastReport") {
            lastReport = try? JSONDecoder().decode(ImportReport.self, from: saved)
        }
        let prepared = await Task.detached(priority: .userInitiated) {
            Library.load().map { lib in
                let scrobbles = ScrobbleStore.load()
                return Prep.prepare(LastFM.merge(scrobbles.items, tracks: scrobbles.trackInfo, into: lib))
            }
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
                let scrobbles = ScrobbleStore.load()
                return (Prep.prepare(LastFM.merge(scrobbles.items, tracks: scrobbles.trackInfo, into: lib)), summary)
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
        ScrobbleStore.delete()
        UserDefaults.standard.removeObject(forKey: "lastfmNewest")
        UserDefaults.standard.removeObject(forKey: "lastfmLastSync")
        syncStatus = nil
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
        if let days = filter.range {
            range = firstIndex(dayAtLeast: days.lowerBound)..<firstIndex(dayAtLeast: days.upperBound + 1)
        }
        let slice = data.plays[range]
        filtered = hideShort ? slice.filter { $0.ms >= 30_000 || $0.ms == LastFM.unknownLength } : Array(slice)
        filterVersion += 1
    }

    /// Periods next to the current one, for the ‹ › buttons.
    func neighbor(_ step: Int) -> PeriodFilter? {
        guard let y = filter.year else { return nil }
        if filter.day != nil, let d = filter.range?.lowerBound {
            let i = step < 0 ? firstIndex(dayAtLeast: d) - 1 : firstIndex(dayAtLeast: d + 1)
            return data.plays.indices.contains(i) ? PeriodFilter(day: data.plays[i].day) : nil
        }
        if let m = filter.month {
            let all = years.flatMap { yy in (monthsByYear[yy] ?? []).map { (yy, $0) } }
            guard let i = all.firstIndex(where: { $0.0 == y && $0.1 == m }),
                  all.indices.contains(i + step) else { return nil }
            return PeriodFilter(year: all[i + step].0, month: all[i + step].1)
        }
        guard let i = years.firstIndex(of: y), years.indices.contains(i + step) else { return nil }
        return PeriodFilter(year: years[i + step])
    }

    // MARK: Working things out, off the main thread

    /// The first and last days with plays, for the calendar.
    var dateRange: ClosedRange<Date>? {
        guard let first = data.plays.first, let last = data.plays.last else { return nil }
        return Fmt.date(fromDay: first.day)...Fmt.date(fromDay: last.day)
    }

    /// Runs `work` with the history and either the plays in the period, or all of them.
    private func work<T: Sendable>(
        all: Bool = false, _ body: @escaping @Sendable (Prepared, [Play]) -> T
    ) async -> T {
        let data = data
        let filtered = filtered
        let hideShort = hideShort
        return await Task.detached(priority: .userInitiated) {
            body(data, all ? data.plays(hideShort: hideShort) : filtered)
        }.value
    }

    func historySections(search: String) async -> [DaySection] {
        await work { $0.sections($1, search: search) }
    }

    func top(_ kind: TopKind, by sort: TopSort) async -> [TopItem] {
        await work { $0.top(kind, by: sort, in: $1) }
    }

    func stats() async -> Stats {
        await work { $0.stats($1) }
    }

    func info(_ detail: Detail) async -> DetailInfo? {
        let today = Fmt.dayNumber(.now)
        return await work(all: true) { $0.info(detail, in: $1, today: today) }
    }

    func forgotten() async -> [Forgotten] {
        await work(all: true) { $0.forgotten(in: $1) }
    }

    func day(_ day: Int32) async -> DaySection? {
        await work(all: true) { $0.day(day, in: $1) }
    }

    func onThisDay(_ date: Date) async -> [DaySection] {
        let day = Int(Fmt.dayNumber(date)) % 10_000
        return await work(all: true) { $0.onThisDay(month: day / 100, day: day % 100, in: $1) }
    }

    func newFinds() async -> NewFinds {
        let period = filter
        return await work(all: true) { $0.newFinds(in: period, all: $1) }
    }

    func recap(_ year: Int) async -> Recap {
        await work(all: true) { $0.recap(year, in: $1) }
    }
}
