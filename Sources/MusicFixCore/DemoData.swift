import Foundation

/// A synthetic library for the `--demo` CLI flags, the GUI's offline mode, and
/// tests. It contains a clean album (never flagged) plus two "compilation split"
/// albums — where Music left some tracks flagged as a compilation and de-flagged
/// others, so the album fragments into separate tiles. One of the splits is all
/// Apple Music streams, to show the streamed indicator.
public enum DemoData {

    public static func splitLibrary() -> [Track] {
        var tracks: [Track] = []

        // --- A clean, consistent album (should NOT be flagged) ---
        for i in 1...3 {
            tracks.append(Track(
                persistentID: "CLEAN\(i)",
                name: "Clean Song \(i)",
                artist: "The Tidy Band",
                albumArtist: "The Tidy Band",
                album: "All Together Now",
                year: 2018,
                compilation: false
            ))
        }

        // --- Compilation split: a "Various Artists" album where Music left three
        //     tracks flagged as a compilation and de-flagged the fourth, so the
        //     album fragments. The CompilationDetector unifies the flag (majority
        //     → true). ---
        for (i, who) in ["Skylark", "Marlowe", "Vela"].enumerated() {
            tracks.append(Track(
                persistentID: "COMP\(i + 1)",
                name: "Festival Cut \(i + 1)",
                artist: who,
                albumArtist: "Various Artists",
                album: "Summer Sampler 2019",
                year: 2019,
                compilation: true
            ))
        }
        tracks.append(Track(
            persistentID: "COMP4",
            name: "Festival Cut 4",
            artist: "Driftwood",
            albumArtist: "",                 // lost its album artist…
            album: "Summer Sampler 2019",
            year: 2019,
            compilation: false               // …and its compilation flag
        ))

        // --- A second compilation split, all Apple Music streams (shows the
        //     "streamed" indicator; the compilation flag is what regroups the
        //     catalog-split tiles). ---
        for (i, who) in ["Auteur", "Río", "Kestrel"].enumerated() {
            tracks.append(Track(
                persistentID: "RARE\(i + 1)",
                name: "Rarity \(i + 1)",
                artist: who,
                albumArtist: "Various Artists",
                album: "Label Rarities",
                year: 2015,
                compilation: (i != 0),       // first track de-flagged → split
                cloudStatus: "subscription"
            ))
        }

        return tracks
    }
}
