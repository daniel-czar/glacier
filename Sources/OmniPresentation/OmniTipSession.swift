import AppKit
import OmniCore

/// One cell: a guess from a side, or a pick answering from the cache.
public struct OmniTipCell: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case picked(TipPick)
        case guess(TipSide)
    }

    public let term: String
    public let gloss: String?
    public let kind: Kind
    /// Which volley on screen the guess belongs to (0 is the base, then More); nil for a pick.
    public let volley: Int?

    public var isPicked: Bool { if case .picked = kind { true } else { false } }
    public var pick: TipPick? { if case .picked(let pick) = kind { pick } else { nil } }
}

/// One drawn group: `Picked`, or a side of one volley.
public struct OmniTipGroup: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case picked
        case side(TipSide)
    }

    public let kind: Kind
    /// Nil for Picked; 0 for the base volley, 1… for volleys appended by More.
    public let volley: Int?
    public let cells: Range<Int>

    public var label: String {
        switch kind {
        case .picked: "Picked"
        case .side(let side): side.label
        }
    }
}

/// The grid's measures: a 640 pt pad, 10 pt result padding, an 88 pt label
/// column with a 6 pt gap, three columns 4 pt apart, cells padded 9 pt left
/// and right. The term and the second line are measured with the very labels
/// the cells draw them in, so "wider than its cell" means exactly what the
/// label would wrap at.
@MainActor
public enum OmniTipMetrics {
    public static let resultInset: CGFloat = 10
    public static let labelWidth: CGFloat = 88
    public static let labelGap: CGFloat = 6
    public static let columnGap: CGFloat = 4
    public static let rowGap: CGFloat = 2
    public static let groupGap: CGFloat = 8
    public static let cellPaddingX: CGFloat = 9
    public static var termFont: NSFont { .systemFont(ofSize: 14, weight: .medium) }
    public static var glossFont: NSFont { .systemFont(ofSize: 11.5) }

    /// The width the three columns share in a pad of `padWidth`.
    public static func cellsWidth(padWidth: CGFloat) -> CGFloat {
        max(1, padWidth - 2 * resultInset - labelWidth - labelGap)
    }

    /// The term at 14 pt medium, wrapping at words (a word too long for the
    /// line breaks inside it); never an ellipsis.
    public static func termText(_ term: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineHeightMultiple = 1.05
        return NSAttributedString(string: term, attributes: [
            .font: termFont, .foregroundColor: OmniFrostedStyle.ink, .paragraphStyle: paragraph])
    }

    public static func makeTermLabel(_ term: String = "") -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.attributedStringValue = termText(term)
        label.isSelectable = false
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.cell?.wraps = true
        label.cell?.truncatesLastVisibleLine = false
        return label
    }

    public static func makeGlossLabel(_ text: String = "") -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = glossFont
        label.textColor = OmniFrostedStyle.ink.withAlphaComponent(0.5)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.wraps = false
        return label
    }

    private static let termMeasure = makeTermLabel()
    private static let lineMeasure = makeGlossLabel()

    /// The width the term label needs to draw `term` on one line.
    public static func termWidth(_ term: String) -> Double {
        termMeasure.attributedStringValue = termText(term)
        return Double(termMeasure.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude,
                                                                   height: .greatestFiniteMagnitude)).width ?? 0)
    }

    /// The width the second-line label needs to draw `line` without cutting it.
    public static func lineWidth(_ line: String) -> Double {
        lineMeasure.stringValue = line
        return Double(lineMeasure.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude,
                                                                   height: .greatestFiniteMagnitude)).width ?? 0)
    }
}

/// Tip's interaction: Picked on every keystroke, a volley after the
/// ephemeral pause, Nearer with anchors and a volley cache, More, and the
/// pick on copy. Each change of cue, anchors, More, park or close moves the
/// revision; a reply for an older one is discarded.
///
/// With automatic requests off (the module's "Generate automatically while
/// typing" setting), typing never sends: an edited cue only dims the volley
/// on screen, and ⌘↩ (or ↩ with nothing selected) asks for it. Nearer and
/// More are explicit requests and still ask at once.
@MainActor
public final class OmniTipSession {
    /// The `tip.volley` call; the second argument is on-screen terms the
    /// request does not carry in `not` (Picked, for a base volley), removed
    /// locally.
    public typealias Volley = @Sendable (TipVolleyRequest, [String]) async throws -> TipVolley
    public typealias Measure = @MainActor (String) -> Double
    /// Stores a copied term with its cue and anchors.
    public typealias RecordPick = @MainActor (_ term: String, _ gloss: String?, _ cue: String, _ near: [String]) -> Void

    public static let maximumAnchors = 3
    public static let maximumInputCharacters = 4_096
    static let tooLong = "Input is too long. Type fewer words."
    static let cacheLimit = 24
    /// Screens kept for undoing Nearer; the oldest goes first.
    static let nearerHistoryLimit = 12
    /// A Picked cell may widen for its `<day month> · <cue>` line up to this
    /// many cells; only its term can make it wider.
    static let pickedLineSpanLimit = 2

    public var onChange: (@MainActor () -> Void)?
    public private(set) var isOpen = false
    public private(set) var input = ""
    /// `Near <term>` chips, oldest first; a fourth drops the oldest.
    public private(set) var anchors: [String] = []
    /// Stored picks matching the cue, at most three, before any model answer.
    public private(set) var picked: [TipPick] = []
    /// The volleys on screen: the base first, then each More.
    public private(set) var volleys: [TipVolley] = []
    /// The cue changed since the volleys on screen were asked for.
    public private(set) var isDimmed = false
    /// A volley request is in flight (the pause is over).
    public private(set) var isRequesting = false
    /// The reason behind the failure mark (shown on hover).
    public private(set) var failure: String?
    public private(set) var selectedIndex: Int?
    public private(set) var cells: [OmniTipCell] = []
    public private(set) var groups: [OmniTipGroup] = []
    /// Visual rows of global cell indices, across groups, for arrows and More.
    public private(set) var rows: [[TipGridPlacement]] = []
    /// The width the three columns share; the view sets it from its own width.
    public var cellsWidth: Double = Double(OmniTipMetrics.cellsWidth(padWidth: OmniPadPlacement.width)) {
        didSet { if cellsWidth != oldValue { rebuild(selection: .keep) } }
    }

    /// A volley's identity: the cue as typed (whitespace collapsed) and the
    /// anchors. `zahlen` and `zählen` are different cues.
    private struct Key: Hashable {
        let cue: String
        let anchors: [String]
    }

    private enum Pending: Equatable {
        case base
        case more
    }

    private enum Selection {
        case first
        case keep
        case firstOfVolley(Int)
    }

    /// The screen before a Nearer, so removing that anchor brings it back.
    private struct BeforeNearer {
        let cue: String
        let anchors: [String]
        let volleys: [TipVolley]
        let shownKey: Key?
        let isDimmed: Bool
        let selectedIndex: Int?
    }

    private let volley: Volley
    private let measure: Measure
    private let measureLine: Measure
    private let recordPick: RecordPick
    private let debounce: Duration
    private let setupNotice: String?
    private let automaticRequestsEnabled: @MainActor () -> Bool
    private var lastAutomaticRequestsEnabled: Bool
    private var library: [TipPicks.IndexedPick]
    private var revision: UInt64 = 0
    private var work: Task<Void, Never>?
    private var pending: Pending?
    private var failedRequest: Pending?
    /// What was owed when the lens took the panel; asked for again on return.
    private var parkedPending: Pending?
    private var shownKey: Key?
    private var cache: [Key: [TipVolley]] = [:]
    private var cacheOrder: [Key] = []
    private var nearerStack: [BeforeNearer] = []

    public init(
        library: [TipPick] = [],
        debounce: Duration = .milliseconds(350),
        setupNotice: String? = nil,
        measure: @escaping Measure = { OmniTipMetrics.termWidth($0) },
        measureLine: @escaping Measure = { OmniTipMetrics.lineWidth($0) },
        automaticRequestsEnabled: @escaping @MainActor () -> Bool = { true },
        volley: @escaping Volley,
        recordPick: @escaping RecordPick = { _, _, _, _ in }
    ) {
        self.library = TipPicks.indexed(library)
        self.debounce = debounce
        self.setupNotice = setupNotice
        self.measure = measure
        self.measureLine = measureLine
        self.automaticRequestsEnabled = automaticRequestsEnabled
        lastAutomaticRequestsEnabled = automaticRequestsEnabled()
        self.volley = volley
        self.recordPick = recordPick
    }

    // MARK: Derived state

    public var cue: String { TipText.normalizedCue(input) }
    public var selectedCell: OmniTipCell? {
        guard isOpen, let selectedIndex, cells.indices.contains(selectedIndex) else { return nil }
        return cells[selectedIndex]
    }
    /// What ↩ copies: the selected term, plain text.
    public var copyText: String? { selectedCell?.term }
    /// Retry occupies Return only when it has no selected result to copy.
    public var canRetry: Bool {
        isOpen && selectedCell == nil && pending == nil && failedRequest != nil && canSend && !isManualMode
    }
    /// Guess cells on screen, every volley, Picked excluded (the honesty line).
    public var guessCount: Int { cells.filter { !$0.isPicked }.count }
    public var isOnLastRow: Bool {
        guard let selectedIndex, let last = rows.last else { return false }
        return last.contains { $0.index == selectedIndex }
    }
    /// How many screens are kept for undoing Nearer (tests).
    var nearerHistoryDepth: Int { nearerStack.count }
    /// Over the input limit nothing is sent, by any path.
    public var isInputTooLong: Bool { input.count > Self.maximumInputCharacters }
    private var canSend: Bool { !isInputTooLong && TipText.isSendable(cue) }
    /// ↓ past the last row may ask for more: a current volley, nothing owed.
    public var canRequestMore: Bool {
        isOpen && !volleys.isEmpty && !isDimmed && pending == nil && canSend
    }
    /// ⇧↩ on any selected cell, a guess or a pick, once the cue can be sent.
    public var canNearer: Bool { selectedCell != nil && canSend }
    /// Automatic requests are off: typing never sends.
    public var isManualMode: Bool { !automaticRequestsEnabled() }
    /// ⌘↩ may ask: manual mode, a sendable cue, nothing in flight, and no
    /// current volley for this cue and these anchors on screen.
    public var canRequestManually: Bool {
        guard isOpen, isManualMode, pending == nil, canSend else { return false }
        return volleys.isEmpty || isDimmed || shownKey != key(for: cue)
    }
    /// The route line's warning before typing: picks that could not be read.
    public var warning: String? { cue.isEmpty ? setupNotice : nil }
    /// The summary's bold part: the selected term.
    public var summaryTerm: String? { selectedCell?.term }
    /// `18 guesses`, `18 guesses · ↓ more`, `picked before`, or `No guesses` after a failure.
    public var summaryDetail: String {
        guard let cell = selectedCell else { return failure == nil ? "" : "No guesses" }
        if cell.isPicked { return "picked before" }
        let count = guessCount
        let guesses = "\(count) \(count == 1 ? "guess" : "guesses")"
        return isOnLastRow && canRequestMore ? guesses + " · ↓ more" : guesses
    }
    /// The full summary line as text: `Omeprazol · 18 guesses`.
    public var summaryLine: String {
        [summaryTerm, summaryDetail.isEmpty ? nil : summaryDetail].compactMap { $0 }.joined(separator: " · ")
    }

    /// A picked cell's second line: `4 Dec · book summary thing back`.
    public static func pickedLine(_ pick: TipPick) -> String {
        pick.pickedAt.formatted(.dateTime.day().month(.abbreviated)) + " · " + pick.cue
    }

    // MARK: Lifecycle

    public func open(input: String = "") {
        invalidate()
        resetState()
        isOpen = true
        inputChanged(input, force: true)
    }

    public func close() {
        invalidate()
        resetState()
        isOpen = false
        onChange?()
    }

    private func resetState() {
        input = ""
        anchors = []
        picked = []
        volleys = []
        isDimmed = false
        failure = nil
        selectedIndex = nil
        cells = []
        groups = []
        rows = []
        shownKey = nil
        cache = [:]
        cacheOrder = []
        parkedPending = nil
        nearerStack = []
    }

    /// The lens takes the panel (⇥): stop what is in flight, keep the rest.
    public func park() {
        guard isOpen else { return }
        parkedPending = pending
        invalidate()
    }

    /// `esc` back from the lens: the volley as it was left; what was owed
    /// before ⇥ (a pending send) is asked for again, unless automatic
    /// requests were turned off meanwhile.
    public func resume() {
        guard isOpen else { return }
        let owed = parkedPending
        parkedPending = nil
        if let owed { schedule(owed, delay: owed == .base ? debounce : .zero) }
        refreshAutomaticRequestMode()
        onChange?()
    }

    /// Settings changed "Generate automatically while typing". Turning it
    /// off drops what is in flight; turning it on asks for a cue that is
    /// waiting.
    public func refreshAutomaticRequestMode() {
        guard isOpen else { return }
        let enabled = automaticRequestsEnabled()
        guard enabled != lastAutomaticRequestsEnabled else { return }
        lastAutomaticRequestsEnabled = enabled
        if !enabled {
            if pending != nil { invalidate() }
        } else if pending == nil, failedRequest == nil, canSend, volleys.isEmpty || isDimmed || shownKey != key(for: cue) {
            schedule(.base, delay: debounce)
        }
        onChange?()
    }

    /// ⌘↩ with automatic requests off (or ↩ with nothing selected): ask for
    /// the cue as typed, at once.
    public func requestNow() {
        guard canRequestManually else { return }
        invalidate()
        failure = nil
        schedule(.base, delay: .zero)
        onChange?()
    }

    // MARK: Typing

    public func inputChanged(_ next: String) { inputChanged(next, force: false) }

    private func inputChanged(_ next: String, force: Bool) {
        guard isOpen else { return }
        let previousCue = cue
        let wasTooLong = isInputTooLong
        input = next
        let cue = self.cue
        // Whitespace only: not a new cue. The selection and anything in
        // flight (a More included) stay as they are, unless the edit moved
        // the input across the length limit.
        if !force, cue == previousCue, isInputTooLong == wasTooLong {
            onChange?()
            return
        }
        failure = nil
        picked = TipPicks.matching(next, in: library)
        nearerStack = []
        guard !isInputTooLong else {
            invalidate()
            clearVolleys()
            failure = Self.tooLong
            rebuild(selection: .first)
            onChange?()
            return
        }
        guard TipText.isSendable(cue) else {
            // Nothing can be asked for this cue: the volley leaves the screen
            // (Picked stays; the cache keeps it for typing back).
            invalidate()
            clearVolleys()
            rebuild(selection: .first)
            onChange?()
            return
        }
        let key = key(for: cue)
        if key == shownKey, !volleys.isEmpty {
            // Typed back to the cue on screen.
            invalidate()
            isDimmed = false
            rebuild(selection: .keep)
            onChange?()
            return
        }
        if let cached = cache[key] {
            invalidate()
            show(cached, key: key)
            rebuild(selection: .first)
            onChange?()
            return
        }
        invalidate()
        isDimmed = !volleys.isEmpty
        rebuild(selection: .first)
        // Manual mode: the volley waits for ⌘↩; nothing leaves while typing.
        if !isManualMode { schedule(.base, delay: debounce) }
        onChange?()
    }

    private func clearVolleys() {
        volleys = []
        shownKey = nil
        isDimmed = false
    }

    private func show(_ volleys: [TipVolley], key: Key) {
        self.volleys = volleys
        shownKey = key
        isDimmed = false
    }

    // MARK: Grid

    /// ←→↑↓ while the field stays live; a fresh ↓ on the last row asks for
    /// More. A key repeat (`repeated`) only walks: a held ↓ stops on the last
    /// row instead of chaining one More per volley. False when there are no
    /// cells, so the field keeps the key.
    @discardableResult
    public func moveSelection(columns dx: Int, rows dy: Int, repeated: Bool = false) -> Bool {
        guard isOpen, !cells.isEmpty else { return false }
        switch TipGrid.move(from: selectedIndex ?? 0, columns: dx, rows: dy, in: rows) {
        case .to(let index):
            selectedIndex = index
        case .pastLastRow:
            if !repeated { requestMore() }
        case .none:
            break
        }
        onChange?()
        return true
    }

    public func select(_ index: Int) {
        guard isOpen, cells.indices.contains(index) else { return }
        selectedIndex = index
        onChange?()
    }

    // MARK: Verbs

    public func retry() {
        guard canRetry, let failedRequest else { return }
        invalidate()
        failure = nil
        schedule(failedRequest, delay: .zero)
        onChange?()
    }

    /// ⇧↩ Nearer: the selected term becomes an anchor; the cue stays. The
    /// screen before it is kept, so removing that anchor brings it back.
    @discardableResult
    public func addAnchor() -> Bool {
        guard isOpen, canNearer, let term = selectedCell?.term else { return false }
        let key = TipText.key(term)
        guard !anchors.contains(where: { TipText.key($0) == key }) else { return false }
        nearerStack.append(BeforeNearer(cue: cue, anchors: anchors, volleys: volleys, shownKey: shownKey,
                                        isDimmed: isDimmed, selectedIndex: selectedIndex))
        if nearerStack.count > Self.nearerHistoryLimit { nearerStack.removeFirst(nearerStack.count - Self.nearerHistoryLimit) }
        anchors.append(term)
        if anchors.count > Self.maximumAnchors { anchors.removeFirst(anchors.count - Self.maximumAnchors) }
        // Nearer is itself a request: it asks at once in either mode.
        anchorsChanged(selection: .keep, explicit: true)
        return true
    }

    /// × on a chip removes that anchor. Removing the last one (× on the last
    /// chip, or ⌫ at the start of the field) goes back to the anchors before
    /// that Nearer; its screen comes back without a request when it held the
    /// landed volley for that cue and those anchors, otherwise the remembered
    /// volley is shown or asked for (see `restore`). Any other removal asks
    /// for the remaining set unless that exact set is remembered (in manual
    /// mode it waits for ⌘↩ instead of asking).
    @discardableResult
    public func removeAnchor(at index: Int) -> Bool {
        guard isOpen, anchors.indices.contains(index) else { return false }
        if index == anchors.count - 1, let before = nearerStack.last, before.cue == cue {
            nearerStack.removeLast()
            restore(before)
            return true
        }
        anchors.remove(at: index)
        nearerStack = []
        anchorsChanged(selection: .first, explicit: false)
        return true
    }

    @discardableResult
    public func removeLastAnchor() -> Bool { removeAnchor(at: anchors.count - 1) }

    /// Back to the screen before a Nearer. Without a request only when that
    /// screen was the answer for this cue and those anchors (the landed
    /// volley, not dimmed); otherwise, as for any anchor change, the
    /// remembered volley for that key is shown or it is asked for (in manual
    /// mode it waits for ⌘↩). A screen that was still waiting, or held a
    /// failure, is asked for again.
    private func restore(_ before: BeforeNearer) {
        invalidate()
        anchors = before.anchors
        let key = key(for: cue)
        if before.shownKey == key, !before.volleys.isEmpty, !before.isDimmed, !isInputTooLong {
            failure = nil
            show(before.volleys, key: key)
            rebuild(selection: .first)
            if let index = before.selectedIndex, cells.indices.contains(index) { selectedIndex = index }
            onChange?()
            return
        }
        volleys = before.volleys
        shownKey = before.shownKey
        isDimmed = before.isDimmed
        anchorsChanged(selection: .first, explicit: false, restoring: before.selectedIndex)
    }

    /// ↓ past the last row: a further volley of terms not shown yet.
    public func requestMore() {
        guard canRequestMore else { return }
        invalidate()
        failure = nil
        schedule(.more, delay: .zero)
        onChange?()
    }

    /// ↩ copied the selected term: it joins the picks.
    public func noteCopied() {
        guard isOpen, let cell = selectedCell else { return }
        let date = Date()
        let picks = TipPicks.recording(term: cell.term, gloss: cell.gloss, cue: cue, near: anchors, at: date,
                                       into: library.map(\.pick))
        library = TipPicks.indexed(picks)
        recordPick(cell.term, cell.gloss, cue, anchors)
    }

    /// `explicit` is Nearer, which asks in either mode; removing an anchor
    /// edits the request and, in manual mode, waits for ⌘↩ like typing.
    private func anchorsChanged(selection: Selection, explicit: Bool, restoring selectedIndex: Int? = nil) {
        invalidate()
        guard !isInputTooLong else {
            // Nothing is sent over the limit, whatever changed the anchors.
            clearVolleys()
            failure = Self.tooLong
            rebuild(selection: .first)
            onChange?()
            return
        }
        failure = nil
        let cue = self.cue
        let key = key(for: cue)
        if !cue.isEmpty, let cached = cache[key] {
            // From memory, without a request; an undo keeps the selection it saved.
            show(cached, key: key)
            rebuild(selection: .first)
            if let selectedIndex, cells.indices.contains(selectedIndex) { self.selectedIndex = selectedIndex }
            onChange?()
            return
        }
        isDimmed = !volleys.isEmpty
        rebuild(selection: selection)
        if let selectedIndex, cells.indices.contains(selectedIndex) { self.selectedIndex = selectedIndex }
        if canSend, explicit || !isManualMode { schedule(.base, delay: .zero) }
        onChange?()
    }

    // MARK: Requests

    private func key(for cue: String) -> Key { Key(cue: cue, anchors: anchors) }

    private func schedule(_ kind: Pending, delay: Duration) {
        // Every send path ends here: the length limit holds for all of them.
        guard canSend else { return }
        let requestRevision = revision
        let cue = self.cue
        let key = key(for: cue)
        // `not` is every term shown, Picked included, for More.
        let shown = kind == .more ? cells.map(\.term) : []
        let request = TipVolleyRequest(cue: cue, near: anchors, not: shown)
        let alsoShown = picked.map(\.term)
        pending = kind
        work = Task { [weak self, volley] in
            if delay > .zero {
                do { try await Task.sleep(for: delay) } catch { return }
            }
            guard !Task.isCancelled, let self, self.isCurrent(requestRevision) else { return }
            self.isRequesting = true
            self.onChange?()
            do {
                let result = try await volley(request, alsoShown)
                guard !Task.isCancelled, self.isCurrent(requestRevision) else { return }
                self.land(result, kind: kind, key: key)
            } catch is CancellationError {
                // Edits, anchors, More, park and close abandon older requests.
                guard self.isCurrent(requestRevision), !Task.isCancelled else { return }
                self.fail("The request was cancelled. Edit the cue to try again.", kind: kind)
            } catch {
                guard self.isCurrent(requestRevision), !Task.isCancelled else { return }
                let failure = error as? EphemeralToolFailure
                self.fail(failure?.userMessage ?? "Tip is unavailable. Edit the cue to try again.",
                          kind: kind, retryable: failure?.retryable == true)
            }
        }
    }

    private func land(_ result: TipVolley, kind: Pending, key: Key) {
        isRequesting = false
        pending = nil
        work = nil
        failure = nil
        switch kind {
        case .base:
            show([result], key: key)
            remember(key, volleys)
            rebuild(selection: .first)
        case .more:
            volleys.append(result)
            remember(key, volleys)
            rebuild(selection: .firstOfVolley(volleys.count - 1))
        }
        onChange?()
    }

    private func fail(_ reason: String, kind: Pending, retryable: Bool = false) {
        isRequesting = false
        pending = nil
        work = nil
        failure = reason
        failedRequest = retryable ? kind : nil
        if kind == .base {
            // The dimmed volley belonged to another cue; Picked stays.
            clearVolleys()
            rebuild(selection: .first)
        }
        onChange?()
    }

    private func remember(_ key: Key, _ volleys: [TipVolley]) {
        cache[key] = volleys
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        while cacheOrder.count > Self.cacheLimit { cache[cacheOrder.removeFirst()] = nil }
    }

    private func isCurrent(_ candidate: UInt64) -> Bool { isOpen && revision == candidate }

    private func invalidate() {
        revision &+= 1
        failedRequest = nil
        work?.cancel()
        work = nil
        pending = nil
        isRequesting = false
    }

    // MARK: Cells, groups, rows

    private func span(for cell: OmniTipCell) -> Int {
        let gap = Double(OmniTipMetrics.columnGap)
        let padding = Double(2 * OmniTipMetrics.cellPaddingX)
        let term = TipGrid.span(termWidth: measure(cell.term), cellsWidth: cellsWidth, columnGap: gap, horizontalPadding: padding)
        guard let pick = cell.pick, term < Self.pickedLineSpanLimit else { return term }
        // A pick widens so its `<day month> · <cue>` line fits, up to two cells.
        let line = TipGrid.span(termWidth: measureLine(Self.pickedLine(pick)), cellsWidth: cellsWidth,
                                columnGap: gap, horizontalPadding: padding)
        return max(term, min(Self.pickedLineSpanLimit, line))
    }

    private func rebuild(selection: Selection) {
        let previous = selectedCell
        var cells: [OmniTipCell] = []
        var groups: [OmniTipGroup] = []
        var rows: [[TipGridPlacement]] = []
        func append(_ kind: OmniTipGroup.Kind, volley: Int?, _ items: [OmniTipCell]) {
            guard !items.isEmpty else { return }
            let start = cells.count
            cells += items
            groups.append(OmniTipGroup(kind: kind, volley: volley, cells: start..<cells.count))
            rows += TipGrid.pack(spans: items.map(span(for:))).map { row in
                row.map { TipGridPlacement(index: start + $0.index, column: $0.column, span: $0.span) }
            }
        }
        append(.picked, volley: nil, picked.map { OmniTipCell(term: $0.term, gloss: $0.gloss, kind: .picked($0), volley: nil) })
        // A term under Picked counts as shown; More never repeats one either.
        var shown = Set(picked.map { TipText.key($0.term) })
        for (index, volley) in volleys.enumerated() {
            for group in volley.groups {
                let guesses = group.guesses.filter { shown.insert(TipText.key($0.term)).inserted }
                append(.side(group.side), volley: index,
                       guesses.map { OmniTipCell(term: $0.term, gloss: $0.gloss, kind: .guess(group.side), volley: index) })
            }
        }
        self.cells = cells
        self.groups = groups
        self.rows = rows
        guard !cells.isEmpty else {
            selectedIndex = nil
            return
        }
        switch selection {
        case .first:
            selectedIndex = 0
        case .keep:
            selectedIndex = previous.flatMap { old in
                cells.firstIndex { $0.term == old.term && $0.isPicked == old.isPicked && $0.volley == old.volley }
            } ?? 0
        case .firstOfVolley(let volley):
            selectedIndex = cells.firstIndex { $0.volley == volley } ?? 0
        }
    }
}
