import Foundation
import Testing
@testable import OmniCore

private let november2026 = Date(timeIntervalSince1970: 1_794_528_000) // 2026-11-13

private func parse(_ text: String) -> PaperQuery { PaperQuery.parse(text, now: november2026) }

private func substring(_ text: String, _ range: NSRange?) -> String? {
    range.map { (text as NSString).substring(with: $0) }
}

@Test func paperGrammarYearSeparatesNamesFromTitleWords() {
    let query = parse("cleveland 1988 shape")
    #expect(query.names == ["cleveland"])
    #expect(query.year == 1988)
    #expect(query.titleWords == ["shape"])
    #expect(query.shape == .structured)
    #expect(substring("cleveland 1988 shape", query.yearRange) == "1988")
    #expect(query.tintRanges.count == 1)
}

@Test func paperGrammarDropsConnectivesAndInitials() {
    let query = parse("Cleveland & McGill and W. S. Smith et al. 1988")
    #expect(query.names == ["Cleveland", "McGill", "Smith"])
    #expect(query.year == 1988)
}

@Test func paperGrammarWithoutYearTreatsAllWordsAsNames() {
    let query = parse("attention is all you need")
    #expect(query.year == nil)
    #expect(query.names == ["attention", "is", "all", "you", "need"])
    #expect(query.titleWords.isEmpty)
    #expect(query.shape == .structured)
}

@Test func paperGrammarYearMustBeInRange() {
    #expect(parse("smith 1499").year == nil)
    #expect(parse("smith 2027").year == 2027)
    #expect(parse("smith 2028").year == nil)
    // The first four-digit token in range is the year; later ones are title words.
    let query = parse("orwell 1949 1984")
    #expect(query.year == 1949)
    #expect(query.titleWords == ["1984"])
}

@Test func paperGrammarLongInputIsAReferenceOrADescription() {
    let reference = parse("Cleveland, W. S., & McGill, R. (1984). Graphical perception: Theory, experimentation")
    #expect(reference.shape == .reference)
    #expect(reference.year == 1984)
    #expect(reference.names == ["Cleveland", "McGill"])
    let description = parse("that paper about banking graphs to 45 degrees")
    #expect(description.shape == .description)
    #expect(description.year == nil)
    // Five words with a year is still a structured search (O55: six words).
    #expect(parse("cleveland mcgill 1988 shape parameter").shape == .structured)
}

@Test func paperGrammarFindsIdentifiersAnywhere() {
    let arxiv = parse("1706.03762")
    #expect(arxiv.identifier == .arxiv("1706.03762"))
    #expect(arxiv.identifier?.doi == "10.48550/arXiv.1706.03762")
    #expect(arxiv.shape == .identifier)
    #expect(substring("1706.03762", arxiv.identifierRange) == "1706.03762")

    let versioned = parse("see arXiv:1706.03762v5 please")
    #expect(versioned.identifier == .arxiv("1706.03762"))

    let link = "https://doi.org/10.1080/01621459.1988.10478598."
    let doi = parse(link)
    #expect(doi.identifier == .doi("10.1080/01621459.1988.10478598"))
    #expect(substring(link, doi.identifierRange) == "https://doi.org/10.1080/01621459.1988.10478598")

    #expect(parse("http://dx.doi.org/10.1063/1.455642").identifier == .doi("10.1063/1.455642"))
    #expect(parse("(doi: 10.1093/bib/bbad467)").identifier == .doi("10.1093/bib/bbad467"))
    #expect(parse("https://arxiv.org/abs/1706.03762v7").identifier == .arxiv("1706.03762"))
    #expect(parse("https://arxiv.org/pdf/1706.03762.pdf").identifier == .arxiv("1706.03762"))
    #expect(parse("hep-th/9901001").identifier == .arxiv("hep-th/9901001"))
    #expect(parse("words/1234567").identifier == nil)
    // A decimal is not an arXiv ID when its month part is out of range.
    #expect(parse("1988.13").identifier == nil)
    #expect(parse("1913.12345").identifier == nil)
}

@Test func paperGrammarSearchTextIsTheToolsOwnGrammar() {
    #expect(parse("Cleveland, McGill (1988) shape").searchText == "Cleveland McGill 1988 shape")
}

@Test func paperGrammarCountsMeaningfulWordsAndNeverTakesNumbersAsNames() {
    // Three names and a year, with connectives: still a structured search.
    #expect(parse("cleveland & mcgill & devlin 1988").shape == .structured)
    // A half-typed year is not a name.
    let typing = parse("cleveland mcgill 198")
    #expect(typing.year == nil)
    #expect(typing.names == ["cleveland", "mcgill"])
    // Joined initials in a pasted reference are not names.
    #expect(parse("Cleveland WS, McGill R. Graphical perception theory 1984").names.contains("WS") == false)
}
