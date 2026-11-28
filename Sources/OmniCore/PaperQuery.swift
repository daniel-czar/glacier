import Foundation

// Paper's input grammar (amendment `omni-intent-paper.md` §4, C165). It is
// deterministic and runs on every keystroke: the field shows its parse by
// tinting the year and an identifier, and the cascade reads the same parse.

/// A DOI or an arXiv ID found anywhere in the input. An identifier is looked
/// up, never searched for.
public enum PaperIdentifier: Equatable, Hashable, Sendable {
    case doi(String)
    case arxiv(String)

    /// The DOI the registries know. arXiv IDs map to DataCite's
    /// `10.48550/arXiv.<id>`, version suffix dropped.
    public var doi: String {
        switch self {
        case .doi(let value): value
        case .arxiv(let id): "10.48550/arXiv.\(id)"
        }
    }

    /// The summary line's wording: `arXiv 1706.03762`, `DOI 10.1080/…`.
    public var summary: String {
        switch self {
        case .doi(let value): "DOI \(value)"
        case .arxiv(let id): "arXiv \(id)"
        }
    }
}

/// What the cascade does with the input.
public enum PaperQueryShape: Equatable, Sendable {
    case empty
    /// An identifier anywhere: lookup, one record.
    case identifier
    /// Names and/or a year, maybe title words: OpenAlex structured search.
    case structured
    /// Six words or more with a year: a pasted reference (Crossref matcher).
    case reference
    /// Six words or more without a year: a title or a description.
    case description
}

public struct PaperQuery: Equatable, Sendable {
    /// O55: the word count that makes input "long".
    public static let longInputWordCount = 6
    public static let maximumInputLength = 2_048

    public let raw: String
    public let identifier: PaperIdentifier?
    /// UTF-16 range of the identifier as typed (the whole link, if a link).
    public let identifierRange: NSRange?
    public let year: Int?
    /// UTF-16 range of the year token.
    public let yearRange: NSRange?
    /// Folded-free display words before the year (or all words without one),
    /// with `&`, `and`, `et al` and one-letter initials dropped.
    public let names: [String]
    /// Words after the year.
    public let titleWords: [String]
    /// Every word of the input in order, connectives dropped, the year kept.
    public let words: [String]
    public let shape: PaperQueryShape

    /// The ranges the field paints in the mode tint once read.
    public var tintRanges: [NSRange] { [identifierRange, yearRange].compactMap { $0 } }

    /// Normalised search text in the tool's own grammar: `names year title`.
    public var searchText: String {
        (names + (year.map { [String($0)] } ?? []) + titleWords).joined(separator: " ")
    }

    /// Whether a model suggestion reads as the search `paper.search` may
    /// return: one to three names, a year, a few title words, no identifier.
    /// A citation does not.
    public var isSuggestedSearchShape: Bool {
        identifier == nil && year != nil && (1...3).contains(names.count) && titleWords.count <= 4
    }

    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> PaperQuery {
        let latestYear = calendar.component(.year, from: now) + 1
        let raw = String(text.prefix(maximumInputLength))
        if let found = Self.identifier(in: raw) {
            let words = Self.tokens(in: raw).map(\.text)
            return PaperQuery(raw: raw, identifier: found.identifier, identifierRange: found.range,
                              year: nil, yearRange: nil, names: [], titleWords: [], words: words, shape: .identifier)
        }
        let tokens = Self.tokens(in: raw)
        guard !tokens.isEmpty else {
            return PaperQuery(raw: raw, identifier: nil, identifierRange: nil, year: nil, yearRange: nil,
                              names: [], titleWords: [], words: [], shape: .empty)
        }
        var yearIndex: Int?
        var year: Int?
        for (index, token) in tokens.enumerated() {
            guard token.text.count == 4, token.text.allSatisfy(\.isASCIIDigit), let value = Int(token.text),
                  (1500...latestYear).contains(value) else { continue }
            yearIndex = index
            year = value
            break
        }
        let kept = Self.droppingConnectives(tokens)
        let before = kept.filter { yearIndex == nil || $0.index < yearIndex! }
        let after = kept.filter { yearIndex != nil && $0.index > yearIndex! }
        // O55 counts words that mean something: `&`, `and`, `et al` do not count.
        let isLong = kept.count >= longInputWordCount
        // Names are words: one-letter initials and numbers (a half-typed year,
        // a page) never are; in a pasted reference neither are joined initials (`WS`).
        let names = before.map(\.token.text).filter { word in
            guard word.count > 1, !word.allSatisfy(\.isNumber) else { return false }
            return !(isLong && word.count <= 3 && word.allSatisfy(\.isUppercase))
        }
        let titleWords = after.map(\.token.text)
        let words = kept.map(\.token.text)
        let shape: PaperQueryShape = isLong
            ? (year == nil ? .description : .reference)
            : .structured
        return PaperQuery(raw: raw, identifier: nil, identifierRange: nil, year: year,
                          yearRange: yearIndex.map { tokens[$0].range }, names: names, titleWords: titleWords,
                          words: words, shape: shape)
    }

    public init(raw: String, identifier: PaperIdentifier?, identifierRange: NSRange?, year: Int?, yearRange: NSRange?,
                names: [String], titleWords: [String], words: [String], shape: PaperQueryShape) {
        self.raw = raw
        self.identifier = identifier
        self.identifierRange = identifierRange
        self.year = year
        self.yearRange = yearRange
        self.names = names
        self.titleWords = titleWords
        self.words = words
        self.shape = shape
    }

    // MARK: Tokens

    struct Token: Equatable {
        let text: String
        let range: NSRange
    }

    /// Letter and digit runs, keeping inner apostrophes and hyphens
    /// (`D'Arpa`, `Smith-Jones`). Everything else, including OpenAlex's
    /// filter syntax (`,` `|` `:`), separates words.
    static func tokens(in text: String) -> [Token] {
        let ns = text as NSString
        return wordPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let value = ns.substring(with: match.range)
            let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "'’-"))
            guard !trimmed.isEmpty else { return nil }
            let offset = (value as NSString).range(of: trimmed).location
            return Token(text: trimmed, range: NSRange(location: match.range.location + offset, length: (trimmed as NSString).length))
        }
    }

    /// Drops `&`, `and`, `et al` (and `et al.`). `&` never forms a token.
    private static func droppingConnectives(_ tokens: [Token]) -> [(index: Int, token: Token)] {
        var result: [(Int, Token)] = []
        var index = 0
        while index < tokens.count {
            let lower = tokens[index].text.lowercased()
            if lower == "and" { index += 1; continue }
            if lower == "et", index + 1 < tokens.count, tokens[index + 1].text.lowercased() == "al" { index += 2; continue }
            result.append((index, tokens[index]))
            index += 1
        }
        return result
    }

    private static let wordPattern = try! NSRegularExpression(pattern: #"[\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N}'’\-]*"#)

    // MARK: Identifiers

    private static let doiLink = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://)?(?:dx\.)?doi\.org/(10\.\d{4,9}/\S+)"#)
    private static let doiBare = try! NSRegularExpression(pattern: #"(?i)\b(?:doi:\s*)?(10\.\d{4,9}/\S+)"#)
    private static let arxivLink = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://)?(?:www\.)?arxiv\.org/(?:abs|pdf)/([a-z\-]+(?:\.[a-z]{2})?/\d{7}|\d{4}\.\d{4,5})(?:v\d+)?(?:\.pdf)?"#)
    private static let arxivPrefixed = try! NSRegularExpression(
        pattern: #"(?i)\barxiv:\s*([a-z\-]+(?:\.[a-z]{2})?/\d{7}|\d{4}\.\d{4,5})(?:v\d+)?"#)
    private static let arxivNew = try! NSRegularExpression(pattern: #"(?<![\d.])(\d{4}\.\d{4,5})(?:v\d+)?(?![\d.])"#)
    private static let arxivOld = try! NSRegularExpression(pattern: #"\b([a-z\-]+(?:\.[A-Z]{2})?/\d{7})(?:v\d+)?\b"#)

    /// The first identifier in the input, links before bare forms.
    static func identifier(in text: String) -> (identifier: PaperIdentifier, range: NSRange)? {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        if let match = doiLink.firstMatch(in: text, range: all) {
            return doiResult(ns, match)
        }
        if let match = arxivLink.firstMatch(in: text, range: all) ?? arxivPrefixed.firstMatch(in: text, range: all) {
            return (.arxiv(ns.substring(with: match.range(at: 1))), trimmedRange(ns, match.range))
        }
        if let match = doiBare.firstMatch(in: text, range: all) {
            return doiResult(ns, match)
        }
        if let match = arxivNew.firstMatch(in: text, range: all) {
            let id = ns.substring(with: match.range(at: 1))
            // `1988.1234` is not an arXiv ID: the yymm part names a month.
            let month = Int(id.dropFirst(2).prefix(2)) ?? 0
            if (1...12).contains(month) { return (.arxiv(id), match.range) }
        }
        if let match = arxivOld.firstMatch(in: text, range: all), Self.oldArchives.contains(
            String(ns.substring(with: match.range(at: 1)).split(separator: "/").first ?? "").lowercased()
                .split(separator: ".").first.map(String.init) ?? "") {
            return (.arxiv(ns.substring(with: match.range(at: 1))), match.range)
        }
        return nil
    }

    private static func doiResult(_ ns: NSString, _ match: NSTextCheckingResult) -> (PaperIdentifier, NSRange) {
        let doiRange = trimmedRange(ns, match.range(at: 1))
        let whole = NSRange(location: match.range.location, length: NSMaxRange(doiRange) - match.range.location)
        return (.doi(ns.substring(with: doiRange)), whole)
    }

    /// A DOI or link ends before trailing sentence punctuation or a closing bracket.
    private static func trimmedRange(_ ns: NSString, _ range: NSRange) -> NSRange {
        var length = range.length
        let trailing = CharacterSet(charactersIn: ".,;:)]}>\"'’")
        while length > 0, let scalar = Unicode.Scalar(ns.character(at: range.location + length - 1)),
              trailing.contains(scalar) {
            length -= 1
        }
        return NSRange(location: range.location, length: length)
    }

    /// arXiv's pre-2007 archive names; a bare `word/1234567` is an ID only with one of these.
    private static let oldArchives: Set<String> = [
        "astro-ph", "cond-mat", "gr-qc", "hep-ex", "hep-lat", "hep-ph", "hep-th", "math-ph", "nlin", "nucl-ex",
        "nucl-th", "physics", "quant-ph", "math", "cs", "q-bio", "q-fin", "stat", "adap-org", "alg-geom", "chao-dyn",
        "cmp-lg", "comp-gas", "dg-ga", "funct-an", "mtrl-th", "patt-sol", "q-alg", "solv-int", "supr-con", "acc-phys",
        "ao-sci", "atom-ph", "bayes-an", "chem-ph", "plasm-ph"
    ]
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
