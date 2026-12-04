import XCTest
@testable import MusicFixCore

final class RelinkedTrackDetectorTests: XCTestCase {

    private let added = Date(timeIntervalSince1970: 1_516_312_592)

    /// Vespertine tracks 4–12, added together.
    private func vespertine() -> [Track] {
        (4...12).map { n in
            Track(persistentID: "V\(n)", name: "Song \(n)", artist: "Björk", albumArtist: "Björk",
                  album: "Vespertine", discNumber: 1, discCount: 1, trackNumber: n, trackCount: 12,
                  cloudStatus: "subscription", dateAdded: added)
        }
    }

    private func stray(_ id: String, album: String, number: Int, of count: Int, disc: Int = 1, discs: Int = 1,
                       compilation: Bool = false, dateAdded: Date? = nil) -> Track {
        Track(persistentID: id, name: id, artist: "Björk", albumArtist: "Björk", album: album,
              discNumber: disc, discCount: discs, trackNumber: number, trackCount: count,
              compilation: compilation, cloudStatus: "subscription", dateAdded: dateAdded ?? added)
    }

    func testFindsTracksRelinkedToOtherReleases() throws {
        let tracks = vespertine() + [
            stray("HIDDEN", album: "Björk's Greatest Hits", number: 11, of: 15, compilation: true),
            stray("COCOON", album: "Cocoon - EP", number: 1, of: 3),
            stray("NOTUP", album: "Family Tree", number: 12, of: 12, disc: 6, discs: 6, compilation: true),
        ]
        let g = try XCTUnwrap(RelinkedTrackDetector().detect(in: tracks).first)

        XCTAssertEqual(g.suggestedAlbum, "Vespertine")
        XCTAssertEqual(g.suggestedCompilation, true)
        XCTAssertEqual(Set(g.retag?.keys.map { $0 } ?? []), ["HIDDEN", "COCOON", "NOTUP"])
        XCTAssertEqual(g.retag?["NOTUP"]?.album, "Vespertine")
        XCTAssertEqual(g.retag?["NOTUP"]?.discNumber, 1)
        XCTAssertEqual(g.retag?["NOTUP"]?.discCount, 1)
        XCTAssertEqual(g.retag?["NOTUP"]?.trackCount, 12)
        XCTAssertNil(g.retag?["NOTUP"]?.trackNumber, "three strays, three gaps: the order is unknown")
        XCTAssertEqual(g.refileTrackIDs?.count, 12, "every track is re-filed together")
        XCTAssertEqual(g.artworkSourceID, "V4")
        XCTAssertEqual(g.confidence, 0.6)
    }

    func testEditionFillingAGapIsConfidentAndNumbered() throws {
        let main = (1...10).filter { $0 != 7 }.map { n in
            Track(persistentID: "D\(n)", artist: "Pink Floyd", albumArtist: "Pink Floyd",
                  album: "The Dark Side of the Moon", discNumber: 1, discCount: 1,
                  trackNumber: n, trackCount: 10, dateAdded: added)
        }
        let usAndThem = Track(persistentID: "US", artist: "Pink Floyd", albumArtist: "Pink Floyd",
                              album: "The Dark Side of the Moon (50th Anniversary) [Remastered]",
                              discNumber: 1, discCount: 1, trackNumber: 7, trackCount: 10, dateAdded: added)
        let g = try XCTUnwrap(RelinkedTrackDetector().detect(in: main + [usAndThem]).first)
        XCTAssertEqual(g.confidence, 0.85)
        XCTAssertEqual(g.retag?["US"]?.trackNumber, 7)
    }

    func testOrdinaryAlbumTrackElsewhereIsNotAStray() {
        // Same batch, different title, but no edition match and not a single/EP/best-of.
        let tracks = vespertine() + [stray("OTHER", album: "Homogenic", number: 3, of: 10)]
        XCTAssertTrue(RelinkedTrackDetector().detect(in: tracks).isEmpty)
    }

    func testDifferentAddTimeIsNotAStray() {
        let tracks = vespertine() + [stray("LATER", album: "Cocoon - EP", number: 1, of: 3,
                                           dateAdded: added.addingTimeInterval(60))]
        XCTAssertTrue(RelinkedTrackDetector().detect(in: tracks).isEmpty)
    }

    func testBulkAddWhereStraysRivalTheAlbumIsSkipped() {
        let main = Array(vespertine().prefix(4))
        let strays = (1...3).map { stray("S\($0)", album: "Single \($0) - Single", number: 1, of: 1) }
        XCTAssertTrue(RelinkedTrackDetector().detect(in: main + strays).isEmpty)
    }

    func testDetectAllNeverPlansATrackTwice() {
        let tracks = vespertine() + [stray("COCOON", album: "Cocoon - EP", number: 1, of: 3)]
        let groups = DetectorRegistry([RelinkedTrackDetector(), RelinkedTrackDetector()]).detectAll(in: tracks)
        XCTAssertEqual(groups.count, 1)
    }

    // MARK: - Merge

    func testMergeRetagsRefilesAndCopiesCover() throws {
        let lib = InMemoryMusicLibrary(tracks: vespertine() + [
            stray("NOTUP", album: "Family Tree", number: 12, of: 12, disc: 6, discs: 6, compilation: true),
        ])
        let g = try XCTUnwrap(RelinkedTrackDetector().detect(in: try lib.fetchTracks()).first)
        let result = AlbumMerger(library: lib).apply(g.mergePlan())

        XCTAssertTrue(result.isFullSuccess, "\(result.failures)")
        let moved = try XCTUnwrap(lib.track("NOTUP"))
        XCTAssertEqual(moved.album, "Vespertine")
        XCTAssertEqual(moved.discNumber, 1)
        XCTAssertEqual(moved.discCount, 1)
        XCTAssertEqual(moved.trackCount, 12)
        XCTAssertTrue(moved.compilation)
        XCTAssertEqual(Set(try lib.fetchTracks().map(\.compilation)), [true])
        XCTAssertEqual(Set(try lib.fetchTracks().map(\.album)), ["Vespertine"], "re-file restores the new album")
        XCTAssertEqual(lib.artworkCopies.map(\.target), ["NOTUP"])
        XCTAssertEqual(lib.artworkCopies.first?.source, "V4")

        // Undo puts the moved track's tags back.
        AlbumMerger(library: lib).undo(result.undo)
        XCTAssertEqual(lib.track("NOTUP")?.album, "Family Tree")
        XCTAssertEqual(lib.track("NOTUP")?.discNumber, 6)
        XCTAssertEqual(lib.track("V4")?.compilation, false)
    }
}
