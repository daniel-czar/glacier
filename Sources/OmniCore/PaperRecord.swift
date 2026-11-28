import Foundation

// Paper's record (amendment §6, C166): one merged record per paper. It is what
// is typeset, copied and stored. Every record came from a registry; nothing a
// model writes becomes one (C164).

/// The row's left column. Crossref's type wins; OpenAlex's fills in.
public enum PaperKind: String, Codable, Sendable, CaseIterable {
    case article
    case proceedings
    case chapter
    case book
    case preprint
    case dataset
    case other

    public var title: String {
        switch self {
        case .article: "Article"
        case .proceedings: "Proceedings"
        case .chapter: "Chapter"
        case .book: "Book"
        case .preprint: "Preprint"
        case .dataset: "Dataset"
        case .other: "Other"
        }
    }

    public static func crossref(_ type: String) -> PaperKind {
        switch type {
        case "journal-article", "journal-issue", "review": .article
        case "proceedings-article", "proceedings": .proceedings
        case "book-chapter", "book-section", "book-part", "reference-entry": .chapter
        case "book", "monograph", "edited-book", "reference-book", "book-set", "book-series", "book-track": .book
        case "posted-content": .preprint
        case "dataset", "database", "component": .dataset
        default: .other
        }
    }

    public static func openAlex(_ type: String, sourceType: String? = nil) -> PaperKind {
        switch type {
        case "preprint": .preprint
        case "book-chapter": .chapter
        case "book", "monograph", "edited-book", "reference-book": .book
        case "dataset": .dataset
        case "proceedings-article", "conference-paper", "proceedings": .proceedings
        case "article", "review", "letter", "editorial", "erratum":
            sourceType == "conference" ? .proceedings : .article
        default: .other
        }
    }
}

public struct PaperAuthor: Codable, Sendable, Equatable, Hashable {
    public var given: String?
    public var family: String

    public init(given: String?, family: String) {
        let given = given?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.given = given?.isEmpty == true ? nil : given
        self.family = family.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `William S. Cleveland`
    public var fullName: String { [given, family].compactMap { $0 }.joined(separator: " ") }

    /// `W. S. Cleveland` — the collapsed row's byline.
    public var initialsName: String {
        guard let given else { return family }
        let initials = given.split(whereSeparator: { $0 == " " || $0 == "." }).compactMap { part -> String? in
            let pieces = part.split(separator: "-")
            guard !pieces.isEmpty else { return nil }
            return pieces.compactMap { $0.first.map { "\($0)." } }.joined(separator: "-")
        }
        return (initials + [family]).joined(separator: " ")
    }

    /// `Cleveland, William S.` — BibTeX's order.
    public var bibtexName: String { given.map { "\(family), \($0)" } ?? family }

    /// Splits an undivided byline (OpenAlex has no given/family split): the
    /// family name is the last word, suffixes dropped and lower-case
    /// particles kept with it (`Ludwig van Beethoven` → `van Beethoven`).
    public static func splitting(_ name: String) -> PaperAuthor {
        // `Family, Given` (a raw byline as printed in some sources).
        let commaParts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        if commaParts.count == 2, !commaParts[0].isEmpty, !commaParts[1].isEmpty,
           !suffixes.contains(commaParts[1].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))) {
            return PaperAuthor(given: commaParts[1], family: commaParts[0])
        }
        var parts = name.split(whereSeparator: \.isWhitespace).map(String.init)
        while parts.count > 1, let last = parts.last,
              suffixes.contains(last.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,"))) {
            parts.removeLast()
        }
        if let last = parts.last, last.hasSuffix(",") { parts[parts.count - 1] = String(last.dropLast()) }
        guard parts.count > 1 else { return PaperAuthor(given: nil, family: parts.first ?? name) }
        var familyStart = parts.count - 1
        while familyStart > 1, particles.contains(parts[familyStart - 1]) { familyStart -= 1 }
        return PaperAuthor(given: parts[..<familyStart].joined(separator: " "),
                           family: parts[familyStart...].joined(separator: " "))
    }

    private static let suffixes: Set<String> = ["jr", "sr", "ii", "iii", "iv"]
    private static let particles: Set<String> = ["van", "von", "de", "der", "den", "da", "di", "du", "le", "la", "del", "della", "dos", "das", "ten", "ter"]
}

/// Where the typeset fields came from; the meta line states it.
public enum PaperDetailsSource: String, Codable, Sendable {
    case crossref
    case openAlex
}

public struct PaperRecord: Codable, Sendable, Equatable, Identifiable {
    /// The DOI as the describing registry spells it (Crossref's casing when it holds the record).
    public var doi: String?
    public var title: String
    public var authors: [PaperAuthor]
    public var year: Int?
    public var container: String?
    public var volume: String?
    public var issue: String?
    public var firstPage: String?
    public var lastPage: String?
    public var publisher: String?
    public var kind: PaperKind
    /// Always OpenAlex's count.
    public var citedBy: Int?
    public var arxivID: String?
    public var openAlexID: String?
    public var details: PaperDetailsSource

    public init(doi: String?, title: String, authors: [PaperAuthor], year: Int?, container: String? = nil,
                volume: String? = nil, issue: String? = nil, firstPage: String? = nil, lastPage: String? = nil,
                publisher: String? = nil, kind: PaperKind, citedBy: Int? = nil, arxivID: String? = nil,
                openAlexID: String? = nil, details: PaperDetailsSource) {
        self.doi = doi.map(PaperRecord.normalizedDOI)
        self.title = PaperRecord.cleanTitle(title)
        self.authors = authors.filter { !$0.family.isEmpty }
        self.year = year
        self.container = container.flatMap(PaperRecord.nonEmpty)
        self.volume = volume.flatMap(PaperRecord.nonEmpty)
        self.issue = issue.flatMap(PaperRecord.nonEmpty)
        self.firstPage = firstPage.flatMap(PaperRecord.nonEmpty)
        self.lastPage = lastPage.flatMap(PaperRecord.nonEmpty)
        self.publisher = publisher.flatMap(PaperRecord.nonEmpty)
        self.kind = kind
        self.citedBy = citedBy
        self.arxivID = arxivID ?? self.doi.flatMap(PaperRecord.arxivID(fromDOI:))
        self.openAlexID = openAlexID
        self.details = details
    }

    /// Duplicates merge on the lower-cased DOI; a record without one keys on its OpenAlex ID.
    public var id: String { key }
    public var key: String {
        if let doi { return doi.lowercased() }
        if let openAlexID { return openAlexID }
        return "title:" + PaperText.fold(title)
    }

    public var doiURL: URL? {
        guard let doi else { return nil }
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "?#"))
        return URL(string: "https://doi.org/" + (doi.addingPercentEncoding(withAllowedCharacters: allowed) ?? doi))
    }

    /// `https://doi.org/<doi>` as copied (plain, not percent-encoded).
    public var doiLink: String? { doi.map { "https://doi.org/\($0)" } }

    // MARK: Merge (§6)

    /// Crossref wins for title, authors, container, volume, issue, pages,
    /// year and kind; OpenAlex fills any field Crossref lacks; citations are
    /// always OpenAlex's. Without Crossref the OpenAlex record stands as is.
    public static func merged(openAlex: PaperRecord?, crossref: PaperRecord?) -> PaperRecord? {
        guard let crossref else { return openAlex }
        guard let openAlex else { return crossref }
        let crossrefPages = crossref.firstPage != nil
        return PaperRecord(
            doi: crossref.doi ?? openAlex.doi,
            title: crossref.title.isEmpty ? openAlex.title : crossref.title,
            authors: crossref.authors.isEmpty ? openAlex.authors : crossref.authors,
            year: crossref.year ?? openAlex.year,
            container: crossref.container ?? openAlex.container,
            volume: crossref.volume ?? openAlex.volume,
            issue: crossref.issue ?? openAlex.issue,
            firstPage: crossrefPages ? crossref.firstPage : openAlex.firstPage,
            lastPage: crossrefPages ? crossref.lastPage : openAlex.lastPage,
            publisher: crossref.publisher ?? openAlex.publisher,
            kind: crossref.kind == .other ? openAlex.kind : crossref.kind,
            citedBy: openAlex.citedBy,
            arxivID: openAlex.arxivID ?? crossref.arxivID,
            openAlexID: openAlex.openAlexID,
            details: .crossref
        )
    }

    // MARK: Normalising

    /// Lower-cases the `10.48550/arxiv.` prefix to arXiv's own spelling and
    /// strips a `doi.org` prefix if one slipped through.
    public static func normalizedDOI(_ value: String) -> String {
        var doi = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/", "http://dx.doi.org/", "doi:"]
        where doi.lowercased().hasPrefix(prefix) {
            doi = String(doi.dropFirst(prefix.count))
        }
        if doi.lowercased().hasPrefix("10.48550/arxiv.") {
            doi = "10.48550/arXiv." + doi.dropFirst("10.48550/arxiv.".count)
        }
        return doi
    }

    public static func arxivID(fromDOI doi: String) -> String? {
        let lower = doi.lowercased()
        guard lower.hasPrefix("10.48550/arxiv.") else { return nil }
        let id = String(doi.dropFirst("10.48550/arxiv.".count))
        return id.isEmpty ? nil : id
    }

    /// `first–last` from a page string: `289-300`, `289–300`, `e1234`, `289`.
    public static func pages(_ value: String?) -> (first: String?, last: String?) {
        guard let value = value.flatMap(nonEmpty) else { return (nil, nil) }
        let parts = value.split(whereSeparator: { $0 == "-" || $0 == "–" || $0 == "—" }).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        guard let first = parts.first else { return (nil, nil) }
        let last = parts.count > 1 ? parts.last : nil
        return (first, last == first ? nil : last)
    }

    static func cleanTitle(_ value: String) -> String {
        // Crossref titles carry JATS/HTML tags (`<i>`, `<sub>`, `<mml:math>`); `x < y and z > w` is not one.
        let untagged = value.replacingOccurrences(of: #"</?[A-Za-z][A-Za-z0-9:.-]*(?:\s[^<>]*)?/?>"#, with: "", options: .regularExpression)
        let collapsed = untagged.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.hasSuffix(".") && !collapsed.hasSuffix("..") ? String(collapsed.dropLast()) : collapsed
    }

    static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// A paper the person copied: the tool's own corpus (C173), stored as its
/// merged record. It answers offline and ranks first.
public struct PaperLibraryEntry: Codable, Sendable, Equatable, Identifiable {
    public var record: PaperRecord
    public var copiedAt: Date

    public init(record: PaperRecord, copiedAt: Date) {
        self.record = record
        self.copiedAt = copiedAt
    }

    public var id: String { record.key }
}

// MARK: Matching

public enum PaperText {
    /// Case, diacritics and script folded to lower-case ASCII letters and
    /// digits: `Łukasz` → `lukasz`, `D'Arpa` → `darpa`.
    public static func fold(_ value: String) -> String {
        let latin = value.applyingTransform(StringTransform("Any-Latin; Latin-ASCII; Lower"), reverse: false)
            ?? value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        return String(latin.unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
    }

    /// The folded word parts of a family name: `van der Berg` → `vanderberg`,
    /// `van`, `der`, `berg`; `Smith-Jones` → `smithjones`, `smith`, `jones`.
    static func familyKeys(_ family: String) -> [String] {
        let parts = family.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map { fold(String($0)) }
        return [fold(family)] + parts.filter { !$0.isEmpty }
    }

    /// Title words a title must contain to count as a match; stop words never count.
    static func significant(_ words: [String]) -> [String] {
        words.map(fold).filter { !$0.isEmpty && !stopWords.contains($0) }
    }

    static let stopWords: Set<String> = [
        "a", "an", "the", "of", "on", "in", "and", "for", "to", "with", "from", "by", "at", "as", "is", "are", "was",
        "be", "or", "its", "it", "that", "this", "about", "into", "via", "all", "you", "we", "our", "what", "which",
        "how", "why", "paper", "article"
    ]
}

public enum PaperMatcher {
    /// Step 4, the local check: each typed name is a prefix of some author's
    /// family name (case and diacritics folded). Returns the indices of the
    /// authors that matched, for lighting; nil when a name matches no one.
    public static func matchedAuthors(names: [String], in record: PaperRecord) -> Set<Int>? {
        let typed = names.map(PaperText.fold).filter { !$0.isEmpty }
        guard !typed.isEmpty else { return [] }
        let keys = record.authors.map { PaperText.familyKeys($0.family) }
        var matched: Set<Int> = []
        for name in typed {
            let hits = keys.indices.filter { index in keys[index].contains { $0.hasPrefix(name) } }
            guard !hits.isEmpty else { return nil }
            matched.formUnion(hits)
        }
        return matched
    }

    /// The pasted-reference gate: some typed name is a byline family name.
    /// A pasted byline carries given names and initials the strict check would refuse.
    public static func anyAuthorMatched(names: [String], in record: PaperRecord) -> Set<Int>? {
        let typed = names.map(PaperText.fold).filter { !$0.isEmpty }
        guard !typed.isEmpty else { return [] }
        let keys = record.authors.map { PaperText.familyKeys($0.family) }
        let hits = Set(keys.indices.filter { index in typed.contains { name in keys[index].contains { $0.hasPrefix(name) } } })
        return hits.isEmpty ? nil : hits
    }

    /// The free-search gate: every significant typed word is a prefix of a
    /// title word or an author's family name. A description that matched
    /// nothing in particular returns nothing, so the model step can run.
    public static func coversWords(_ words: [String], record: PaperRecord) -> Bool {
        let typed = PaperText.significant(words)
        guard !typed.isEmpty else { return false }
        let titleWords = Set(PaperQuery.tokens(in: record.title).map { PaperText.fold($0.text) })
        let families = record.authors.flatMap { PaperText.familyKeys($0.family) }
        return typed.allSatisfy { word in
            titleWords.contains { $0.hasPrefix(word) } || families.contains { $0.hasPrefix(word) }
        }
    }

    /// A copied paper answers when its DOI is the typed identifier, or when
    /// every word matches an author or the title and the year agrees.
    public static func libraryMatch(_ query: PaperQuery, entry: PaperLibraryEntry) -> Set<Int>? {
        let record = entry.record
        if let identifier = query.identifier {
            return record.key == identifier.doi.lowercased() ? [] : nil
        }
        if let year = query.year, record.year != year { return nil }
        let words = query.names + query.titleWords
        guard !words.isEmpty else { return query.year == nil ? nil : [] }
        let titleWords = PaperQuery.tokens(in: record.title).map { PaperText.fold($0.text) }
        let keys = record.authors.map { PaperText.familyKeys($0.family) }
        var matched: Set<Int> = []
        for word in words.map(PaperText.fold) where !word.isEmpty {
            let hits = keys.indices.filter { index in keys[index].contains { $0.hasPrefix(word) } }
            if hits.isEmpty, !titleWords.contains(where: { $0.hasPrefix(word) }) { return nil }
            matched.formUnion(hits)
        }
        return matched
    }
}
