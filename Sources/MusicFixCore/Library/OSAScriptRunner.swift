import Foundation

/// Runs AppleScript by piping source into `/usr/bin/osascript` via stdin. Using
/// stdin (rather than `-e`) avoids shell-escaping pitfalls and argument-length
/// limits for the large read script.
public struct OSAScriptRunner: ScriptRunner {
    public init() {}

    public func run(_ source: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        // Read script source from stdin ("-").
        process.arguments = ["-"]

        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()

        if let data = source.data(using: .utf8) {
            stdin.fileHandleForWriting.write(data)
        }
        stdin.fileHandleForWriting.closeFile()

        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(data: outData, encoding: .utf8) ?? ""
        let errorText = String(data: errData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw ScriptError.executionFailed(
                code: process.terminationStatus,
                message: errorText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        // osascript appends a trailing newline to `return`ed strings.
        return output.hasSuffix("\n") ? String(output.dropLast()) : output
    }
}
