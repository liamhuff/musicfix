import XCTest
@testable import MusicFixCore

final class DetectorTests: XCTestCase {

    // MARK: - EditionSuffixDetector

    func testDetectsDeluxeSplit() {
        let detector = EditionSuffixDetector()
        let groups = detector.detect(in: DemoData.splitLibrary())

        // Two splits in the demo data: Midnight Tales and Harbor Lights.
        XCTAssertEqual(groups.count, 2)
        let albums = Set(groups.map { $0.suggestedAlbum })
        XCTAssertTrue(albums.contains("Midnight Tales"))
        XCTAssertTrue(albums.contains("Harbor Lights"))
    }

    func testSuggestsShortestTitleAsCanonical() {
        let detector = EditionSuffixDetector()
        let groups = detector.detect(in: DemoData.splitLibrary())
        let midnight = groups.first { $0.suggestedAlbum.contains("Midnight") }
        XCTAssertEqual(midnight?.suggestedAlbum, "Midnight Tales")
        XCTAssertEqual(midnight?.totalTrackCount, 6) // 4 base + 2 deluxe
    }

    func testCleanLibraryHasNoSplits() {
        let tracks = (1...3).map {
            Track(persistentID: "T\($0)", artist: "Solo", albumArtist: "Solo",
                  album: "One Album", trackNumber: $0)
        }
        XCTAssertTrue(EditionSuffixDetector().detect(in: tracks).isEmpty)
    }

    func testDoesNotMergeDifferentArtistsWithSameAlbumName() {
        let tracks = [
            Track(persistentID: "A1", artist: "Band A", albumArtist: "Band A", album: "Greatest Hits"),
            Track(persistentID: "B1", artist: "Band B", albumArtist: "Band B", album: "Greatest Hits"),
        ]
        XCTAssertTrue(EditionSuffixDetector().detect(in: tracks).isEmpty,
                      "Same album title by different artists must not be merged")
    }

    func testHandlesBlankAlbumArtistFallback() {
        // Harbor Lights deluxe fragment has blank albumArtist; should still group
        // via the artist fallback.
        let groups = EditionSuffixDetector().detect(in: DemoData.splitLibrary())
        let harbor = groups.first { $0.suggestedAlbum.contains("Harbor") }
        XCTAssertEqual(harbor?.suggestedAlbumArtist, "Glass Harbor")
        XCTAssertEqual(harbor?.totalTrackCount, 5)
    }

    func testConfidenceHigherWithCleanBaseAndSharedYear() {
        let groups = EditionSuffixDetector().detect(in: DemoData.splitLibrary())
        // Both demo splits have a clean base edition and a shared year.
        for g in groups {
            XCTAssertGreaterThanOrEqual(g.confidence, 0.9)
        }
    }

    func testIgnoresUntitledAlbums() {
        let tracks = [
            Track(persistentID: "U1", artist: "X", albumArtist: "X", album: ""),
            Track(persistentID: "U2", artist: "X", albumArtist: "X", album: "(Deluxe Edition)"),
        ]
        XCTAssertTrue(EditionSuffixDetector().detect(in: tracks).isEmpty)
    }

    // MARK: - FuzzyTitleDetector

    func testFuzzyDetectsTypoVariant() {
        let tracks = [
            Track(persistentID: "F1", artist: "Echoes", albumArtist: "Echoes", album: "Parallel Lines"),
            Track(persistentID: "F2", artist: "Echoes", albumArtist: "Echoes", album: "Parralel Lines"), // typo
        ]
        let groups = FuzzyTitleDetector().detect(in: tracks)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.totalTrackCount, 2)
    }

    func testFuzzyDoesNotMergeClearlyDifferentTitles() {
        let tracks = [
            Track(persistentID: "F1", artist: "Echoes", albumArtist: "Echoes", album: "Parallel Lines"),
            Track(persistentID: "F2", artist: "Echoes", albumArtist: "Echoes", album: "Eat to the Beat"),
        ]
        XCTAssertTrue(FuzzyTitleDetector().detect(in: tracks).isEmpty)
    }

    func testFuzzyNeverMergesAcrossArtists() {
        let tracks = [
            Track(persistentID: "F1", artist: "Artist One", albumArtist: "Artist One", album: "Common Title"),
            Track(persistentID: "F2", artist: "Artist Two", albumArtist: "Artist Two", album: "Common Title"),
        ]
        XCTAssertTrue(FuzzyTitleDetector().detect(in: tracks).isEmpty)
    }

    func testFuzzyConfidenceBelowExactDetector() {
        let tracks = [
            Track(persistentID: "F1", artist: "Echoes", albumArtist: "Echoes", album: "Parallel Lines"),
            Track(persistentID: "F2", artist: "Echoes", albumArtist: "Echoes", album: "Parralel Lines"),
        ]
        let conf = FuzzyTitleDetector().detect(in: tracks).first!.confidence
        XCTAssertLessThanOrEqual(conf, 0.8)
    }

    func testSimilarityBounds() {
        let d = FuzzyTitleDetector()
        XCTAssertEqual(d.similarity("abc", "abc"), 1.0, accuracy: 0.0001)
        XCTAssertEqual(d.similarity("abc", "xyz"), 0.0, accuracy: 0.0001)
        XCTAssertGreaterThan(d.similarity("kitten", "sitting"), 0.5)
    }

    // MARK: - Registry & determinism

    func testRegistryResolvesByID() {
        let r = DetectorRegistry.standard()
        XCTAssertEqual(r.detector(id: "edition-suffix")?.id, "edition-suffix")
        XCTAssertEqual(r.detector(id: "fuzzy-title")?.id, "fuzzy-title")
        XCTAssertEqual(r.detector(id: "all")?.id, "all")
        XCTAssertNil(r.detector(id: "nope"))
        XCTAssertEqual(r.defaultDetector.id, "all")
    }

    func testDetectionIsDeterministic() {
        let detector = EditionSuffixDetector()
        let a = detector.detect(in: DemoData.splitLibrary()).map(\.suggestedAlbum)
        let b = detector.detect(in: DemoData.splitLibrary()).map(\.suggestedAlbum)
        XCTAssertEqual(a, b)
    }
}
