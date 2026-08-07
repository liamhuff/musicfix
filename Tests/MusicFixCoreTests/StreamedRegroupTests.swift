import XCTest
@testable import MusicFixCore

final class StreamedRegroupTests: XCTestCase {

    private func streamedEditionGroup() -> SplitAlbumGroup {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Rec", cloudStatus: "subscription"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Rec (Deluxe Edition)", cloudStatus: "subscription"),
        ]
        return EditionSuffixDetector().detect(in: tracks).first!
    }

    private func localEditionGroup() -> SplitAlbumGroup {
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Rec", cloudStatus: "downloaded"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Rec (Deluxe Edition)", cloudStatus: "downloaded"),
        ]
        return EditionSuffixDetector().detect(in: tracks).first!
    }

    func testStreamedGroupDefaultsToCompilationRegroup() {
        let sg = ScanGroup(group: streamedEditionGroup())
        XCTAssertTrue(sg.effectiveStreamedRegroup)
        XCTAssertEqual(sg.mergePlan().targetCompilation, true)
    }

    func testLocalGroupDoesNotRegroup() {
        let sg = ScanGroup(group: localEditionGroup())
        XCTAssertFalse(sg.effectiveStreamedRegroup)
        XCTAssertNil(sg.mergePlan().targetCompilation)
    }

    func testTogglingRegroupOffWritesNoCompilation() {
        var sg = ScanGroup(group: streamedEditionGroup())
        sg.effectiveStreamedRegroup = false
        XCTAssertNil(sg.mergePlan().targetCompilation)
    }

    func testExplicitCompilationDetectionStillWins() {
        // A streamed, compilation-flagged split: the detector's decision is used.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "VA", album: "Mix", year: 2020, compilation: true, cloudStatus: "subscription"),
            Track(persistentID: "2", artist: "B", albumArtist: "VA", album: "Mix", year: 2020, compilation: false, cloudStatus: "subscription"),
        ]
        let group = CompilationDetector().detect(in: tracks).first!
        XCTAssertEqual(ScanGroup(group: group).mergePlan().targetCompilation, true) // majority
    }

    func testApplyingStreamedRegroupSetsCompilation() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "Rec", compilation: false, cloudStatus: "subscription"),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "Rec (Deluxe Edition)", compilation: false, cloudStatus: "subscription"),
        ])
        let sg = ScanGroup(group: EditionSuffixDetector().detect(in: try lib.fetchTracks()).first!)
        AlbumMerger(library: lib).apply(sg.mergePlan())
        let after = try lib.fetchTracks()
        XCTAssertEqual(Set(after.map(\.compilation)), [true], "streamed regroup set compilation")
        XCTAssertEqual(Set(after.map(\.album)), ["Rec"], "tags still unified")
    }

    func testRegroupChoicePersistsAndDefaultsForOldData() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MusicFixRegroup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CheckpointStore(directory: dir)

        var sg = ScanGroup(group: streamedEditionGroup())
        sg.effectiveStreamedRegroup = false
        var scan = Scan(name: "s", detectorID: "all", groups: [sg])
        try store.save(scan)
        XCTAssertFalse(try store.load(id: scan.id).groups[0].effectiveStreamedRegroup)

        // Old checkpoint without the field → defaults to on for a streamed group.
        scan.groups[0].streamedRegroup = nil
        try store.save(scan)
        XCTAssertTrue(try store.load(id: scan.id).groups[0].effectiveStreamedRegroup)
    }
}
