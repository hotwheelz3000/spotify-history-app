import Foundation

// Made-up exports in the shape of a real one, zipped with Python the way Spotify does.
func expect(_ ok: Bool, _ what: String) {
    print((ok ? "ok    " : "FAIL  ") + what)
    if !ok { exit(1) }
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func file(_ name: String) -> URL { dir.appending(path: name) }
func expected(_ name: String) throws -> Int {
    let text = try String(contentsOf: file(name), encoding: .utf8)
    return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
}
func message(_ name: String) -> String {
    do {
        _ = try Importer.build(from: [file(name)], into: nil)
        return "no error"
    } catch { return error.localizedDescription }
}

let total = try expected("total.txt")
let clock = ContinuousClock()
let start = clock.now
let (lib, report) = try Importer.build(from: [file("full.zip")], into: nil)
print("read \(report.read) plays in \(clock.now - start)")
expect(report.read == total && report.added == total && lib.ts.count == total, "every song play in the zip is kept (\(total))")
expect(report.files.count == 4 && !report.hasProblem, "all 4 files read with no problems")
expect(lib.ms.contains(0) && lib.ms.contains(1_500), "0 second and short plays are kept")
expect(lib.tracks.allSatisfy(\.isMusic) && report.notSongs == 3, "podcasts, audiobooks and untitled plays are left out")
expect(lib.ts == lib.ts.sorted(), "plays are in time order")

let (again, second) = try Importer.build(from: [file("full.zip")], into: lib)
expect(second.added == 0 && again.ts.count == total, "importing the same zip again adds nothing")

let loose = try FileManager.default.contentsOfDirectory(at: file("loose"), includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "json" }
let (fromLoose, _) = try Importer.build(from: loose, into: nil)
expect(fromLoose.ts.count == total, "the unzipped files give the same plays")
var oneByOne: Library?
for url in loose { oneByOne = try Importer.build(from: [url], into: oneByOne).0 }
print("one by one: \(oneByOne?.ts.count ?? 0)")
expect(oneByOne?.ts.count == total, "adding the files one at a time gives the same plays")

let (partial, cut) = try Importer.build(from: [file("cut.zip")], into: nil)
print("cut zip gave \(partial.ts.count) of \(total)")
expect(cut.cutOff && partial.ts.count > total / 3 && partial.ts.count < total, "a cut-off zip gives what it can")
let (healed, _) = try Importer.build(from: [file("full.zip")], into: partial)
expect(healed.ts.count == total, "the full zip then fills in the rest, with no doubles")

let (odd, oddReport) = try Importer.build(from: [file("odd.json")], into: nil)
expect(odd.ts.count == 3 && oddReport.files[0].unreadable == 1, "odd values don't drop plays; an entry with no date is reported")
let (basic, _) = try Importer.build(from: [file("StreamingHistory_music_0.json")], into: nil)
expect(basic.ts.count == 1, "the basic export works")

expect(message("page.zip").contains("web page"), "a web page named .zip is explained")
expect(message("empty.zip").contains("empty"), "an empty file is explained")
expect(message("stub.zip").contains("cut off"), "a zip with nothing readable is explained")

// A history saved by version 1.0 has no "kind".
let old = #"{"tracks":[{"name":"A","artist":"B","album":"C"}],"ts":[60],"ms":[5],"track":[0],"day":[19700101]}"#
let oldLib = try JSONDecoder().decode(Library.self, from: Data(old.utf8))
expect(oldLib.tracks[0].isMusic, "a history saved by the first build still loads")
// Build 2 also saved podcasts.
let mixed = #"{"tracks":[{"name":"A","artist":"B","album":"C","kind":"music"},{"name":"E","artist":"S","album":"","kind":"podcast"}],"ts":[60,120,180],"ms":[5,6,7],"track":[0,1,0],"day":[19700101,19700101,19700101]}"#
let songs = try JSONDecoder().decode(Library.self, from: Data(mixed.utf8)).songsOnly()
expect(songs.ts == [60, 180] && songs.ms == [5, 7] && songs.track == [0, 0], "podcasts saved by build 2 are taken out")
// The Import folder.
let root = file("folder")
ImportFolder.create(in: root)
expect(ImportFolder.items(in: root).isEmpty, "a new Import folder is there and empty")
let inbox = ImportFolder.folder(in: root)
try FileManager.default.copyItem(at: file("full.zip"), to: inbox.appending(path: "my_spotify_data.zip"))
try FileManager.default.copyItem(at: file("loose"), to: inbox.appending(path: "Unzipped"))
try Data("x".utf8).write(to: inbox.appending(path: "notes.txt"))
let items = await ImportFolder.settledItems(in: root)
expect(items.count == 5, "the zip and an unzipped folder are both found, other files aren't")
let (fromFolder, _) = try Importer.build(from: items.map(\.url), into: nil)
expect(fromFolder.ts.count == total, "having both doesn't double anything")
// History rows.
let all = lib.plays
let days = DaySection.build(all) { _ in true }
let ids = days.flatMap { $0.plays.map(\.id) }
expect(ids.count == total && Set(ids).count == total, "every play is a History row with its own id")
expect(Set(days.map(\.day)).count == days.count && days.count == report.totalDays, "each day is listed once")
expect(days.map(\.day) == days.map(\.day).sorted(by: >), "newest day first")
let cal = Calendar(identifier: .gregorian)
expect(days.allSatisfy { d in
    d.plays.allSatisfy {
        let c = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: TimeInterval($0.ts)))
        return $0.day == d.day && Int(d.day) == c.year! * 10_000 + c.month! * 100 + c.day!
    }
}, "every row is under the date it was played")
let june = Set(DaySection.build(all.filter { $0.month == 6 }) { _ in true }.flatMap { $0.plays.map(\.id) })
let july = Set(DaySection.build(all.filter { $0.month == 7 }) { _ in true }.flatMap { $0.plays.map(\.id) })
expect(!june.isEmpty && !july.isEmpty && june.isDisjoint(with: july), "two months never share row ids")
// Pages worked out from the plays, compared with slow, simple counts.
let made = Prep.prepare(lib)
let songCount = Set(all.map(\.track)).count
let everySong = made.top(.songs, by: .plays, in: all)
expect(everySong.count == songCount && songCount > 200, "Top lists every song (\(songCount))")
expect(everySong.reduce(0) { $0 + $1.count } == total, "Top's play counts add up to every play")
let song = everySong[0].id
let songInfo = made.info(.song(song), in: all)
expect(songInfo?.plays == all.filter { Int($0.track) == song }.count
    && songInfo?.years.reduce(0) { $0 + $1.plays } == songInfo?.plays
    && songInfo?.days.reduce(0) { $0 + $1.plays.count } == songInfo?.plays, "a song page counts every play")
let artistPlays = made.artists.indices.reduce(0) { $0 + (made.info(.artist($1), in: all)?.plays ?? 0) }
expect(artistPlays == total, "artist pages add up to every play")
expect(made.info(.album(0), in: all)?.artist != nil && made.info(.song(-1), in: all) == nil, "album pages work, missing ones are safe")

let oneDay = days[days.count / 2].day
expect(PeriodFilter(day: oneDay).range == oneDay...oneDay && all.filter { PeriodFilter(day: oneDay).contains($0.day) }.count
    == days[days.count / 2].plays.count, "picking a day shows just that day")
expect(PeriodFilter(year: 2015, month: 6).contains(20150630) && !PeriodFilter(year: 2015, month: 6).contains(20150701), "months end where they should")
let sameDay = made.onThisDay(month: 3, day: 9, in: all)
expect(sameDay.count == Set(all.filter { $0.month == 3 && $0.day % 100 == 9 }.map(\.year)).count && !sameDay.isEmpty, "On This Day finds every year")

let february = PeriodFilter(year: 2015, month: 2)
let before = Set(all.filter { $0.day < 20150201 }.map(\.track))
let during = Set(all.filter { february.contains($0.day) }.map(\.track))
let finds = made.newFinds(in: february, all: all)
expect(Set(finds.songs.map { Int32($0.id) }) == during.subtracting(before) && !finds.songs.isEmpty && finds.songs.count < during.count, "New finds are only first listens (\(finds.songs.count))")
expect(finds.songs.allSatisfy { february.contains(Fmt.dayNumber(Date(timeIntervalSince1970: TimeInterval($0.firstTs)))) }, "first listens have the right date")
let recap = made.recap(2015, in: all)
expect(recap.stats.plays == all.filter { $0.year == 2015 }.count && recap.songs.count == 5 && recap.artists.count == 5, "the recap covers just its year")
let keys = [made.favoriteKey(.song(5)), made.favoriteKey(.artist(3)), made.favoriteKey(.song(2))].compactMap { $0 }
expect(made.favorites(.songs, keys: keys, in: all).map(\.id) == [5, 2] && made.favorites(.artists, keys: keys, in: all).map(\.id) == [3]
    && made.favorites(.albums, keys: keys, in: all).isEmpty, "favorites list what was picked, in order")
// Streaks, the listening clock, forgotten favorites and day pages.
let tiny = Library(
    tracks: [Track(name: "A", artist: "B", album: "C", uri: nil, kind: .music)],
    ts: [1_704_103_200, 1_704_189_600, 1_704_276_000, 1_704_880_800, 1_704_967_200],
    ms: [60_000, 60_000, 60_000, 60_000, 60_000], track: [0, 0, 0, 0, 0],
    day: [20240101, 20240102, 20240103, 20240110, 20240111])
let tinyPlays = tiny.plays
expect(Prepared.dayNumber(ordinal: Prepared.dayOrdinal(20240229)) == 20240229
    && Prepared.dayNumber(ordinal: Prepared.dayOrdinal(19991231) + 1) == 20000101, "day numbers count right, leap days too")
expect(Prepared.streak(tinyPlays, today: 20240112) == Streak(longest: 3, longestEnd: 20240103, current: 2), "streaks: longest 3, still going")
expect(Prepared.streak(tinyPlays, today: 20240115).current == 0, "a streak ends after a day off")
expect(Prepared.weekdays(tinyPlays) == [1, 1, 2, 1, 0, 0, 0], "plays land on the right weekday (Jan 1, 2024 was a Monday)")
expect(Prepared.hours(tinyPlays, zone: TimeZone(identifier: "UTC")!)[9] == 5, "plays land on the hour they started")
let tinyInfo = Prep.prepare(tiny).info(.song(0), in: tinyPlays, today: 20240112)
expect(tinyInfo?.streak.longest == 3 && tinyInfo?.hours.reduce(0, +) == 5, "song pages carry streaks and the clock")
let forgot = made.forgotten(in: all)
let newest = all.last!.ts
expect(forgot.allSatisfy { f in f.item.count >= 10 && f.lastTs < newest - 6 * 2_629_746
    && all.last(where: { Int($0.track) == f.id })?.ts == f.lastTs }, "forgotten favorites: 10+ plays, none in 6 months (\(forgot.count))")
expect(made.day(oneDay, in: all)?.plays.count == days[days.count / 2].plays.count, "a day page has every play from that day")

// Last.fm.
let page = ##"{"recenttracks":{"track":[{"artist":{"#text":"Band"},"name":"Now","album":{"#text":"X"},"@attr":{"nowplaying":"true"}},{"artist":{"#text":"Band"},"name":"Song é","album":{"#text":"LP"},"date":{"uts":"1700000000","#text":"x"}}],"@attr":{"page":"1","totalPages":"3"}}}"##
let parsed = try LastFM.parse(Data(page.utf8))
expect(parsed.totalPages == 3 && parsed.scrobbles == [Scrobble(name: "Song é", artist: "Band", album: "LP", start: 1_700_000_000)],
       "Last.fm pages are read; the song playing now is skipped")
expect(parsed.nowPlaying == NowPlaying(name: "Now", artist: "Band", album: "X", image: nil), "the song playing now comes back as Now playing")
expect(LastFM.url(user: "me", key: "k", from: 0, page: 1, limit: 1)?.absoluteString.contains("limit=1") == true, "Now playing asks for one song")
let single = ##"{"recenttracks":{"track":{"artist":{"#text":"A"},"name":"One","album":{"#text":""},"date":{"uts":"5"}},"@attr":{"totalPages":"1"}}}"##
expect(try LastFM.parse(Data(single.utf8)).scrobbles.count == 1, "a page with one play is read")
func lastfmError(_ json: String) -> String {
    do { _ = try LastFM.parse(Data(json.utf8), user: "nobody"); return "none" } catch { return error.localizedDescription }
}
expect(lastfmError(#"{"error":10,"message":"Invalid API key"}"#).contains("API key")
    && lastfmError(#"{"error":6,"message":"User not found"}"#).contains("nobody"), "Last.fm errors are explained")
expect(LastFM.url(user: "me", key: "k", from: 9, page: 2)?.absoluteString.contains("from=9&page=2") == true, "the Last.fm address asks for the right page")

// Plays Spotify already has (same song, started within 2 minutes) aren't added; later ones are.
let tail = all.suffix(400).filter { $0.ms >= 30_000 }
let echoes = tail.map { p in
    let t = lib.tracks[Int(p.track)]
    return Scrobble(name: t.name.uppercased(), artist: t.artist, album: t.album, start: p.ts - Int64(p.ms) / 1000 + 40)
}
let known = lib.tracks[Int(tail[tail.startIndex].track)]
let later = (1...25).map { Scrobble(name: known.name, artist: known.artist, album: known.album, start: newest + Int64($0) * 600) }
    + [Scrobble(name: "Brand New", artist: "Someone", album: "", start: newest + 99_999)]
let mixedIn = LastFM.merge(echoes + later, into: lib)
expect(!echoes.isEmpty && mixedIn.ts.count == lib.ts.count + later.count, "Last.fm plays already in the export aren't added twice (\(echoes.count) skipped)")
expect(mixedIn.ts == mixedIn.ts.sorted() && mixedIn.tracks.count == lib.tracks.count + 1, "they go in time order, matched to songs already there")
expect(mixedIn.ms.last == LastFM.unknownLength && mixedIn.ms[mixedIn.ms.count - 2] == 180_000,
       "a song Spotify has keeps its real length; an unknown one is left blank")
expect(Fmt.duration(LastFM.unknownLength) == "" && Fmt.duration(185_000) == "3:05", "a blank length shows nothing")
let withInfo = LastFM.merge(echoes + later, tracks: [LastFM.key("Brand New", "Someone"): LastFMTrack(ms: 201_000, image: "https://x/c.png")], into: lib)
expect(withInfo.ms.last == 201_000 && withInfo.tracks.last?.uri == "https://x/c.png", "Last.fm's length and cover are used for a song only it knows")
let trackJSON = ##"{"track":{"name":"Brand New","duration":"201000","album":{"image":[{"#text":"http://img/s.png","size":"small"},{"#text":"http://img/xl.png","size":"extralarge"}]}}}"##
expect(try LastFM.parseTrack(Data(trackJSON.utf8)) == LastFMTrack(ms: 201_000, image: "https://img/xl.png"), "track info: length and the big cover, over https")
let starJSON = ##"{"track":{"duration":"0","album":{"image":[{"#text":"https://img/2a96cbd8b46e442fc41c2b86b821562f.png","size":"extralarge"}]}}}"##
expect(try LastFM.parseTrack(Data(starJSON.utf8)) == LastFMTrack(), "no length and Last.fm's grey star mean unknown")
expect(try LastFM.parseTrack(Data(##"{"error":6,"message":"Track not found"}"##.utf8)) == LastFMTrack(), "a song Last.fm doesn't have isn't an error")
var lookupStore = ScrobbleStore(items: later)
expect(LastFM.needsLookup(lookupStore, library: lib).map(\.name) == ["Brand New"], "only songs Spotify's files don't have get looked up, once each")
lookupStore.tracks = [LastFM.key("Brand New", "Someone"): LastFMTrack()]
expect(LastFM.needsLookup(lookupStore, library: lib).isEmpty, "a song already looked up isn't looked up again")
expect(LastFM.merge(later, into: mixedIn).ts.count == mixedIn.ts.count, "syncing the same plays again adds nothing")
var scrobbleStore = ScrobbleStore()
expect(scrobbleStore.add(later) == later.count && scrobbleStore.add(later) == 0, "the Last.fm store keeps each play once")
expect(LastFM.merge([], into: lib).ts == lib.ts, "with no Last.fm plays nothing changes")

// Themes: every theme and hand-picked colours stay readable.
expect(ThemeColors.presets.count == 20 && Set(ThemeColors.presets.map(\.name)).count == 20, "20 themes, each with its own name")
expect(RGB(hex: "#1F4FD8").hex == "#1F4FD8" && RGB(hex: "nope").hex == "#808080", "colours read from hex and back")
func readable(_ c: ThemeColors) -> String? {
    let backs = [c.bgRGB, c.surfaceRGB, c.row]
    if [c.bgRGB, c.surfaceRGB].contains(where: { c.text.contrast($0) < 4.5 }) { return "text" }
    if backs.contains(where: { c.muted.contrast($0) < 4.5 }) { return "grey text" }
    if c.onAccent.contrast(c.accentRGB) < 4.5 { return "text on accent" }
    if c.onAccent2.contrast(c.accent2RGB) < 4.5 { return "text on accent 2" }
    if (0...4).contains(where: { c.heatInk($0).contrast(c.heat($0)) < 3 }) { return "calendar numbers" }
    return nil
}
let unreadable = ThemeColors.presets.compactMap { p in readable(p.colors).map { "\(p.name): \($0)" } }
expect(unreadable.isEmpty, "all 20 themes pass 4.5:1 for text, grey text and text on accents \(unreadable)")
var handPicked = ThemeColors.preset("Lime")
let picks = ["#FFFFFF", "#000000", "#777777", "#FF0000", "#FFFF00", "#123456", "#E0E0E0", "#3A3A3A"]
var oddFails: [String] = []
for bg in picks { for card in picks { for accent in picks {
    handPicked.bg = bg; handPicked.surface = card; handPicked.accent = accent; handPicked.accent2 = accent
    if handPicked.onAccent.contrast(handPicked.accentRGB) < 4.5 { oddFails.append("on \(accent)") }
} } }
expect(oddFails.isEmpty, "hand-picked accents always get readable text on them \(Array(Set(oddFails)).prefix(5))")
expect(ThemeColors.preset("Paper").isLight && !ThemeColors.preset("Lime").isLight && ThemeColors.preset("Nope") == ThemeColors.presets[0].colors,
       "light themes are light, dark themes dark, an unknown name is Lime")

// YouTube Music.
expect(YouTubeMusic.searchURL("Up + Down & é/x? A#1")?.absoluteString
    == "https://music.youtube.com/search?q=Up%20%2B%20Down%20%26%20%C3%A9%2Fx%3F%20A%231", "YouTube Music searches keep odd characters")
func row(_ id: String, _ title: String, _ by: String) -> String {
    func cell(_ t: String) -> String { #"{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(t)"}]}}}"# }
    return #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"\#(id)"},"flexColumns":[\#(cell(title)),\#(cell(by))]}}"#
}
let answer = #"{"contents":{"list":[\#(row("a", "Song (Live)", "Band • Album • 3:00")),\#(row("b", "Song", "Other • X • 3:00")),\#(row("c", "Song (feat. Guest)", "Band & Guest • Album • 3:00")),\#(row("d", "Song (Remix)", "Band • Album • 3:00"))]}}"#
let choices = YouTubeMusic.songs(in: Data(answer.utf8))
expect(choices.map(\.id) == ["a", "b", "c", "d"], "YouTube Music answers are read in order")
expect(YouTubeMusic.best(choices, title: "Song - Remastered 2011", artist: "Band")?.id == "c", "the normal version by the right artist is picked")
expect(YouTubeMusic.best(choices, title: "Song (Live)", artist: "Band")?.id == "a"
    && YouTubeMusic.best(choices, title: "Song - Remix", artist: "Band")?.id == "d", "a live version or remix is picked when that's what was played")
expect(YouTubeMusic.best(choices, title: "Else", artist: "Band") == nil, "no match gives a search instead of a wrong song")
// The real thing. Only printed, since YouTube can refuse GitHub's machines.
for (title, artist) in [("Vibin", "Wxoda"), ("Seduce You", "Loe Shimmy"), ("WAIT FOR U (feat. Drake & Tems)", "Future"),
                        ("Risk Assessment", "Gabzy"), ("I LIKE IT (feat. Loe Shimmy)", "BigXthaPlug"), ("Ghost", "Jhené Aiko")] {
    let match = await YouTubeMusic.find(title: title, artist: artist)
    print("live  \(title) by \(artist) -> \(match.map { "\($0.id) \($0.title) | \($0.artist)" } ?? "no match")")
}
print("All import checks passed.")
