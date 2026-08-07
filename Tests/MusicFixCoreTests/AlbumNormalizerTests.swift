import XCTest
@testable import MusicFixCore

final class AlbumNormalizerTests: XCTestCase {
    let n = AlbumNormalizer()

    func testStripsParentheticalEditionSuffixes() {
        let base = n.canonicalAlbum("Midnight Tales")
        XCTAssertEqual(n.canonicalAlbum("Midnight Tales (Deluxe Edition)"), base)
        XCTAssertEqual(n.canonicalAlbum("Midnight Tales (Deluxe)"), base)
        XCTAssertEqual(n.canonicalAlbum("Midnight Tales (Super Deluxe Edition)"), base)
        XCTAssertEqual(n.canonicalAlbum("Midnight Tales (Expanded Edition)"), base)
        XCTAssertEqual(n.canonicalAlbum("Midnight Tales (Bonus Track Version)"), base)
    }

    func testStripsBracketedAndDashEditionSuffixes() {
        let base = n.canonicalAlbum("Harbor Lights")
        XCTAssertEqual(n.canonicalAlbum("Harbor Lights [Remastered]"), base)
        XCTAssertEqual(n.canonicalAlbum("Harbor Lights [Remastered 2011]"), base)
        XCTAssertEqual(n.canonicalAlbum("Harbor Lights - Deluxe Edition"), base)
        XCTAssertEqual(n.canonicalAlbum("Harbor Lights (Remastered 2011)"), base)
    }

    func testYearOnlyRemasterTagStripped() {
        XCTAssertEqual(n.canonicalAlbum("Nevermind (Remastered)"), n.canonicalAlbum("Nevermind"))
    }

    func testDoesNotStripMeaningfulParentheticals() {
        // "Live" / "Acoustic" change the album's identity — must NOT be stripped.
        XCTAssertNotEqual(n.canonicalAlbum("Unplugged (Live)"), n.canonicalAlbum("Unplugged"))
        XCTAssertNotEqual(n.canonicalAlbum("Songs (Acoustic)"), n.canonicalAlbum("Songs"))
    }

    func testCaseAndPunctuationInsensitive() {
        XCTAssertEqual(n.canonicalAlbum("The Wall"), n.canonicalAlbum("the wall"))
        XCTAssertEqual(n.canonicalAlbum("Sgt. Pepper's!"), n.canonicalAlbum("sgt peppers"))
    }

    func testDifferentAlbumsStayDistinct() {
        XCTAssertNotEqual(n.canonicalAlbum("Album One"), n.canonicalAlbum("Album Two"))
        // "Deluxe" mid-title is part of the name, not a suffix.
        XCTAssertNotEqual(n.canonicalAlbum("Deluxe"), n.canonicalAlbum("Midnight Tales"))
    }

    func testArtistNormalizationKeepsWords() {
        XCTAssertEqual(n.canonicalArtist("The Beatles"), n.canonicalArtist("the beatles"))
        // No word stripping for artists.
        XCTAssertNotEqual(n.canonicalArtist("Beatles"), n.canonicalArtist("The Beatles Deluxe"))
    }

    func testEmptyAndWhitespace() {
        XCTAssertEqual(n.canonicalAlbum(""), "")
        XCTAssertEqual(n.canonicalAlbum("   "), "")
        XCTAssertEqual(n.canonicalAlbum("  Spaced   Out  "), "spaced out")
    }

    func testCanonicalSortAlbumIsArticleInsensitive() {
        let base = n.canonicalSortAlbum("Suburbs")
        XCTAssertEqual(n.canonicalSortAlbum("The Suburbs"), base)
        XCTAssertEqual(n.canonicalSortAlbum("Suburbs, The"), base)
        XCTAssertEqual(n.canonicalSortAlbum("A Hard Day's Night"), n.canonicalSortAlbum("Hard Day's Night"))
        XCTAssertEqual(n.canonicalSortAlbum("Hard Day's Night, A"), n.canonicalSortAlbum("Hard Day's Night"))
    }

    func testCanonicalSortAlbumStripsEditions() {
        XCTAssertEqual(n.canonicalSortAlbum("Rec (Deluxe Edition)"), n.canonicalSortAlbum("Rec"))
    }

    func testCanonicalSortKeepsGenuinelyDifferentTitles() {
        XCTAssertNotEqual(n.canonicalSortAlbum("Suburbs"), n.canonicalSortAlbum("Funeral"))
    }

    func testNestedAndMultipleSuffixes() {
        let base = n.canonicalAlbum("Greatest Hits")
        XCTAssertEqual(n.canonicalAlbum("Greatest Hits (Remastered) (Deluxe Edition)"), base)
    }
}
