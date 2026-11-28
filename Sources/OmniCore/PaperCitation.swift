import Foundation

// Paper's forms and templates (amendment §8, C169–C170). Both templates are
// filled locally from the merged record; a field the record lacks is left
// out with its punctuation, never guessed.

/// What Enter copies. ⇥ steps Citation + DOI → Citation → DOI → BibTeX; the
/// choice sticks between uses (a preference, not content).
public enum PaperForm: String, Codable, Sendable, CaseIterable {
    case citationAndDOI
    case citation
    case doi
    case bibtex

    public var title: String {
        switch self {
        case .citationAndDOI: "Citation + DOI"
        case .citation: "Citation"
        case .doi: "DOI"
        case .bibtex: "BibTeX"
        }
    }

    public var next: PaperForm {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// One displayed block of the selected row and whether Enter copies it.
public struct PaperPart: Equatable, Sendable {
    public enum Role: Equatable, Sendable { case citation, doi, bibtex }
    public let role: Role
    public let text: String
    public let copied: Bool

    public init(role: Role, text: String, copied: Bool) {
        self.role = role
        self.text = text
        self.copied = copied
    }
}

public enum PaperCitation {
    /// O53: all authors up to ten, then `et al.`
    public static let authorCap = 10

    /// The selected row's blocks for a form. The view tints exactly the
    /// copied parts and `copyText` joins exactly those, so the mark is the copy.
    public static func parts(for record: PaperRecord, form: PaperForm) -> [PaperPart] {
        if form == .bibtex { return [PaperPart(role: .bibtex, text: bibtex(record), copied: true)] }
        var parts = [PaperPart(role: .citation, text: citation(record), copied: form != .doi)]
        if let link = record.doiLink {
            parts.append(PaperPart(role: .doi, text: link, copied: form != .citation))
        }
        return parts
    }

    /// The pasteboard text: citation, blank line, DOI for Citation + DOI.
    /// Nil when the form has nothing to copy (DOI form, record without a DOI).
    public static func copyText(for record: PaperRecord, form: PaperForm) -> String? {
        let copied = parts(for: record, form: form).filter(\.copied).map(\.text)
        return copied.isEmpty ? nil : copied.joined(separator: "\n\n")
    }

    // MARK: Citation

    /// `Given Family, Given Family & Given Family (Year) Title, Container, Volume:Issue, First–Last`
    public static func citation(_ record: PaperRecord) -> String {
        var head: [String] = []
        let byline = authorList(record.authors)
        if !byline.isEmpty { head.append(byline) }
        if let year = record.year { head.append("(\(year))") }
        if !record.title.isEmpty { head.append(record.title) }
        var segments = [head.joined(separator: " ")].filter { !$0.isEmpty }
        let pages = pageRange(record, separator: "–")
        switch record.kind {
        case .preprint:
            if let arxiv = record.arxivID { segments.append("arXiv:\(arxiv)") }
            else if let container = record.container { segments.append(container) }
        case .chapter, .proceedings:
            if let container = record.container { segments.append("in \(container)") }
            if let pages { segments.append(pages) }
        case .book:
            if let publisher = record.publisher { segments.append(publisher) }
        case .article, .dataset, .other:
            if let container = record.container { segments.append(container) }
            switch (record.volume, record.issue) {
            case let (volume?, issue?): segments.append("\(volume):\(issue)")
            case let (volume?, nil): segments.append(volume)
            case let (nil, issue?): segments.append(issue)
            case (nil, nil): break
            }
            if let pages { segments.append(pages) }
        }
        return segments.joined(separator: ", ")
    }

    static func authorList(_ authors: [PaperAuthor]) -> String {
        let names = authors.map(\.fullName)
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2...authorCap: return names.dropLast().joined(separator: ", ") + " & " + names.last!
        default: return names.prefix(authorCap).joined(separator: ", ") + " et al."
        }
    }

    static func pageRange(_ record: PaperRecord, separator: String) -> String? {
        guard let first = record.firstPage else { return nil }
        guard let last = record.lastPage, last != first else { return first }
        return first + separator + last
    }

    // MARK: BibTeX

    public static func bibtex(_ record: PaperRecord) -> String {
        let type: String
        var fields: [(String, String)] = []
        // A family-only name with spaces is a corporate author: braced, or BibTeX splits it at "and".
        let authorField = record.authors.map { author in
            author.given == nil && author.family.contains(" ") ? "{\(escape(author.family))}" : escape(author.bibtexName)
        }.joined(separator: " and ")
        if !authorField.isEmpty { fields.append(("author", authorField)) }
        fields.append(("title", escape(record.title)))
        switch record.kind {
        case .article:
            type = "article"
            if let container = record.container { fields.append(("journal", escape(container))) }
        case .proceedings:
            type = "inproceedings"
            if let container = record.container { fields.append(("booktitle", escape(container))) }
        case .chapter:
            type = "incollection"
            if let container = record.container { fields.append(("booktitle", escape(container))) }
            if let publisher = record.publisher { fields.append(("publisher", escape(publisher))) }
        case .book:
            type = "book"
            if let publisher = record.publisher { fields.append(("publisher", escape(publisher))) }
        case .preprint, .dataset, .other:
            type = "misc"
            if record.arxivID == nil, let container = record.container {
                fields.append(("howpublished", escape(container)))
            }
        }
        if let year = record.year { fields.append(("year", String(year))) }
        if record.kind != .preprint && record.kind != .book {
            if let volume = record.volume { fields.append(("volume", volume)) }
            if let issue = record.issue { fields.append(("number", issue)) }
            if let pages = pageRange(record, separator: "--") { fields.append(("pages", pages)) }
        }
        if record.kind == .preprint, let arxiv = record.arxivID {
            fields.append(("eprint", arxiv))
            fields.append(("archivePrefix", "arXiv"))
        }
        if let doi = record.doi { fields.append(("doi", doi)) }
        let width = fields.map(\.0.count).max() ?? 0
        let lines = fields.map { name, value -> String in
            let label = "  " + name.padding(toLength: width, withPad: " ", startingAt: 0) + " = {"
            return label + wrapped(value, name: name, indent: label.count) + "}"
        }
        return "@\(type){\(key(record)),\n" + lines.joined(separator: ",\n") + "\n}"
    }

    /// `cleveland1988shape`: first author's family name, year, first title
    /// word that is not a stop word; lower-case ASCII.
    public static func key(_ record: PaperRecord) -> String {
        let family = record.authors.first.map { PaperText.fold($0.family) } ?? ""
        let word = PaperQuery.tokens(in: record.title).map { PaperText.fold($0.text) }
            .first { !$0.isEmpty && !PaperText.stopWords.contains($0) } ?? ""
        let key = family + (record.year.map(String.init) ?? "") + word
        return key.isEmpty ? "paper" : key
    }

    /// Author lists break before ` and ` past 60 columns, continuation
    /// aligned under the opening brace, as on the canvas.
    private static func wrapped(_ value: String, name: String, indent: Int) -> String {
        guard name == "author", indent + value.count > 64 else { return value }
        let names = value.components(separatedBy: " and ")
        var lines: [String] = []
        var line = ""
        for (index, part) in names.enumerated() {
            let piece = index == 0 ? part : "and " + part
            if line.isEmpty { line = piece; continue }
            if indent + line.count + 1 + piece.count > 64 {
                lines.append(line)
                line = piece
            } else {
                line += " " + piece
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines.joined(separator: "\n" + String(repeating: " ", count: indent))
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\textbackslash{}")
            .replacingOccurrences(of: "&", with: "\\&")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "#", with: "\\#")
            .replacingOccurrences(of: "{", with: "\\{")
            .replacingOccurrences(of: "}", with: "\\}")
            .replacingOccurrences(of: "\\textbackslash\\{\\}", with: "\\textbackslash{}")
    }
}
