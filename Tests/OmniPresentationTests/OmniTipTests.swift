import AppKit
import Foundation
import Testing
@testable import OmniCore
@testable import OmniPresentation

/// A `tip.volley` stand-in. Held replies wait for `release`, ignoring
/// cancellation, as a provider that cannot stop would; the session must
/// still discard a reply that is no longer current.
private actor VolleyFake {
    private(set) var requests: [TipVolleyRequest] = []
    private(set) var alsoShown: [[String]] = []
    private var holding = false
    private var released: Set<Int> = []
    private let reply: @Sendable (TipVolleyRequest, Int) throws -> TipVolley

    init(reply: @escaping @Sendable (TipVolleyRequest, Int) throws -> TipVolley) { self.reply = reply }

    func hold(_ value: Bool) { holding = value }
    func release(_ index: Int) { released.insert(index) }

    func call(_ request: TipVolleyRequest, _ shown: [String]) async throws -> TipVolley {
        let index = requests.count
        requests.append(request)
        alsoShown.append(shown)
        while holding, !released.contains(index) { try? await Task.sleep(for: .milliseconds(2)) }
        return try reply(request, index)
    }
}

private func volley(names: [String] = [], words: [String] = [], umbrellas: [String] = [], nearby: [String] = []) -> TipVolley {
    func guesses(_ terms: [String]) -> [TipGuess] { terms.map { TipGuess(term: $0, gloss: "gloss of \($0)") } }
    return TipVolley(groups: [
        .init(side: .names, guesses: guesses(names)), .init(side: .words, guesses: guesses(words)),
        .init(side: .umbrellas, guesses: guesses(umbrellas)), .init(side: .nearby, guesses: guesses(nearby)),
    ])
}

private let medicine = volley(names: ["Omeprazol", "Pantoprazol", "Esomeprazol", "Iberogast"],
                              words: ["Magenmittel"], umbrellas: ["Antazida"], nearby: ["Sodbrennen"])

/// Eight points per character: a term of 20 characters needs two cells.
@MainActor private func fixedWidth(_ term: String) -> Double { Double(term.count * 8) }

@MainActor private func session(_ fake: VolleyFake, library: [TipPick] = [], debounce: Duration = .zero,
                                measureLine: @escaping OmniTipSession.Measure = { Double($0.count * 4) },
                                recorded: @escaping OmniTipSession.RecordPick = { _, _, _, _ in }) -> OmniTipSession {
    OmniTipSession(library: library, debounce: debounce, measure: fixedWidth, measureLine: measureLine,
                   volley: { request, shown in try await fake.call(request, shown) }, recordPick: recorded)
}

@MainActor private func key(_ code: UInt16, _ characters: String, flags: NSEvent.ModifierFlags = [], repeated: Bool = false) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: repeated, keyCode: code)!
}

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
}

@MainActor private func waitUntil(_ condition: @MainActor () async -> Bool) async throws {
    for _ in 0..<400 {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
}

private let blurbPick = TipPick(term: "blurb", gloss: "back-cover summary", cue: "book summary thing back",
                                pickedAt: Date(timeIntervalSince1970: 1_796_342_400)) // 4 Dec 2026

@Suite(.serialized) struct OmniTipSessionTests {
    @Test @MainActor func tipOpensEmptyWithNoResultRegionAndSendsNothing() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        tip.open()
        #expect(tip.cells.isEmpty && tip.groups.isEmpty && tip.selectedIndex == nil)
        #expect(tip.summaryLine.isEmpty)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.isEmpty)
    }

    @Test @MainActor func tipSendsAfterThePauseOnceTheCueHasTwoWordsOrSixCharacters() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake, debounce: .milliseconds(80))
        tip.open(input: "blurb")
        try await Task.sleep(for: .milliseconds(150))
        #expect(await fake.requests.isEmpty)
        tip.inputChanged("blurbs")
        #expect(await fake.requests.isEmpty)
        try await Task.sleep(for: .milliseconds(20))
        #expect(await fake.requests.isEmpty, "the pause has not passed")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(await fake.requests == [TipVolleyRequest(cue: "blurbs", near: [], not: [])])
        tip.inputChanged("blurbs  ")
        try await Task.sleep(for: .milliseconds(150))
        #expect(await fake.requests.count == 1, "whitespace does not change the cue")
        tip.close()
    }

    @Test @MainActor func tipDrawsSidesInFixedOrderAndSelectsTheFirstCell() async throws {
        let fake = VolleyFake { _, _ in volley(names: ["Omeprazol"], words: ["Magenmittel", "Säureblocker"], nearby: ["Sodbrennen"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(tip.groups.map(\.label) == ["Names", "Words", "Nearby"])
        #expect(tip.groups.map(\.cells) == [0..<1, 1..<3, 3..<4])
        #expect(tip.selectedIndex == 0)
        #expect(tip.summaryLine == "Omeprazol · 4 guesses")
        #expect(!tip.isDimmed && !tip.isRequesting)
    }

    @Test @MainActor func tipTypingDimsTheVolleyAndAStaleReplyNeverLands() async throws {
        let fake = VolleyFake { request, _ in
            switch request.cue {
            case "medicine de name": volley(names: ["Old one", "Old two", "Old three"])
            case "medicine de name ma": volley(names: ["Stale one", "Stale two", "Stale three"])
            default: volley(names: ["New one", "New two", "New three"])
            }
        }
        let tip = session(fake)
        tip.open(input: "medicine de name")
        try await waitUntil { tip.cells.count == 3 }
        await fake.hold(true)
        tip.inputChanged("medicine de name ma")
        #expect(tip.isDimmed)
        #expect(tip.cells.map(\.term) == ["Old one", "Old two", "Old three"], "the old volley stays, dimmed")
        try await waitUntil { tip.isRequesting }
        #expect(tip.summaryLine == "Old one · 3 guesses")
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        #expect(controller.view.subviews.contains { $0.accessibilityIdentifier() == "omni.tip.working" }, "the stepping dot shows")
        #expect(controller.gridView.cellViews.allSatisfy { $0.alphaValue == 0.42 })
        tip.inputChanged("medicine de name magen")
        try await waitUntil { tip.isRequesting }
        await fake.release(1)
        try await Task.sleep(for: .milliseconds(40))
        #expect(tip.cells.map(\.term) == ["Old one", "Old two", "Old three"], "a reply for an older cue is discarded")
        #expect(tip.isDimmed)
        await fake.release(2)
        try await waitUntil { !tip.isDimmed }
        #expect(tip.cells.map(\.term) == ["New one", "New two", "New three"])
        #expect(await fake.requests.map(\.cue) == ["medicine de name", "medicine de name ma", "medicine de name magen"])
    }

    @Test @MainActor func tipPickedAnswersBeforeTheModelAndIsNeverDimmed() async throws {
        let fake = VolleyFake { _, _ in volley(words: ["blurb", "cover copy", "tagline", "jacket copy"]) }
        let tip = session(fake, library: [blurbPick])
        tip.open(input: "book cover text")
        #expect(tip.cells.map(\.term) == ["blurb"], "Picked shows on the keystroke")
        #expect(tip.summaryLine == "blurb · picked before")
        try await waitUntil { tip.cells.count > 1 }
        #expect(tip.groups.map(\.label) == ["Picked", "Words"])
        #expect(tip.cells.map(\.term) == ["blurb", "cover copy", "tagline", "jacket copy"], "a picked term counts as shown")
        #expect(tip.guessCount == 3)
        #expect(await fake.alsoShown.first == ["blurb"])
        #expect(await fake.requests.first?.not == [], "a base volley carries no `not`; Picked is removed locally")
        #expect(OmniTipSession.pickedLine(blurbPick).hasSuffix(" · book summary thing back"))
        await fake.hold(true)
        tip.inputChanged("book cover text sho")
        #expect(tip.isDimmed)
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        let cells = controller.gridView.cellViews
        #expect(cells.first?.alphaValue == 1)
        #expect(cells.dropFirst().allSatisfy { $0.alphaValue == 0.42 })
        #expect(controller.gridView.labelViews.first?.alphaValue == 1)
        await fake.hold(false)
        tip.close()
    }

    @Test @MainActor func tipNearerAsksAroundTheAnchorAndRemovingItRestoresFromMemory() async throws {
        let fake = VolleyFake { request, _ in
            request.near.isEmpty ? medicine : volley(names: ["Rennie", "Maaloxan", "Talcid"], words: ["Säurebinder"])
        }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let first = tip.cells
        _ = tip.moveSelection(columns: 0, rows: 1)
        let anchor = try #require(tip.selectedCell?.term)
        #expect(tip.addAnchor())
        #expect(tip.anchors == [anchor])
        #expect(tip.input == "medicine de name magen", "the cue stays as typed")
        #expect(tip.isDimmed)
        try await waitUntil { !tip.isDimmed }
        #expect(tip.cells.map(\.term) == ["Rennie", "Maaloxan", "Talcid", "Säurebinder"])
        #expect(await fake.requests.last == TipVolleyRequest(cue: "medicine de name magen", near: [anchor], not: []))
        #expect(tip.removeLastAnchor())
        #expect(tip.anchors.isEmpty)
        #expect(tip.cells == first, "the earlier volley, from memory")
        #expect(!tip.isDimmed && !tip.isRequesting)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 2, "no request for a remembered volley")
    }

    @Test @MainActor func tipKeepsThreeAnchorsAndTheOldestDrops() async throws {
        let fake = VolleyFake { request, index in
            volley(names: ["A\(index)", "B\(index)", "C\(index)"])
        }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        var added: [String] = []
        for step in 0..<4 {
            try await waitUntil { tip.cells.first?.term == "A\(step)" && !tip.isDimmed }
            added.append(try #require(tip.selectedCell?.term))
            #expect(tip.addAnchor())
        }
        #expect(tip.anchors == Array(added.suffix(3)))
        #expect(!tip.anchors.contains(added[0]))
    }

    @Test @MainActor func tipAReplyForAnOlderAnchorSetIsDiscarded() async throws {
        let fake = VolleyFake { request, _ in
            request.near.isEmpty ? medicine : volley(names: ["Late one", "Late two", "Late three"])
        }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let first = tip.cells
        await fake.hold(true)
        #expect(tip.addAnchor())
        try await waitUntil { tip.isRequesting }
        #expect(tip.removeLastAnchor())
        #expect(tip.cells == first)
        await fake.release(1)
        try await Task.sleep(for: .milliseconds(40))
        #expect(tip.cells == first)
        #expect(tip.anchors.isEmpty)
    }

    @Test @MainActor func tipMoreAppendsTermsNotShownBelowAHairlineAndMovesTheSelection() async throws {
        let fake = VolleyFake { request, _ in
            request.not.isEmpty ? medicine : volley(names: ["Riopan"], nearby: ["Natron", "Gaviscon"])
        }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(tip.summaryLine == "Omeprazol · 7 guesses")
        while !tip.isOnLastRow { _ = tip.moveSelection(columns: 0, rows: 1) }
        #expect(tip.selectedCell?.term == "Sodbrennen")
        #expect(tip.summaryLine == "Sodbrennen · 7 guesses · ↓ more")
        _ = tip.moveSelection(columns: 0, rows: 1)
        try await waitUntil { tip.volleys.count == 2 }
        #expect(await fake.requests.last?.not == medicine.terms)
        #expect(tip.groups.map(\.volley) == [0, 0, 0, 0, 1, 1])
        #expect(tip.groups.suffix(2).map(\.label) == ["Names", "Nearby"])
        #expect(tip.selectedCell?.term == "Riopan")
        #expect(tip.summaryLine == "Riopan · 10 guesses")
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        #expect(controller.gridView.hairlines.count == 1)
    }

    @Test @MainActor func tipMoreSupersededByTypingIsDiscarded() async throws {
        let fake = VolleyFake { request, _ in
            if !request.not.isEmpty { return volley(names: ["More one", "More two", "More three"]) }
            return request.cue == "medicine de name magen" ? medicine : volley(names: ["Fresh one", "Fresh two", "Fresh three"])
        }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        await fake.hold(true)
        while !tip.isOnLastRow { _ = tip.moveSelection(columns: 0, rows: 1) }
        _ = tip.moveSelection(columns: 0, rows: 1)
        try await waitUntil { tip.isRequesting }
        tip.inputChanged("medicine de name magenschmerz")
        await fake.release(1)
        try await Task.sleep(for: .milliseconds(40))
        #expect(tip.volleys.count == 1)
        #expect(!tip.cells.contains { $0.term == "More one" })
        await fake.release(2)
        try await waitUntil { !tip.isDimmed }
        #expect(tip.cells.map(\.term) == ["Fresh one", "Fresh two", "Fresh three"])
    }

    @Test(arguments: [false, true]) @MainActor
    func tipFailureShowsTheMarkAndKeepsPicked(retryable: Bool) async throws {
        let fake = VolleyFake { _, _ in
            throw EphemeralToolFailure("Provider: the service did not answer.", retryable: retryable)
        }
        let tip = session(fake, library: [blurbPick])
        tip.open(input: "book cover text")
        try await waitUntil { tip.failure != nil }
        #expect(tip.failure == "Provider: the service did not answer.")
        #expect(tip.cells.map(\.term) == ["blurb"])
        #expect(tip.summaryLine == "blurb · picked before")
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        #expect(controller.routeLabel.toolTip == "Provider: the service did not answer.")
        #expect(controller.routeLabel.stringValue.hasPrefix("● "))
        #expect(controller.hints.contains(.init("↩", "Copy and close")))
        #expect(!tip.canRetry)

        let unpicked = session(fake)
        unpicked.open(input: "medicine de name magen")
        try await waitUntil { unpicked.failure != nil }
        #expect(unpicked.cells.isEmpty)
        #expect(unpicked.summaryLine == "No guesses")
        #expect(unpicked.canRetry == retryable)
    }

    @Test @MainActor func tipCopyRecordsTheTermWithItsCueAndAnchors() async throws {
        let fake = VolleyFake { request, _ in request.near.isEmpty ? medicine : volley(names: ["Rennie", "Talcid", "Riopan"]) }
        var recorded: [[String]] = []
        let tip = session(fake, recorded: { term, gloss, cue, near in recorded.append([term, gloss ?? "", cue] + near) })
        tip.open(input: "medicine  de name magen ")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(tip.addAnchor())
        try await waitUntil { !tip.isDimmed }
        #expect(tip.copyText == "Rennie")
        tip.noteCopied()
        #expect(recorded == [["Rennie", "gloss of Rennie", "medicine de name magen", "Omeprazol"]])
        tip.inputChanged("tummy medicine")
        #expect(tip.picked.map(\.term) == ["Rennie"], "the pick answers at once")
    }

    @Test @MainActor func tipParkKeepsEverythingAndResumeSendsNothingForWhatIsShown() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        _ = tip.moveSelection(columns: 2, rows: 0)
        let cells = tip.cells
        let selection = tip.selectedIndex
        tip.park()
        tip.resume()
        #expect(tip.cells == cells && tip.selectedIndex == selection && !tip.isDimmed && !tip.isRequesting)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 1)

        // A send owed at ⇥ is cancelled while parked and asked for on return.
        await fake.hold(true)
        tip.inputChanged("medicine de name magen tablets")
        try await waitUntil { tip.isRequesting }
        tip.park()
        #expect(!tip.isRequesting && tip.isDimmed)
        await fake.release(1)
        try await Task.sleep(for: .milliseconds(30))
        #expect(tip.isDimmed && tip.cells == cells, "nothing lands while parked")
        await fake.hold(false)
        tip.resume()
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.count == 3)
    }

    @Test @MainActor func tipSummarySaysOneGuessAndArrowsCrossGroups() async throws {
        let fake = VolleyFake { _, _ in volley(names: ["Omeprazol"], words: ["Magenmittel", "Säureblocker", "Magenschutz", "Antazida"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(tip.rows.map { $0.map(\.index) } == [[0], [1, 2, 3], [4]])
        _ = tip.moveSelection(columns: 0, rows: 1)
        #expect(tip.selectedCell?.term == "Magenmittel")
        _ = tip.moveSelection(columns: 0, rows: 1)
        #expect(tip.selectedCell?.term == "Antazida")
        _ = tip.moveSelection(columns: -1, rows: 0)
        #expect(tip.selectedCell?.term == "Magenschutz")
        let one = session(VolleyFake { _, _ in volley(names: ["Omeprazol"]) })
        one.open(input: "medicine de name magen")
        try await waitUntil { !one.cells.isEmpty }
        #expect(one.summaryLine == "Omeprazol · 1 guess · ↓ more")
    }

    @Test @MainActor func tipLongTermsTakeTwoThenThreeCells() async throws {
        // At eight points a character: 154.67 pt fit one cell, 331.33 pt two.
        let long = "Protonenpumpenhemmer" // 160 pt
        let longer = "Protonenpumpenhemmer und Antazida" // 264 pt
        let longest = String(repeating: "y", count: 42) // 336 pt
        let fake = VolleyFake { _, _ in volley(umbrellas: [long, "Antazida", longer, longest]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        #expect(tip.rows.flatMap { $0 }.map(\.span) == [2, 1, 2, 3])
        #expect(tip.rows.map { $0.map(\.index) } == [[0, 1], [2], [3]])
    }

    // The cue is what the model reads, so case and diacritics count.
    @Test @MainActor func tipADiacriticOrCaseEditIsANewCueButWhitespaceIsNot() async throws {
        let fake = VolleyFake { request, _ in volley(words: ["\(request.cue) one", "\(request.cue) two", "\(request.cue) three"]) }
        let tip = session(fake)
        tip.open(input: "zahlen bitte")
        try await waitUntil { !tip.cells.isEmpty }
        tip.inputChanged("zählen bitte")
        #expect(tip.isDimmed)
        try await waitUntil { !tip.isDimmed }
        tip.inputChanged("Zählen bitte")
        try await waitUntil { !tip.isDimmed && tip.cells.first?.term == "Zählen bitte one" }
        tip.inputChanged("  Zählen   bitte ")
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.map(\.cue) == ["zahlen bitte", "zählen bitte", "Zählen bitte"])
        tip.inputChanged("zahlen bitte")
        #expect(!tip.isDimmed && tip.cells.first?.term == "zahlen bitte one", "typed back: from memory")
        #expect(await fake.requests.count == 3)
    }

    // A Picked term on screen is a shown term.
    @Test @MainActor func tipPickedTermsAreShownTermsForMoreAndOfferNearer() async throws {
        let fake = VolleyFake { _, _ in volley(words: ["cover copy", "tagline", "jacket copy"]) }
        let tip = session(fake, library: [blurbPick])
        tip.open(input: "book cover text")
        try await waitUntil { tip.cells.count == 4 }
        #expect(tip.selectedCell?.isPicked == true)
        #expect(tip.canNearer)
        while !tip.isOnLastRow { _ = tip.moveSelection(columns: 0, rows: 1) }
        _ = tip.moveSelection(columns: 0, rows: 1)
        try await waitUntil { tip.volleys.count == 2 }
        #expect(await fake.requests.last?.not == ["blurb", "cover copy", "tagline", "jacket copy"])
        tip.select(0)
        #expect(tip.addAnchor())
        #expect(tip.anchors == ["blurb"])
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.last?.near == ["blurb"])
    }

    // With the oldest anchor dropped, removing the last still brings back the screen before that Nearer.
    @Test @MainActor func tipRemovingTheLastAnchorRestoresTheScreenBeforeThatNearer() async throws {
        let fake = VolleyFake { _, index in volley(names: ["A\(index)", "B\(index)", "C\(index)"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        for step in 0..<4 {
            try await waitUntil { tip.cells.first?.term == "A\(step)" && !tip.isDimmed }
            if step == 3 { tip.select(1) }
            #expect(tip.addAnchor())
        }
        try await waitUntil { tip.cells.first?.term == "A4" && !tip.isDimmed }
        #expect(tip.anchors == ["A1", "A2", "B3"])
        #expect(tip.removeLastAnchor())
        #expect(tip.anchors == ["A0", "A1", "A2"], "the anchors that screen had")
        #expect(tip.cells.first?.term == "A3" && tip.selectedCell?.term == "B3")
        #expect(!tip.isDimmed && !tip.isRequesting)
        #expect(tip.removeLastAnchor())
        #expect(tip.anchors == ["A0", "A1"] && tip.cells.first?.term == "A2")
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 5, "from memory, no request")

        // × on another chip removes that anchor and asks for the set that is left.
        #expect(tip.removeAnchor(at: 0))
        #expect(tip.anchors == ["A1"])
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.count == 6)
        #expect(await fake.requests.last?.near == ["A1"])
        #expect(tip.removeAnchor(at: 0))
        #expect(tip.anchors.isEmpty && tip.cells.first?.term == "A0", "that set was remembered")
        #expect(await fake.requests.count == 6)
    }

    // Below the send threshold nothing is owed, so nothing stays on screen.
    @Test @MainActor func tipShorteningBelowTheThresholdTakesTheVolleyOffAndTypingBackRestoresIt() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake, library: [TipPick(term: "Rennie", cue: "magen tablets", pickedAt: Date())])
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.guessCount == 7 }
        tip.inputChanged("magen")
        #expect(tip.volleys.isEmpty && !tip.isDimmed && !tip.isRequesting)
        #expect(tip.cells.map(\.term) == ["Rennie"], "Picked stays")
        tip.inputChanged("mage")
        #expect(tip.cells.isEmpty && tip.selectedCell == nil)
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        #expect(controller.keyHintsView.hints.isEmpty && controller.copyButton.isHidden)
        tip.inputChanged("medicine de name magen")
        #expect(tip.guessCount == 7 && !tip.isDimmed, "from memory")
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 1)
    }

    // A trailing space is not a new cue: More in flight and the selection stay.
    @Test @MainActor func tipAWhitespaceEditKeepsTheSelectionAndAMoreInFlight() async throws {
        // A base request carries no `not`; More carries every term shown.
        let fake = VolleyFake { request, _ in request.not.isEmpty ? medicine : volley(names: ["Riopan", "Natron", "Talcid"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        await fake.hold(true)
        while !tip.isOnLastRow { _ = tip.moveSelection(columns: 0, rows: 1) }
        let selected = tip.selectedIndex
        _ = tip.moveSelection(columns: 0, rows: 1)
        try await waitUntil { tip.isRequesting }
        tip.inputChanged("medicine de name magen ")
        #expect(tip.isRequesting && tip.selectedIndex == selected)
        await fake.hold(false)
        try await waitUntil { tip.volleys.count == 2 }
        #expect(await fake.requests.map(\.not.count) == [0, 7])
        #expect(tip.selectedCell?.term == "Riopan")
    }

    // Undoing a Nearer pressed while the base volley was still owed asks for it.
    @Test @MainActor func tipUndoingANearerFromAPickWhileTheVolleyWasOwedAsksForIt() async throws {
        let fake = VolleyFake { request, _ in
            request.near.isEmpty ? medicine : volley(names: ["Rennie", "Maaloxan", "Talcid"])
        }
        let tip = session(fake, library: [TipPick(term: "Antazida tablets", cue: "magen tablets", pickedAt: Date())])
        await fake.hold(true)
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.isRequesting }
        #expect(tip.selectedCell?.isPicked == true && tip.guessCount == 0)
        #expect(tip.addAnchor())
        try await waitUntil { await fake.requests.count == 2 }
        await fake.release(1)
        try await waitUntil { tip.guessCount == 3 }
        #expect(tip.removeLastAnchor())
        #expect(tip.anchors.isEmpty)
        try await waitUntil { await fake.requests.count == 3 }
        #expect(await fake.requests.last == TipVolleyRequest(cue: "medicine de name magen", near: [], not: []),
                "the owed volley is asked for again")
        await fake.release(2)
        try await waitUntil { tip.guessCount == 7 }
        #expect(tip.guessCount == 7 && !tip.isDimmed)
        await fake.hold(false)
    }

    // A screen that held a failure is asked for again; the mark comes back if it fails again.
    @Test @MainActor func tipUndoingANearerAfterAFailedVolleyAsksAgainAndKeepsTheMark() async throws {
        let fake = VolleyFake { request, _ in
            guard !request.near.isEmpty else { throw EphemeralToolFailure("Provider: the service did not answer.") }
            return volley(names: ["Rennie", "Maaloxan", "Talcid"])
        }
        let tip = session(fake, library: [TipPick(term: "Antazida tablets", cue: "magen tablets", pickedAt: Date())])
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.failure != nil }
        #expect(tip.addAnchor())
        try await waitUntil { tip.guessCount == 3 }
        #expect(tip.failure == nil)
        #expect(tip.removeLastAnchor())
        try await waitUntil { tip.failure != nil }
        #expect(tip.failure == "Provider: the service did not answer.")
        #expect(await fake.requests.count == 3)
        #expect(tip.cells.map(\.term) == ["Antazida tablets"])
    }

    // Deleting the whitespace that made the input too long clears the verdict and sends.
    @Test @MainActor func tipFittingAgainAfterTooLongClearsTheMarkAndSends() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let fits = String(repeating: "abc ", count: 1_023) + "abcd"
        #expect(fits.count == OmniTipSession.maximumInputCharacters)
        tip.open(input: fits + "   ")
        #expect(tip.failure == "Input is too long. Type fewer words.")
        try await Task.sleep(for: .milliseconds(20))
        #expect(await fake.requests.isEmpty)
        tip.inputChanged(fits)
        #expect(tip.failure == nil)
        try await waitUntil { !tip.cells.isEmpty }
        #expect(await fake.requests.count == 1)
    }

    // No path sends an over-long cue: not Nearer, not removing a chip, not More.
    @Test @MainActor func tipNothingIsSentOverTheLimitByAnyPath() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake, library: [TipPick(term: "Antazida tablets", cue: "magen tablets", pickedAt: Date())])
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.guessCount == 7 }
        #expect(tip.addAnchor())
        try await waitUntil { !tip.isDimmed && tip.anchors.count == 1 }
        let sent = await fake.requests.count
        tip.inputChanged("magen " + String(repeating: "x", count: OmniTipSession.maximumInputCharacters))
        #expect(tip.failure == "Input is too long. Type fewer words.")
        #expect(tip.selectedCell?.isPicked == true, "Picked still answers")
        #expect(!tip.canNearer && !tip.addAnchor())
        #expect(!tip.canRequestMore)
        #expect(tip.removeAnchor(at: 0))
        #expect(tip.failure == "Input is too long. Type fewer words.")
        tip.requestMore()
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == sent)
        let controller = OmniTipViewController(session: tip)
        controller.loadViewIfNeeded()
        #expect(!controller.keyHintsView.hints.contains(.init("⇧↩", "Nearer")))
    }

    // An undo that finds its anchors' volley remembered keeps the saved selection.
    // The saved screen for [a, b, c] was still waiting when `d` was pressed; the same
    // set comes round again later (oldest dropped) and its volley is then remembered.
    @Test @MainActor func tipAnUndoFromMemoryKeepsTheSavedSelection() async throws {
        let fake = VolleyFake { _, index in volley(names: ["a", "b", "c", "d"], words: ["w\(index)"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.cells.contains { $0.term == "w0" } }
        func nearer(_ term: String, landing index: Int?) async throws {
            tip.select(try #require(tip.cells.firstIndex { $0.term == term }))
            #expect(tip.addAnchor())
            if let index { try await waitUntil { tip.cells.contains { $0.term == "w\(index)" } && !tip.isDimmed } }
        }
        try await nearer("a", landing: 1)
        try await nearer("b", landing: 2)
        await fake.hold(true)
        try await nearer("c", landing: nil)
        try await waitUntil { await fake.requests.count == 4 }
        try await nearer("d", landing: nil)
        try await waitUntil { await fake.requests.count == 5 }
        await fake.release(4)
        try await waitUntil { tip.cells.contains { $0.term == "w4" } && !tip.isDimmed }
        #expect(tip.anchors == ["b", "c", "d"])
        await fake.hold(false)
        try await nearer("a", landing: 5)
        try await nearer("b", landing: 6)
        try await nearer("c", landing: 7)
        #expect(tip.anchors == ["a", "b", "c"])
        for _ in 0..<3 { #expect(tip.removeLastAnchor()) }
        #expect(tip.anchors == ["b", "c", "d"])
        #expect(tip.removeLastAnchor())
        #expect(tip.anchors == ["a", "b", "c"])
        #expect(tip.cells.contains { $0.term == "w7" }, "the remembered volley for [a, b, c]")
        #expect(tip.selectedCell?.term == "d", "the selection saved with that screen, not the first cell")
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 8)
    }

    // The screens kept for undoing Nearer are capped; the oldest go first.
    @Test @MainActor func tipTheNearerHistoryKeepsAtMostTwelveScreens() async throws {
        let fake = VolleyFake { _, index in volley(names: ["A\(index)", "B\(index)", "C\(index)"]) }
        let tip = session(fake)
        tip.open(input: "medicine de name magen")
        for step in 0..<14 {
            try await waitUntil { tip.cells.first?.term == "A\(step)" && !tip.isDimmed }
            #expect(tip.addAnchor())
        }
        #expect(tip.nearerHistoryDepth == OmniTipSession.nearerHistoryLimit)
        #expect(OmniTipSession.nearerHistoryLimit == 12)
    }

    // A pick widens for its `<day month> · <cue>` line, up to two cells.
    @Test @MainActor func tipAPickedCellWidensForItsLineUpToTwoCells() async throws {
        let fake = VolleyFake { _, _ in volley(words: ["cover copy", "tagline", "jacket copy"]) }
        let long = session(fake, library: [blurbPick], measureLine: { _ in 1_000 })
        long.open(input: "book cover text")
        #expect(long.rows.first?.first?.span == 2, "a long line takes two cells, never three")
        let short = session(fake, library: [blurbPick], measureLine: { _ in 40 })
        short.open(input: "book cover text")
        #expect(short.rows.first?.first?.span == 1)
        let wideTerm = TipPick(term: String(repeating: "w", count: 45), cue: "book summary", pickedAt: Date())
        let three = session(fake, library: [wideTerm], measureLine: { _ in 40 })
        three.open(input: "book cover text")
        #expect(three.rows.first?.first?.span == 3, "only the term can take three")
        try await waitUntil { long.guessCount == 3 }
        #expect(long.rows.dropFirst().first?.allSatisfy { $0.span == 1 } == true, "guesses keep the term-only rule")
    }
}

@Suite(.serialized) struct OmniTipViewTests {
    @Test @MainActor func tipViewOpensWithFieldAndFooterOnly() throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let window = OmniTipWindowController(session: session(fake), presentsInterface: false)
        window.show()
        let view = window.viewController
        #expect(view.editor.placeholderString == "A few words around it, any language")
        #expect(view.toolPill.title == "Tip")
        #expect(view.gridView.cellViews.isEmpty)
        #expect(view.keyHintsView.hints.isEmpty)
        #expect(view.copyButton.isHidden)
        #expect(abs(view.view.frame.height - (52 + 54)) < 0.5, "field strip and footer strip only")
        window.dismiss()
    }

    @Test @MainActor func tipTermNeverTruncatesAndAGlossDoes() throws {
        _ = NSApplication.shared
        let term = "Protonenpumpenhemmerverordnungsgesetz"
        let cell = OmniTipCellView(cell: OmniTipCell(term: term, gloss: "a law about proton pump inhibitors in Germany",
                                                     kind: .guess(.umbrellas), volley: 0))
        let narrow = cell.fittingHeight(width: 60)
        let wide = cell.fittingHeight(width: 600)
        #expect(narrow > wide, "the term wraps instead of being cut")
        #expect(cell.termLabel.lineBreakMode == .byWordWrapping)
        #expect(cell.termLabel.maximumNumberOfLines == 0)
        #expect(cell.termLabel.cell?.truncatesLastVisibleLine == false)
        let style = cell.termLabel.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(style?.lineBreakMode == .byWordWrapping)
        #expect(cell.glossLabel.lineBreakMode == .byTruncatingTail)
        #expect(cell.toolTip == "a law about proton pump inhibitors in Germany")
        cell.frame = NSRect(x: 0, y: 0, width: 60, height: narrow)
        cell.layoutContent()
        #expect(cell.termLabel.frame.height >= cell.termLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: cell.termLabel.frame.width, height: .greatestFiniteMagnitude)).height ?? .infinity)
    }

    @Test @MainActor func tipReturnWaitsWhileASelectionEditOwnsTheClipboard() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        var closed = 0
        var clipboardIsFree = false
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = { closed += 1 }
        window.canCopyResult = { clipboardIsFree }
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let term = try #require(tip.copyText)

        window.copyCurrentSelection()
        #expect(copied.isEmpty, "a staged selection edit keeps the clipboard")
        #expect(closed == 0, "Tip stays open for a retry")

        clipboardIsFree = true
        window.copyCurrentSelection()
        #expect(copied == [term])
        #expect(closed == 1)
        window.dismiss()
    }

    @Test(arguments: [false, true]) @MainActor
    func tipRetriesTheSameCueAndAnchorsWhenNoResultCanBeCopied(useButton: Bool) async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, index in
            if index == 1 { throw EphemeralToolFailure("The request timed out.", retryable: true) }
            return index == 0 ? medicine : volley(names: ["Rennie", "Talcid", "Riopan"])
        }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        defer { window.dismiss() }
        let cue = "medicine de name magen"
        window.show(input: cue)
        try await waitUntil { !tip.cells.isEmpty }
        try #require(tip.addAnchor())
        try await waitUntil { tip.failure != nil }

        let view = window.viewController
        #expect(tip.anchors == ["Omeprazol"])
        #expect(view.editor.string == cue)
        #expect(view.hints == [.init("↩", "Retry")])
        #expect(!view.copyButton.isHidden && view.copyButton.isEnabled)
        #expect(view.copyButton.accessibilityLabel() == "Retry")
        view.editor.keyDown(with: key(36, "\r", repeated: true))
        #expect(tip.canRetry)
        #expect(await fake.requests.count == 2)

        if useButton { view.copyButton.performClick(nil) }
        else { view.editor.keyDown(with: key(36, "\r")) }
        #expect(!tip.canRetry)
        #expect(tip.failure == nil)
        try await waitUntil { tip.copyText == "Rennie" }
        #expect(await fake.requests == [
            TipVolleyRequest(cue: cue, near: [], not: []),
            TipVolleyRequest(cue: cue, near: ["Omeprazol"], not: []),
            TipVolleyRequest(cue: cue, near: ["Omeprazol"], not: [])
        ])
        #expect(view.hints.contains(.init("↩", "Copy and close")))
    }

    @Test @MainActor func tipHintsChipsAndKeysFollowTheSelection() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { request, _ in request.near.isEmpty ? medicine : volley(names: ["Rennie", "Talcid", "Riopan"]) }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        var closed = 0
        var lens: [(String, String)] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = { closed += 1 }
        window.onLensRequested = { lens.append(($0, $1)) }
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let view = window.viewController
        #expect(view.keyHintsView.hints == [.init("⇧↩", "Nearer"), .init("⇥", "Lens"), .init("↩", "Copy and close")])
        #expect(!view.copyButton.isHidden && view.copyButton.isEnabled)
        #expect(view.routeLabel.stringValue == "Omeprazol · 7 guesses")

        let right = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124)!
        view.editor.keyDown(with: right)
        #expect(tip.selectedCell?.term == "Pantoprazol")
        view.editor.insertTab(nil)
        #expect(lens.count == 1 && lens.first?.0 == "Pantoprazol" && lens.first?.1 == "medicine de name magen")

        let shiftReturn = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        view.editor.keyDown(with: shiftReturn)
        #expect(tip.anchors == ["Pantoprazol"])
        #expect(view.editor.string == "medicine de name magen", "⇧↩ never inserts a line break")
        #expect(view.anchorChips.count == 1)
        #expect(view.anchorChips.first?.attributedLabel.string == "Near Pantoprazol")
        try await waitUntil { !tip.isDimmed }

        view.editor.setSelectedRange(NSRange(location: 4, length: 0))
        view.editor.deleteBackward(nil)
        #expect(tip.anchors == ["Pantoprazol"], "⌫ inside the cue deletes a character")
        #expect(view.editor.string == "medcine de name magen")
        view.editor.string = "medicine de name magen"
        view.textDidChange(Notification(name: NSText.didChangeNotification, object: view.editor))
        try await waitUntil { !tip.isDimmed }
        #expect(tip.cells.map(\.term) == ["Rennie", "Talcid", "Riopan"], "typed back to the cue on screen")
        view.editor.setSelectedRange(NSRange(location: 0, length: 0))
        view.editor.deleteBackward(nil)
        #expect(tip.anchors.isEmpty, "⌫ at the start removes the last anchor")
        #expect(view.editor.string == "medicine de name magen")
        #expect(tip.cells.first?.term == "Omeprazol", "and the earlier volley comes back from memory")
        #expect(view.anchorChips.isEmpty)

        let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        let term = try #require(tip.copyText)
        view.editor.keyDown(with: enter)
        #expect(copied == [term])
        #expect(closed == 1)
        window.dismiss()
    }

    @Test @MainActor func tipClickOnACellCopiesAndCloses() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        var recorded: [String] = []
        let tip = session(fake, recorded: { term, _, _, _ in recorded.append(term) })
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = { window.dismiss() }
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let cell = try #require(window.viewController.gridView.cellViews.dropFirst(2).first)
        #expect(cell.accessibilityPerformPress())
        #expect(copied == ["Esomeprazol"])
        #expect(recorded == ["Esomeprazol"])
        #expect(!tip.isOpen)
    }

    @Test @MainActor func tipParkedWindowIsNotVisibleAndResumesInThePanel() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let panel = try #require(window.park())
        #expect(!window.isVisible && window.panel == nil && tip.isOpen)
        window.resume(reusing: panel)
        #expect(window.isVisible && window.panel === panel)
        #expect(panel.contentViewController === window.viewController)
        window.dismiss()
    }
}

@Suite(.serialized) struct OmniTipReviewViewTests {
    // The span comes from the label's own measure, so a term never wraps
    // inside the cells it was given, and needs every extra cell it gets.
    @Test @MainActor func tipSpanIsMeasuredWithTheLabelThatDrawsTheTerm() throws {
        _ = NSApplication.shared
        let cellsWidth = Double(OmniTipMetrics.cellsWidth(padWidth: OmniPadPlacement.width))
        func label(_ span: Int) -> CGFloat {
            CGFloat(TipGrid.labelWidth(span: span, cellsWidth: cellsWidth, columnGap: Double(OmniTipMetrics.columnGap),
                                       horizontalPadding: Double(2 * OmniTipMetrics.cellPaddingX)))
        }
        let word = "Protonenpumpenhemmerverordnung"
        var terms = (6...30).map { String(word.prefix($0)) }
        terms += ["Magen-Darm-Mittel", "back-cover copy", "Sodbrennen-Mittel", "jacket copy flap", "H2-Blocker gegen Reflux"]
        var spans: Set<Int> = []
        for term in terms {
            let span = TipGrid.span(termWidth: OmniTipMetrics.termWidth(term), cellsWidth: cellsWidth,
                                    columnGap: Double(OmniTipMetrics.columnGap), horizontalPadding: Double(2 * OmniTipMetrics.cellPaddingX))
            spans.insert(span)
            let view = OmniTipCellView(cell: OmniTipCell(term: term, gloss: nil, kind: .guess(.words), volley: 0))
            // The measure is the drawn label's, insets included, not the bare text's.
            let drawn = view.termLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude,
                                                                        height: .greatestFiniteMagnitude)).width ?? 0
            #expect(OmniTipMetrics.termWidth(term) == Double(drawn))
            #expect(OmniTipMetrics.termWidth(term) > Double((term as NSString).size(withAttributes: [.font: OmniTipMetrics.termFont]).width))
            let oneLine = view.termHeight(width: .greatestFiniteMagnitude)
            if span < 3 { #expect(view.termHeight(width: label(span)) == oneLine, "\(term) fits the \(span) cell(s) it was given") }
            if span > 1 { #expect(view.termHeight(width: label(span - 1)) > oneLine, "\(term) needs \(span) cells") }
        }
        #expect(spans.isSuperset(of: [1, 2]))
    }

    // On the real measure: a pick's date-and-cue line fits in the cells it gets.
    @Test @MainActor func tipThePickedLineFitsTheCellsItGets() throws {
        _ = NSApplication.shared
        let pick = TipPick(term: "blurb", cue: "book summary thing back", pickedAt: Date(timeIntervalSince1970: 1_796_342_400))
        let tip = OmniTipSession(library: [pick], volley: { _, _ in TipVolley(groups: []) })
        tip.open(input: "book cover text")
        let span = try #require(tip.rows.first?.first?.span)
        let cellsWidth = tip.cellsWidth
        let width = TipGrid.labelWidth(span: span, cellsWidth: cellsWidth, columnGap: Double(OmniTipMetrics.columnGap),
                                       horizontalPadding: Double(2 * OmniTipMetrics.cellPaddingX))
        #expect(OmniTipMetrics.lineWidth(OmniTipSession.pickedLine(pick)) <= width)
        tip.close()
    }

    // In the view: Nearer and Lens on a pick; selection moves without new cell views.
    @Test @MainActor func tipSelectionMovesWithoutRebuildingAndPicksOfferNearer() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake, library: [TipPick(term: "Rennie", cue: "magen tablets", pickedAt: Date())])
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        window.show(input: "medicine de name magen")
        try await waitUntil { tip.guessCount == 7 }
        let view = window.viewController
        #expect(tip.selectedCell?.isPicked == true)
        #expect(view.keyHintsView.hints == [.init("⇧↩", "Nearer"), .init("⇥", "Lens"), .init("↩", "Copy and close")])
        let cells = view.gridView.cellViews
        let rebuilds = view.gridView.rebuildCount
        view.editor.keyDown(with: key(125, "\u{F701}"))
        view.editor.keyDown(with: key(124, "\u{F703}"))
        #expect(tip.selectedIndex == 2)
        #expect(view.gridView.rebuildCount == rebuilds)
        #expect(zip(view.gridView.cellViews, cells).allSatisfy { $0 === $1 })
        #expect(view.gridView.cellViews.enumerated().allSatisfy { $0.element.isSelected == ($0.offset == 2) })
        tip.inputChanged("medicine de name magen tablets")
        #expect(view.gridView.rebuildCount > rebuilds, "a change of cells rebuilds")
        await fake.hold(false)
        window.dismiss()
    }

    // A held Tab hands over once; a held esc acts once across the hand-over.
    @Test @MainActor func tipKeyRepeatsOfTabAndEscDoNothing() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var lens = 0
        var closed = 0
        window.onLensRequested = { _, _ in lens += 1 }
        window.onCloseRequested = { closed += 1 }
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let editor = window.viewController.editor
        editor.keyDown(with: key(48, "\t", repeated: true))
        #expect(lens == 0)
        editor.keyDown(with: key(48, "\t"))
        #expect(lens == 1)
        editor.keyDown(with: key(53, "\u{1B}", repeated: true))
        #expect(closed == 0, "the esc that brought Tip back does not close it")
        editor.keyDown(with: key(53, "\u{1B}"))
        #expect(closed == 1)

        let descriptor = OmniEphemeralToolDescriptor(id: "concept-lens", title: "Concept Lens", subtitle: "",
            inputPlaceholder: "", emptyResultHint: "", routeTitle: "Concept lens", resultStyle: .drawnConcept)
        let concept = OmniEphemeralWindowController(descriptor: descriptor, producer: { _, _ in "{}" }, presentsInterface: false)
        var returned = 0
        concept.onReturnRequested = { returned += 1 }
        concept.show(input: "Antazida", origin: OmniToolOrigin(tool: "Tip", detail: "medicine de name magen"))
        let field = concept.viewController.editor
        field.keyDown(with: key(48, "\t", repeated: true))
        #expect(field.string == "Antazida", "no tab typed into the lens")
        field.keyDown(with: key(53, "\u{1B}", repeated: true))
        #expect(returned == 0)
        field.keyDown(with: key(53, "\u{1B}"))
        #expect(returned == 1)
        concept.dismiss()
        window.dismiss()
    }

    // A click on the term lands on the cell and acts on mouse-up inside it.
    @Test @MainActor func tipAClickOnTheTermCopiesOnMouseUpAndADragAwayDoesNot() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = {}
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let panel = try #require(window.panel)
        let grid = window.viewController.gridView
        let cell = grid.cellViews[1]
        let onLabel = cell.convert(NSPoint(x: cell.termLabel.frame.midX, y: cell.termLabel.frame.midY), to: grid.superview)
        #expect(grid.hitTest(onLabel) === cell, "the label does not take the click")
        func mouse(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: cell.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let inside = NSPoint(x: cell.termLabel.frame.midX, y: cell.termLabel.frame.midY)
        cell.mouseDown(with: mouse(.leftMouseDown, at: inside))
        #expect(copied.isEmpty, "nothing on mouse-down")
        cell.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: cell.bounds.maxX + 40, y: inside.y)))
        #expect(copied.isEmpty, "dragged away: nothing")
        cell.mouseDown(with: mouse(.leftMouseDown, at: inside))
        cell.mouseUp(with: mouse(.leftMouseUp, at: inside))
        #expect(copied == ["Pantoprazol"])
        window.dismiss()
    }
}

@Suite(.serialized) struct OmniTipHeldArrowTests {
    // A held ↓ walks to the last row and stops; only a fresh ↓ there asks for More.
    @Test @MainActor func tipAHeldDownArrowNeverChainsMore() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { request, _ in
            request.not.isEmpty ? medicine : volley(names: ["Riopan"], nearby: ["Natron", "Gaviscon"])
        }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let editor = window.viewController.editor
        for _ in 0..<20 { editor.keyDown(with: key(125, "\u{F701}", repeated: true)) }
        #expect(tip.isOnLastRow)
        let last = tip.selectedIndex
        editor.keyDown(with: key(125, "\u{F701}", repeated: true))
        try await Task.sleep(for: .milliseconds(30))
        #expect(await fake.requests.count == 1, "a repeat ↓ on the last row sends nothing")
        #expect(tip.selectedIndex == last && tip.volleys.count == 1)
        editor.keyDown(with: key(125, "\u{F701}"))
        try await waitUntil { tip.volleys.count == 2 }
        #expect(await fake.requests.count == 2, "a fresh ↓ on the last row asks")
        #expect(tip.selectedCell?.term == "Riopan")
        for _ in 0..<20 { editor.keyDown(with: key(125, "\u{F701}", repeated: true)) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(tip.isOnLastRow && tip.volleys.count == 2)
        #expect(await fake.requests.count == 2, "the held ↓ stops on the new volley's last row")
        window.dismiss()
    }
}

@Suite(.serialized) struct OmniTipStaleClickTests {
    // A press on a cell, a new volley before release: the old view acts on nothing.
    @Test @MainActor func tipAClickOnACellReplacedBeforeReleaseDoesNothing() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { request, _ in
            request.cue == "medicine de name magen" ? medicine : volley(names: ["Rennie", "Maaloxan", "Talcid"])
        }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = {}
        window.show(input: "medicine de name magen")
        try await waitUntil { tip.guessCount == 7 }
        let panel = try #require(window.panel)
        let old = window.viewController.gridView.cellViews[1]
        let inside = NSPoint(x: old.termLabel.frame.midX, y: old.termLabel.frame.midY)
        let location = old.convert(inside, to: nil)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        old.mouseDown(with: mouse(.leftMouseDown))
        tip.inputChanged("medicine de name magen tablets")
        try await waitUntil { tip.cells.first?.term == "Rennie" }
        #expect(old.window == nil, "the old cell left the screen")
        old.mouseUp(with: mouse(.leftMouseUp))
        #expect(copied.isEmpty, "released on a cell that is gone")
        #expect(old.accessibilityPerformPress())
        #expect(copied.isEmpty, "index 1 is another cell now")
        let current = window.viewController.gridView.cellViews[1]
        #expect(current.accessibilityPerformPress())
        #expect(copied == ["Maaloxan"])
        window.dismiss()
    }
}

@Suite(.serialized) struct OmniLensOriginTests {
    @Test @MainActor func lensOpenedFromTipShowsTheChipAndEscGoesBackOnce() throws {
        _ = NSApplication.shared
        let descriptor = OmniEphemeralToolDescriptor(id: "concept-lens", title: "Concept Lens", subtitle: "",
            inputPlaceholder: "", emptyResultHint: "", routeTitle: "Concept lens", resultStyle: .drawnConcept)
        let lens = OmniEphemeralWindowController(descriptor: descriptor, producer: { _, _ in "{}" }, presentsInterface: false)
        var returned = 0
        var closed = 0
        lens.onReturnRequested = { returned += 1 }
        lens.onCloseRequested = { closed += 1 }
        lens.show(input: "Antazida", origin: OmniToolOrigin(tool: "Tip", detail: "medicine de name magen"))
        let view = lens.viewController
        #expect(!view.originChip.isHidden)
        #expect(view.originChip.attributedLabel.string == "Tip · medicine de name magen")
        #expect(view.originChip.symbolName == "arrow.uturn.backward")
        #expect(view.keyHintsView.hints.last == .init("esc", "Back to Tip"))
        #expect(view.provenance == nil, "the origin is not a captured selection")
        view.editor.onEscape?()
        #expect(returned == 1 && closed == 0)
        lens.requestEscape()
        #expect(returned == 2 && closed == 0)
        lens.dismiss()
    }

    @Test @MainActor func lensOpenedTheOrdinaryWayIsUnchanged() throws {
        _ = NSApplication.shared
        let descriptor = OmniEphemeralToolDescriptor(id: "concept-lens", title: "Concept Lens", subtitle: "",
            inputPlaceholder: "", emptyResultHint: "", routeTitle: "Concept lens", resultStyle: .drawnConcept)
        let lens = OmniEphemeralWindowController(descriptor: descriptor, producer: { _, _ in "{}" }, presentsInterface: false)
        var returned = 0
        var closed = 0
        lens.onReturnRequested = { returned += 1 }
        lens.onCloseRequested = { closed += 1 }
        lens.show(input: "Antazida")
        let view = lens.viewController
        #expect(view.originChip.isHidden)
        #expect(view.keyHintsView.hints.last == .init("esc", "Close"))
        view.editor.onEscape?()
        #expect(returned == 0 && closed == 1)
        lens.dismiss()
    }
}

/// Glacier's "Generate automatically while typing" is off by default: Tip
/// then sends only when asked (⌘↩, or ↩ with nothing selected); Nearer and
/// More are requests of their own.
@MainActor private final class AutomaticSwitch {
    var enabled: Bool
    init(_ enabled: Bool) { self.enabled = enabled }
}

@MainActor private func manualSession(_ fake: VolleyFake, _ automatic: AutomaticSwitch, library: [TipPick] = []) -> OmniTipSession {
    OmniTipSession(library: library, debounce: .zero, measure: fixedWidth, measureLine: { Double($0.count * 4) },
                   automaticRequestsEnabled: { automatic.enabled },
                   volley: { request, shown in try await fake.call(request, shown) })
}

@Suite(.serialized) struct OmniTipManualRequestTests {
    @Test @MainActor func tipInManualModeSendsOnlyWhenAsked() async throws {
        let fake = VolleyFake { request, _ in
            request.cue == "medicine de name magen" ? medicine : volley(names: ["New one", "New two", "New three"])
        }
        let tip = manualSession(fake, AutomaticSwitch(false), library: [blurbPick])
        tip.open(input: "medicine de name magen")
        #expect(tip.isManualMode && tip.canRequestManually)
        try await Task.sleep(for: .milliseconds(40))
        #expect(await fake.requests.isEmpty, "typing never sends")
        tip.requestNow()
        try await waitUntil { !tip.cells.isEmpty }
        #expect(await fake.requests.count == 1)
        #expect(!tip.canRequestManually, "the volley on screen is current")

        tip.inputChanged("medicine de name magen tablets")
        #expect(tip.isDimmed && !tip.isRequesting && tip.canRequestManually)
        try await Task.sleep(for: .milliseconds(40))
        #expect(await fake.requests.count == 1, "an edit only dims")
        tip.requestNow()
        try await waitUntil { !tip.isDimmed }
        #expect(tip.cells.map(\.term) == ["New one", "New two", "New three"])
        #expect(await fake.requests.map(\.cue) == ["medicine de name magen", "medicine de name magen tablets"])

        tip.inputChanged("medicine de name magen")
        #expect(!tip.isDimmed && tip.cells.first?.term == "Omeprazol", "typed back: from memory, no request")
        #expect(await fake.requests.count == 2)
    }

    @Test @MainActor func tipNearerAndMoreAskInManualModeButRemovingAnAnchorWaits() async throws {
        let fake = VolleyFake { request, index in
            if !request.not.isEmpty { return volley(names: ["More one", "More two", "More three"]) }
            return volley(names: ["A\(index)", "B\(index)", "C\(index)"])
        }
        let tip = manualSession(fake, AutomaticSwitch(false))
        tip.open(input: "medicine de name magen")
        tip.requestNow()
        try await waitUntil { tip.cells.first?.term == "A0" }
        #expect(tip.addAnchor())
        try await waitUntil { tip.cells.first?.term == "A1" && !tip.isDimmed }
        tip.select(1)
        #expect(tip.addAnchor())
        try await waitUntil { tip.cells.first?.term == "A2" && !tip.isDimmed }
        #expect(tip.anchors == ["A0", "B1"])
        while !tip.isOnLastRow { _ = tip.moveSelection(columns: 0, rows: 1) }
        _ = tip.moveSelection(columns: 0, rows: 1)
        try await waitUntil { tip.volleys.count == 2 }
        #expect(await fake.requests.count == 4, "Nearer twice and More asked at once")

        #expect(tip.removeAnchor(at: 0))
        #expect(tip.anchors == ["B1"] && tip.isDimmed && tip.canRequestManually)
        try await Task.sleep(for: .milliseconds(40))
        #expect(await fake.requests.count == 4, "an edited anchor set waits for ⌘↩")
        tip.requestNow()
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.last?.near == ["B1"])
    }

    @Test @MainActor func tipTurningAutomaticOffDropsTheRequestInFlightAndOnAsksAgain() async throws {
        let fake = VolleyFake { _, _ in medicine }
        let automatic = AutomaticSwitch(true)
        let tip = manualSession(fake, automatic)
        await fake.hold(true)
        tip.open(input: "medicine de name magen")
        try await waitUntil { tip.isRequesting }
        automatic.enabled = false
        tip.refreshAutomaticRequestMode()
        #expect(!tip.isRequesting && tip.canRequestManually)
        await fake.release(0)
        try await Task.sleep(for: .milliseconds(40))
        #expect(tip.cells.isEmpty, "the dropped reply never lands")

        await fake.hold(false)
        automatic.enabled = true
        tip.refreshAutomaticRequestMode()
        try await waitUntil { !tip.cells.isEmpty }
        #expect(await fake.requests.count == 2)
        tip.close()
    }

    @Test @MainActor func tipManualFailureKeepsGuessUntilAutomaticModeOffersRetry() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, index in
            if index == 0 { throw EphemeralToolFailure("The request timed out.", retryable: true) }
            return medicine
        }
        let automatic = AutomaticSwitch(false)
        let tip = manualSession(fake, automatic)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        defer { window.dismiss() }
        window.show(input: "medicine de name magen")
        let view = window.viewController
        view.editor.keyDown(with: key(36, "\r"))
        try await waitUntil { tip.failure != nil }
        #expect(view.hints == [.init("↩", "Guess"), .init("⌘↩", "Guess")])

        automatic.enabled = true
        tip.refreshAutomaticRequestMode()
        #expect(view.hints == [.init("↩", "Retry")])
        #expect(await fake.requests.count == 1)

        automatic.enabled = false
        tip.refreshAutomaticRequestMode()
        #expect(view.hints == [.init("↩", "Guess"), .init("⌘↩", "Guess")])
        view.editor.keyDown(with: key(36, "\r", flags: .command))
        try await waitUntil { tip.copyText == "Omeprazol" }
        #expect(tip.copyText == "Omeprazol")
        #expect(await fake.requests.count == 2)
    }

    @Test @MainActor func tipManualHintsAskWithReturnUntilSomethingIsSelected() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = manualSession(fake, AutomaticSwitch(false))
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = {}
        window.show(input: "medicine de name magen")
        let view = window.viewController
        #expect(view.keyHintsView.hints == [.init("↩", "Guess"), .init("⌘↩", "Guess")])
        #expect(!view.copyButton.isHidden && view.copyButton.isEnabled && view.copyButton.symbolName == "sparkles")
        view.editor.keyDown(with: key(36, "\r"))
        try await waitUntil { !tip.cells.isEmpty }
        #expect(copied.isEmpty, "↩ asked; nothing was selected to copy")
        #expect(view.keyHintsView.hints == [.init("⇧↩", "Nearer"), .init("⇥", "Lens"), .init("↩", "Copy and close")])
        #expect(view.copyButton.symbolName == "doc.on.doc")

        // The cue changes: the volley on screen answers the old cue, so ↩ asks
        // instead of copying a stale guess (and recording it under the new cue).
        view.editor.string = "medicine de name magen tablets"
        view.textDidChange(Notification(name: NSText.didChangeNotification, object: view.editor))
        #expect(tip.isDimmed && tip.selectedCell?.isPicked == false)
        #expect(view.keyHintsView.hints == [.init("⇧↩", "Nearer"), .init("⇥", "Lens"), .init("⌘↩", "Guess"), .init("↩", "Guess")])
        #expect(view.copyButton.symbolName == "sparkles")
        view.editor.keyDown(with: key(36, "\r"))
        #expect(copied.isEmpty, "a stale guess is never copied")
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.map(\.cue) == ["medicine de name magen", "medicine de name magen tablets"])
        #expect(copied.isEmpty)
        view.editor.keyDown(with: key(36, "\r"))
        #expect(copied == ["Omeprazol"])

        view.editor.string = "medicine de name magen pills"
        view.textDidChange(Notification(name: NSText.didChangeNotification, object: view.editor))
        view.editor.keyDown(with: key(36, "\r", flags: .command))
        try await waitUntil { !tip.isDimmed }
        #expect(await fake.requests.count == 3, "⌘↩ asks as before")
        window.dismiss()
    }

    @Test @MainActor func tipManualReturnCopiesAPickButNeverAStaleGuessEvenWhileAsking() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in volley(words: ["cover copy", "tagline", "jacket copy"]) }
        let tip = manualSession(fake, AutomaticSwitch(false), library: [blurbPick])
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var copied: [String] = []
        window.onCopy = { copied.append($0) }
        window.onCloseRequested = {}
        window.show(input: "book cover text")
        let view = window.viewController
        tip.requestNow()
        try await waitUntil { tip.guessCount == 3 }

        view.editor.string = "book cover text short"
        view.textDidChange(Notification(name: NSText.didChangeNotification, object: view.editor))
        #expect(tip.isDimmed && tip.selectedCell?.isPicked == true)
        #expect(view.keyHintsView.hints.last == .init("↩", "Copy and close"), "a pick answers the cue as typed")
        view.editor.keyDown(with: key(36, "\r"))
        #expect(copied == ["blurb"])

        tip.select(1)
        #expect(view.keyHintsView.hints.last == .init("↩", "Guess"))
        await fake.hold(true)
        view.editor.keyDown(with: key(36, "\r"))
        try await waitUntil { tip.isRequesting }
        #expect(!view.keyHintsView.hints.contains { $0.key == "↩" }, "nothing to copy or ask while the volley is on its way")
        view.editor.keyDown(with: key(36, "\r"))
        #expect(copied == ["blurb"], "a stale guess is never copied")
        #expect(await fake.requests.count == 2)
        await fake.release(1)
        try await waitUntil { !tip.isDimmed }
        tip.select(1)
        view.editor.keyDown(with: key(36, "\r"))
        #expect(copied == ["blurb", "cover copy"])
        await fake.hold(false)
        window.dismiss()
    }

    @Test @MainActor func tipWithTheLensUnavailableHidesTheHintAndTabStays() async throws {
        _ = NSApplication.shared
        let fake = VolleyFake { _, _ in medicine }
        let tip = session(fake)
        let window = OmniTipWindowController(session: tip, presentsInterface: false)
        var lens = 0
        window.onLensRequested = { _, _ in lens += 1 }
        window.viewController.isLensAvailable = { false }
        window.show(input: "medicine de name magen")
        try await waitUntil { !tip.cells.isEmpty }
        let view = window.viewController
        #expect(view.keyHintsView.hints == [.init("⇧↩", "Nearer"), .init("↩", "Copy and close")])
        view.editor.keyDown(with: key(48, "\t"))
        window.requestLens()
        #expect(lens == 0 && tip.isOpen && window.isVisible)
        #expect(view.editor.string == "medicine de name magen", "no tab typed into the cue")
        window.dismiss()
    }
}
