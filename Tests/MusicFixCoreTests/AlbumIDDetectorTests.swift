import XCTest
@testable import MusicFixCore

final class AlbumIDDetectorTests: XCTestCase {

    private func track(_ id: String, album: String = "Piñata", artist: String = "Freddie Gibbs & Madlib",
                       albumID: String?, compilation: Bool = false) -> Track {
        Track(persistentID: id, artist: artist, albumArtist: artist, album: album,
              compilation: compilation, cloudStatus: "subscription", albumID: albumID)
    }

    func testFlagsStrayAlbumID() throws {
        let tracks = [
            track("1", albumID: "MAIN"), track("2", albumID: "MAIN"), track("3", albumID: "MAIN"),
            track("4", albumID: "STRAY"),
        ]
        let groups = AlbumIDDetector().detect(in: tracks)
        let g = try XCTUnwrap(groups.first)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(g.refileTrackIDs, ["4"])
        XCTAssertNil(g.suggestedCompilation)
        XCTAssertEqual(g.clusters.map(\.trackCount), [3, 1])
        XCTAssertTrue(g.isStreamed)
    }

    func testSingleAlbumIDIsClean() {
        let tracks = [track("1", albumID: "A"), track("2", albumID: "A")]
        XCTAssertTrue(AlbumIDDetector().detect(in: tracks).isEmpty)
    }

    func testTiedFragmentsAreAmbiguous() {
        // Two one-track albums that merely share a title — no clear main album.
        let tracks = [track("1", album: "ABBA", artist: "ABBA", albumID: "A"),
                      track("2", album: "ABBA", artist: "ABBA", albumID: "B")]
        XCTAssertTrue(AlbumIDDetector().detect(in: tracks).isEmpty)
    }

    func testDifferentEditionsAreDifferentAlbums() {
        let tracks = [track("1", album: "Piñata", albumID: "A"), track("2", album: "Piñata", albumID: "A"),
                      track("3", album: "Piñata (Deluxe Edition)", albumID: "B")]
        XCTAssertTrue(AlbumIDDetector().detect(in: tracks).isEmpty)
    }

    func testCompilationDisagreementLeftToCompilationDetector() {
        let tracks = [track("1", albumID: "A", compilation: true), track("2", albumID: "A", compilation: true),
                      track("3", albumID: "B", compilation: false)]
        XCTAssertTrue(AlbumIDDetector().detect(in: tracks).isEmpty)
    }

    func testTracksWithoutAlbumIDAreIgnored() {
        let tracks = [track("1", albumID: nil), track("2", albumID: nil)]
        XCTAssertTrue(AlbumIDDetector().detect(in: tracks).isEmpty)
    }

    func testHexPadsToSixteenDigits() {
        XCTAssertEqual(MusicLibraryExtras.hex(NSNumber(value: UInt64(0x17408DFA4296A9B))), "017408DFA4296A9B")
    }

    // MARK: - Re-file

    func testRefileRenamesThenRestoresAlbum() throws {
        let lib = InMemoryMusicLibrary(tracks: [track("1", albumID: "MAIN"), track("2", albumID: "STRAY")])
        let plan = MergePlan(label: "Piñata", targetCompilation: nil, trackIDs: ["1", "2"], refileTrackIDs: ["2"])
        let result = AlbumMerger(library: lib).apply(plan)

        XCTAssertTrue(result.isFullSuccess)
        XCTAssertEqual(result.updatedTrackIDs, ["2"])
        XCTAssertTrue(result.undo.isEmpty, "re-filing is a net no-op; nothing to undo")
        XCTAssertEqual(lib.writes.map(\.persistentID), ["2", "2"])
        XCTAssertEqual(lib.writes.map(\.changes.album), ["Piñata [musicfix]", "Piñata"])
        XCTAssertEqual(lib.track("2")?.album, "Piñata")
        XCTAssertEqual(lib.track("2")?.compilation, false)
    }

    func testScanGroupDoesNotDefaultCompilationForRefile() {
        let group = SplitAlbumGroup(detectorID: "album-id", suggestedAlbum: "Piñata", suggestedAlbumArtist: "x",
                                    clusters: [], confidence: 0.9, refileTrackIDs: ["2"])
        let plan = ScanGroup(group: group).mergePlan()
        XCTAssertNil(plan.targetCompilation)
        XCTAssertEqual(plan.refileTrackIDs, ["2"])
    }
}
