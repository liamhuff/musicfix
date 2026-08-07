import XCTest
@testable import MusicFixCore

final class AlbumMergerTests: XCTestCase {

    private func splitFixture() -> InMemoryMusicLibrary {
        InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "Aurora", albumArtist: "Aurora", album: "Tales", trackNumber: 1),
            Track(persistentID: "2", artist: "Aurora", albumArtist: "Aurora", album: "Tales", trackNumber: 2),
            Track(persistentID: "3", artist: "Aurora", albumArtist: "Aurora", album: "Tales (Deluxe Edition)", trackNumber: 1),
        ])
    }

    func testMergeUnifiesAlbumTitle() throws {
        let lib = splitFixture()
        let plan = MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora", trackIDs: ["1", "2", "3"])
        let result = AlbumMerger(library: lib).apply(plan)

        XCTAssertTrue(result.isFullSuccess)
        XCTAssertEqual(result.updatedTrackIDs.count, 3)
        let albums = Set((try lib.fetchTracks()).map(\.album))
        XCTAssertEqual(albums, ["Tales"])
    }

    func testMergeSetsAlbumArtist() throws {
        let lib = splitFixture()
        AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora Skies", trackIDs: ["1", "2", "3"])
        )
        XCTAssertEqual(Set((try lib.fetchTracks()).map(\.albumArtist)), ["Aurora Skies"])
    }

    func testNilAlbumArtistLeavesItUntouched() throws {
        let lib = splitFixture()
        AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: nil, trackIDs: ["1", "2", "3"])
        )
        XCTAssertEqual(lib.track("3")?.albumArtist, "Aurora") // unchanged
        XCTAssertEqual(lib.track("3")?.album, "Tales")        // changed
    }

    func testPerTrackOverridesApplyOnTop() throws {
        let lib = splitFixture()
        let plan = MergePlan(
            targetAlbum: "Tales",
            targetAlbumArtist: "Aurora",
            trackIDs: ["1", "2", "3"],
            perTrackOverrides: ["3": TrackChanges(discNumber: 2, trackNumber: 1)]
        )
        AlbumMerger(library: lib).apply(plan)
        XCTAssertEqual(lib.track("3")?.discNumber, 2)
        XCTAssertEqual(lib.track("3")?.trackNumber, 1)
        XCTAssertEqual(lib.track("3")?.album, "Tales")
    }

    func testWritesRecordedExactly() {
        let lib = splitFixture()
        AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", targetAlbumArtist: "Aurora", trackIDs: ["3"])
        )
        XCTAssertEqual(lib.writes.count, 1)
        XCTAssertEqual(lib.writes.first?.persistentID, "3")
        XCTAssertEqual(lib.writes.first?.changes.album, "Tales")
        XCTAssertEqual(lib.writes.first?.changes.albumArtist, "Aurora")
    }

    func testMissingTrackBecomesFailureNotCrash() {
        let lib = splitFixture()
        let result = AlbumMerger(library: lib).apply(
            MergePlan(targetAlbum: "Tales", trackIDs: ["1", "DOESNOTEXIST"])
        )
        XCTAssertEqual(result.updatedTrackIDs, ["1"])
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertEqual(result.failures.first?.persistentID, "DOESNOTEXIST")
        XCTAssertFalse(result.isFullSuccess)
    }

    func testEmptyChangesSkipWrite() {
        let lib = splitFixture()
        // A plan whose only field is album, but per-track override blanks nothing;
        // verify empty TrackChanges are never sent.
        let plan = MergePlan(targetAlbum: "Tales", trackIDs: ["1"])
        AlbumMerger(library: lib).apply(plan)
        XCTAssertFalse(lib.writes.isEmpty)
        XCTAssertFalse(lib.writes[0].changes.isEmpty)
    }

    func testTrackChangesMergingPrecedence() {
        let base = TrackChanges(album: "A", albumArtist: "X")
        let override = TrackChanges(album: "B", trackNumber: 5)
        let merged = base.merging(override)
        XCTAssertEqual(merged.album, "B")       // override wins
        XCTAssertEqual(merged.albumArtist, "X") // base preserved
        XCTAssertEqual(merged.trackNumber, 5)   // added by override
    }
}
