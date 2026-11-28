import Foundation
import Testing
@testable import OmniCore

/// Records which registry steps ran and answers from canned data.
final class FakePaperRegistry: PaperRegistry, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    var byDOI: [String: PaperRecord] = [:]
    var crossrefByDOI: [String: PaperRecord] = [:]
    var structured: (_ names: [String], _ years: ClosedRange<Int>?, _ title: [String]) -> PaperPage = { _, _, _ in PaperPage(records: []) }
    var free: [PaperRecord] = []
    var bibliographic: [PaperRecord] = []
    var failure: PaperRegistryError?
    var cancelled = false
    var cancelCitationLookup = false

    var calls: [String] { lock.withLock { log } }
    private func note(_ call: String) throws {
        lock.withLock { log.append(call) }
        if cancelled { throw CancellationError() }
        if let failure { throw failure }
    }

    func openAlexWork(doi: String) async throws -> PaperRecord? {
        try note("openAlexWork \(doi)")
        return byDOI[doi.lowercased()]
    }
    func openAlexWorks(dois: [String]) async throws -> [PaperRecord] {
        try note("openAlexWorks \(dois.count)")
        if cancelCitationLookup { throw CancellationError() }
        return dois.compactMap { byDOI[$0.lowercased()] }
    }
    func openAlexStructured(names: [String], years: ClosedRange<Int>?, titleWords: [String]) async throws -> PaperPage {
        try note("structured \(names.joined(separator: " ")) \(years.map { "\($0.lowerBound)-\($0.upperBound)" } ?? "-") \(titleWords.joined(separator: " "))")
        return structured(names, years, titleWords)
    }
    func openAlexSearch(words: [String], years: ClosedRange<Int>?) async throws -> PaperPage {
        try note("free \(words.joined(separator: " "))")
        return PaperPage(records: free, total: free.count)
    }
    func crossrefWork(doi: String) async throws -> PaperRecord? {
        try note("crossrefWork \(doi)")
        return crossrefByDOI[doi.lowercased()]
    }
    func crossrefBibliographic(_ text: String) async throws -> [PaperRecord] {
        try note("bibliographic")
        return bibliographic
    }
}

private func record(_ title: String, _ authors: [String], _ year: Int, doi: String, cited: Int = 1) -> PaperRecord {
    PaperRecord(doi: doi, title: title, authors: authors.map(PaperAuthor.splitting), year: year, kind: .article,
                citedBy: cited, details: .openAlex)
}

@Test func paperCascadeLooksUpIdentifiersWithoutAList() async {
    let registry = FakePaperRegistry()
    registry.byDOI["10.48550/arxiv.1706.03762"] = PaperSamples.attention
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse("1706.03762"))
    #expect(outcome.stage == .identifier)
    #expect(outcome.rows.map(\.record.title) == ["Attention Is All You Need"])
    #expect(registry.calls == ["openAlexWork 10.48550/arXiv.1706.03762"])
}

@Test func paperCascadeStopsAfterRegistryAuthorityInterruptsSearch() async {
    let registry = FakePaperRegistry()
    registry.cancelled = true
    let outcome = await PaperCascade(registry: registry, suggest: { _ in
        Issue.record("An interrupted registry search must never trigger a model request")
        return "cleveland 1988"
    }).run(PaperQuery.parse("cleveland 1988"))
    #expect(outcome.failure == .interrupted)
    #expect(outcome.rows.isEmpty)
    #expect(registry.calls.count == 1)
}

@Test func paperCascadeFallsBackToCrossrefForAnUnknownDOI() async {
    let registry = FakePaperRegistry()
    registry.crossrefByDOI["10.1080/01621459.1988.10478598"] = PaperSamples.shape
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse("doi.org/10.1080/01621459.1988.10478598"))
    #expect(outcome.rows.count == 1)
    #expect(registry.calls.count == 2)
    let missing = await PaperCascade(registry: FakePaperRegistry()).run(PaperQuery.parse("10.9999/none"))
    #expect(missing.identifierMissing)
    #expect(missing.rows.isEmpty)
}

@Test func paperCascadeChecksNamesLocallyAndKeepsCitationOrder() async {
    let registry = FakePaperRegistry()
    registry.structured = { _, _, _ in
        PaperPage(records: [
            record("Locally Weighted Regression", ["William S. Cleveland", "Susan J. Devlin"], 1988, doi: "10.1/loess", cited: 5_894),
            record("Sparse matrices", ["Cleve Ashcraft"], 1988, doi: "10.1/ash", cited: 300),
            record("The Shape Parameter", ["William S. Cleveland", "Robert McGill"], 1988, doi: "10.1/shape", cited: 105),
            record("The Shape Parameter", ["William S. Cleveland", "Robert McGill"], 1988, doi: "10.1/SHAPE", cited: 105),
        ], total: 132)
    }
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse("cleveland 1988"))
    #expect(outcome.stage == .structured)
    #expect(outcome.rows.map(\.record.key) == ["10.1/loess", "10.1/shape"])
    #expect(outcome.rows.first?.matchedAuthors == [0])
    #expect(outcome.total == 130)
    #expect(registry.calls == ["structured cleveland 1988-1988 "])
}

@Test func paperCascadeWidensTheYearOnlyOnZeroRows() async {
    let registry = FakePaperRegistry()
    registry.structured = { _, years, _ in
        years == 1988...1988 ? PaperPage(records: [], total: 0)
            : PaperPage(records: [record("Shape", ["W. Cleveland"], 1989, doi: "10.1/s")], total: 1)
    }
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse("cleveland 1988"))
    #expect(outcome.rows.count == 1)
    #expect(registry.calls == ["structured cleveland 1988-1988 ", "structured cleveland 1987-1989 "])
}

@Test func paperCascadeFreeSearchesWhenNamesFindNobody() async {
    let registry = FakePaperRegistry()
    registry.free = [PaperSamples.attention, record("Attention Is All You Need In Speech Separation", ["Cem Subakan"], 2021, doi: "10.1/speech"),
                     record("Diversification in Banking", ["A Banker"], 2004, doi: "10.1/bank")]
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse("attention is all you need"))
    #expect(outcome.stage == .freeSearch)
    #expect(outcome.rows.first?.record.title == "Attention Is All You Need")
    #expect(!outcome.rows.contains { $0.record.key == "10.1/bank" })
}

@Test func paperCascadeSendsAPastedReferenceStraightToCrossref() async {
    let registry = FakePaperRegistry()
    var crossref = PaperSamples.shape
    crossref.doi = "10.1080/01621459.1984.10478080"
    crossref.year = 1984
    crossref.citedBy = nil
    registry.bibliographic = [crossref, record("Graphical Methods for Assessing", ["Somebody Else"], 1984, doi: "10.2307/2288338")]
    var openAlex = crossref
    openAlex.citedBy = 3_000
    openAlex.details = .openAlex
    registry.byDOI[crossref.key] = openAlex
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse(
        "Cleveland, W. S., & McGill, R. (1984). Graphical perception: Theory, experimentation, and application"))
    #expect(outcome.stage == .reference)
    #expect(outcome.rows.map(\.record.key) == ["10.1080/01621459.1984.10478080"])
    #expect(outcome.rows.first?.record.citedBy == 3_000)
    #expect(outcome.rows.first?.record.details == .crossref)
    #expect(registry.calls == ["bibliographic", "openAlexWorks 1"])
}

@Test func interruptedCitationLookupDoesNotPublishRegistryRows() async {
    let registry = FakePaperRegistry()
    registry.bibliographic = [PaperSamples.shape]
    registry.cancelCitationLookup = true
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse(
        "Cleveland, W. S., & McGill, R. (1988). The Shape Parameter of a Two-Variable Graph"))
    #expect(registry.calls == ["bibliographic", "openAlexWorks 1"])
    #expect(outcome.failure == .interrupted)
    #expect(outcome.rows.isEmpty)
}

@Test func paperCascadeAsksTheModelOnlyForASearchAndOnlyOnce() async {
    let registry = FakePaperRegistry()
    registry.free = [record("Green banking initiatives", ["S Kumar"], 2021, doi: "10.1/green")]
    registry.bibliographic = [record("Vertex Degrees", ["A Graph"], 2015, doi: "10.1/vertex")]
    registry.structured = { names, years, _ in
        names == ["cleveland", "mcgill"] && years == 1988...1988
            ? PaperPage(records: [PaperSamples.shape], total: 1) : PaperPage(records: [], total: 0)
    }
    let asked = FakeCounter()
    let cascade = PaperCascade(registry: registry, suggest: { _ in
        asked.increment()
        return "cleveland mcgill 1988"
    })
    let outcome = await cascade.run(PaperQuery.parse("that paper about banking graphs to 45 degrees"))
    #expect(asked.value == 1)
    #expect(outcome.stage == .suggested)
    #expect(outcome.suggestedSearch == "cleveland mcgill 1988")
    #expect(outcome.rows.map(\.record.key) == [PaperSamples.shape.key])
    // Every row is a registry record; the suggestion is never one.
    #expect(outcome.rows.allSatisfy { $0.record.title != "cleveland mcgill 1988" })
}

@Test func paperCascadeRejectsAModelReplyThatIsNotASearch() async {
    let registry = FakePaperRegistry()
    let cascade = PaperCascade(registry: registry, suggest: { _ in
        "William S. Cleveland, Marylyn E. McGill & Robert McGill (1988) The Shape Parameter of a Two-Variable Graph"
    })
    let outcome = await cascade.run(PaperQuery.parse("the paper about banking to forty five degrees"))
    #expect(outcome.rows.isEmpty)
    #expect(outcome.suggestedSearch == nil)
}

@Test func paperCascadeReportsAnUnreachableRegistry() async {
    let registry = FakePaperRegistry()
    registry.failure = .unreachable("OpenAlex")
    let asked = FakeCounter()
    let outcome = await PaperCascade(registry: registry, suggest: { _ in asked.increment(); return nil })
        .run(PaperQuery.parse("cleveland 1988"))
    #expect(outcome.rows.isEmpty)
    #expect(outcome.failure == .unreachable("OpenAlex"))
    #expect(asked.value == 0)
}

final class FakeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
