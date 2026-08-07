import Foundation
import MusicFixCore

/// Minimal flag/value scanner shared by all subcommands.
struct ArgScanner {
    let args: [String]
    init(_ args: [String]) { self.args = args }

    func flag(_ name: String) -> Bool { args.contains(name) }

    func value(_ name: String) -> String? {
        guard let i = args.firstIndex(of: name) else { return nil }
        let next = args.index(after: i)
        return next < args.endIndex ? args[next] : nil
    }
}

func stderr(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    stderr(message.hasSuffix("\n") ? message : message + "\n")
    exit(code)
}

/// Print the *reasons* behind merge/undo failures, grouped by message so a
/// whole-batch failure (same osascript error on every track) reads as one line
/// rather than hundreds. `items` pairs each album name with its failures.
func reportFailures(_ items: [(album: String, failures: [AlbumMerger.Failure])]) {
    let all = items.flatMap { item in item.failures.map { (album: item.album, failure: $0) } }
    guard !all.isEmpty else { return }

    var order: [String] = []
    var byMessage: [String: [(album: String, id: String)]] = [:]
    for entry in all {
        if byMessage[entry.failure.message] == nil { order.append(entry.failure.message) }
        byMessage[entry.failure.message, default: []].append((entry.album, entry.failure.persistentID))
    }

    print("\nFailure details:")
    for message in order {
        let hits = byMessage[message] ?? []
        print("  • \(message)  (\(hits.count) track\(hits.count == 1 ? "" : "s"))")
        var albums: [String] = []
        for hit in hits where !albums.contains(hit.album) { albums.append(hit.album) }
        let shown = albums.prefix(6).joined(separator: ", ")
        print("      in: \(shown)\(albums.count > 6 ? ", …" : "")")
    }
}

func printTracks(_ tracks: [Track], title: String) {
    print("  \(title):")
    for t in tracks.sorted(by: { $0.persistentID < $1.persistentID }) {
        print("    [\(t.persistentID)] \(t.effectiveAlbumArtist) — \"\(t.album)\" — \(t.name)")
    }
}

/// Open the live library, or the synthetic demo library when `--demo` is set.
func makeLibrary(demo: Bool) -> MusicLibrary {
    demo ? InMemoryMusicLibrary(tracks: DemoData.splitLibrary()) : AppleScriptLibrary()
}

// MARK: - Sort strategy (parity with the GUI)

enum SortStrategyArg: String {
    case base, clear, keep
}

func mostCommon(_ values: [String]) -> String {
    var counts: [String: Int] = [:]
    var order: [String] = []
    for v in values {
        if counts[v] == nil { order.append(v) }
        counts[v, default: 0] += 1
    }
    return order.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) } ?? ""
}

/// The Sort Album / Sort Album Artist a merge writes for `matched` under
/// `strategy`; `nil` means "leave untouched".
func sortTargets(_ strategy: SortStrategyArg, matched: [Track]) -> (album: String?, albumArtist: String?) {
    switch strategy {
    case .keep:
        return (nil, nil)
    case .clear:
        return ("", "")
    case .base:
        let album = Set(matched.map(\.sortAlbum)).count > 1 ? mostCommon(matched.map(\.sortAlbum)) : nil
        let artist = Set(matched.map(\.effectiveSortAlbumArtist)).count > 1 ? mostCommon(matched.map(\.effectiveSortAlbumArtist)) : nil
        return (album, artist)
    }
}
