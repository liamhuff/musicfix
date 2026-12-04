import Foundation

/// A fully in-memory `MusicLibrary` used by tests. It records every write so tests can
/// assert on the exact mutations the merger requested.
public final class InMemoryMusicLibrary: MusicLibrary {
    /// A single recorded `updateTrack` call.
    public struct WriteRecord: Equatable {
        public let persistentID: String
        public let changes: TrackChanges
    }

    private var tracksByID: [String: Track]
    private var order: [String]
    public private(set) var writes: [WriteRecord] = []
    /// Recorded `copyArtwork` calls (source, target).
    public private(set) var artworkCopies: [(source: String, target: String)] = []

    public init(tracks: [Track] = []) {
        self.tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.persistentID, $0) })
        self.order = tracks.map(\.persistentID)
    }

    public func fetchTracks() throws -> [Track] {
        order.compactMap { tracksByID[$0] }
    }

    public func fetchTrack(persistentID: String) throws -> Track? {
        tracksByID[persistentID]
    }

    public func updateTrack(persistentID: String, changes: TrackChanges) throws {
        writes.append(WriteRecord(persistentID: persistentID, changes: changes))
        guard let existing = tracksByID[persistentID] else {
            throw ScriptError.applicationError("no track with persistent ID \(persistentID)")
        }
        tracksByID[persistentID] = changes.applied(to: existing)
    }

    public func copyArtwork(from source: String, to targets: [String]) throws -> BatchWriteResult {
        var result = BatchWriteResult()
        for target in targets {
            guard tracksByID[source] != nil, tracksByID[target] != nil else {
                result.failures[target] = "track not found"
                continue
            }
            artworkCopies.append((source, target))
            result.updated.insert(target)
        }
        return result
    }

    /// Current track for assertions in tests.
    public func track(_ persistentID: String) -> Track? {
        tracksByID[persistentID]
    }
}
