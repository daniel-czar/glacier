import Foundation
import OmniCore

public enum PaperLibraryStoreError: Error, CustomStringConvertible {
    case malformed
    case sourceChanged
    case unsafePath

    public var description: String {
        switch self {
        case .malformed: "The copied-papers file is not a list of paper records"
        case .sourceChanged: "The copied-papers file changed while the update was prepared; no change was applied"
        case .unsafePath: "The copied-papers file must be in Glacier's own data folder"
        }
    }
}

/// Copied papers (C173): each copy stores the merged record with `copiedAt`,
/// most recent first, one row per DOI. Same convention as Recall's and
/// Regex's sheets: one private JSON file, compare-before-write, atomic
/// replacement, locked across store instances. A malformed file is reported
/// and never replaced.
public final class PaperLibraryStore: Sendable {
    public static let capacity = 2_000
    public let url: URL
    private static let lock = NSLock()

    public init(url: URL) { self.url = url }

    public func load() throws -> [PaperLibraryEntry] {
        try Self.lock.withLock { try read().entries }
    }

    /// Records a copy: an existing row for the DOI is replaced and moves to the top.
    @discardableResult
    public func record(_ record: PaperRecord, at date: Date = Date()) throws -> [PaperLibraryEntry] {
        try Self.lock.withLock {
            let current = try read()
            var entries = current.entries.filter { $0.record.key != record.key }
            entries.insert(PaperLibraryEntry(record: record, copiedAt: date), at: 0)
            entries = Array(entries.prefix(Self.capacity))
            try write(entries, expected: current.data)
            return entries
        }
    }

    /// A delayed registry response may update the same copy in place.
    public func refine(_ record: PaperRecord, copiedAt: Date) throws {
        try Self.lock.withLock {
            let current = try read()
            guard let index = current.entries.firstIndex(where: {
                $0.record.key == record.key && $0.copiedAt == copiedAt
            }) else { return }
            var entries = current.entries
            entries[index].record = record
            try write(entries, expected: current.data)
        }
    }

    /// Removes a copied paper (O54, ⌘⌫); returns the entry and its position for undo.
    public func remove(key: String, copiedAt: Date? = nil) throws -> (entry: PaperLibraryEntry, index: Int)? {
        try Self.lock.withLock {
            let current = try read()
            guard let index = current.entries.firstIndex(where: { $0.record.key == key }) else { return nil }
            if let copiedAt, current.entries[index].copiedAt != copiedAt { throw PaperLibraryStoreError.sourceChanged }
            var entries = current.entries
            let removed = entries.remove(at: index)
            try write(entries, expected: current.data)
            return (removed, index)
        }
    }

    /// Undo of a removal: puts the entry back where it was, unless the paper
    /// was copied again meanwhile.
    @discardableResult
    public func restore(_ entry: PaperLibraryEntry, at index: Int) throws -> [PaperLibraryEntry] {
        try Self.lock.withLock {
            let current = try read()
            guard !current.entries.contains(where: { $0.record.key == entry.record.key }) else { return current.entries }
            var entries = current.entries
            entries.insert(entry, at: min(max(0, index), entries.count))
            entries = Array(entries.prefix(Self.capacity))
            try write(entries, expected: current.data)
            return entries
        }
    }

    private struct File: Codable {
        var schemaVersion: Int
        var papers: [PaperLibraryEntry]
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    // Retain subsecond precision so a late refinement cannot overwrite a
    // newer copy of the same DOI.
    private static let decoder = JSONDecoder()

    private func read() throws -> (data: Data?, entries: [PaperLibraryEntry]) {
        try verifyPath()
        guard FileManager.default.fileExists(atPath: url.path) else { return (nil, []) }
        let data = try Data(contentsOf: url)
        guard let file = try? Self.decoder.decode(File.self, from: data),
              file.schemaVersion == 1, file.papers.count <= Self.capacity,
              Set(file.papers.map(\.id)).count == file.papers.count else { throw PaperLibraryStoreError.malformed }
        return (data, file.papers)
    }

    private func write(_ entries: [PaperLibraryEntry], expected: Data?) throws {
        try verifyPath()
        let manager = FileManager.default
        let present = manager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        guard present == expected else { throw PaperLibraryStoreError.sourceChanged }
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        let data = try Self.encoder.encode(File(schemaVersion: 1, papers: entries)) + Data("\n".utf8)
        try data.write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func verifyPath() throws {
        let manager = FileManager.default
        for (path, expected) in [(url.deletingLastPathComponent(), FileAttributeType.typeDirectory),
                                 (url, FileAttributeType.typeRegular)] {
            do {
                let attributes = try manager.attributesOfItem(atPath: path.path)
                guard attributes[.type] as? FileAttributeType == expected else {
                    throw PaperLibraryStoreError.unsafePath
                }
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
                continue
            }
        }
    }
}
