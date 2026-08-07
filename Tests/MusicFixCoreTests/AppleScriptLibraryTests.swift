import XCTest
@testable import MusicFixCore

/// A `ScriptRunner` that records the source it was asked to run and returns a
/// canned response, so we can test script *generation* and output *parsing* with
/// no live Music.app.
final class FakeScriptRunner: ScriptRunner {
    var lastSource: String?
    var allSources: [String] = []
    var response: (String) -> String

    init(response: @escaping (String) -> String = { _ in "" }) {
        self.response = response
    }

    func run(_ source: String) throws -> String {
        lastSource = source
        allSources.append(source)
        return response(source)
    }
}

final class AppleScriptLibraryTests: XCTestCase {

    private let us = AppleScriptLibrary.unitSep
    private let cs = AppleScriptLibrary.columnSep

    /// Build columnar wire output from per-track rows (each row = 12 fields),
    /// mirroring what the AppleScript read produces: 12 columns joined by `cs`,
    /// values within a column joined by `us`.
    private func wire(_ rows: [[String]]) -> String {
        // Pad short rows to the current field count so adding columns doesn't
        // require touching every fixture.
        let padded = rows.map { row -> [String] in
            row + Array(repeating: "", count: max(0, AppleScriptLibrary.fieldCount - row.count))
        }
        let columns = (0..<AppleScriptLibrary.fieldCount).map { col in
            padded.map { $0[col] }.joined(separator: us)
        }
        return columns.joined(separator: cs)
    }

    // MARK: - Parsing

    func testParseTwoTracks() {
        let raw = wire([
            ["ID1", "Song One", "Artist", "AlbumArtist", "Album", "1", "1", "3", "10", "2020", "Pop", "false", "", "", "", "", ""],
            ["ID2", "Song Two", "Artist", "AlbumArtist", "Album", "1", "1", "4", "10", "2020", "Pop", "true", "", "", "", "", ""],
        ])

        let tracks = AppleScriptLibrary.parse(raw)
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[0].persistentID, "ID1")
        XCTAssertEqual(tracks[0].name, "Song One")
        XCTAssertEqual(tracks[0].trackNumber, 3)
        XCTAssertEqual(tracks[0].year, 2020)
        XCTAssertEqual(tracks[0].compilation, false)
        XCTAssertEqual(tracks[1].compilation, true)
        XCTAssertEqual(tracks[1].persistentID, "ID2")
        XCTAssertEqual(tracks[1].trackNumber, 4)
    }

    func testParseReadsSortFields() {
        let raw = wire([
            ["ID1", "N", "A", "AA", "Alb", "1", "1", "1", "1", "2020", "Pop", "false",
             "SortName", "SortArtist", "SortAlbum", "SortAlbumArtist", "SortComposer"],
        ])
        let t = AppleScriptLibrary.parse(raw).first
        XCTAssertEqual(t?.sortName, "SortName")
        XCTAssertEqual(t?.sortArtist, "SortArtist")
        XCTAssertEqual(t?.sortAlbum, "SortAlbum")
        XCTAssertEqual(t?.sortAlbumArtist, "SortAlbumArtist")
        XCTAssertEqual(t?.sortComposer, "SortComposer")
    }

    func testParseSingleTrack() {
        // One track → each column is a single value with no unit separators.
        let raw = wire([["SOLO", "Only", "A", "AA", "Alb", "1", "1", "1", "1", "2001", "G", "false", "", "", "", "", ""]])
        let tracks = AppleScriptLibrary.parse(raw)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks.first?.persistentID, "SOLO")
    }

    func testParseEmptyStringLibrary() {
        XCTAssertEqual(AppleScriptLibrary.parse(""), [])
    }

    func testParseEmptyLibraryColumnarForm() {
        // An empty library yields 12 empty columns (11 column separators).
        let raw = Array(repeating: "", count: AppleScriptLibrary.fieldCount).joined(separator: cs)
        XCTAssertEqual(AppleScriptLibrary.parse(raw), [])
    }

    func testParsePreservesSpecialCharactersInTitles() {
        let weird = "Title with, commas — dashes & (parens)"
        let raw = wire([["ID1", weird, "A", "AA", "Alb", "1", "1", "1", "1", "2000", "G", "false", "", "", "", "", ""]])
        XCTAssertEqual(AppleScriptLibrary.parse(raw).first?.name, weird)
    }

    func testParseWrongColumnCountReturnsEmpty() {
        // A truncated/garbled payload with the wrong number of columns is rejected
        // wholesale rather than producing half-built tracks.
        let raw = ["onlyOneColumn"].joined(separator: cs)
        XCTAssertEqual(AppleScriptLibrary.parse(raw), [])
    }

    func testParseToleratesShortColumns() {
        // If a later column has fewer values than the id column, missing cells
        // read as empty rather than crashing.
        var columns = (0..<AppleScriptLibrary.fieldCount).map { _ in "ID-A\(self.us)ID-B" }
        columns[0] = "ID-A\(us)ID-B"          // 2 ids
        columns[11] = "false"                  // only 1 compilation value
        let raw = columns.joined(separator: cs)
        let tracks = AppleScriptLibrary.parse(raw)
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[1].compilation, false) // missing → "" → false
    }

    func testNonNumericNumbersDefaultToZero() {
        let raw = wire([["ID1", "N", "A", "AA", "Alb", "x", "y", "z", "w", "notayear", "G", "false", "", "", "", "", ""]])
        let t = AppleScriptLibrary.parse(raw).first
        XCTAssertEqual(t?.trackNumber, 0)
        XCTAssertEqual(t?.year, 0)
    }

    // MARK: - fetchTracks via runner

    func testFetchTracksRunsReadScriptAndParses() throws {
        let raw = wire([["ID9", "Hello", "Art", "AArt", "Alb", "1", "1", "2", "5", "1999", "Rock", "false", "", "", "", "", ""]])
        let runner = FakeScriptRunner { _ in raw }
        let lib = AppleScriptLibrary(runner: runner)

        let tracks = try lib.fetchTracks()
        XCTAssertEqual(tracks.first?.persistentID, "ID9")
        XCTAssertTrue(runner.lastSource?.contains("library playlist 1") == true)
        XCTAssertTrue(runner.lastSource?.contains("persistent ID of every track") == true)
    }

    // MARK: - Update script generation

    func testUpdateScriptContainsIDAndSetters() {
        let script = AppleScriptLibrary.updateScript(
            persistentID: "ABC123",
            changes: TrackChanges(album: "New", albumArtist: "Artist", compilation: true)
        )
        XCTAssertTrue(script.contains("set theID to \"ABC123\""))
        XCTAssertTrue(script.contains("set album of t to \"New\""))
        XCTAssertTrue(script.contains("set album artist of t to \"Artist\""))
        XCTAssertTrue(script.contains("set compilation of t to true"))
        XCTAssertTrue(script.contains("whose persistent ID is theID"))
    }

    func testUpdateScriptEmitsSortFields() {
        let script = AppleScriptLibrary.updateScript(
            persistentID: "X",
            changes: TrackChanges(sortAlbum: "Wall", sortAlbumArtist: "Pink Floyd")
        )
        XCTAssertTrue(script.contains("set sort album of t to \"Wall\""))
        XCTAssertTrue(script.contains("set sort album artist of t to \"Pink Floyd\""))
    }

    func testUpdateScriptOnlyEmitsProvidedFields() {
        let script = AppleScriptLibrary.updateScript(
            persistentID: "X", changes: TrackChanges(album: "Only")
        )
        XCTAssertTrue(script.contains("set album of t to \"Only\""))
        XCTAssertFalse(script.contains("set album artist of t"))
        XCTAssertFalse(script.contains("set compilation of t"))
    }

    func testUpdateScriptEscapesQuotesAndBackslashes() {
        let script = AppleScriptLibrary.updateScript(
            persistentID: "X", changes: TrackChanges(album: #"Quote " and \ back"#)
        )
        XCTAssertTrue(script.contains(#"set album of t to "Quote \" and \\ back""#))
    }

    func testUpdateTrackThrowsOnNotFoundSentinel() {
        let runner = FakeScriptRunner { _ in AppleScriptLibrary.notFoundSentinel }
        let lib = AppleScriptLibrary(runner: runner)
        XCTAssertThrowsError(try lib.updateTrack(persistentID: "missing", changes: TrackChanges(album: "X")))
    }

    func testUpdateTrackSucceedsOnOKSentinel() {
        let runner = FakeScriptRunner { _ in AppleScriptLibrary.okSentinel }
        let lib = AppleScriptLibrary(runner: runner)
        XCTAssertNoThrow(try lib.updateTrack(persistentID: "ok", changes: TrackChanges(album: "X")))
    }

    func testEmptyChangesDoesNotInvokeRunner() throws {
        let runner = FakeScriptRunner { _ in "should not be called" }
        let lib = AppleScriptLibrary(runner: runner)
        try lib.updateTrack(persistentID: "x", changes: TrackChanges())
        XCTAssertTrue(runner.allSources.isEmpty)
    }

    func testReadScriptIsStable() {
        // Guard the field order contract between generator and parser.
        let s = AppleScriptLibrary.readScript()
        let expectedOrder = [
            "persistent ID", "name", "artist", "album artist", "album",
            "disc number", "disc count", "track number", "track count",
            "year", "genre", "compilation",
            "sort name", "sort artist", "sort album", "sort album artist", "sort composer",
            "cloud status",
        ]
        var lastIndex = s.startIndex
        for field in expectedOrder {
            guard let r = s.range(of: "\(field) of every track", range: lastIndex..<s.endIndex) else {
                return XCTFail("missing or out-of-order field: \(field)")
            }
            lastIndex = r.upperBound
        }
    }
}
