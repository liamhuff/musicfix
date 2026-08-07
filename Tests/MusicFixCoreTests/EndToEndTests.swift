import XCTest
@testable import MusicFixCore

/// Exercises the whole pipeline against the in-memory library: detect → build a
/// scan → approve → apply → verify the library is actually merged.
final class EndToEndTests: XCTestCase {

    func testDetectApproveApplyMergesLibrary() throws {
        let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())

        // 1. Detect.
        let detector = EditionSuffixDetector()
        let detected = detector.detect(in: try library.fetchTracks())
        XCTAssertEqual(detected.count, 2)

        // 2. Build a scan and approve everything.
        var scan = Scan(name: "E2E", detectorID: detector.id, detected: detected)
        for i in scan.groups.indices { scan.groups[i].decision = .approved }

        // 3. Apply approved plans.
        let merger = AlbumMerger(library: library)
        let results = merger.apply(scan.pendingApprovedPlans())
        XCTAssertTrue(results.allSatisfy(\.isFullSuccess))

        // 4. Re-scan: the splits should be gone.
        let after = detector.detect(in: try library.fetchTracks())
        XCTAssertTrue(after.isEmpty, "library should have no splits after merging")

        // 5. Concretely: each merged album now has exactly one title.
        let tracks = try library.fetchTracks()
        let midnightAlbums = Set(tracks.filter { $0.persistentID.hasPrefix("MID") }.map(\.album))
        XCTAssertEqual(midnightAlbums, ["Midnight Tales"])
        let harborAlbums = Set(tracks.filter { $0.persistentID.hasPrefix("ECHO") }.map(\.album))
        XCTAssertEqual(harborAlbums, ["Harbor Lights"])
    }

    func testHarborMergeFixesBlankAlbumArtist() throws {
        let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        let detected = EditionSuffixDetector().detect(in: try library.fetchTracks())
        let harbor = try XCTUnwrap(detected.first { $0.suggestedAlbum == "Harbor Lights" })

        AlbumMerger(library: library).apply(harbor.mergePlan())

        // The previously-blank album artist fragment is now unified.
        let artists = Set(try library.fetchTracks()
            .filter { $0.persistentID.hasPrefix("ECHO") }
            .map(\.albumArtist))
        XCTAssertEqual(artists, ["Glass Harbor"])
    }

    func testCleanAlbumUntouchedAfterFullPipeline() throws {
        let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        let before = try library.fetchTracks().filter { $0.persistentID.hasPrefix("CLEAN") }

        var scan = Scan(name: "E2E", detectorID: "edition-suffix",
                        detected: EditionSuffixDetector().detect(in: try library.fetchTracks()))
        for i in scan.groups.indices { scan.groups[i].decision = .approved }
        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())

        let after = try library.fetchTracks().filter { $0.persistentID.hasPrefix("CLEAN") }
        XCTAssertEqual(before, after, "the clean album must be untouched")
        // And no writes targeted clean tracks.
        XCTAssertFalse(library.writes.contains { $0.persistentID.hasPrefix("CLEAN") })
    }

    func testRejectedGroupsAreNotApplied() throws {
        let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        var scan = Scan(name: "E2E", detectorID: "edition-suffix",
                        detected: EditionSuffixDetector().detect(in: try library.fetchTracks()))
        // Reject all.
        for i in scan.groups.indices { scan.groups[i].decision = .rejected }
        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())
        XCTAssertTrue(library.writes.isEmpty, "rejected groups must not write")
    }

    func testEditedTargetTitleIsWhatGetsWritten() throws {
        let library = InMemoryMusicLibrary(tracks: DemoData.splitLibrary())
        var scan = Scan(name: "E2E", detectorID: "edition-suffix",
                        detected: EditionSuffixDetector().detect(in: try library.fetchTracks()))
        let idx = try XCTUnwrap(scan.groups.firstIndex { $0.group.suggestedAlbum == "Midnight Tales" })
        scan.groups[idx].decision = .approved
        scan.groups[idx].editedAlbum = "Midnight Tales (Complete)"

        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())
        let albums = Set(try library.fetchTracks()
            .filter { $0.persistentID.hasPrefix("MID") }.map(\.album))
        XCTAssertEqual(albums, ["Midnight Tales (Complete)"])
    }
}
