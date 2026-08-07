import XCTest
@testable import MusicFixCore

final class CompilationTests: XCTestCase {

    private func va(_ id: String, artist: String, album: String = "Sampler",
                    compilation: Bool, year: Int = 2019, albumArtist: String = "Various Artists") -> Track {
        Track(persistentID: id, artist: artist, albumArtist: albumArtist, album: album,
              year: year, compilation: compilation)
    }

    // MARK: - Detection

    func testDetectsMixedCompilationFlag() {
        let tracks = [
            va("1", artist: "A", compilation: true),
            va("2", artist: "B", compilation: true),
            va("3", artist: "C", compilation: false),
        ]
        let groups = CompilationDetector().detect(in: tracks)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.totalTrackCount, 3)
        XCTAssertEqual(groups.first?.suggestedCompilation, true) // majority
        XCTAssertTrue(groups.first?.hasCompilationFix == true)
    }

    func testNoFlagWhenAllConsistent() {
        let tracks = [
            va("1", artist: "A", compilation: true),
            va("2", artist: "B", compilation: true),
        ]
        XCTAssertTrue(CompilationDetector().detect(in: tracks).isEmpty)
    }

    func testMajorityFalseUnifiesToFalse() {
        // One stray compilation=true on an otherwise normal album → set all false.
        let tracks = [
            Track(persistentID: "1", artist: "The Band", albumArtist: "The Band", album: "Record", year: 2010, compilation: false),
            Track(persistentID: "2", artist: "The Band", albumArtist: "The Band", album: "Record", year: 2010, compilation: false),
            Track(persistentID: "3", artist: "The Band", albumArtist: "The Band", album: "Record", year: 2010, compilation: true),
        ]
        XCTAssertEqual(CompilationDetector().detect(in: tracks).first?.suggestedCompilation, false)
    }

    func testCoherenceGuardSkipsDifferentAlbumsSharingTitle() {
        // Same title, different years AND different album artists → not one album.
        let tracks = [
            Track(persistentID: "1", artist: "X", albumArtist: "X", album: "Greatest Hits", year: 1999, compilation: true),
            Track(persistentID: "2", artist: "Y", albumArtist: "Y", album: "Greatest Hits", year: 2015, compilation: false),
        ]
        XCTAssertTrue(CompilationDetector().detect(in: tracks).isEmpty)
    }

    func testCoherenceAllowsSharedYearEvenWithManyArtists() {
        // A real compilation: many track artists but a single album year.
        let tracks = [
            Track(persistentID: "1", artist: "A", albumArtist: "", album: "Now 50", year: 2020, compilation: true),
            Track(persistentID: "2", artist: "B", albumArtist: "", album: "Now 50", year: 2020, compilation: false),
        ]
        XCTAssertEqual(CompilationDetector().detect(in: tracks).count, 1)
    }

    func testIgnoresUntitledAlbums() {
        let tracks = [
            Track(persistentID: "1", artist: "A", album: "", compilation: true),
            Track(persistentID: "2", artist: "B", album: "", compilation: false),
        ]
        XCTAssertTrue(CompilationDetector().detect(in: tracks).isEmpty)
    }

    func testNormalizesEditionSuffixWhenGroupingByTitle() {
        let tracks = [
            va("1", artist: "A", album: "Sampler", compilation: true),
            va("2", artist: "B", album: "Sampler (Deluxe Edition)", compilation: false),
        ]
        XCTAssertEqual(CompilationDetector().detect(in: tracks).count, 1)
    }

    func testDemoDataCompilationSplit() {
        let groups = CompilationDetector().detect(in: DemoData.splitLibrary())
        let comp = groups.first { $0.suggestedAlbum == "Summer Sampler 2019" }
        XCTAssertNotNil(comp)
        XCTAssertEqual(comp?.suggestedCompilation, true)
        XCTAssertEqual(comp?.totalTrackCount, 4)
    }

    func testRegistryIncludesCompilationDetector() {
        XCTAssertNotNil(DetectorRegistry.standard().detector(id: "compilation"))
    }

    func testOtherDetectorsDontFlagCompilationOnlySplit() {
        // Title/sort detectors must not report the compilation-only split.
        let tracks = [
            va("1", artist: "A", compilation: true),
            va("2", artist: "B", compilation: false),
        ]
        XCTAssertNil(EditionSuffixDetector().detect(in: tracks).first)
        XCTAssertNil(SortDivergenceDetector().detect(in: tracks).first)
    }

    // MARK: - Merge applies (and undoes) the compilation flag

    func testMergeUnifiesCompilationFlag() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            va("1", artist: "A", compilation: true),
            va("2", artist: "B", compilation: true),
            va("3", artist: "C", compilation: false),
        ])
        let group = CompilationDetector().detect(in: try lib.fetchTracks()).first!
        AlbumMerger(library: lib).apply(group.mergePlan())
        XCTAssertEqual(Set(try lib.fetchTracks().map(\.compilation)), [true])
    }

    func testScanGroupMergePlanCarriesCompilation() {
        let group = CompilationDetector().detect(in: [
            va("1", artist: "A", compilation: true),
            va("2", artist: "B", compilation: false),
        ]).first!
        XCTAssertEqual(ScanGroup(group: group).mergePlan().targetCompilation, true)
    }

    func testUndoRestoresCompilationFlags() throws {
        let lib = InMemoryMusicLibrary(tracks: [
            va("1", artist: "A", compilation: true),
            va("3", artist: "C", compilation: false),
        ])
        let before = try lib.fetchTracks()
        let merger = AlbumMerger(library: lib)
        let group = CompilationDetector().detect(in: before).first!
        let result = merger.apply(group.mergePlan())
        XCTAssertNotEqual(try lib.fetchTracks(), before)
        merger.undo(result.undo)
        XCTAssertEqual(try lib.fetchTracks(), before, "undo must restore the per-track compilation flags")
    }
}
