import Foundation

/// Catches tracks Apple Music linked to a *different release* than the album
/// they were added with — a best-of, a single, an EP, a box set, another edition —
/// so they show that release's title, numbering and cover and sit in its tile.
/// Neither the tags nor the album ID point back to the right album; what does is
/// that the track was added in the same second as the rest of it.
///
/// Within each batch of tracks added together by one album artist, the largest
/// title is taken as the album. A smaller fragment (≤ 2 tracks) is a stray when
/// either
///   - its title is another edition of the album's ("X (Remastered)" vs "X") and
///     its track number fills a gap in the album — high confidence; or
///   - it looks like a release a track gets re-linked to (single, EP, best-of,
///     compilation, later disc of a box set) and the album has enough gaps to
///     hold it — lower confidence.
/// The album must clearly dominate the batch (at least twice the strays), which
/// screens out bulk adds where many albums share a timestamp.
///
/// The fix retags each stray to the album (title, numbering), sets compilation on
/// every track — which lets Music merge tracks from different releases — re-files
/// them all together, and copies the album's cover onto the strays.
public struct RelinkedTrackDetector: SplitAlbumDetector {
    public let id = "relinked"
    public let displayName = "Tracks Filed Under Another Release"

    private let normalizer: AlbumNormalizer

    public init(normalizer: AlbumNormalizer = AlbumNormalizer()) {
        self.normalizer = normalizer
    }

    private struct BatchKey: Hashable {
        let artist: String
        let second: Int
    }

    public func detect(in tracks: [Track]) -> [SplitAlbumGroup] {
        var order: [BatchKey] = []
        var batches: [BatchKey: [Track]] = [:]
        for t in tracks {
            guard let added = t.dateAdded else { continue }
            let key = BatchKey(artist: normalizer.canonicalArtist(t.effectiveAlbumArtist),
                               second: Int(added.timeIntervalSince1970))
            if batches[key] == nil { order.append(key) }
            batches[key, default: []].append(t)
        }
        return order.compactMap { group(for: batches[$0] ?? []) }
    }

    private func group(for batch: [Track]) -> SplitAlbumGroup? {
        var titleOrder: [String] = []
        var byTitle: [String: [Track]] = [:]
        for t in batch {
            let title = t.album.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            if byTitle[title] == nil { titleOrder.append(title) }
            byTitle[title, default: []].append(t)
        }
        guard byTitle.count > 1 else { return nil }

        let fragments = titleOrder.map { byTitle[$0]! }.sorted { $0.count > $1.count }
        let main = fragments[0]
        guard main.count >= 4, fragments[1].count < main.count,
              main.allSatisfy({ $0.discCount <= 1 }) else { return nil }

        let total = Self.mostCommon(main.map(\.trackCount))
        guard total > 0 else { return nil }
        let taken = Set(main.map(\.trackNumber))
        var gaps = (1...total).filter { !taken.contains($0) }

        // Pick the strays and, where it can be known, the slot each one fills.
        var strays: [(track: Track, number: Int?, edition: Bool)] = []
        for fragment in fragments.dropFirst() where fragment.count <= 2 {
            for t in fragment {
                let edition = isEdition(t.album, of: main[0].album)
                if edition, let i = gaps.firstIndex(of: t.trackNumber) {
                    strays.append((t, gaps.remove(at: i), true))
                } else if looksLikeOtherRelease(t) {
                    strays.append((t, nil, false))
                }
            }
        }
        guard !strays.isEmpty, strays.count <= strays.filter({ $0.number != nil }).count + gaps.count,
              main.count >= 2 * strays.count else { return nil }
        // A lone unplaced stray with a single slot left can only go there.
        if strays.count == 1, strays[0].number == nil, gaps.count == 1 {
            strays[0].number = gaps[0]
        }

        let album = main[0].album
        let artist = CompilationDetector.mostCommon(main.map(\.effectiveAlbumArtist))
        let reference = main.min { $0.trackNumber < $1.trackNumber }!
        var retag: [String: TrackChanges] = [:]
        for stray in strays {
            retag[stray.track.persistentID] = TrackChanges(
                album: album,
                albumArtist: stray.track.albumArtist == reference.albumArtist ? nil : reference.albumArtist,
                discNumber: reference.discNumber,
                discCount: reference.discCount,
                trackNumber: stray.number,
                trackCount: total
            )
        }

        let strayTracks = strays.map(\.track)
        var clusters = [cluster(main, title: album, artist: artist, tag: "main album")]
        for t in strayTracks {
            clusters.append(cluster([t], title: t.album, artist: artist, tag: "filed under “\(t.album)”"))
        }
        let allIDs = (main + strayTracks).map(\.persistentID)

        return SplitAlbumGroup(
            detectorID: id,
            suggestedAlbum: album,
            suggestedAlbumArtist: artist,
            suggestedCompilation: true,
            clusters: clusters,
            confidence: strays.allSatisfy(\.edition) ? 0.85 : 0.6,
            refileTrackIDs: allIDs,
            retag: retag,
            artworkSourceID: reference.persistentID
        )
    }

    /// True when one title is the other plus edition wording ("X" vs "X (Deluxe)",
    /// "X (50th Anniversary) [Remastered]").
    func isEdition(_ a: String, of b: String) -> Bool {
        let x = normalizer.canonicalAlbum(a), y = normalizer.canonicalAlbum(b)
        guard min(x.count, y.count) >= 3 else { return false }
        return x.hasPrefix(y) || y.hasPrefix(x)
    }

    /// Releases Apple Music commonly re-links a track to.
    func looksLikeOtherRelease(_ t: Track) -> Bool {
        let title = t.album.lowercased()
        let markers = [" - single", " - ep", "greatest hits", "best of", "the hits", "collection",
                       "anthology", "essentials", "singles", "box set"]
        return t.compilation || t.discNumber > 1 || markers.contains { title.contains($0) }
    }

    private func cluster(_ tracks: [Track], title: String, artist: String, tag: String) -> AlbumCluster {
        AlbumCluster(
            key: AlbumKey(albumArtist: artist, album: title),
            trackIDs: tracks.map(\.persistentID),
            displayAlbum: title,
            displayAlbumArtist: tracks.count == 1 ? "\(tracks[0].name) — \(tag)" : "\(artist) — \(tag)",
            streamedTrackCount: tracks.filter(\.isStreamed).count
        )
    }

    private static func mostCommon(_ values: [Int]) -> Int {
        var counts: [Int: Int] = [:]
        for v in values { counts[v, default: 0] += 1 }
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? 0
    }
}
