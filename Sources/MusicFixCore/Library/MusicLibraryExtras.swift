import Foundation
import iTunesLibrary

/// Reads per-track details AppleScript can't provide, via the iTunesLibrary
/// framework: Music.app's internal album identity (what it tiles albums by, so the
/// only way to see an album-ID split) and the exact date each track was added
/// (tracks added together came from the same album).
public enum MusicLibraryExtras {
    public struct Details: Equatable, Sendable {
        public let albumID: String
        public let dateAdded: Date?
    }

    /// persistentID (16-digit uppercase hex, as AppleScript reports it) → details.
    /// Empty if the library can't be opened.
    public static func load() -> [String: Details] {
        guard let library = try? ITLibrary(apiVersion: "1.1") else { return [:] }
        var details: [String: Details] = [:]
        for item in library.allMediaItems {
            details[hex(item.persistentID)] = Details(albumID: hex(item.album.persistentID), dateAdded: item.addedDate)
        }
        return details
    }

    /// Returns `tracks` with `albumID` and `dateAdded` filled in from `load()`.
    public static func annotate(_ tracks: [Track]) -> [Track] {
        let details = load()
        guard !details.isEmpty else { return tracks }
        return tracks.map { t in
            var t = t
            t.albumID = details[t.persistentID]?.albumID
            t.dateAdded = details[t.persistentID]?.dateAdded
            return t
        }
    }

    static func hex(_ id: NSNumber) -> String {
        let digits = String(id.uint64Value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}
