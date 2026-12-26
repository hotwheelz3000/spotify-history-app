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
expect(YouTubeMusicLink.search("Up + Down & é/x? A#1")?.absoluteString
    == "https://music.youtube.com/search?q=Up%20%2B%20Down%20%26%20%C3%A9%2Fx%3F%20A%231", "YouTube Music searches keep odd characters")
print("All import checks passed.")
