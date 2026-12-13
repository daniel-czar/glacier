import Foundation
import Testing
@testable import OmniCore

private func object(_ json: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
}

private func validate(_ json: String, cue: String = "medicine de name magen", near: [String] = [], not: [String] = [],
                      alsoShown: [String] = []) -> TipVolley {
    TipVolleyValidator.validate(object(json), request: TipVolleyRequest(cue: cue, near: near, not: not), alsoShown: alsoShown)
}

// MARK: Validation: one test per rule; each fails if its rule is removed.

@Test func tipValidationIgnoresUnknownKeysAtBothLevels() {
    let volley = validate(#"{"names":[{"t":"Omeprazol","g":"acid blocker, PPI","score":3}],"verdict":"fine","words":[]}"#)
    #expect(volley.terms == ["Omeprazol"])
    #expect(volley.guesses(for: .names).first?.gloss == "acid blocker, PPI")
}

@Test func tipValidationDropsAnEmptyTerm() {
    let volley = validate(#"{"names":[{"t":"   ","g":"blank"},{"t":"","g":"empty"},{"g":"no term"},{"t":"Rennie"}]}"#)
    #expect(volley.terms == ["Rennie"])
}

@Test func tipValidationDropsATermLongerThanFortyCharacters() {
    let forty = String(repeating: "a", count: 40)
    let fortyOne = String(repeating: "b", count: 41)
    let volley = validate(#"{"words":[{"t":"\#(forty)"},{"t":"\#(fortyOne)"}]}"#)
    #expect(volley.terms == [forty])
}

@Test func tipValidationDropsATermOfMoreThanFourWords() {
    let volley = validate(#"{"umbrellas":[{"t":"one two three four"},{"t":"one two three four five"}]}"#)
    #expect(volley.terms == ["one two three four"])
}

@Test func tipValidationDropsALongGlossButKeepsItsTerm() {
    let forty = String(repeating: "g", count: 40)
    let fortyOne = String(repeating: "h", count: 41)
    let volley = validate(#"{"nearby":[{"t":"Sodbrennen","g":"\#(fortyOne)"},{"t":"Reflux","g":"\#(forty)"}]}"#)
    #expect(volley.terms == ["Sodbrennen", "Reflux"])
    #expect(volley.guesses(for: .nearby).map(\.gloss) == [nil, forty])
}

@Test func tipValidationFoldsCaseAndDiacriticsAndTheEarlierSideWins() {
    let volley = validate(#"{"names":[{"t":"Säureblocker","g":"brand"}],"words":[{"t":"SAUREBLOCKER","g":"word"},{"t":"säureblocker"},{"t":"Magenschutz"}]}"#)
    #expect(volley.guesses(for: .names).map(\.term) == ["Säureblocker"])
    #expect(volley.guesses(for: .words).map(\.term) == ["Magenschutz"])
}

@Test func tipValidationRemovesACueWordAndTheWholeCue() {
    let volley = validate(#"{"words":[{"t":"Magen"},{"t":"MEDICINE"},{"t":"medicine de name magen"},{"t":"Magenmittel"}]}"#)
    #expect(volley.terms == ["Magenmittel"])
}

@Test func tipValidationRemovesAnAnchor() {
    let volley = validate(#"{"names":[{"t":"antazida"},{"t":"Rennie"}]}"#, near: ["Antazida"])
    #expect(volley.terms == ["Rennie"])
}

@Test func tipValidationRemovesAShownTerm() {
    let volley = validate(#"{"names":[{"t":"RENNIE"},{"t":"Riopan"}]}"#, not: ["Rennie"])
    #expect(volley.terms == ["Riopan"])
}

@Test func tipValidationRemovesTermsShownUnderPickedThatNeverTravel() {
    let volley = validate(#"{"words":[{"t":"Blurb"},{"t":"synopsis"}]}"#, cue: "book summary thing back", alsoShown: ["blurb"])
    #expect(volley.terms == ["synopsis"])
}

@Test func tipValidationKeepsAtMostNinePerSideAndLetsALaterSideUseTheRest() {
    let names = (1...12).map { #"{"t":"Name\#($0)"}"# }.joined(separator: ",")
    let volley = validate(#"{"names":[\#(names)],"words":[{"t":"Name10"}]}"#)
    #expect(volley.guesses(for: .names).count == 9)
    #expect(volley.guesses(for: .words).map(\.term) == ["Name10"])
}

@Test func tipValidationKeepsFixedOrderAndDropsSilentSides() {
    let volley = validate(#"{"nearby":[{"t":"Reflux"}],"words":"not a list","names":[{"t":""}],"umbrellas":[{"t":"Antazida"},7,{"t":42}]}"#)
    #expect(volley.groups.map(\.side) == [.umbrellas, .nearby])
    #expect(volley.count == 2)
}

@Test func tipKeysKeepSymbolsSoCSharpCPlusPlusAndCAreThreeTerms() {
    #expect(Set(["C#", "C++", "C", "c#"].map(TipText.key)) == ["c#", "c++", "c"])
    #expect(TipText.key("AT&T") != TipText.key("AT T"))
    #expect(TipText.key("Back-cover  copy") == "back cover copy")
    #expect(TipText.key("#") == "#")
    let volley = validate(##"{"names":[{"t":"C#"},{"t":"C++"},{"t":"C"},{"t":"#"}],"words":[{"t":"c++"},{"t":"F#"}]}"##,
                          cue: "language c# microsoft")
    // `c#` is a cue word; `C` is not, and the `c++` on Words repeats Names.
    #expect(volley.guesses(for: .names).map(\.term) == ["C++", "C", "#"])
    #expect(volley.guesses(for: .words).map(\.term) == ["F#"])
    #expect(TipText.cueWords("FAANG, other umbrellas!") == ["faang", "other", "umbrellas"])
}

// Keys shed edge punctuation, separators alone are empty, cue words split further.
@Test func tipKeysShedEdgePunctuationAndSeparatorOnlyTermsAreEmpty() {
    for quoted in ["\"blurb\"", "(blurb)", "blurb.", "«blurb»", "„blurb“"] { #expect(TipText.key(quoted) == "blurb", "\(quoted)") }
    #expect(TipText.key("Magen–Darm") == TipText.key("magen darm"), "the en dash joins like a hyphen")
    #expect(Set(["C#", "C++", "C"].map(TipText.key)).count == 3, "a trailing # or + is not edge punctuation")
    for separators in ["-", "--", "–", " - ", "‐"] { #expect(TipText.key(separators).isEmpty, "\(separators)") }
    #expect(Set(TipText.cueWords("pill/tablet magen-darm Rennie's")).isSuperset(of: ["pill", "tablet", "magen", "darm", "rennie"]))
    let volley = validate(##"{"names":[{"t":"-"},{"t":"--"},{"t":"–"},{"t":"(blurb)"},{"t":"Tablet"},{"t":"Darm"},{"t":"Rennie"},{"t":"Talcid"},{"t":"C#"}],"words":[{"t":"Talcid."}]}"##,
                          cue: "pill/tablet magen-darm Rennie's", alsoShown: ["blurb"])
    #expect(volley.terms == ["Talcid", "C#"])
}

// An echo is a reply of nothing but the example's terms (after the
// ordinary drops), on any side, whatever the cue; otherwise none is dropped.
@Test func tipAnEchoIsAReplyOfNothingButTheExampleWhateverTheCue() {
    let echo = TipVolleyExample.json
    for cue in ["red tape word", "moons of mars", "medicine de name magen"] {
        #expect(validate(echo, cue: cue).count == 0, "\(cue): a verbatim echo is the too-few failure")
    }
    let subset = #"{"names":[{"t":"Phobos"}],"nearby":[{"t":"Deimos"}]}"#
    #expect(validate(subset, cue: "moons of mars").count == 0, "two example items only")
    let shuffled = #"{"words":[{"t":"Deimos"},{"t":"natural satellite"}],"names":[{"t":"moonlet"}]}"#
    #expect(validate(shuffled, cue: "red tape word").count == 0, "example terms on any side")
    let afterDrops = #"{"names":[{"t":"Phobos"},{"t":"Mars"}],"nearby":[{"t":"Deimos"},{"t":"Moons"}]}"#
    #expect(validate(afterDrops, cue: "moons of mars").count == 0, "judged on what is left after the cue words go")
    // A real answer keeps the example's terms on the sides it gives them.
    let answer = #"{"names":[{"t":"Phobos"},{"t":"Ares"}],"words":[{"t":"Trabant"}],"nearby":[{"t":"Deimos"},{"t":"Asaph Hall"}]}"#
    for cue in ["moons of mars", "greek god of fear", "Marsmonde"] {
        let volley = validate(answer, cue: cue)
        #expect(volley.guesses(for: .names).map(\.term) == ["Phobos", "Ares"], "\(cue)")
        #expect(volley.guesses(for: .nearby).map(\.term) == ["Deimos", "Asaph Hall"], "\(cue)")
    }
    let stray = #"{"names":[{"t":"Phobos"},{"t":"Omeprazol"}],"nearby":[{"t":"Reflux"}]}"#
    #expect(validate(stray).terms == ["Phobos", "Omeprazol", "Reflux"], "one example term among real content is kept")
    #expect(TipVolleyExample.items.map(\.side) == TipSide.allCases)
    for item in TipVolleyExample.items { #expect(TipVolleyExample.json.contains(#"{"t": "\#(item.term)", "g": "\#(item.gloss)"}"#)) }
}

// A leading dot stays; contractions and one-letter parts are not cue words.
@Test func tipKeysKeepALeadingDotAndShortStemsAndPartsAreNotCueWords() {
    #expect(TipText.key(".NET") == ".net")
    for spelling in ["blurb.", "\"blurb\"", "(blurb)", "blurb!", "‘blurb’"] { #expect(TipText.key(spelling) == "blurb", "\(spelling)") }
    #expect(validate(#"{"names":[{"t":".NET"},{"t":"Mono"},{"t":"C#"}]}"#, cue: "microsoft dot net framework").terms == [".NET", "Mono", "C#"])
    let novel = validate(#"{"names":[{"t":"It"},{"t":"Pennywise"},{"t":"Derry"}]}"#, cue: "clown horror novel it's by king")
    #expect(novel.terms == ["It", "Pennywise", "Derry"], "`it's` is not a possessive of `it`")
    let language = validate(#"{"names":[{"t":"C"},{"t":"Smalltalk"},{"t":"Objective-C"}]}"#, cue: "objective-c predecessor")
    #expect(language.terms == ["C", "Smalltalk"], "a one-letter part is not a cue word; the whole token still is")
    #expect(TipText.cueWords("Rennie's pill/tablet").contains("rennie"))
    #expect(TipText.cueWords("magen-darm's").contains("darm"), "a possessive stem keeps its parts")
}

// MARK: Text rules

@Test func tipTextFoldsAndSplitsWords() {
    #expect(TipText.fold("  Säure   BLOCKER ") == "saure blocker")
    #expect(TipText.words("Magen-Darm-Mittel, FAANG!") == ["magen", "darm", "mittel", "faang"])
    #expect(TipText.key("Back-cover copy") == TipText.key("back cover  COPY"))
}

@Test func tipCueIsSentAtTwoWordsOrSixCharacters() {
    #expect(!TipText.isSendable(""))
    #expect(!TipText.isSendable("blurb"))
    #expect(!TipText.isSendable("  abcde  "))
    #expect(TipText.isSendable("abcdef"))
    #expect(TipText.isSendable("ab c"))
    #expect(TipText.isSendable("book thing"))
}

@Test func tipRequestCarriesTheContractKeys() throws {
    let request = TipVolleyRequest(cue: "book \"summary\"", near: ["blurb"], not: ["synopsis", "a/b"])
    #expect(request.json == #"{"cue":"book \"summary\"","near":["blurb"],"not":["synopsis","a/b"]}"#)
    let decoded = try JSONDecoder().decode(TipVolleyRequest.self, from: Data(request.json.utf8))
    #expect(decoded == request)
}

// MARK: Picks: one shared word of three letters or more

private let day: TimeInterval = 86_400

@Test func tipPicksMatchOnOneSharedWordOfThreeLettersOrMore() {
    let picks = [
        TipPick(term: "blurb", cue: "book summary thing back", pickedAt: Date(timeIntervalSince1970: 10 * day)),
        TipPick(term: "Omeprazol", cue: "medicine de name magen", pickedAt: Date(timeIntervalSince1970: 11 * day)),
    ]
    #expect(TipPicks.matching("book cover text", in: picks).map(\.term) == ["blurb"])
    // `de` is under three letters; it never matches on its own.
    #expect(TipPicks.matching("de la", in: picks).isEmpty)
    #expect(TipPicks.matching("MÉDICINE", in: picks).map(\.term) == ["Omeprazol"])
    #expect(TipPicks.matching("boo", in: picks).isEmpty)
}

@Test func tipPicksOrderBySharedWordsThenRecencyAndShowThree() {
    let picks = [
        TipPick(term: "old two", cue: "book cover", pickedAt: Date(timeIntervalSince1970: 1 * day)),
        TipPick(term: "new one", cue: "book", pickedAt: Date(timeIntervalSince1970: 9 * day)),
        TipPick(term: "mid one", cue: "book shelf", pickedAt: Date(timeIntervalSince1970: 5 * day)),
        TipPick(term: "older one", cue: "book", pickedAt: Date(timeIntervalSince1970: 2 * day)),
    ]
    #expect(TipPicks.matching("book cover", in: picks).map(\.term) == ["old two", "new one", "mid one"])
}

@Test func tipPicksCountUpOnARepeatAndTakeTheLatestCue() {
    let first = Date(timeIntervalSince1970: 1 * day)
    let second = Date(timeIntervalSince1970: 3 * day)
    var picks = TipPicks.recording(term: "blurb", gloss: "back-cover summary", cue: "book summary thing back", near: [],
                                   at: first, into: [])
    picks = TipPicks.recording(term: "Synopsis", gloss: nil, cue: "plot short", near: [], at: first, into: picks)
    picks = TipPicks.recording(term: "Blurb", gloss: nil, cue: " book  cover text ", near: ["jacket copy"], at: second, into: picks)
    #expect(picks.count == 2)
    let blurb = picks.first
    #expect(blurb?.term == "Blurb")
    #expect(blurb?.count == 2)
    #expect(blurb?.cue == "book cover text")
    #expect(blurb?.near == ["jacket copy"])
    #expect(blurb?.pickedAt == second)
    #expect(blurb?.gloss == "back-cover summary")
}

@Test func tipPicksKeepACapacity() {
    var picks: [TipPick] = []
    for index in 0..<5 {
        picks = TipPicks.recording(term: "term \(index)", gloss: nil, cue: "cue words", near: [],
                                   at: Date(timeIntervalSince1970: Double(index)), into: picks, capacity: 3)
    }
    #expect(picks.map(\.term) == ["term 4", "term 3", "term 2"])
}

// MARK: Grid: three to a row, the two-cell rule, moves

@Test func tipTermTakesOneTwoOrThreeCells() {
    // 526 pt of cells, 4 pt gaps, 18 pt padding: 154.67 / 331.33 / 508 inner.
    func span(_ width: Double) -> Int { TipGrid.span(termWidth: width, cellsWidth: 526, columnGap: 4, horizontalPadding: 18) }
    #expect(span(80) == 1)
    #expect(span(154) == 1)
    #expect(span(160) == 2)
    #expect(span(331) == 2)
    #expect(span(340) == 3)
    #expect(span(2_000) == 3)
    // Exact at the boundary: no rounding pushes a fitting term into two cells.
    let one = TipGrid.labelWidth(span: 1, cellsWidth: 526, columnGap: 4, horizontalPadding: 18)
    #expect(span(one) == 1)
    #expect(span(one + 0.01) == 2)
}

@Test func tipRowsPackInOrderAndAWideCellNeverSplits() {
    let rows = TipGrid.pack(spans: [2, 1, 1])
    #expect(rows == [[.init(index: 0, column: 0, span: 2), .init(index: 1, column: 2, span: 1)],
                     [.init(index: 2, column: 0, span: 1)]])
    let gap = TipGrid.pack(spans: [1, 1, 2, 3, 1])
    #expect(gap.map { $0.map(\.index) } == [[0, 1], [2], [3], [4]])
    #expect(gap[1].first?.span == 2)
    #expect(TipGrid.pack(spans: [1, 1, 1, 1]).map(\.count) == [3, 1])
    #expect(TipGrid.pack(spans: []).isEmpty)
}

@Test func tipArrowsMoveAcrossRowsAndGroupsAndPastTheLastRow() {
    // Group 1: [0 1 2][3]; group 2: [4 (wide) 5][6]
    let rows: [[TipGridPlacement]] = [
        [.init(index: 0, column: 0, span: 1), .init(index: 1, column: 1, span: 1), .init(index: 2, column: 2, span: 1)],
        [.init(index: 3, column: 0, span: 1)],
        [.init(index: 4, column: 0, span: 2), .init(index: 5, column: 2, span: 1)],
        [.init(index: 6, column: 0, span: 1)],
    ]
    #expect(TipGrid.move(from: 2, columns: 1, rows: 0, in: rows) == .to(3))
    #expect(TipGrid.move(from: 0, columns: -1, rows: 0, in: rows) == .none)
    #expect(TipGrid.move(from: 2, columns: 0, rows: 1, in: rows) == .to(3))
    #expect(TipGrid.move(from: 3, columns: 0, rows: 1, in: rows) == .to(4))
    #expect(TipGrid.move(from: 1, columns: 0, rows: 0, in: rows) == .none)
    #expect(TipGrid.move(from: 5, columns: 0, rows: -1, in: rows) == .to(3))
    #expect(TipGrid.move(from: 4, columns: 0, rows: -1, in: rows) == .to(3))
    #expect(TipGrid.move(from: 6, columns: 0, rows: 1, in: rows) == .pastLastRow)
    #expect(TipGrid.move(from: 0, columns: 0, rows: -1, in: rows) == .none)
    #expect(TipGrid.move(from: 99, columns: 0, rows: 1, in: rows) == .to(0))
    #expect(TipGrid.move(from: 0, columns: 0, rows: 1, in: []) == .none)
}
