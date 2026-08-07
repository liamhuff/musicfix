import XCTest
@testable import MusicFixCore

final class CombinedDetectorTests: XCTestCase {

    private func combined() -> CombinedDetector {
        CombinedDetector(detectors: [EditionSuffixDetector(), SortDivergenceDetector(), CompilationDetector()])
    }

    // MARK: - Merging overlapping suggestions

    func testMergesEditionAndCompilationIntoOneGroup() {
        // Same 3 tracks are flagged by the edition detector (base + deluxe) AND
        // the compilation detector (mixed flag). The combined detector must
        // produce ONE group carrying both fixes, not two.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true),
            Track(persistentID: "3", artist: "A", albumArtist: "A", album: "X (Deluxe Edition)", year: 2020, compilation: false),
        ]
        // Sanity: two separate detectors each flag it.
        XCTAssertEqual(EditionSuffixDetector().detect(in: tracks).count, 1)
        XCTAssertEqual(CompilationDetector().detect(in: tracks).count, 1)

        let groups = combined().detect(in: tracks)
        XCTAssertEqual(groups.count, 1, "overlapping suggestions must be merged")
        let g = groups[0]
        XCTAssertEqual(g.detectorID, "all")
        XCTAssertEqual(g.suggestedAlbum, "X")                 // cleanest title
        XCTAssertEqual(g.suggestedCompilation, true)          // compilation fix carried over
        XCTAssertEqual(Set(g.allTrackIDs), ["1", "2", "3"])   // union, no duplicates
        XCTAssertEqual(g.totalTrackCount, 3)
    }

    func testCombinedMergePlanAppliesAllFixes() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            Track(persistentID: "1", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true),
            Track(persistentID: "2", artist: "A", albumArtist: "A", album: "X", year: 2020, compilation: true),
            Track(persistentID: "3", artist: "A", albumArtist: "A", album: "X (Deluxe Edition)", year: 2020, compilation: false),
        ])
        let group = combined().detect(in: try lib.fetchTracks())[0]
        AlbumMerger(library: lib).apply(group.mergePlan())

        let after = try lib.fetchTracks()
        XCTAssertEqual(Set(after.map(\.album)), ["X"], "title unified")
        XCTAssertEqual(Set(after.map(\.compilation)), [true], "compilation unified")
    }

    func testCombinedMergesSortAndCompilationWithSortFix() throws {
        // Same album text on all tracks; some diverge on Sort Album (sort split)
        // and one is de-flagged as compilation. Both detectors fire on the same
        // tracks → merged, and the plan must carry BOTH the sort and comp fixes.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "VA", album: "Mix", year: 2021, compilation: true, sortAlbum: "Mix"),
            Track(persistentID: "2", artist: "B", albumArtist: "VA", album: "Mix", year: 2021, compilation: true, sortAlbum: "Mix"),
            Track(persistentID: "3", artist: "C", albumArtist: "VA", album: "Mix", year: 2021, compilation: false, sortAlbum: "Mezcla"),
        ]
        let group = combined().detect(in: tracks)
        XCTAssertEqual(group.count, 1)
        XCTAssertTrue(group[0].hasSortDivergence)
        XCTAssertEqual(group[0].suggestedCompilation, true)

        let lib = InMemoryMusicLibrary(tracks: tracks)
        AlbumMerger(library: lib).apply(group[0].mergePlan())
        let after = try lib.fetchTracks()
        XCTAssertEqual(Set(after.map(\.sortAlbum)).count, 1, "sort unified")
        XCTAssertEqual(Set(after.map(\.compilation)), [true], "compilation unified")
    }

    // MARK: - Pass-through & coverage

    func testNonOverlappingGroupsPassThroughUnchanged() {
        // Two unrelated split albums → two groups, each keeping its own detector id.
        let tracks = [
            Track(persistentID: "a1", artist: "A", albumArtist: "A", album: "One"),
            Track(persistentID: "a2", artist: "A", albumArtist: "A", album: "One (Deluxe Edition)"),
            Track(persistentID: "b1", artist: "B", albumArtist: "B", album: "Two", sortAlbum: "Two"),
            Track(persistentID: "b2", artist: "B", albumArtist: "B", album: "Two", sortAlbum: "Dos"),
        ]
        let groups = combined().detect(in: tracks)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(Set(groups.map(\.detectorID)), ["edition-suffix", "sort-divergence"],
                       "singletons keep their originating detector for provenance")
    }

    func testCombinedCoversAllDemoSplits() {
        let groups = combined().detect(in: DemoData.splitLibrary())
        let albums = Set(groups.map(\.suggestedAlbum))
        XCTAssertTrue(albums.contains("Midnight Tales"))      // edition
        XCTAssertTrue(albums.contains("Harbor Lights"))       // edition
        XCTAssertTrue(albums.contains("Parallel Universe"))   // sort
        XCTAssertTrue(albums.contains("Summer Sampler 2019")) // compilation
    }

    func testDeterministicOrder() {
        let a = combined().detect(in: DemoData.splitLibrary()).map(\.suggestedAlbum)
        let b = combined().detect(in: DemoData.splitLibrary()).map(\.suggestedAlbum)
        XCTAssertEqual(a, b)
    }

    func testEmptyWhenNothingDetected() {
        let tracks = (1...3).map { Track(persistentID: "T\($0)", artist: "X", albumArtist: "X", album: "Clean", trackNumber: $0) }
        XCTAssertTrue(combined().detect(in: tracks).isEmpty)
    }
}
