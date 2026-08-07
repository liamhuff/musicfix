import Foundation

/// Reduces an album title (and artist) to a canonical form so that fragments of
/// the same logical album collapse together. This is the shared normalization
/// used by the default detector; it is deliberately a standalone value type so it
/// can be unit-tested in isolation and reused by future heuristics.
public struct AlbumNormalizer: Sendable {

    /// Edition / version qualifiers that Music.app appends when it splits or
    /// re-catalogs an album. Matched case-insensitively, whether wrapped in
    /// `( )`, `[ ]`, or trailing after a `-`. The leading anchor in each pattern
    /// keeps "Deluxe" from matching album titles that legitimately contain the
    /// word mid-title.
    public static let defaultEditionKeywords: [String] = [
        "deluxe",
        "deluxe edition",
        "deluxe version",
        "super deluxe",
        "super deluxe edition",
        "expanded",
        "expanded edition",
        "special edition",
        "anniversary edition",
        "collector's edition",
        "collectors edition",
        "remaster",
        "remastered",
        "remastered version",
        "remaster version",
        "mono version",
        "stereo version",
        "single version",
        "album version",
        "bonus track version",
        "bonus tracks",
        "bonus track",
        "explicit",
        "explicit version",
        "clean",
        "clean version",
        "the complete edition",
        "complete edition",
        "platinum edition",
        "gold edition",
        "extended",
        "extended version",
    ]

    private let editionKeywords: [String]

    public init(editionKeywords: [String] = AlbumNormalizer.defaultEditionKeywords) {
        // Longer keywords first so "deluxe edition" wins over "deluxe".
        self.editionKeywords = editionKeywords.sorted { $0.count > $1.count }
    }

    /// Canonicalize an album title: strip edition qualifiers, drop a trailing
    /// "(YYYY ...)" year-only remaster tag, collapse punctuation/whitespace, and
    /// lowercase. Returns a stable key used for grouping (not for display).
    public func canonicalAlbum(_ raw: String) -> String {
        var s = raw

        // Strip parenthetical / bracketed qualifiers that are *only* edition info
        // (and possibly a year), e.g. "(Deluxe Edition)", "[Remastered 2011]".
        s = stripQualifierGroups(in: s)

        // Strip a trailing dash-qualifier, e.g. "Album - Deluxe Edition".
        s = stripTrailingDashQualifier(in: s)

        return normalizeWhitespaceAndCase(s)
    }

    /// Canonicalize an artist string for grouping (case/whitespace/punctuation
    /// only — we never strip words from artist names).
    public func canonicalArtist(_ raw: String) -> String {
        normalizeWhitespaceAndCase(raw)
    }

    /// Canonical key for a **Sort Album** value: like `canonicalAlbum` but also
    /// article-insensitive, so the leading/trailing-article sort conventions
    /// ("The Suburbs" / "Suburbs" / "Suburbs, The") all collapse together. Used to
    /// tell a *real* sort divergence from a cosmetic one.
    public func canonicalSortAlbum(_ raw: String) -> String {
        canonicalAlbum(strippingArticles(raw))
    }

    /// Canonical key for a **Sort Artist** value (article-insensitive).
    public func canonicalSortArtist(_ raw: String) -> String {
        canonicalArtist(strippingArticles(raw))
    }

    /// Drops a leading "The/A/An " or a trailing ", The/A/An" (the two sort-field
    /// article conventions) before further canonicalization.
    private func strippingArticles(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        for article in ["the", "a", "an"] where s.lowercased().hasSuffix(", \(article)") {
            s = String(s.dropLast(article.count + 2)).trimmingCharacters(in: .whitespaces)
            break
        }
        for article in ["the ", "a ", "an "] where s.lowercased().hasPrefix(article) {
            s = String(s.dropFirst(article.count))
            break
        }
        return s
    }

    /// Convenience: the normalized grouping key for a track.
    public func canonicalKey(for track: Track) -> AlbumKey {
        AlbumKey(
            albumArtist: canonicalArtist(track.effectiveAlbumArtist),
            album: canonicalAlbum(track.album)
        )
    }

    // MARK: - Internals

    /// Removes `( ... )` and `[ ... ]` groups whose contents are entirely edition
    /// keywords and/or a 4-digit year. Leaves meaningful parentheticals intact,
    /// e.g. "Album (Live)" is kept because "live" is not an edition keyword.
    private func stripQualifierGroups(in input: String) -> String {
        var result = input
        let openers: [(Character, Character)] = [("(", ")"), ("[", "]")]
        for (open, close) in openers {
            result = stripGroups(in: result, open: open, close: close)
        }
        return result
    }

    private func stripGroups(in input: String, open: Character, close: Character) -> String {
        var output = ""
        var buffer = ""
        var depth = 0
        for ch in input {
            if ch == open {
                if depth == 0 { buffer = "" }
                depth += 1
                if depth > 0 { continue }
            }
            if ch == close && depth > 0 {
                depth -= 1
                if depth == 0 {
                    if !isEditionOnly(buffer) {
                        output += "\(open)\(buffer)\(close)"
                    }
                    buffer = ""
                }
                continue
            }
            if depth > 0 {
                buffer.append(ch)
            } else {
                output.append(ch)
            }
        }
        // Unbalanced opener: keep what we had buffered verbatim.
        if depth > 0 {
            output += String(open) + buffer
        }
        return output
    }

    private func stripTrailingDashQualifier(in input: String) -> String {
        guard let range = input.range(of: " - ", options: .backwards) else { return input }
        let tail = String(input[range.upperBound...])
        if isEditionOnly(tail) {
            return String(input[..<range.lowerBound])
        }
        return input
    }

    /// True if `content` consists solely of edition keywords and/or a 4-digit
    /// year, separated by spaces, commas, or dashes.
    private func isEditionOnly(_ content: String) -> Bool {
        let cleaned = content.lowercased().trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { return false }

        // Pull out the keyword phrases greedily; what remains must be only years
        // and separators.
        var remaining = cleaned
        for keyword in editionKeywords {
            remaining = remaining.replacingOccurrences(of: keyword, with: " ")
        }
        // Remove standalone 4-digit years and separators.
        let tokens = remaining
            .split(whereSeparator: { " ,-/".contains($0) })
            .map(String.init)
        let leftover = tokens.filter { token in
            !(token.count == 4 && token.allSatisfy(\.isNumber))
        }
        // If we removed at least one real keyword and nothing meaningful is left.
        let removedSomething = remaining.count < cleaned.count
        return removedSomething && leftover.isEmpty
    }

    private func normalizeWhitespaceAndCase(_ input: String) -> String {
        // Drop apostrophes entirely so contractions/possessives join cleanly
        // ("Pepper's" → "peppers") rather than splitting into two tokens.
        let deapostrophized = input
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        let lowered = deapostrophized.lowercased()
        // Drop punctuation we don't care about for grouping; keep alphanumerics
        // and spaces, then collapse runs of whitespace.
        let filtered = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) { return Character(scalar) }
            return " "
        }
        let collapsed = String(filtered)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return collapsed
    }
}
