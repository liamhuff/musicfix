import Foundation

/// Abstraction over "execute this AppleScript source and give me stdout".
/// The single seam that separates pure logic from the live Music.app. Tests
/// inject a fake; production uses `OSAScriptRunner`.
public protocol ScriptRunner {
    func run(_ source: String) throws -> String
}

public enum ScriptError: Error, Equatable, CustomStringConvertible {
    /// `osascript` exited non-zero. Carries exit code and stderr.
    case executionFailed(code: Int32, message: String)
    /// The script ran but returned an application-level sentinel (e.g. NOTFOUND).
    case applicationError(String)

    public var description: String {
        switch self {
        case let .executionFailed(code, message):
            return "osascript failed (exit \(code)): \(message)"
        case let .applicationError(message):
            return "Music.app error: \(message)"
        }
    }
}
