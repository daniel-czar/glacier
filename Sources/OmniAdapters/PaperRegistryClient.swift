import Foundation
import OmniCore

/// One GET with redirects disabled; returns the body and HTTP status.
public typealias PaperHTTPGet = @Sendable (URLRequest) async throws -> (Data, Int)

/// OpenAlex finds, Crossref describes (C166). The OpenAlex key travels only
/// in the `Authorization` header; Crossref gets a `mailto=` only when Settings
/// holds a contact address. Nothing else identifies the person.
public struct PaperRegistryClient: PaperRegistry {
    public static let openAlexBase = URL(string: "https://api.openalex.org")!
    public static let crossrefBase = URL(string: "https://api.crossref.org")!
    public static let openAlexSelect = "id,doi,title,publication_year,cited_by_count,type,primary_location,authorships,biblio"
    public static let crossrefSelect = "DOI,type,title,subtitle,container-title,volume,issue,page,issued,published,author,publisher"

    private let get: PaperHTTPGet
    private let openAlexKey: @Sendable () -> String?
    private let contactEmail: @Sendable () -> String?

    public init(get: @escaping PaperHTTPGet,
                openAlexKey: @escaping @Sendable () -> String?,
                contactEmail: @escaping @Sendable () -> String? = { nil }) {
        self.get = get
        self.openAlexKey = openAlexKey
        self.contactEmail = contactEmail
    }

    // MARK: OpenAlex

    public func openAlexWork(doi: String) async throws -> PaperRecord? {
        let path = "/works/https://doi.org/" + Self.pathEncoded(doi)
        guard let data = try await openAlex(path: path, query: [("select", Self.openAlexSelect)], notFoundIsNil: true) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let record = Self.openAlexRecord(object) else { throw PaperRegistryError.malformed("OpenAlex") }
        return record
    }

    public func openAlexWorks(dois: [String]) async throws -> [PaperRecord] {
        let unique = Array(NSOrderedSet(array: dois.map { $0.lowercased() })) as? [String] ?? []
        guard !unique.isEmpty else { return [] }
        let filter = "doi:" + unique.prefix(25).joined(separator: "|")
        return try await openAlexList(query: [("filter", filter), ("per-page", String(min(25, unique.count)))]).records
    }

    public func openAlexStructured(names: [String], years: ClosedRange<Int>?, titleWords: [String]) async throws -> PaperPage {
        var filters: [String] = []
        let names = Self.filterValue(names)
        let title = Self.filterValue(titleWords)
        if !names.isEmpty { filters.append("raw_author_name.search:" + names) }
        if let years { filters.append("publication_year:" + years.map(String.init).joined(separator: "|")) }
        if !title.isEmpty { filters.append("title.search:" + title) }
        guard !filters.isEmpty else { return PaperPage(records: []) }
        return try await openAlexList(query: [("filter", filters.joined(separator: ",")), ("sort", "cited_by_count:desc"), ("per-page", "25")])
    }

    public func openAlexSearch(words: [String], years: ClosedRange<Int>?) async throws -> PaperPage {
        let search = Self.filterValue(words)
        guard !search.isEmpty else { return PaperPage(records: []) }
        var query = [("search", search), ("per-page", "10")]
        if let years { query.append(("filter", "publication_year:" + years.map(String.init).joined(separator: "|"))) }
        return try await openAlexList(query: query)
    }

    private func openAlexList(query: [(String, String)]) async throws -> PaperPage {
        guard let data = try await openAlex(path: "/works", query: query + [("select", Self.openAlexSelect)], notFoundIsNil: false),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]] else { throw PaperRegistryError.malformed("OpenAlex") }
        let total = (object["meta"] as? [String: Any])?["count"] as? Int
        return PaperPage(records: results.compactMap(Self.openAlexRecord), total: total)
    }

    private func openAlex(path: String, query: [(String, String)], notFoundIsNil: Bool) async throws -> Data? {
        try Task.checkCancellation()
        guard let key = openAlexKey()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty, key.utf8.count <= 4_096,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PaperRegistryError.missingKey
        }
        var request = URLRequest(url: try Self.url(Self.openAlexBase, path: path, query: query))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request, registry: "OpenAlex", origin: Self.openAlexBase, notFoundIsNil: notFoundIsNil)
    }

    // MARK: Crossref

    public func crossrefWork(doi: String) async throws -> PaperRecord? {
        // arXiv's DOIs are DataCite's; Crossref answers 404 for every one.
        if doi.lowercased().hasPrefix("10.48550/") { return nil }
        let path = "/works/" + Self.pathEncoded(doi)
        guard let data = try await crossref(path: path, query: [], notFoundIsNil: true) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = object["message"] as? [String: Any],
              let record = Self.crossrefRecord(message) else { throw PaperRegistryError.malformed("Crossref") }
        return record
    }

    public func crossrefBibliographic(_ text: String) async throws -> [PaperRecord] {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return [] }
        guard let data = try await crossref(path: "/works", query: [
                  ("query.bibliographic", String(text.prefix(1_000))), ("rows", "5"), ("select", Self.crossrefSelect)
              ], notFoundIsNil: false),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = object["message"] as? [String: Any],
              let items = message["items"] as? [[String: Any]] else { throw PaperRegistryError.malformed("Crossref") }
        return items.compactMap(Self.crossrefRecord)
    }

    private func crossref(path: String, query: [(String, String)], notFoundIsNil: Bool) async throws -> Data? {
        var query = query
        if let email = contactEmail()?.trimmingCharacters(in: .whitespacesAndNewlines), email.contains("@") {
            query.append(("mailto", email))
        }
        var request = URLRequest(url: try Self.url(Self.crossrefBase, path: path, query: query))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request, registry: "Crossref", origin: Self.crossrefBase, notFoundIsNil: notFoundIsNil)
    }

    // MARK: Transport

    private func send(_ request: URLRequest, registry: String, origin: URL, notFoundIsNil: Bool) async throws -> Data? {
        try Task.checkCancellation()
        guard request.httpMethod == "GET", let url = request.url,
              url.scheme == "https", url.host == origin.host, (url.port ?? 443) == 443,
              url.user == nil, url.password == nil, url.fragment == nil else {
            throw PaperRegistryError.malformed(registry)
        }
        var request = request
        request.timeoutInterval = 8
        let data: Data
        let status: Int
        do {
            (data, status) = try await get(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as PaperRegistryError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw PaperRegistryError.unreachable(registry)
        }
        try Task.checkCancellation()
        if status == 404, notFoundIsNil { return nil }
        guard (200..<300).contains(status) else { throw PaperRegistryError.refused(registry, status) }
        return data
    }

    static func url(_ base: URL, path: String, query: [(String, String)]) throws -> URL {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw PaperRegistryError.malformed("request") }
        components.percentEncodedPath = path
        if !query.isEmpty {
            components.percentEncodedQuery = query.map { "\(queryEncoded($0.0))=\(queryEncoded($0.1))" }.joined(separator: "&")
        }
        guard let url = components.url else { throw PaperRegistryError.malformed("request") }
        return url
    }

    /// Filter syntax characters (`,` `|` `:`) never reach a filter value;
    /// the grammar's tokens already exclude them, this is the second guard.
    static func filterValue(_ words: [String]) -> String {
        words.map { $0.replacingOccurrences(of: #"[,|:&]"#, with: " ", options: .regularExpression) }
            .joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// ASCII only: `CharacterSet.alphanumerics` would pass non-ASCII letters
    /// through unencoded, which `percentEncodedQuery` rejects. `|` is encoded.
    private static let asciiAlphanumerics = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    private static let queryAllowed: CharacterSet = asciiAlphanumerics.union(CharacterSet(charactersIn: "-._~:,/@"))

    private static func queryEncoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? value
    }

    private static let pathAllowed: CharacterSet = asciiAlphanumerics.union(CharacterSet(charactersIn: "-._~/():;"))

    static func pathEncoded(_ doi: String) -> String {
        doi.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? doi
    }

    // MARK: Parsing

    static func openAlexRecord(_ object: [String: Any]) -> PaperRecord? {
        let title = (object["title"] as? String) ?? (object["display_name"] as? String) ?? ""
        guard !title.isEmpty else { return nil }
        let doi = (object["doi"] as? String).map(PaperRecord.normalizedDOI)
        let location = object["primary_location"] as? [String: Any]
        let source = location?["source"] as? [String: Any]
        let biblio = object["biblio"] as? [String: Any] ?? [:]
        var first = biblio["first_page"] as? String
        var last = biblio["last_page"] as? String
        // OpenAlex often repeats the first page as the last (`289–289`): first page only.
        if let firstPage = first, last == firstPage { last = nil }
        if first == nil, last != nil { first = last; last = nil }
        let authors = (object["authorships"] as? [[String: Any]] ?? []).compactMap { authorship -> PaperAuthor? in
            // `display_name` is normalised (`Aidan N. Gomez`); the raw byline may read `Aidan N.Gomez` or `Zhang, Min`.
            let raw = ((authorship["author"] as? [String: Any])?["display_name"] as? String)
                ?? (authorship["raw_author_name"] as? String)
            guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return PaperAuthor.splitting(raw)
        }
        let landing = location?["landing_page_url"] as? String
        let arxiv = doi.flatMap(PaperRecord.arxivID(fromDOI:)) ?? landing.flatMap(arxivID(fromLink:))
        let type = object["type"] as? String ?? ""
        return PaperRecord(
            doi: doi, title: title, authors: authors, year: object["publication_year"] as? Int,
            container: source?["display_name"] as? String,
            volume: biblio["volume"] as? String, issue: biblio["issue"] as? String,
            firstPage: first, lastPage: last,
            publisher: source?["host_organization_name"] as? String,
            // An arXiv DOI is a preprint whatever OpenAlex types it.
            kind: doi.flatMap(PaperRecord.arxivID(fromDOI:)) != nil ? .preprint
                : PaperKind.openAlex(type, sourceType: source?["type"] as? String),
            citedBy: object["cited_by_count"] as? Int, arxivID: arxiv,
            openAlexID: object["id"] as? String, details: .openAlex
        )
    }

    static func crossrefRecord(_ message: [String: Any]) -> PaperRecord? {
        guard let doi = message["DOI"] as? String else { return nil }
        var title = (message["title"] as? [String])?.first ?? ""
        if let subtitle = (message["subtitle"] as? [String])?.first, !subtitle.isEmpty,
           !title.localizedCaseInsensitiveContains(subtitle) {
            title += ": " + subtitle
        }
        guard !title.isEmpty else { return nil }
        let authors = (message["author"] as? [[String: Any]] ?? []).compactMap { author -> PaperAuthor? in
            if let family = author["family"] as? String { return PaperAuthor(given: author["given"] as? String, family: family) }
            if let name = author["name"] as? String { return PaperAuthor(given: nil, family: name) }
            return nil
        }
        let pages = PaperRecord.pages(message["page"] as? String)
        let type = message["type"] as? String ?? ""
        return PaperRecord(
            doi: doi, title: title, authors: authors, year: year(message["issued"]) ?? year(message["published"]),
            container: (message["container-title"] as? [String])?.first,
            volume: message["volume"] as? String, issue: message["issue"] as? String,
            firstPage: pages.first, lastPage: pages.last,
            publisher: message["publisher"] as? String,
            kind: PaperKind.crossref(type), details: .crossref
        )
    }

    private static func year(_ value: Any?) -> Int? {
        guard let parts = (value as? [String: Any])?["date-parts"] as? [[Any]], let first = parts.first?.first else { return nil }
        return (first as? Int) ?? (first as? String).flatMap(Int.init)
    }

    private static func arxivID(fromLink link: String) -> String? {
        guard let range = link.range(of: #"arxiv\.org/(?:abs|pdf)/([^\s?#]+?)(?:v\d+)?(?:\.pdf)?$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let tail = link[range].split(separator: "/", maxSplits: 2).dropFirst(2).first.map(String.init) ?? ""
        let id = tail.replacingOccurrences(of: #"(v\d+)?(\.pdf)?$"#, with: "", options: .regularExpression)
        return id.isEmpty ? nil : id
    }
}
