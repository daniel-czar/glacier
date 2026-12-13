import Foundation
import OmniAdapters
import OmniCore
import Testing

// The store lives in OmniAdapters; Glacier keeps its adapter tests in this target.
private func temporaryURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("tip-\(UUID().uuidString)/tip/picks.json")
}

@Test func tipPicksRoundTripMostRecentFirstInAPrivateFile() throws {
    let url = temporaryURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
    let store = TipPickStore(url: url)
    #expect(try store.load().isEmpty)
    try store.record(term: "blurb", gloss: "back-cover summary", cue: "book summary thing back", near: [],
                     at: Date(timeIntervalSince1970: 100))
    try store.record(term: "Antazida", gloss: "antacids", cue: "medicine de name magen", near: ["Rennie"],
                     at: Date(timeIntervalSince1970: 200))
    let picks = try TipPickStore(url: url).load()
    #expect(picks.map(\.term) == ["Antazida", "blurb"])
    #expect(picks.first == TipPick(term: "Antazida", gloss: "antacids", cue: "medicine de name magen", near: ["Rennie"],
                                   pickedAt: Date(timeIntervalSince1970: 200), count: 1))
    let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("\"schemaVersion\" : 1"))
    #expect(text.contains("\"pickedAt\" : \"1970-01-01T00:03:20Z\""))
}

@Test func tipPickRepeatCountsUpAndTakesTheLatestCue() throws {
    let url = temporaryURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
    let store = TipPickStore(url: url)
    try store.record(term: "blurb", gloss: "back-cover summary", cue: "book summary thing back", near: [],
                     at: Date(timeIntervalSince1970: 100))
    try store.record(term: "synopsis", gloss: nil, cue: "plot short", near: [], at: Date(timeIntervalSince1970: 150))
    try store.record(term: "Blurb", gloss: nil, cue: "book cover text", near: ["jacket copy"], at: Date(timeIntervalSince1970: 300))
    let picks = try store.load()
    #expect(picks.count == 2)
    #expect(picks.first?.count == 2)
    #expect(picks.first?.cue == "book cover text")
    #expect(picks.first?.near == ["jacket copy"])
    #expect(picks.first?.pickedAt == Date(timeIntervalSince1970: 300))
    #expect(picks.first?.gloss == "back-cover summary")
}

@Test func tipPicksFromANewerSchemaAreReadButNeverRewritten() throws {
    let url = temporaryURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let newer = Data(#"{"schemaVersion":2,"futureField":{"kept":true},"picks":[{"term":"blurb","cue":"book summary thing back","near":[],"pickedAt":"2026-12-04T10:00:00Z","count":3,"weight":0.5}]}"#.utf8)
    try newer.write(to: url)
    let store = TipPickStore(url: url)
    #expect(try store.load().map(\.term) == ["blurb"], "readable for matching")
    #expect(throws: TipPickStoreError.newerSchema(2)) {
        try store.record(term: "synopsis", gloss: nil, cue: "plot short", near: [])
    }
    #expect(try Data(contentsOf: url) == newer)
}

@Test func tipPicksNeverReplaceAMalformedFile() throws {
    let url = temporaryURL()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let garbage = Data(#"{"schemaVersion":1,"picks":[{"term":"blurb"}]}"#.utf8)
    try garbage.write(to: url)
    let store = TipPickStore(url: url)
    #expect(throws: TipPickStoreError.malformed) { try store.load() }
    #expect(throws: TipPickStoreError.malformed) {
        try store.record(term: "blurb", gloss: nil, cue: "book thing", near: [])
    }
    #expect(try Data(contentsOf: url) == garbage)
}
