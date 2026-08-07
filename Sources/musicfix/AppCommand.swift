import Foundation

/// `musicfix app` — launch the SwiftUI GUI. The GUI lives in the sibling
/// `MusicFixApp` executable; we find it next to this binary (they're installed
/// together) and run it, blocking until the window is closed.
func runApp(_ argv: [String]) {
    let candidates = guiBinaryCandidates()
    guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
        fail("""
        Couldn't find the MusicFixApp binary next to `musicfix`.
        Looked in:
        \(candidates.map { "  " + $0.path }.joined(separator: "\n"))
        Reinstall so `musicfix` and `MusicFixApp` sit in the same directory, or run
        the GUI from the project with: swift run MusicFixApp
        """)
    }

    let process = Process()
    process.executableURL = bin
    process.arguments = argv
    do {
        try process.run()
    } catch {
        fail("failed to launch MusicFixApp: \(error)")
    }
    print("Launched MusicFixApp (\(bin.path)). Close the window to return here.")
    process.waitUntilExit()
    exit(process.terminationStatus)
}

private func guiBinaryCandidates() -> [URL] {
    var urls: [URL] = []
    if let dir = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent() {
        urls.append(dir.appendingPathComponent("MusicFixApp"))
    }
    urls.append(URL(fileURLWithPath: "/usr/local/bin/MusicFixApp"))
    return urls
}
