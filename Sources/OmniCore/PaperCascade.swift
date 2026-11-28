import Foundation

// Paper's cascade (amendment §5, C167): identifier → copied papers →
// structured search → local name check → OpenAlex free search → Crossref
// reference matcher → model-suggested search. Copied papers (step 2) are
// local and run in the session on every keystroke; this type runs the
// registry steps after the debounce.

public struct PaperPage: Sendable, Equatable {
    public var records: [PaperRecord]
    /// The registry's own count (OpenAlex `meta.count`); nil when unknown.
    public var total: Int?

    public init(records: [PaperRecord], total: Int? = nil) {
        self.records = records
        self.total = total
    }
}

/// A registry failure the summary line can explain on hover. Remote error
/// bodies are never shown: they may echo the input.
public enum PaperRegistryError: Error, Sendable, Equatable, CustomStringConvertible {
    case missingKey
    case offline
    case interrupted
    case unreachable(String)
    case refused(String, Int)
    case malformed(String)

    public var description: String {
        switch self {
        case .missingKey: "No OpenAlex key. Add it in Settings → Tools & Data → Paper."
        case .offline: "Online registry searches are disabled."
        case .interrupted: "The registry search was interrupted. Edit the query to try again."
        case .unreachable(let registry): "\(registry) is unreachable."
        case .refused(let registry, let status):
            status == 429 ? "\(registry) asked us to slow down (HTTP 429)." : "\(registry) returned HTTP \(status)."
        case .malformed(let registry): "\(registry) sent a reply Paper could not read."
        }
    }
}

/// The two registries, as the cascade needs them. Adapters implement it over
/// HTTP; tests use fakes. Each call honours task cancellation.
public protocol PaperRegistry: Sendable {
    /// OpenAlex `GET /works/https://doi.org/<doi>`; nil on 404.
    func openAlexWork(doi: String) async throws -> PaperRecord?
    /// OpenAlex `filter=doi:a|b|…`, for citations on Crossref-found rows.
    func openAlexWorks(dois: [String]) async throws -> [PaperRecord]
    /// Step 3, most cited first.
    func openAlexStructured(names: [String], years: ClosedRange<Int>?, titleWords: [String]) async throws -> PaperPage
    /// Step 5, relevance order.
    func openAlexSearch(words: [String], years: ClosedRange<Int>?) async throws -> PaperPage
    /// Crossref `GET /works/<doi>`; nil only on a 404 (not in Crossref).
    func crossrefWork(doi: String) async throws -> PaperRecord?
    /// Step 6, `query.bibliographic`, rows=5.
    func crossrefBibliographic(_ text: String) async throws -> [PaperRecord]
}

public enum PaperStage: Sendable, Equatable {
    case identifier
    case structured
    case freeSearch
    case reference
    case suggested
}

public struct PaperResultRow: Sendable, Equatable, Identifiable {
    public var record: PaperRecord
    /// Author indices to light: the typed names that matched.
    public var matchedAuthors: Set<Int>
    public var copiedAt: Date?

    public init(record: PaperRecord, matchedAuthors: Set<Int> = [], copiedAt: Date? = nil) {
        self.record = record
        self.matchedAuthors = matchedAuthors
        self.copiedAt = copiedAt
    }

    public var id: String { record.key }
}

public struct PaperSearchOutcome: Sendable, Equatable {
    public var rows: [PaperResultRow]
    public var total: Int?
    public var stage: PaperStage?
    /// Step 7: the search the model suggested, in the tool's grammar.
    public var suggestedSearch: String?
    /// The first registry failure, if any; rows may still be present.
    public var failure: PaperRegistryError?
    /// An identifier no registry holds.
    public var identifierMissing: Bool

    public init(rows: [PaperResultRow] = [], total: Int? = nil, stage: PaperStage? = nil, suggestedSearch: String? = nil,
                failure: PaperRegistryError? = nil, identifierMissing: Bool = false) {
        self.rows = rows
        self.total = total
        self.stage = stage
        self.suggestedSearch = suggestedSearch
        self.failure = failure
        self.identifierMissing = identifierMissing
    }
}

public struct PaperCascade: Sendable {
    /// `paper.search`: a description in, a search in the tool's grammar out (or nil).
    public typealias Suggest = @Sendable (String) async throws -> String?

    public let registry: any PaperRegistry
    public let suggest: Suggest?

    public init(registry: any PaperRegistry, suggest: Suggest? = nil) {
        self.registry = registry
        self.suggest = suggest
    }

    public func run(_ query: PaperQuery) async -> PaperSearchOutcome {
        var failure: PaperRegistryError?
        switch query.shape {
        case .empty:
            return PaperSearchOutcome()
        case .identifier:
            return await lookup(query.identifier!)
        case .reference:
            // A pasted reference goes straight to the matcher: its initials and
            // journal words would only narrow a structured search to nothing.
            let rows = await attempt(&failure) { try await referenceMatch(query) } ?? []
            if !rows.isEmpty { return await withCitations(rows, stage: .reference, failure: failure) }
        case .structured, .description:
            if let outcome = await structuredWithTolerance(query, failure: &failure) { return outcome }
            let free = await attempt(&failure) { try await freeSearch(query) }
            if let free, !free.rows.isEmpty {
                return PaperSearchOutcome(rows: free.rows, total: free.total, stage: .freeSearch, failure: failure)
            }
            let rows = await attempt(&failure) { try await referenceMatch(query) } ?? []
            if !rows.isEmpty { return await withCitations(rows, stage: .reference, failure: failure) }
        }
        guard !Task.isCancelled else { return PaperSearchOutcome(failure: failure) }
        // Step 7, once: the model may only suggest a search. Its text is never a row.
        // A registry that failed would fail the suggested search too.
        guard failure == nil, let suggest,
              let suggestion = try? await suggest(query.raw), !Task.isCancelled else {
            return PaperSearchOutcome(failure: failure)
        }
        let suggested = PaperQuery.parse(suggestion)
        guard suggested.isSuggestedSearchShape else {
            return PaperSearchOutcome(failure: failure)
        }
        var suggestedFailure: PaperRegistryError?
        let outcome = await structuredWithTolerance(suggested, failure: &suggestedFailure)
        return PaperSearchOutcome(rows: outcome?.rows ?? [], total: outcome?.total, stage: .suggested,
                                  suggestedSearch: suggested.searchText, failure: failure ?? suggestedFailure)
    }

    // MARK: Steps

    /// Step 1: OpenAlex by DOI, then Crossref by DOI. One record, no list.
    func lookup(_ identifier: PaperIdentifier) async -> PaperSearchOutcome {
        let doi = identifier.doi
        var failure: PaperRegistryError?
        if let record = await attempt(&failure, { try await registry.openAlexWork(doi: doi) }) ?? nil {
            return PaperSearchOutcome(rows: [PaperResultRow(record: record)], total: 1, stage: .identifier, failure: failure)
        }
        if let record = await attempt(&failure, { try await registry.crossrefWork(doi: doi) }) ?? nil {
            return PaperSearchOutcome(rows: [PaperResultRow(record: record)], total: 1, stage: .identifier, failure: failure)
        }
        return PaperSearchOutcome(stage: .identifier, failure: failure, identifierMissing: failure == nil)
    }

    /// Steps 3–4 with C172's year tolerance: exact first, ±1 only on zero rows.
    func structuredWithTolerance(_ query: PaperQuery, failure: inout PaperRegistryError?) async -> PaperSearchOutcome? {
        guard !query.names.isEmpty || query.year != nil else { return nil }
        let exact = query.year.map { $0...$0 }
        if let page = await attempt(&failure, { try await structured(query, years: exact) }), !page.rows.isEmpty {
            return PaperSearchOutcome(rows: page.rows, total: page.total, stage: .structured, failure: failure)
        }
        guard let year = query.year, !Task.isCancelled else { return nil }
        if let page = await attempt(&failure, { try await structured(query, years: (year - 1)...(year + 1)) }),
           !page.rows.isEmpty {
            return PaperSearchOutcome(rows: page.rows, total: page.total, stage: .structured, failure: failure)
        }
        return nil
    }

    func structured(_ query: PaperQuery, years: ClosedRange<Int>?) async throws -> (rows: [PaperResultRow], total: Int?) {
        let page = try await registry.openAlexStructured(names: query.names, years: years, titleWords: query.titleWords)
        let rows = Self.deduplicated(page.records.compactMap { record -> PaperResultRow? in
            guard let matched = PaperMatcher.matchedAuthors(names: query.names, in: record) else { return nil }
            return PaperResultRow(record: record, matchedAuthors: matched)
        })
        let dropped = page.records.count - rows.count
        return (rows, page.total.map { max(rows.count, $0 - dropped) })
    }

    /// Step 5: relevance order, kept only when every significant word is in
    /// the title or a byline (the gate that lets a description fall through).
    func freeSearch(_ query: PaperQuery) async throws -> (rows: [PaperResultRow], total: Int?) {
        let words = query.names + query.titleWords
        guard !words.isEmpty else { return ([], nil) }
        let page = try await registry.openAlexSearch(words: words, years: query.year.map { $0...$0 })
        let rows = Self.deduplicated(page.records.filter { PaperMatcher.coversWords(words, record: $0) }.map { record in
            PaperResultRow(record: record, matchedAuthors: PaperMatcher.matchedAuthors(names: query.names, in: record) ?? [])
        })
        return (rows, rows.count)
    }

    /// Step 6: Crossref's matcher. With a year the row must be within a year
    /// and carry the typed names; without one it must cover the words.
    func referenceMatch(_ query: PaperQuery) async throws -> [PaperResultRow] {
        let records = try await registry.crossrefBibliographic(query.raw)
        guard let year = query.year else {
            return Self.deduplicated(records.compactMap { record -> PaperResultRow? in
                guard PaperMatcher.coversWords(query.words, record: record) else { return nil }
                return PaperResultRow(record: record, matchedAuthors: PaperMatcher.matchedAuthors(names: query.names, in: record) ?? [])
            })
        }
        // C172 here too: the exact year first, a year either side only when none matches.
        func rows(within tolerance: Int) -> [PaperResultRow] {
            Self.deduplicated(records.compactMap { record -> PaperResultRow? in
                guard let found = record.year, abs(found - year) <= tolerance,
                      let matched = PaperMatcher.anyAuthorMatched(names: query.names, in: record) else { return nil }
                return PaperResultRow(record: record, matchedAuthors: matched)
            })
        }
        let exact = rows(within: 0)
        return exact.isEmpty ? rows(within: 1) : exact
    }

    /// Crossref-found rows take their citation count from OpenAlex (C166).
    func withCitations(_ rows: [PaperResultRow], stage: PaperStage, failure: PaperRegistryError?) async -> PaperSearchOutcome {
        var failure = failure
        let dois = rows.compactMap(\.record.doi)
        let found = dois.isEmpty ? [] : (await attempt(&failure) { try await registry.openAlexWorks(dois: dois) } ?? [])
        guard !Task.isCancelled, failure != .interrupted else { return PaperSearchOutcome(failure: .interrupted) }
        let byKey = Dictionary(found.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let merged = rows.map { row -> PaperResultRow in
            guard let openAlex = byKey[row.record.key] else { return row }
            var next = row
            next.record = PaperRecord.merged(openAlex: openAlex, crossref: row.record) ?? row.record
            return next
        }
        return PaperSearchOutcome(rows: merged, total: merged.count, stage: stage, failure: failure)
    }

    /// Duplicates merge on the DOI; the first (most cited or most relevant) stays.
    static func deduplicated(_ rows: [PaperResultRow]) -> [PaperResultRow] {
        var seen: Set<String> = []
        return rows.filter { seen.insert($0.record.key).inserted }
    }

    /// Runs one registry step; records the first failure and yields nil
    /// instead of throwing, so later steps can still answer.
    private func attempt<T: Sendable>(_ failure: inout PaperRegistryError?, _ body: () async throws -> T) async -> T? {
        guard !Task.isCancelled, failure != .interrupted else { return nil }
        do {
            return try await body()
        } catch is CancellationError {
            failure = .interrupted
            return nil
        } catch let error as PaperRegistryError {
            if failure == nil { failure = error }
            return nil
        } catch {
            if failure == nil { failure = .unreachable("The registry") }
            return nil
        }
    }
}
