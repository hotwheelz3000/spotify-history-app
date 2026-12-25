import Foundation

/// The app's own folder in Files: On My iPhone > Stream History > Import.
/// History put there is read without the file picker.
enum ImportFolder {
    struct Item: Equatable, Sendable {
        let url: URL
        /// Name, size and date, so a file is only read by itself once.
        let mark: String
    }

    static var root: URL { URL.documentsDirectory }

    static func folder(in root: URL = root) -> URL {
        root.appending(path: "Import", directoryHint: .isDirectory)
    }

    static func create(in root: URL = root) {
        try? FileManager.default.createDirectory(at: folder(in: root), withIntermediateDirectories: true)
    }

    /// Opens the folder in the Files app.
    static var filesLink: URL? {
        var link = URLComponents()
        link.scheme = "shareddocuments"
        link.host = ""
        link.path = folder().path(percentEncoded: false)
        return link.url
    }

    /// Zips, and Spotify's JSON files, anywhere in the app's folder (an unzipped folder works too).
    static func items(in root: URL = root) -> [Item] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let all = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        var found: [Item] = []
        for case let url as URL in all {
            guard url.pathExtension.lowercased() == "zip" || HistoryZip.isHistoryFile(url.lastPathComponent),
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true else { continue }
            let date = Int(info.contentModificationDate?.timeIntervalSince1970 ?? 0)
            found.append(Item(url: url, mark: "\(url.lastPathComponent)|\(info.fileSize ?? 0)|\(date)"))
        }
        return found.sorted { $0.url.path < $1.url.path }
    }

    /// The same list once no file is still being copied in (waits up to a minute).
    static func settledItems(in root: URL = root) async -> [Item] {
        var last = items(in: root)
        for _ in 0..<60 where !last.isEmpty {
            try? await Task.sleep(for: .seconds(1))
            let now = items(in: root)
            if now == last { break }
            last = now
        }
        return last
    }
}
