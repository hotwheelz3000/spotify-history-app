import Foundation
import ZIPFoundation

/// Opens a picked file, whatever its name says it is.
enum FileReader {
    enum Source {
        case zip(HistoryZip)
        case json(Data)
    }

    /// Reads through a file coordinator, which makes iCloud finish downloading the file first.
    static func read(_ url: URL, _ body: (Source) throws -> Void) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var coordinationError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { ready in
            result = Result { try body(try open(ready, name: url.lastPathComponent)) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    private static func open(_ url: URL, name: String) throws -> Source {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw ImportError.empty(name) }
        if data.starts(with: HistoryZip.entryMark) {
            if let archive = try? Archive(url: url, accessMode: .read) {
                return .zip(HistoryZip(data: data, archive: archive))
            }
            let salvage = HistoryZip(data: data, archive: nil)
            guard salvage.hasHistory else { throw ImportError.cutOff(name, size: data.count) }
            return .zip(salvage)
        }
        let first = data.prefix(64).first { !" \n\r\t\u{FEFF}".utf8.contains($0) }
        guard first == UInt8(ascii: "[") else { throw ImportError.notHistory(name, size: data.count) }
        return .json(data)
    }
}

/// The history files in Spotify's zip. When the end of the zip is missing (`archive` is
/// nil), the files are found by the marker in front of each one instead.
struct HistoryZip {
    static let entryMark = Data([0x50, 0x4B, 0x03, 0x04])

    let data: Data
    let archive: Archive?

    var cutOff: Bool { archive == nil }
    var hasHistory: Bool { !looseEntries().isEmpty }

    /// Every listening file in Spotify's exports: music, podcasts, audiobooks and videos.
    static func isHistoryFile(_ path: String) -> Bool {
        let n = (path as NSString).lastPathComponent.lowercased()
        return n.hasSuffix(".json") && (n.hasPrefix("streaming_history") || n.hasPrefix("streaminghistory"))
    }

    /// Calls `body` with one unpacked file at a time (name, contents, whether it was whole).
    func forEachFile(_ body: (String, Data, Bool) -> Void) {
        guard let archive else {
            for entry in looseEntries() {
                autoreleasepool {
                    let (contents, whole) = Self.inflate(data.subdata(in: entry.range), method: entry.method)
                    body(entry.name, contents, whole)
                }
            }
            return
        }
        for entry in archive where entry.type == .file && Self.isHistoryFile(entry.path) {
            autoreleasepool {
                var contents = Data()
                contents.reserveCapacity(Int(clamping: entry.uncompressedSize))
                let done: Void? = try? { _ = try archive.extract(entry, skipCRC32: true) { contents.append($0) } }()
                body((entry.path as NSString).lastPathComponent, contents, done != nil)
            }
        }
    }

    private struct LooseEntry {
        let name: String
        let method: Int
        let range: Range<Int>
    }

    private func looseEntries() -> [LooseEntry] {
        var found: [(name: String, method: Int, header: Int, start: Int)] = []
        var from = 0
        while let mark = data.range(of: Self.entryMark, in: from..<data.count) {
            from = mark.upperBound
            let at = mark.lowerBound
            guard at + 30 <= data.count else { break }
            func number(_ offset: Int) -> Int { Int(data[at + offset]) | Int(data[at + offset + 1]) << 8 }
            let nameEnd = at + 30 + number(26)
            let start = nameEnd + number(28)
            guard number(26) > 0, start <= data.count,
                  let name = String(data: data[(at + 30)..<nameEnd], encoding: .utf8),
                  name.utf8.allSatisfy({ $0 >= 0x20 }) else { continue }
            found.append((name, number(8), at, start))
            from = start
        }
        return found.indices.compactMap { i in
            let f = found[i]
            guard Self.isHistoryFile(f.name) else { return nil }
            let end = i + 1 < found.count ? found[i + 1].header : data.count
            return LooseEntry(name: (f.name as NSString).lastPathComponent, method: f.method, range: f.start..<end)
        }
    }

    private struct RanOut: Error {}

    /// Unpacks as much as there is.
    private static func inflate(_ packed: Data, method: Int) -> (Data, Bool) {
        guard method == 8 else { return (packed, method == 0) }
        var out = Data()
        do {
            _ = try Data.decompress(
                size: Int64(packed.count), bufferSize: 32_768, skipCRC32: true,
                provider: { position, size in
                    let start = Int(position)
                    guard start < packed.count, size > 0 else { throw RanOut() }
                    return packed.subdata(in: start..<min(start + size, packed.count))
                },
                consumer: { out.append($0) })
            return (out, true)
        } catch {
            return (out, false)
        }
    }
}
