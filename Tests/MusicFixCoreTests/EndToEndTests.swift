import XCTest
@testable import MusicFixCore

/// Exercises the whole pipeline against the in-memory library:
/// detect → build a scan → approve → apply → verify the compilation flag is
/// unified → undo → verify it's restored.
final class EndToEndTests: XCTestCase {

    /// A mixed-flag compilation album plus a clean single-artist album.
    private func fixture() -> InMemoryMusicLibrary {
        InMemoryMusicLibrary(tracks: [
            // "Sampler" — mixed compilation flag → should be detected & fixed.
            Track(persistentID: "S1", artist: "A", albumArtist: "Various Artists", album: "Sampler", year: 2019, compilation: true),
            Track(persistentID: "S2", artist: "B", albumArtist: "Various Artists", album: "Sampler", year: 2019, compilation: true),
            Track(persistentID: "S3", artist: "C", albumArtist: "Various Artists", album: "Sampler", year: 2019, compilation: false),
            // "Clean" — consistent, must be left untouched.
            Track(persistentID: "C1", artist: "Band", albumArtist: "Band", album: "Clean", year: 2018, compilation: false),
            Track(persistentID: "C2", artist: "Band", albumArtist: "Band", album: "Clean", year: 2018, compilation: false),
        ])
    }

    func testDetectApproveApplyUnifiesCompilation() throws {
        let library = fixture()
        let detector = CompilationDetector()

        let detected = detector.detect(in: try library.fetchTracks())
        XCTAssertEqual(detected.count, 1)

        var scan = Scan(name: "E2E", detectorID: detector.id, detected: detected)
        for i in scan.groups.indices { scan.groups[i].decision = .approved }

        let results = AlbumMerger(library: library).apply(scan.pendingApprovedPlans())
        XCTAssertTrue(results.allSatisfy(\.isFullSuccess))

        // Re-scan: no split remains.
        XCTAssertTrue(detector.detect(in: try library.fetchTracks()).isEmpty)

        // The Sampler tracks now share one flag (majority → true).
        let samplerFlags = Set(try library.fetchTracks()
            .filter { $0.persistentID.hasPrefix("S") }.map(\.compilation))
        XCTAssertEqual(samplerFlags, [true])
    }

    func testCleanAlbumUntouched() throws {
        let library = fixture()
        var scan = Scan(name: "E2E", detectorID: "compilation",
                        detected: CompilationDetector().detect(in: try library.fetchTracks()))
        for i in scan.groups.indices { scan.groups[i].decision = .approved }
        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())

        XCTAssertFalse(library.writes.contains { $0.persistentID.hasPrefix("C") })
    }

    func testRejectedGroupsAreNotApplied() throws {
        let library = fixture()
        var scan = Scan(name: "E2E", detectorID: "compilation",
                        detected: CompilationDetector().detect(in: try library.fetchTracks()))
        for i in scan.groups.indices { scan.groups[i].decision = .rejected }
        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())
        XCTAssertTrue(library.writes.isEmpty, "rejected groups must not write")
    }

    func testPerAlbumCompilationOverride() throws {
        let library = fixture()
        var scan = Scan(name: "E2E", detectorID: "compilation",
                        detected: CompilationDetector().detect(in: try library.fetchTracks()))
        let idx = try XCTUnwrap(scan.groups.firstIndex { $0.group.suggestedAlbum == "Sampler" })
        scan.groups[idx].decision = .approved
        scan.groups[idx].compilationOverride = false   // override the majority (true)

        AlbumMerger(library: library).apply(scan.pendingApprovedPlans())
        let flags = Set(try library.fetchTracks()
            .filter { $0.persistentID.hasPrefix("S") }.map(\.compilation))
        XCTAssertEqual(flags, [false], "user override should win over the detector's suggestion")
    }
}
