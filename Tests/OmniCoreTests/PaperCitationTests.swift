import Foundation
import Testing
@testable import OmniCore

enum PaperSamples {
    static let shape = PaperRecord(
        doi: "10.1080/01621459.1988.10478598", title: "The Shape Parameter of a Two-Variable Graph",
        authors: [PaperAuthor(given: "William S.", family: "Cleveland"), PaperAuthor(given: "Marylyn E.", family: "McGill"),
                  PaperAuthor(given: "Robert", family: "McGill")],
        year: 1988, container: "Journal of the American Statistical Association", volume: "83", issue: "402",
        firstPage: "289", lastPage: "300", publisher: "Informa UK Limited", kind: .article, citedBy: 105, details: .crossref)

    static let attention = PaperRecord(
        doi: "https://doi.org/10.48550/arxiv.1706.03762", title: "Attention Is All You Need",
        authors: ["Ashish Vaswani", "Noam Shazeer", "Niki Parmar", "Jakob Uszkoreit", "Llion Jones", "Aidan N. Gomez",
                  "Łukasz Kaiser", "Illia Polosukhin"].map(PaperAuthor.splitting),
        year: 2017, container: "arXiv (Cornell University)", volume: "30", firstPage: "5998", lastPage: "6008",
        kind: .preprint, citedBy: 136_165, details: .openAlex)
}

@Test func paperCitationMatchesTheCanvasArticle() {
    #expect(PaperCitation.citation(PaperSamples.shape)
        == "William S. Cleveland, Marylyn E. McGill & Robert McGill (1988) The Shape Parameter of a Two-Variable Graph, Journal of the American Statistical Association, 83:402, 289–300")
}

@Test func paperCitationMatchesTheCanvasPreprint() {
    let record = PaperSamples.attention
    #expect(record.doi == "10.48550/arXiv.1706.03762")
    #expect(record.arxivID == "1706.03762")
    #expect(PaperCitation.citation(record)
        == "Ashish Vaswani, Noam Shazeer, Niki Parmar, Jakob Uszkoreit, Llion Jones, Aidan N. Gomez, Łukasz Kaiser & Illia Polosukhin (2017) Attention Is All You Need, arXiv:1706.03762")
    #expect(record.doiLink == "https://doi.org/10.48550/arXiv.1706.03762")
}

@Test func paperCitationDropsMissingFieldsWithTheirPunctuation() {
    var record = PaperSamples.shape
    record.issue = nil
    record.lastPage = nil
    #expect(PaperCitation.citation(record).hasSuffix("Association, 83, 289"))
    record.volume = nil
    record.firstPage = nil
    record.year = nil
    #expect(PaperCitation.citation(record)
        == "William S. Cleveland, Marylyn E. McGill & Robert McGill The Shape Parameter of a Two-Variable Graph, Journal of the American Statistical Association")
}

@Test func paperCitationKindTemplates() {
    var chapter = PaperSamples.shape
    chapter.kind = .chapter
    chapter.container = "Handbook of Graphs"
    #expect(PaperCitation.citation(chapter).hasSuffix("Two-Variable Graph, in Handbook of Graphs, 289–300"))
    var book = PaperSamples.shape
    book.kind = .book
    #expect(PaperCitation.citation(book).hasSuffix("Two-Variable Graph, Informa UK Limited"))
}

@Test func paperCitationCapsAuthorsAtTenThenEtAl() {
    var record = PaperSamples.shape
    record.authors = (1...12).map { PaperAuthor(given: "A", family: "Author\($0)") }
    let citation = PaperCitation.citation(record)
    #expect(citation.hasPrefix("A Author1, A Author2"))
    #expect(citation.contains("A Author10 et al. (1988)"))
    #expect(!citation.contains("Author11"))
}

@Test func paperBibtexMatchesTheCanvas() {
    #expect(PaperCitation.bibtex(PaperSamples.shape) == """
    @article{cleveland1988shape,
      author  = {Cleveland, William S. and McGill, Marylyn E.
                 and McGill, Robert},
      title   = {The Shape Parameter of a Two-Variable Graph},
      journal = {Journal of the American Statistical Association},
      year    = {1988},
      volume  = {83},
      number  = {402},
      pages   = {289--300},
      doi     = {10.1080/01621459.1988.10478598}
    }
    """)
}

@Test func paperBibtexPreprintIsMiscWithEprint() {
    let entry = PaperCitation.bibtex(PaperSamples.attention)
    #expect(entry.hasPrefix("@misc{vaswani2017attention,"))
    #expect(entry.contains("eprint        = {1706.03762}"))
    #expect(entry.contains("archivePrefix = {arXiv}"))
    #expect(!entry.contains("pages"))
    #expect(!entry.contains("volume"))
    #expect(entry.contains("Kaiser, Łukasz"))
}

@Test func paperBibtexKeyFoldsToASCII() {
    var record = PaperSamples.shape
    record.authors = [PaperAuthor(given: "Łukasz", family: "Łęcki")]
    record.title = "The Über Graph"
    #expect(PaperCitation.key(record) == "lecki1988uber")
}

@Test func paperFormsStepAndTheMarkIsTheCopy() {
    #expect(PaperForm.citationAndDOI.next == .citation)
    #expect(PaperForm.citation.next == .doi)
    #expect(PaperForm.doi.next == .bibtex)
    #expect(PaperForm.bibtex.next == .citationAndDOI)
    for record in [PaperSamples.shape, PaperSamples.attention] {
        for form in PaperForm.allCases {
            let parts = PaperCitation.parts(for: record, form: form)
            let marked = parts.filter(\.copied).map(\.text).joined(separator: "\n\n")
            #expect(PaperCitation.copyText(for: record, form: form) == marked)
        }
    }
    #expect(PaperCitation.copyText(for: PaperSamples.shape, form: .citationAndDOI)
        == PaperCitation.citation(PaperSamples.shape) + "\n\nhttps://doi.org/10.1080/01621459.1988.10478598")
    #expect(PaperCitation.copyText(for: PaperSamples.shape, form: .doi) == "https://doi.org/10.1080/01621459.1988.10478598")
    var noDOI = PaperSamples.shape
    noDOI.doi = nil
    #expect(PaperCitation.copyText(for: noDOI, form: .doi) == nil)
}

@Test func paperMergeLetsCrossrefDescribeAndOpenAlexCount() throws {
    let openAlex = PaperRecord(
        doi: "https://doi.org/10.1080/01621459.1988.10478598", title: "The shape parameter of a two-variable graph",
        authors: ["William S. Cleveland", "Marylyn E. McGill", "Robert McGill"].map(PaperAuthor.splitting),
        year: 1988, container: "JASA", volume: "83", issue: "402", firstPage: "289", kind: .article,
        citedBy: 105, openAlexID: "https://openalex.org/W1", details: .openAlex)
    var crossref = PaperSamples.shape
    crossref.citedBy = nil
    crossref.container = nil
    let merged = try #require(PaperRecord.merged(openAlex: openAlex, crossref: crossref))
    #expect(merged.title == "The Shape Parameter of a Two-Variable Graph")
    #expect(merged.lastPage == "300")
    #expect(merged.container == "JASA")
    #expect(merged.citedBy == 105)
    #expect(merged.details == .crossref)
    #expect(PaperRecord.merged(openAlex: openAlex, crossref: nil) == openAlex)
}

@Test func paperPagesParseDefensively() {
    #expect(PaperRecord.pages("289-300") == ("289", "300"))
    #expect(PaperRecord.pages("289–300") == ("289", "300"))
    #expect(PaperRecord.pages("e1234") == ("e1234", nil))
    #expect(PaperRecord.pages("596-596") == ("596", nil))
    #expect(PaperRecord.pages(nil) == (nil, nil))
}

@Test func paperAuthorSplittingKeepsParticlesAndDropsSuffixes() {
    #expect(PaperAuthor.splitting("Ludwig van Beethoven") == PaperAuthor(given: "Ludwig", family: "van Beethoven"))
    #expect(PaperAuthor.splitting("Martin Luther King Jr.") == PaperAuthor(given: "Martin Luther", family: "King"))
    #expect(PaperAuthor.splitting("P N Hoffman").initialsName == "P. N. Hoffman")
    #expect(PaperAuthor(given: "Jean-Paul", family: "Sartre").initialsName == "J.-P. Sartre")
}

@Test func paperMatcherFoldsAndLightsTheMatchedNames() {
    #expect(PaperText.fold("Łukasz D'Arpa Müller ß") == "lukaszdarpamullerss")
    #expect(PaperMatcher.matchedAuthors(names: ["cleveland", "mcgill"], in: PaperSamples.shape) == [0, 1, 2])
    #expect(PaperMatcher.matchedAuthors(names: ["clev"], in: PaperSamples.shape) == [0])
    #expect(PaperMatcher.matchedAuthors(names: ["cleveland", "devlin"], in: PaperSamples.shape) == nil)
    let ashcraft = PaperRecord(doi: "10.1/x", title: "Sparse", authors: [PaperAuthor.splitting("Cleve Ashcraft")],
                               year: 1988, kind: .article, details: .openAlex)
    #expect(PaperMatcher.matchedAuthors(names: ["cleveland"], in: ashcraft) == nil)
    let kaiser = PaperSamples.attention
    #expect(PaperMatcher.matchedAuthors(names: ["kaiser"], in: kaiser) == [6])
}

@Test func paperFreeSearchGateNeedsEverySignificantWord() {
    #expect(PaperMatcher.coversWords(["attention", "is", "all", "you", "need"], record: PaperSamples.attention))
    #expect(PaperMatcher.coversWords(["vaswani", "attention"], record: PaperSamples.attention))
    #expect(!PaperMatcher.coversWords(["that", "paper", "about", "banking", "graphs", "to", "45", "degrees"],
                                      record: PaperSamples.shape))
}

@Test func paperLibraryMatchAnswersAuthorsTitlesAndIdentifiers() {
    let entry = PaperLibraryEntry(record: PaperSamples.shape, copiedAt: Date())
    #expect(PaperMatcher.libraryMatch(PaperQuery.parse("cleveland"), entry: entry) == [0])
    #expect(PaperMatcher.libraryMatch(PaperQuery.parse("mcgill 1988 shape"), entry: entry) == [1, 2])
    #expect(PaperMatcher.libraryMatch(PaperQuery.parse("cleveland 1989"), entry: entry) == nil)
    #expect(PaperMatcher.libraryMatch(PaperQuery.parse("10.1080/01621459.1988.10478598"), entry: entry) == [])
    #expect(PaperMatcher.libraryMatch(PaperQuery.parse("devlin"), entry: entry) == nil)
}

@Test func paperAuthorSplittingReadsFamilyCommaGiven() {
    #expect(PaperAuthor.splitting("Zhang, Min") == PaperAuthor(given: "Min", family: "Zhang"))
    #expect(PaperAuthor.splitting("Döbeli Honegger, Beat") == PaperAuthor(given: "Beat", family: "Döbeli Honegger"))
    #expect(PaperAuthor.splitting("King, Jr.") == PaperAuthor(given: nil, family: "King"))
}

@Test func paperBibtexBracesCorporateAuthorsAndEscapes() {
    var record = PaperSamples.shape
    record.authors = [PaperAuthor(given: nil, family: "Food and Agriculture Organization"), PaperAuthor(given: "A", family: "AT&T")]
    record.title = "Sets {a} & 50% #1"
    let entry = PaperCitation.bibtex(record)
    #expect(entry.contains("author  = {{Food and Agriculture Organization} and AT\\&T, A}"))
    #expect(entry.contains("title   = {Sets \\{a\\} \\& 50\\% \\#1}"))
}

@Test func paperTitleKeepsComparisonsButDropsTags() {
    #expect(PaperRecord.cleanTitle("When x < y and z > w") == "When x < y and z > w")
    #expect(PaperRecord.cleanTitle("The <i>E. coli</i> genome<sub>2</sub>.") == "The E. coli genome2")
}

@Test func paperReferenceGateNeedsOneBylineName() async {
    let registry = FakePaperRegistry()
    var crossref = PaperSamples.shape
    crossref.year = 1984
    crossref.doi = "10.1080/01621459.1984.10478080"
    registry.bibliographic = [crossref]
    let outcome = await PaperCascade(registry: registry).run(PaperQuery.parse(
        "Cleveland, William S., and Robert McGill. 1984. Graphical Perception: Theory, Experimentation"))
    #expect(outcome.rows.count == 1)
}
