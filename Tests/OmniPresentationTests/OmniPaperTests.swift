import AppKit
import Foundation
import Testing
@testable import OmniCore
@testable import OmniPresentation

private let shape = PaperRecord(
    doi: "10.1080/01621459.1988.10478598", title: "The Shape Parameter of a Two-Variable Graph",
    authors: [PaperAuthor(given: "William S.", family: "Cleveland"), PaperAuthor(given: "Marylyn E.", family: "McGill"),
              PaperAuthor(given: "Robert", family: "McGill")],
    year: 1988, container: "Journal of the American Statistical Association", volume: "83", issue: "402",
    firstPage: "289", lastPage: "300", kind: .article, citedBy: 105, details: .crossref)

private var openAlexShape: PaperRecord {
    var record = shape
    record.lastPage = nil
    record.details = .openAlex
    return record
}

private let loess = PaperRecord(
    doi: "10.1080/01621459.1988.10478639", title: "Locally Weighted Regression",
    authors: [PaperAuthor(given: "William S.", family: "Cleveland"), PaperAuthor(given: "Susan J.", family: "Devlin")],
    year: 1988, container: "Journal of the American Statistical Association", firstPage: "596",
    kind: .article, citedBy: 5_894, details: .openAlex)

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
}

@MainActor private func session(
    library: [PaperLibraryEntry] = [], form: PaperForm = .citationAndDOI,
    outcome: @escaping @Sendable (PaperQuery) -> PaperSearchOutcome,
    describe: @escaping OmniPaperSession.Describe = { _ in .notFound },
    saved: @escaping @MainActor (PaperForm) -> Void = { _ in },
    recorded: @escaping OmniPaperSession.RecordCopy = { _, _ in },
    removed: @escaping OmniPaperSession.Remove = { _, _ in nil },
    restored: @escaping OmniPaperSession.Restore = { _, _ in }
) -> OmniPaperSession {
    OmniPaperSession(library: library, form: form, debounce: .zero,
                     search: { query in outcome(query) }, describe: describe,
                     recordCopy: recorded, remove: removed, restore: restored, saveForm: saved)
}

@Test @MainActor func paperSessionMergesCrossrefDetailsIntoTheSelectedRow() async throws {
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: openAlexShape, matchedAuthors: [0, 1, 2])],
                                                            total: 1, stage: .structured) },
                        describe: { _ in .found(shape) })
    paper.open(input: "cleveland mcgill 1988")
    try await waitUntil { paper.selectedRow?.meta == .crossref }
    let row = try #require(paper.selectedRow)
    #expect(row.meta == .crossref)
    #expect(row.record.lastPage == "300")
    #expect(row.matchedAuthors == [0, 1, 2])
    #expect(paper.summaryDetail == "1 paper")
    #expect(paper.copyText == PaperCitation.citation(shape) + "\n\nhttps://doi.org/10.1080/01621459.1988.10478598")
}

@Test @MainActor func paperSessionSaysWhenCrossrefDoesNotHoldTheDOI() async throws {
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: loess)], total: 132, stage: .structured) },
                        describe: { _ in .notFound })
    paper.open(input: "cleveland 1988")
    try await waitUntil { paper.selectedRow?.meta == .openAlexOnly }
    #expect(paper.selectedRow?.meta == .openAlexOnly)
    #expect(paper.summaryDetail == "132 papers")
}

@Test @MainActor func paperSessionStepsFormsAndKeepsTheChoice() async throws {
    var saved: [PaperForm] = []
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: shape)], total: 1, stage: .structured) },
                        saved: { saved.append($0) })
    paper.open(input: "cleveland mcgill 1988")
    try await waitUntil { paper.selectedRow != nil }
    paper.cycleForm()
    #expect(paper.copyText == PaperCitation.citation(shape))
    paper.cycleForm()
    #expect(paper.copyText == "https://doi.org/10.1080/01621459.1988.10478598")
    paper.cycleForm()
    #expect(paper.copyText == PaperCitation.bibtex(shape))
    paper.cycleForm()
    #expect(saved == [.citation, .doi, .bibtex, .citationAndDOI])
}

@Test @MainActor func paperCopiedPapersAnswerOfflineAndRankFirst() async throws {
    let copiedAt = Date(timeIntervalSince1970: 1_793_750_400) // 3 Nov 2026
    let paper = session(library: [PaperLibraryEntry(record: shape, copiedAt: copiedAt)],
                        outcome: { _ in PaperSearchOutcome(failure: .unreachable("OpenAlex")) })
    paper.open(input: "cleveland")
    // Copied papers answer on the keystroke, before the debounce.
    #expect(paper.rows.first?.isCopied == true)
    try await waitUntil { !paper.isSearching }
    #expect(paper.rows.count == 1)
    #expect(paper.selectedRow?.meta == .copied(copiedAt))
    #expect(paper.copiedOnly)
    #expect(paper.summaryDetail == "copied papers only")
    #expect(paper.failureReason == "OpenAlex is unreachable.")
}

@Test @MainActor func paperCopiedRowWinsOverItsRegistryRow() async throws {
    let paper = session(library: [PaperLibraryEntry(record: shape, copiedAt: Date())],
                        outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: loess), PaperResultRow(record: openAlexShape)],
                                                           total: 132, stage: .structured) })
    paper.open(input: "cleveland 1988")
    try await waitUntil { !paper.isSearching && paper.outcome != nil }
    #expect(paper.rows.map(\.record.key) == [shape.key, loess.key])
    #expect(paper.rows.first?.isCopied == true)
}

@Test @MainActor func paperRemovesACopiedPaperAndUndoes() async throws {
    var library = [PaperLibraryEntry(record: shape, copiedAt: Date())]
    let paper = session(library: library, outcome: { _ in PaperSearchOutcome(rows: [], total: 0, stage: .structured) },
                        removed: { key, _ in
                            guard let index = library.firstIndex(where: { $0.record.key == key }) else { return nil }
                            return (library.remove(at: index), index)
                        },
                        restored: { entry, index in library.insert(entry, at: index) })
    paper.open(input: "cleveland")
    // Typed text: ⌘⌫ keeps deleting the line until the row is chosen on purpose.
    #expect(!paper.canRemoveSelected)
    paper.moveSelection(by: 0)
    #expect(paper.canRemoveSelected)
    #expect(paper.removeSelected())
    try await waitUntil { paper.canUndoRemove }
    #expect(paper.rows.isEmpty)
    #expect(library.isEmpty)
    #expect(paper.undoRemove())
    try await waitUntil { !paper.rows.isEmpty }
    #expect(paper.rows.first?.record.key == shape.key)
    #expect(library.count == 1)
}

@Test @MainActor func paperCopyWaitsForPendingHistoryRemoval() async throws {
    let entry = PaperLibraryEntry(record: shape, copiedAt: Date())
    var finish: CheckedContinuation<(PaperLibraryEntry, Int)?, Never>?
    var copied: [String] = []
    let paper = session(library: [entry], outcome: { _ in PaperSearchOutcome() },
                        removed: { _, _ in await withCheckedContinuation { finish = $0 } })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    window.onCopy = { copied.append($0) }
    window.show()
    #expect(paper.copyText != nil)
    #expect(paper.removeSelected())
    try await waitUntil { finish != nil }
    let pending = try #require(finish)
    #expect(paper.copyText == nil)
    window.copyCurrentSelection()
    #expect(paper.isOpen)
    #expect(copied.isEmpty)
    pending.resume(returning: (entry, 0))
    try await waitUntil { paper.canUndoRemove }
    #expect(paper.selectedRow == nil)
    window.dismiss()
}

@Test @MainActor func paperKeepsANoticeWhenClipboardCopySucceedsButHistoryWriteFails() async throws {
    var copied: [String] = []
    let paper = OmniPaperSession(library: [], debounce: .zero,
        setupNotice: "Could not read Glacier's copied papers.",
        search: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: shape)]) },
        describe: { _ in .notFound },
        recordCopy: { _, _ in throw CocoaError(.fileWriteNoPermission) })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    window.onCopy = { copied.append($0) }
    window.show(input: "cleveland 1988")
    try await waitUntil { paper.selectedRow != nil }
    #expect(paper.warning == "Could not read Glacier's copied papers.")
    let expected = try #require(paper.copyText)
    window.copyCurrentSelection()
    #expect(copied == [expected])
    #expect(paper.isOpen)
    #expect(paper.copiedCount == 0)
    #expect(paper.warning == "Copied to the clipboard. Could not save to copied papers.")
    window.dismiss()
}

@Test @MainActor func paperEnterRecordsTheMergedRecordAndCopiesTheMarkedText() async throws {
    var recorded: [PaperRecord] = []
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: openAlexShape)], total: 1, stage: .structured) },
                        describe: { _ in .found(shape) }, recorded: { record, _ in recorded.append(record) })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    var copied: [String] = []
    window.onCopy = { copied.append($0) }
    window.onCloseRequested = { window.dismiss() }
    window.show(input: "cleveland mcgill 1988")
    try await waitUntil { paper.selectedRow?.meta == .crossref }
    let expected = try #require(paper.copyText)
    window.copyCurrentSelection()
    #expect(copied == [expected])
    #expect(recorded.first?.lastPage == "300")
    #expect(!paper.isOpen)
}

@Test @MainActor func paperCommandOOpensTheDOIAndCloses() async throws {
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: shape)], total: 1, stage: .identifier) })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    var opened: [URL] = []
    window.onOpenURL = { opened.append($0) }
    window.onCloseRequested = { window.dismiss() }
    window.show(input: "10.1080/01621459.1988.10478598")
    try await waitUntil { paper.selectedRow != nil }
    #expect(paper.summaryDetail == "DOI 10.1080/01621459.1988.10478598")
    window.openCurrentSelection()
    #expect(opened.map(\.absoluteString) == ["https://doi.org/10.1080/01621459.1988.10478598"])
    #expect(!paper.isOpen)
}

@Test @MainActor func paperViewTintsTheYearAndMarksExactlyWhatEnterCopies() async throws {
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: shape), PaperResultRow(record: loess, matchedAuthors: [0])],
                                                            total: 2, stage: .structured) })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    window.show(input: "cleveland 1988 shape")
    try await waitUntil { paper.rows.count == 2 }
    let controller = window.viewController
    controller.render()
    let storage = try #require(controller.editor.textStorage)
    let yearColor = storage.attribute(.foregroundColor, at: 10, effectiveRange: nil) as? NSColor
    #expect(yearColor == OmniFrostedStyle.mode)
    let nameColor = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
    #expect(nameColor == OmniFrostedStyle.ink)

    for form in PaperForm.allCases {
        let rows = controller.view.paperRowViews
        let selected = try #require(rows.first)
        let marked = [selected.primary, selected.secondary].filter { !$0.isHidden }.compactMap { label -> String? in
            let text = label.attributedStringValue
            guard text.length > 0, text.attribute(.backgroundColor, at: 0, effectiveRange: nil) != nil else { return nil }
            return text.string
        }
        #expect(marked.joined(separator: "\n\n") == paper.copyText, "form \(form)")
        #expect(controller.routeLabel.stringValue.hasPrefix(paper.form.title))
        #expect(controller.keyHintsView.hints.first == OmniPadKeyHint("⇥", paper.form.next.title))
        controller.editor.insertTab(nil)
    }
    // The collapsed row lights the matched name.
    let collapsed = try #require(controller.view.paperRowViews.last)
    let byline = collapsed.secondary.attributedStringValue
    #expect(byline.string.hasPrefix("W. S. Cleveland, S. J. Devlin"))
    let lit = byline.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
    let quiet = byline.attribute(.foregroundColor, at: ("W. S. Cleveland, " as NSString).length, effectiveRange: nil) as? NSColor
    #expect(lit != nil && quiet != nil && lit != quiet)
}

@Test @MainActor func paperShowsTheSuggestedSearchAboveTheHairline() async throws {
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: shape)], total: 1, stage: .suggested,
                                                            suggestedSearch: "cleveland mcgill 1988") })
    let window = OmniPaperWindowController(session: paper, presentsInterface: false)
    window.show(input: "that paper about banking graphs to 45 degrees")
    try await waitUntil { paper.outcome != nil }
    window.viewController.render()
    let views = window.viewController.view.allSubviews
    let header = try #require(views.first { $0.accessibilityIdentifier() == "omni.paper.suggested" })
    let divider = try #require(views.first { $0.accessibilityIdentifier() == "omni.paper.suggested-divider" })
    let row = try #require(window.viewController.view.paperRowViews.first)
    #expect(header.frame.maxY <= divider.frame.minY)
    #expect(divider.frame.maxY <= row.frame.minY)
    // The row is the registry record; the suggestion text is not typeset as a citation.
    #expect(row.primary.stringValue == PaperCitation.citation(shape))
}

@Test func paperRouteReadsTheSlashQuery() {
    #expect(OmniPaperRoute.query(in: "/paper cleveland 1988") == "cleveland 1988")
    #expect(OmniPaperRoute.query(in: "  /paper") == "")
    #expect(OmniPaperRoute.query(in: "/papers") == nil)
    #expect(OmniPaperRoute.query(in: "paper") == nil)
}

private extension NSView {
    var allSubviews: [NSView] { subviews + subviews.flatMap(\.allSubviews) }
    var paperRowViews: [OmniPaperRowView] { allSubviews.compactMap { $0 as? OmniPaperRowView } }
}

@Test @MainActor func paperCopyBeforeCrossrefAnswersStoresTheMergeLater() async throws {
    var recorded: [(PaperRecord, Date)] = []
    let gate = AsyncGate()
    let paper = session(outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: openAlexShape)], total: 1, stage: .structured) },
                        describe: { _ in await gate.wait(); return .found(shape) },
                        recorded: { recorded.append(($0, $1)) })
    paper.open(input: "cleveland mcgill 1988")
    try await waitUntil { paper.selectedRow?.meta == .checkingCrossref }
    paper.noteCopied()
    #expect(recorded.count == 1 && recorded[0].0.lastPage == nil)
    await gate.open()
    try await waitUntil { recorded.count == 2 }
    #expect(recorded.last?.0.lastPage == "300")
    #expect(recorded.last?.1 == recorded.first?.1)
}

@Test @MainActor func paperCountDoesNotDoubleACopiedPaperOpenAlexAlsoFound() async throws {
    let paper = session(library: [PaperLibraryEntry(record: shape, copiedAt: Date())],
                        outcome: { _ in PaperSearchOutcome(rows: [PaperResultRow(record: loess), PaperResultRow(record: openAlexShape)],
                                                           total: 132, stage: .structured) })
    paper.open(input: "cleveland 1988")
    try await waitUntil { paper.outcome != nil }
    #expect(paper.summaryDetail == "132 papers")
}

actor AsyncGate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
