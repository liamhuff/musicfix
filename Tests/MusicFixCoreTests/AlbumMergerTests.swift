import XCTest
@testable import MusicFixCore

final class AlbumMergerTests: XCTestCase {

    /// A "Tales" album whose tracks disagree on the compilation flag.
    private func splitFixture() -> InMemoryMusicLibrary {
        InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: false),
            Track(persistentID: "2", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: false),
            Track(persistentID: "3", artist: "Aurora", albumArtist: "Aurora", album: "Tales", compilation: true),
        ])
    }

    func testMergeUnifiesCompilationFlag() throws {
        let lib = splitFixture()
        let plan = MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "2", "3"])
        let result = AlbumMerger(library: lib).apply(plan)

        XCTAssertTrue(result.isFullSuccess)
        XCTAssertEqual(result.updatedTrackIDs.count, 3)
        XCTAssertEqual(Set((try lib.fetchTracks()).map(\.compilation)), [true])
    }

    func testMergeCanClearCompilation() throws {
        let lib = splitFixture()
        AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: false, trackIDs: ["1", "2", "3"])
        )
        XCTAssertEqual(Set((try lib.fetchTracks()).map(\.compilation)), [false])
    }

    func testWritesRecordedExactly() {
        let lib = splitFixture()
        AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["3"])
        )
        XCTAssertEqual(lib.writes.count, 1)
        XCTAssertEqual(lib.writes.first?.persistentID, "3")
        XCTAssertEqual(lib.writes.first?.changes.compilation, true)
    }

    func testMissingTrackBecomesFailureNotCrash() {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: true, trackIDs: ["1", "DOESNOTEXIST"])
        )
        XCTAssertEqual(result.updatedTrackIDs, ["1"])
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertEqual(result.failures.first?.persistentID, "DOESNOTEXIST")
        XCTAssertFalse(result.isFullSuccess)
    }

    func testNilCompilationSkipsWrite() {
        let lib = splitFixture()
        // A plan that doesn't set the flag produces empty changes → no write.
        AlbumMerger(library: lib).apply(
            MergePlan(label: "Tales", targetCompilation: nil, trackIDs: ["1"])
        )
        XCTAssertTrue(lib.writes.isEmpty)
    }
}
