import Foundation
import iTunesLibrary

/// Reads Music.app's internal album identity for every track via the
/// iTunesLibrary framework. AppleScript exposes no such field, yet it's what Music
/// tiles albums by — so this is the only way to see an album-ID split.
public enum MusicAlbumIDs {
    /// persistentID (16-digit uppercase hex, as AppleScript reports it) → album ID.
    /// Empty if the library can't be opened.
    public static func load() -> [String: String] {
        guard let library = try? ITLibrary(apiVersion: "1.1") else { return [:] }
        var ids: [String: String] = [:]
        for item in library.allMediaItems {
            ids[hex(item.persistentID)] = hex(item.album.persistentID)
        }
        return ids
    }

    /// Returns `tracks` with `albumID` filled in from `load()`.
    public static func annotate(_ tracks: [Track]) -> [Track] {
        let ids = load()
        guard !ids.isEmpty else { return tracks }
        return tracks.map { t in
            var t = t
            t.albumID = ids[t.persistentID]
            return t
        }
    }

    static func hex(_ id: NSNumber) -> String {
        let digits = String(id.uint64Value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}
