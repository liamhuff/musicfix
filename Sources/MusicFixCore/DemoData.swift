import Foundation

/// A synthetic library that reproduces the classic Apple Music breakage, used by
/// the `--demo` CLI flags, the GUI's offline mode, and tests. It contains one
/// clean album, one album split into a base + "(Deluxe Edition)", and one split
/// by a "[Remastered]" tag with an empty album-artist on one fragment.
public enum DemoData {

    public static func splitLibrary() -> [Track] {
        var tracks: [Track] = []

        // --- A clean, untouched album (should NOT be flagged) ---
        for i in 1...3 {
            tracks.append(Track(
                persistentID: "CLEAN\(i)",
                name: "Clean Song \(i)",
                artist: "The Tidy Band",
                albumArtist: "The Tidy Band",
                album: "All Together Now",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 3,
                year: 2018, genre: "Rock"
            ))
        }

        // --- Album split into base + Deluxe Edition ---
        for i in 1...4 {
            tracks.append(Track(
                persistentID: "MID\(i)",
                name: "Midnight Track \(i)",
                artist: "Aurora Skies",
                albumArtist: "Aurora Skies",
                album: "Midnight Tales",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 4,
                year: 2020, genre: "Pop"
            ))
        }
        for i in 1...2 {
            tracks.append(Track(
                persistentID: "MIDDLX\(i)",
                name: "Bonus Track \(i)",
                artist: "Aurora Skies",
                albumArtist: "Aurora Skies",
                album: "Midnight Tales (Deluxe Edition)",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 2,
                year: 2020, genre: "Pop",
                // Deluxe fragment carries a divergent Sort Album; the base above
                // leaves it blank. Merging should unify both to the base value.
                sortAlbum: "Midnight Tales Deluxe Edition"
            ))
        }

        // --- Album split by a Remastered tag, with one fragment missing
        //     its album-artist (Music left it blank) ---
        for i in 1...3 {
            tracks.append(Track(
                persistentID: "ECHO\(i)",
                name: "Echo \(i)",
                artist: "Glass Harbor",
                albumArtist: "Glass Harbor",
                album: "Harbor Lights",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 3,
                year: 2011, genre: "Indie"
            ))
        }
        for i in 1...2 {
            tracks.append(Track(
                persistentID: "ECHORM\(i)",
                name: "Echo Remaster \(i)",
                artist: "Glass Harbor",
                albumArtist: "",   // blank → falls back to artist for grouping
                album: "Harbor Lights (Remastered 2011)",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 2,
                year: 2011, genre: "Indie"
            ))
        }

        // --- Album split purely by Sorting metadata: identical visible Album and
        //     Album Artist on every track, but Music pushed a divergent "Sort
        //     Album" onto two of them, so it shows as two tiles. Only the
        //     SortDivergenceDetector catches this. ---
        for i in 1...3 {
            tracks.append(Track(
                persistentID: "NOVA\(i)",
                name: "Orbit \(i)",
                artist: "Nova",
                albumArtist: "Nova",
                album: "Parallel Universe",
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 5,
                year: 2022, genre: "Electronic",
                sortAlbum: "Parallel Universe"        // predominant (base) value
            ))
        }
        for i in 4...5 {
            tracks.append(Track(
                persistentID: "NOVA\(i)",
                name: "Orbit \(i)",
                artist: "Nova",
                albumArtist: "Nova",
                album: "Parallel Universe",            // SAME visible album text…
                discNumber: 1, discCount: 1,
                trackNumber: i, trackCount: 5,
                year: 2022, genre: "Electronic",
                sortAlbum: "Universo Paralelo"          // …but a genuinely different Sort Album
            ))
        }

        // --- Compilation split: a "Various Artists" album where Music left some
        //     tracks flagged as a compilation and de-flagged others, so the album
        //     fragments (the de-flagged track scatters to its own artist). Only
        //     the CompilationDetector catches this. ---
        for (i, who) in ["Skylark", "Marlowe", "Vela"].enumerated() {
            tracks.append(Track(
                persistentID: "COMP\(i + 1)",
                name: "Festival Cut \(i + 1)",
                artist: who,
                albumArtist: "Various Artists",
                album: "Summer Sampler 2019",
                discNumber: 1, discCount: 1,
                trackNumber: i + 1, trackCount: 4,
                year: 2019, genre: "Compilation",
                compilation: true
            ))
        }
        tracks.append(Track(
            persistentID: "COMP4",
            name: "Festival Cut 4",
            artist: "Driftwood",
            albumArtist: "",                 // lost its album artist…
            album: "Summer Sampler 2019",
            discNumber: 1, discCount: 1,
            trackNumber: 4, trackCount: 4,
            year: 2019, genre: "Indie",
            compilation: false               // …and its compilation flag
        ))

        return tracks
    }
}
