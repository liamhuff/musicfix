import Foundation

/// Loads and saves `Scan` checkpoints as individual JSON files in a directory.
/// Default location is `~/Library/Application Support/MusicFix/scans`, but the
/// directory is injectable so tests use a temp dir.
public struct CheckpointStore {
    public let directory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory()
        // ISO8601 *with fractional seconds* so scans saved within the same second
        // still sort deterministically by `updatedAt`.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(formatter.string(from: date))
        }
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = formatter.date(from: s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "bad date: \(s)"))
            }
            return date
        }
        self.decoder = dec
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("MusicFix/scans", isDirectory: true)
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    /// Persist a scan (create or overwrite), stamping `updatedAt`.
    @discardableResult
    public func save(_ scan: Scan) throws -> URL {
        try ensureDirectory()
        var stamped = scan
        stamped.updatedAt = Date()
        let data = try encoder.encode(stamped)
        let fileURL = url(for: scan.id)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    public func load(id: UUID) throws -> Scan {
        let data = try Data(contentsOf: url(for: id))
        return try decoder.decode(Scan.self, from: data)
    }

    /// All saved scans, newest first.
    public func loadAll() throws -> [Scan] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let scans = files.compactMap { try? decoder.decode(Scan.self, from: Data(contentsOf: $0)) }
        return scans.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func delete(id: UUID) throws {
        let fileURL = url(for: id)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
