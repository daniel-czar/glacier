import Foundation
import OmniCore

public enum TipPickStoreError: Error, CustomStringConvertible, Equatable {
    case malformed
    case sourceChanged
    /// Written by a newer build: read for matching, never rewritten, so a
    /// rollback cannot drop that build's fields.
    case newerSchema(Int)

    public var description: String {
        switch self {
        case .malformed: "The Tip picks file is not a list of picks"
        case .sourceChanged: "The Tip picks file changed while the pick was prepared; no change was applied"
        case .newerSchema(let version): "The Tip picks file has schema \(version), newer than this build writes; it is read, not changed"
        }
    }
}

/// Tip's picks: every copied term with its cue, kept on this Mac. One
/// private JSON file with `schemaVersion` (0600 in a 0700 folder),
/// compare-before-write, atomic replacement, locked across store instances.
/// A malformed file is reported and never replaced; a file from a newer
/// schema is read but never rewritten.
public final class TipPickStore: @unchecked Sendable {
    public static let schemaVersion = 1
    public let url: URL
    private static let lock = NSLock()

    public init(url: URL) { self.url = url }

    public func load() throws -> [TipPick] {
        try Self.lock.withLock { try read().picks }
    }

    /// Records a copy (`TipPicks.recording`): the same term counts up.
    @discardableResult
    public func record(term: String, gloss: String?, cue: String, near: [String], at date: Date = Date()) throws -> [TipPick] {
        try Self.lock.withLock {
            let current = try read()
            guard current.schemaVersion <= Self.schemaVersion else { throw TipPickStoreError.newerSchema(current.schemaVersion) }
            let picks = TipPicks.recording(term: term, gloss: gloss, cue: cue, near: near, at: date, into: current.picks)
            try write(picks, expected: current.data)
            return picks
        }
    }

    private struct File: Codable {
        var schemaVersion: Int
        var picks: [TipPick]
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private func read() throws -> (data: Data?, picks: [TipPick], schemaVersion: Int) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (nil, [], Self.schemaVersion) }
        let data = try Data(contentsOf: url)
        guard let file = try? Self.decoder.decode(File.self, from: data) else { throw TipPickStoreError.malformed }
        return (data, file.picks, file.schemaVersion)
    }

    private func write(_ picks: [TipPick], expected: Data?) throws {
        let manager = FileManager.default
        let present = manager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        guard present == expected else { throw TipPickStoreError.sourceChanged }
        let encoded = try Self.encoder.encode(File(schemaVersion: Self.schemaVersion, picks: picks)) + Data("\n".utf8)
        guard encoded != present else { return }
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try encoded.write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
