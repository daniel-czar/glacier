import AppKit
import OmniCore

/// The field keeps focus (as in Emoji): plain arrows move the grid while
/// there are cells, ⇧↩ is Nearer, ⇥ opens the lens on the selection, ⌘↩
/// asks for a volley when automatic requests are off, and ⌫ with the caret
/// at the start of the field removes the last anchor.
@MainActor
public final class OmniTipInputView: OmniEphemeralTextView {
    /// Columns, rows and whether the key is a repeat; false leaves the key to
    /// the text view.
    public var onMoveSelection: ((Int, Int, Bool) -> Bool)?
    public var onNearer: (() -> Void)?
    public var onLens: (() -> Void)?
    /// ⌘↩: ask now (manual mode).
    public var onGenerate: (() -> Void)?
    /// True when ⌫ removed an anchor instead of a character.
    public var onDeleteAtStart: (() -> Bool)?

    public override func keyDown(with event: NSEvent) {
        guard !hasMarkedText() else { super.keyDown(with: event); return }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
        if modifiers == [.command], event.keyCode == 36 || event.keyCode == 76 {
            if !event.isARepeat { onGenerate?() }
            return
        }
        if modifiers.isEmpty {
            let move: (Int, Int)? = switch event.keyCode {
            case 123: (-1, 0)
            case 124: (1, 0)
            case 125: (0, 1)
            case 126: (0, -1)
            default: nil
            }
            // A held ↓ walks the grid; only a fresh press on the last row asks for More.
            if let move, onMoveSelection?(move.0, move.1, event.isARepeat) == true { return }
            if event.keyCode == 48 {
                // A held Tab hands the term over once; its repeats go nowhere.
                if !event.isARepeat { onLens?() }
                return
            }
        }
        if modifiers == [.shift], event.keyCode == 36 || event.keyCode == 76 {
            // Without this, ⇧↩ would insert a line break.
            if !event.isARepeat { onNearer?() }
            return
        }
        super.keyDown(with: event)
    }

    public override func insertTab(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        onLens?()
    }

    public override func deleteBackward(_ sender: Any?) {
        if !hasMarkedText(), selectedRange() == NSRange(location: 0, length: 0), onDeleteAtStart?() == true { return }
        super.deleteBackward(sender)
    }
}


/// One cell: the term at 14 pt medium, never cut (it wraps when even three
/// cells are too narrow), and a gloss at 11.5 pt that ends in an ellipsis
/// when it is wider than the cell, in full on hover. The whole cell is one
/// target: a click on its text lands on the cell, and acts on mouse-up
/// inside it.
@MainActor
public final class OmniTipCellView: NSView {
    public static let paddingTop: CGFloat = 6
    public static let paddingBottom: CGFloat = 7
    public static let glossGap: CGFloat = 1

    public override var isFlipped: Bool { true }
    public let cell: OmniTipCell
    public let termLabel: NSTextField
    public let glossLabel: NSTextField
    public var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    public var onActivate: (() -> Void)?
    private var pressed = false

    public init(cell: OmniTipCell) {
        self.cell = cell
        termLabel = OmniTipMetrics.makeTermLabel(cell.term)
        let gloss = cell.pick.map(OmniTipSession.pickedLine) ?? cell.gloss ?? ""
        glossLabel = OmniTipMetrics.makeGlossLabel(gloss)
        super.init(frame: .zero)
        termLabel.setAccessibilityIdentifier("omni.tip.term")
        glossLabel.isHidden = gloss.isEmpty
        glossLabel.setAccessibilityIdentifier("omni.tip.gloss")
        toolTip = gloss.isEmpty ? nil : gloss
        for child in [termLabel, glossLabel] { addSubview(child) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(gloss.isEmpty ? cell.term : "\(cell.term), \(gloss)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override var allowsVibrancy: Bool { false }

    /// The labels never take the click: any point inside is the cell's.
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        return frame.contains(point) ? self : nil
    }

    /// The height at `width`: the term's lines, then one gloss line.
    public func fittingHeight(width: CGFloat) -> CGFloat {
        let inner = max(1, width - 2 * OmniTipMetrics.cellPaddingX)
        var height = Self.paddingTop + termHeight(width: inner)
        if !glossLabel.isHidden { height += Self.glossGap + ceil(glossLabel.intrinsicContentSize.height) }
        return ceil(height + Self.paddingBottom)
    }

    /// The term's height at a label `width`.
    public func termHeight(width: CGFloat) -> CGFloat {
        guard let cell = termLabel.cell else { return 19 }
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height)
    }

    public func layoutContent() {
        let inner = max(1, bounds.width - 2 * OmniTipMetrics.cellPaddingX)
        let termHeight = termHeight(width: inner)
        termLabel.frame = NSRect(x: OmniTipMetrics.cellPaddingX, y: Self.paddingTop, width: inner, height: termHeight)
        let glossHeight = ceil(glossLabel.intrinsicContentSize.height)
        glossLabel.frame = NSRect(x: OmniTipMetrics.cellPaddingX, y: Self.paddingTop + termHeight + Self.glossGap,
                                  width: inner, height: glossHeight)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard isSelected else { return }
        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        OmniFrostedStyle.selectedFill.setFill()
        path.fill()
        let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 7.25, yRadius: 7.25)
        ring.lineWidth = 1.5
        OmniFrostedStyle.accent.withAlphaComponent(0.9).setStroke()
        ring.stroke()
    }

    /// A click does what ↩ does, on mouse-up inside the cell: pressing and
    /// dragging away copies nothing, and a cell taken off screen by a new
    /// volley between press and release does nothing.
    public override func mouseDown(with event: NSEvent) { pressed = true }

    public override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        guard pressed, window != nil, superview != nil,
              bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onActivate?()
    }

    public override func accessibilityPerformPress() -> Bool {
        onActivate?()
        return true
    }
}

/// The result region: one group per side (Picked first), the side's label
/// in the leading column, cells three to a row; each More volley below a
/// hairline with its own labels. Guess groups dim while the cue changed.
/// A change of selection alone updates the cells in place.
@MainActor
public final class OmniTipGridView: NSView {
    public override var isFlipped: Bool { true }
    public private(set) var cellViews: [OmniTipCellView] = []
    public private(set) var labelViews: [NSTextField] = []
    public private(set) var hairlines: [NSView] = []
    /// How many times the cells were made anew (tests: selection-only changes keep them).
    public private(set) var rebuildCount = 0
    /// A cell's index and the cell it was built for, so a stale view cannot act on a new cell.
    public var onActivate: ((Int, OmniTipCell) -> Void)?
    private var groups: [OmniTipGroup] = []
    private var rows: [[TipGridPlacement]] = []
    private var cells: [OmniTipCell] = []
    private var dimmed = false

    /// Shows the session's grid; true when the cells were rebuilt (and need layout).
    @discardableResult
    public func display(session: OmniTipSession) -> Bool {
        defer {
            setAccessibilityLabel(session.selectedCell.map { "\(session.cells.count) terms, \($0.term) selected" } ?? "No terms")
        }
        if session.cells == cells, session.groups == groups, session.rows == rows, session.isDimmed == dimmed {
            for (index, view) in cellViews.enumerated() { view.isSelected = index == session.selectedIndex }
            return false
        }
        rebuildCount += 1
        cellViews.forEach { $0.removeFromSuperview() }
        labelViews.forEach { $0.removeFromSuperview() }
        hairlines.forEach { $0.removeFromSuperview() }
        cells = session.cells
        groups = session.groups
        rows = session.rows
        dimmed = session.isDimmed
        cellViews = session.cells.enumerated().map { index, cell in
            let view = OmniTipCellView(cell: cell)
            view.isSelected = index == session.selectedIndex
            view.setAccessibilityIdentifier("omni.tip.cell.\(index)")
            view.onActivate = { [weak self] in self?.onActivate?(index, cell) }
            view.alphaValue = dimmed && !cell.isPicked ? 0.42 : 1
            addSubview(view)
            return view
        }
        labelViews = groups.map { group in
            let label = NSTextField(labelWithString: "")
            label.attributedStringValue = NSAttributedString(string: group.label.uppercased(), attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.5),
                .kern: 0.63])
            label.setAccessibilityIdentifier("omni.tip.side")
            label.alphaValue = dimmed && group.kind != .picked ? 0.42 : 1
            addSubview(label)
            return label
        }
        hairlines = groups.indices.compactMap { index in
            guard let volley = groups[index].volley, volley > 0, index > 0, groups[index - 1].volley != volley else { return nil }
            let line = OmniTipHairline()
            line.setAccessibilityIdentifier("omni.tip.more-hairline")
            line.alphaValue = dimmed ? 0.42 : 1
            addSubview(line)
            return line
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        return true
    }

    /// Lays the cells out at `width` and returns the content height.
    @discardableResult
    public func arrange(width: CGFloat) -> CGFloat {
        guard !groups.isEmpty else { return 0 }
        let cellsX = OmniTipMetrics.labelWidth + OmniTipMetrics.labelGap
        let cellsWidth = max(1, width - cellsX)
        let gap = OmniTipMetrics.columnGap
        let column = (cellsWidth - CGFloat(TipGrid.columns - 1) * gap) / CGFloat(TipGrid.columns)
        var y: CGFloat = 0
        var hairline = 0
        for (index, group) in groups.enumerated() {
            if index > 0 { y += OmniTipMetrics.groupGap }
            if let volley = group.volley, volley > 0, index > 0, groups[index - 1].volley != volley, hairlines.indices.contains(hairline) {
                y += 2
                hairlines[hairline].frame = NSRect(x: -OmniTipMetrics.resultInset, y: y, width: width + 2 * OmniTipMetrics.resultInset,
                                                   height: OmniFrostedStyle.hairlineWidth)
                hairline += 1
                y += 10
            }
            if labelViews.indices.contains(index) {
                labelViews[index].frame = NSRect(x: 8, y: y + 10, width: OmniTipMetrics.labelWidth - 8, height: 14)
            }
            let groupRows = rows.filter { row in row.first.map { group.cells.contains($0.index) } ?? false }
            for (rowIndex, row) in groupRows.enumerated() {
                if rowIndex > 0 { y += OmniTipMetrics.rowGap }
                var height: CGFloat = 0
                for placement in row where cellViews.indices.contains(placement.index) {
                    let width = CGFloat(placement.span) * column + CGFloat(placement.span - 1) * gap
                    height = max(height, cellViews[placement.index].fittingHeight(width: width))
                }
                for placement in row where cellViews.indices.contains(placement.index) {
                    let view = cellViews[placement.index]
                    let width = CGFloat(placement.span) * column + CGFloat(placement.span - 1) * gap
                    view.frame = NSRect(x: cellsX + CGFloat(placement.column) * (column + gap), y: y, width: width, height: height)
                    view.layoutContent()
                }
                y += height
            }
        }
        return ceil(y)
    }
}

@MainActor private final class OmniTipHairline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        OmniFrostedStyle.controlLine.setFill()
        bounds.fill()
    }
}

@MainActor private final class OmniTipFlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
public final class OmniTipViewController: NSViewController, NSTextViewDelegate {
    public static let preferredSize = NSSize(width: OmniPadPlacement.width, height: 106)
    public nonisolated static let placeholder = "A few words around it, any language"
    public let editor = OmniTipInputView()
    public let toolPill = OmniToolPillView(title: "Tip")
    public let gridView = OmniTipGridView()
    public let routeLabel = NSTextField(labelWithString: "")
    public let keyHintsView = OmniKeyHintsView()
    public let copyButton = OmniPadRunButton()
    public let session: OmniTipSession
    public private(set) var anchorChips: [OmniLabelledChip] = []
    public var onCloseRequested: (() -> Void)?
    /// ↩, the round button or a click on a cell: copy and close.
    public var onCopyRequested: (() -> Void)?
    /// ⇥: the selected term into the Concept lens.
    public var onLensRequested: (() -> Void)?
    /// Whether the Concept lens can open now (its module may be off); the
    /// `⇥ Lens` hint shows only when it can.
    public var isLensAvailable: () -> Bool = { true }
    public var onSizeChanged: ((NSSize) -> Void)?
    public var maximumHeight: CGFloat = 640
    public static let maximumResultHeight: CGFloat = 460

    private let chipStrip = OmniTipFlippedView()
    private let inputScroll = NSScrollView()
    private let resultScroll = NSScrollView()
    private let resultBody = OmniTipFlippedView()
    private let resultDivider = OmniTipHairline()
    private let footerDivider = OmniTipHairline()
    private let resultFade = OmniPadResultFade()
    private var workingIndicator: OmniPadWorkingIndicator?
    private var layoutInProgress = false
    private var lastScrolledIndex: Int?
    private var lastScrolledCells = 0

    public init(session: OmniTipSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func loadView() {
        let root = OmniFrostedSurface(frame: NSRect(origin: .zero, size: Self.preferredSize))
        root.autoresizingMask = [.width, .height]
        root.setAccessibilityIdentifier("omni.tip")
        view = root

        editor.isEditable = true
        editor.isSelectable = true
        editor.isRichText = false
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize: 17)
        editor.textColor = OmniFrostedStyle.ink
        editor.insertionPointColor = OmniFrostedStyle.accent
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.placeholderString = Self.placeholder
        editor.delegate = self
        // A held esc that brought Tip back from the lens must not close it too.
        editor.ignoresRepeatedTabAndEscape = true
        editor.onEscape = { [weak self] in self?.onCloseRequested?() }
        editor.onSubmit = { [weak self] in self?.submitOrCopy() }
        editor.onGenerate = { [weak self] in self?.session.requestNow() }
        editor.onMoveSelection = { [weak self] dx, dy, repeated in
            self?.session.moveSelection(columns: dx, rows: dy, repeated: repeated) ?? false
        }
        editor.onNearer = { [weak self] in _ = self?.session.addAnchor() }
        editor.onLens = { [weak self] in self?.onLensRequested?() }
        editor.onDeleteAtStart = { [weak self] in
            guard let self, !self.session.anchors.isEmpty else { return false }
            return self.session.removeLastAnchor()
        }
        editor.setAccessibilityIdentifier("omni.tip.input")
        inputScroll.drawsBackground = false
        inputScroll.hasVerticalScroller = false
        inputScroll.borderType = .noBorder
        inputScroll.documentView = editor

        gridView.onActivate = { [weak self] index, cell in
            // Only the cell the view was built for; a new volley may have moved the index.
            guard let self, self.session.cells.indices.contains(index), self.session.cells[index] == cell else { return }
            self.session.select(index)
            self.onCopyRequested?()
        }
        resultBody.addSubview(gridView)
        resultScroll.drawsBackground = false
        resultScroll.hasVerticalScroller = true
        resultScroll.scrollerStyle = .overlay
        resultScroll.borderType = .noBorder
        resultScroll.documentView = resultBody
        resultScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(resultScrolled(_:)),
            name: NSView.boundsDidChangeNotification, object: resultScroll.contentView)
        resultScroll.setAccessibilityIdentifier("omni.tip.results")
        resultFade.setAccessibilityIdentifier("omni.tip.result-fade")
        chipStrip.setAccessibilityIdentifier("omni.tip.anchors")

        routeLabel.font = .systemFont(ofSize: 13)
        routeLabel.lineBreakMode = .byTruncatingTail
        routeLabel.setAccessibilityIdentifier("omni.tip.route")
        copyButton.symbolName = "doc.on.doc"
        copyButton.setAccessibilityLabel("Copy and close")
        copyButton.toolTip = "Copy and close"
        copyButton.setAccessibilityIdentifier("omni.tip.copy")
        copyButton.onPress = { [weak self] in self?.submitOrCopy() }
        for child in [chipStrip, inputScroll, toolPill, resultDivider, resultScroll, resultFade,
                      footerDivider, routeLabel, keyHintsView, copyButton] as [NSView] {
            root.addSubview(child)
        }
        render()
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        layoutControls()
    }

    public func focusInput() {
        guard isViewLoaded, let window = view.window else { return }
        window.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    }

    public func clearUndoHistory() { if isViewLoaded { editor.undoManager?.removeAllActions() } }

    /// Manual mode only: the selection is a guess from a dimmed volley, which
    /// answers an earlier cue, not the one typed. ↩ never copies it. (Picked
    /// cells match the cue as typed and never dim; automatic mode keeps the
    /// reference behaviour, where a new volley is already on its way.)
    private var selectionIsStale: Bool {
        session.isManualMode && session.isDimmed && session.selectedCell?.isPicked == false
    }

    /// ↩ asks instead of copying: manual mode with nothing selected, or with
    /// a stale guess selected, as Quick Question's ↩ asks while its output
    /// is not current.
    private var enterAsks: Bool {
        (session.selectedCell == nil || selectionIsStale) && session.canRequestManually
    }

    /// ↩ copies the selected term.
    private var enterCopies: Bool { session.copyText != nil && !selectionIsStale }

    /// The hints that need a selection appear only with one. With automatic
    /// requests off, `⌘↩ Guess` appears while a volley can be asked for, and
    /// `↩ Guess` stands in for copy while nothing current is selected.
    public var hints: [OmniPadKeyHint] {
        let manual: [OmniPadKeyHint] = session.canRequestManually ? [.init("⌘↩", "Guess")] : []
        let enter: [OmniPadKeyHint] = if session.canRetry { [.init("↩", "Retry")] }
            else if enterAsks { [.init("↩", "Guess")] }
            else if enterCopies { [.init("↩", "Copy and close")] }
            else { [] }
        guard session.selectedCell != nil else { return enter + manual }
        return (session.canNearer ? [.init("⇧↩", "Nearer")] : []) + (isLensAvailable() ? [.init("⇥", "Lens")] : [])
            + manual + enter
    }

    /// ↩ and the round button share the action shown in the hint.
    func submitOrCopy() {
        if session.canRetry { session.retry() }
        else if enterAsks { session.requestNow() }
        else if enterCopies { onCopyRequested?() }
    }

    public func render() {
        guard isViewLoaded else { return }
        if editor.string != session.input { editor.string = session.input }
        editor.needsDisplay = true
        rebuildChips()
        gridView.display(session: session)
        let hasResults = !session.cells.isEmpty
        resultScroll.isHidden = !hasResults
        resultDivider.isHidden = !hasResults
        resultFade.isHidden = !hasResults
        routeLabel.attributedStringValue = summary()
        routeLabel.toolTip = session.failure
        routeLabel.setAccessibilityLabel(session.failure.map { "\(session.summaryLine). \($0)" } ?? session.summaryLine)
        keyHintsView.hints = hints
        let asks = enterAsks
        let retry = session.canRetry
        copyButton.isHidden = session.copyText == nil && !asks && !retry
        copyButton.isEnabled = enterCopies || asks || retry
        copyButton.symbolName = if retry { "arrow.clockwise" } else if asks { "sparkles" } else { "doc.on.doc" }
        let actionLabel = if retry { "Retry" } else if asks { "Ask for guesses" } else { "Copy and close" }
        copyButton.setAccessibilityLabel(actionLabel)
        copyButton.toolTip = if retry { "Retry with the current cue and anchors" }
            else if asks { "Ask for guesses from the current words" } else { "Copy and close" }
        copyButton.needsDisplay = true
        if session.isRequesting {
            if workingIndicator == nil {
                let indicator = OmniPadWorkingIndicator(frame: .zero)
                indicator.setAccessibilityIdentifier("omni.tip.working")
                view.addSubview(indicator)
                workingIndicator = indicator
            }
        } else {
            workingIndicator?.stop()
            workingIndicator?.removeFromSuperview()
            workingIndicator = nil
        }
        layoutControls()
    }

    public func textDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === editor else { return }
        session.inputChanged(editor.string)
    }

    /// `● ` when the last volley failed (reason on hover), the selected term
    /// in bold, then `· 18 guesses`, `· ↓ more` or `· picked before`.
    public func summary() -> NSAttributedString {
        if let warning = session.warning {
            return NSAttributedString(string: warning, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: OmniFrostedStyle.warning])
        }
        let text = NSMutableAttributedString()
        if session.failure != nil {
            text.append(NSAttributedString(string: "● ", attributes: [
                .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.systemRed, .baselineOffset: 1.5]))
        }
        if let term = session.summaryTerm {
            text.append(NSAttributedString(string: term, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.9)]))
        }
        let detail = session.summaryDetail
        if !detail.isEmpty {
            text.append(NSAttributedString(string: (session.summaryTerm == nil ? "" : " · ") + detail, attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: OmniFrostedStyle.secondaryInk]))
        }
        return text
    }

    private func rebuildChips() {
        guard anchorChips.map(\.value) != session.anchors else { return }
        anchorChips.forEach { $0.removeFromSuperview() }
        anchorChips = session.anchors.enumerated().map { index, anchor in
            let chip = OmniLabelledChip(prefix: "Near", value: anchor)
            chip.removeLabel = "Remove anchor"
            chip.onRemove = { [weak self] in
                guard let self else { return }
                _ = self.session.removeAnchor(at: index)
                self.focusInput()
            }
            chip.setAccessibilityIdentifier("omni.tip.anchor.\(index)")
            chipStrip.addSubview(chip)
            return chip
        }
    }

    /// Chips flow left to right and wrap; a chip is never cut.
    private func layoutChips(width: CGFloat) -> CGFloat {
        guard !anchorChips.isEmpty else { return 0 }
        var x: CGFloat = 0
        var y: CGFloat = 0
        for chip in anchorChips {
            let chipWidth = min(chip.fittingWidth, width)
            if x > 0, x + chipWidth > width {
                x = 0
                y += OmniLabelledChip.height + 6
            }
            chip.frame = NSRect(x: x, y: y, width: chipWidth, height: OmniLabelledChip.height)
            x += chipWidth + 6
        }
        return y + OmniLabelledChip.height
    }

    private func layoutControls() {
        guard isViewLoaded, !layoutInProgress else { return }
        layoutInProgress = true
        defer { layoutInProgress = false }
        let width = view.bounds.width
        let contentWidth = max(1, width - 20)
        let cellsWidth = Double(contentWidth - OmniTipMetrics.labelWidth - OmniTipMetrics.labelGap)
        if abs(session.cellsWidth - cellsWidth) > 0.5 {
            session.cellsWidth = cellsWidth
            gridView.display(session: session)
        }
        let gridHeight = gridView.arrange(width: contentWidth)
        let hasResults = !session.cells.isEmpty
        let bodyHeight = hasResults ? gridHeight + 22 : 0
        resultBody.frame = NSRect(x: 0, y: 0, width: contentWidth, height: bodyHeight)
        gridView.frame = NSRect(x: 0, y: 10, width: contentWidth, height: gridHeight)

        let chipsHeight = layoutChips(width: max(1, width - 32))
        let chipStripHeight: CGFloat = chipsHeight == 0 ? 0 : chipsHeight + 12
        editor.frame = NSRect(x: 0, y: 0, width: max(1, width - 36), height: 25)
        OmniToolPillLayout.reserveFirstLine(beside: editor, pill: toolPill, fieldWidth: editor.frame.width)
        editor.textContainer?.containerSize = NSSize(width: editor.frame.width, height: .greatestFiniteMagnitude)
        if let container = editor.textContainer { editor.layoutManager?.ensureLayout(for: container) }
        let textHeight = editor.textContainer.map { editor.layoutManager?.usedRect(for: $0).height ?? 25 } ?? 25
        let fieldHeight = min(96, max(25, ceil(textHeight + 2)))
        let inputHeight = fieldHeight + 27
        let narrow = routeLabel.intrinsicContentSize.width + keyHintsView.fittingWidth + 90 > width
        let footerHeight: CGFloat = narrow ? 70 : 54
        let resultBudget = max(0, maximumHeight - chipStripHeight - inputHeight - footerHeight)
        let resultHeight = min(Self.maximumResultHeight, resultBudget, bodyHeight)
        let height = chipStripHeight + inputHeight + resultHeight + footerHeight
        if abs(view.bounds.height - height) > 0.5 {
            view.setFrameSize(NSSize(width: width, height: height))
            onSizeChanged?(view.frame.size)
        }
        chipStrip.frame = NSRect(x: 16, y: height - chipStripHeight, width: max(1, width - 32), height: max(0, chipStripHeight - 12))
        chipStrip.isHidden = chipStripHeight == 0
        inputScroll.frame = NSRect(x: 18, y: height - chipStripHeight - 14 - fieldHeight, width: width - 36, height: fieldHeight)
        editor.frame = NSRect(x: 0, y: 0, width: inputScroll.frame.width, height: max(fieldHeight, textHeight))
        OmniToolPillLayout.place(toolPill, beside: editor, in: inputScroll.frame)
        resultDivider.frame = NSRect(x: 0, y: height - chipStripHeight - inputHeight, width: width, height: OmniFrostedStyle.hairlineWidth)
        resultScroll.frame = NSRect(x: 10, y: footerHeight, width: contentWidth, height: resultHeight)
        resultFade.frame = NSRect(x: 10, y: footerHeight, width: contentWidth, height: 24)
        footerDivider.frame = NSRect(x: 0, y: footerHeight, width: width, height: OmniFrostedStyle.hairlineWidth)
        copyButton.frame = NSRect(x: width - 44, y: 11, width: 32, height: 32)
        let hintWidth = min(keyHintsView.fittingWidth, max(1, width - 76))
        keyHintsView.frame = NSRect(x: copyButton.frame.minX - 12 - hintWidth, y: 12, width: hintWidth, height: 30)
        let routeY: CGFloat = narrow ? 51 : 19
        let routeX: CGFloat = workingIndicator == nil ? 18 : 42
        routeLabel.frame = NSRect(x: routeX, y: routeY,
            width: max(1, (narrow ? width - 18 : keyHintsView.frame.minX - 12) - routeX), height: 18)
        workingIndicator?.frame = NSRect(x: 16, y: routeY, width: 24, height: 18)
        scrollSelectionIntoView(resultHeight: resultHeight)
        updateFade()
    }

    private func scrollSelectionIntoView(resultHeight: CGFloat) {
        defer {
            lastScrolledIndex = session.selectedIndex
            lastScrolledCells = session.cells.count
        }
        guard resultHeight > 0, let index = session.selectedIndex, gridView.cellViews.indices.contains(index),
              index != lastScrolledIndex || session.cells.count != lastScrolledCells else { return }
        let frame = gridView.convert(gridView.cellViews[index].frame, to: resultBody)
        if index == 0 {
            resultScroll.contentView.scroll(to: .zero)
            resultScroll.reflectScrolledClipView(resultScroll.contentView)
        } else {
            resultBody.scrollToVisible(frame.insetBy(dx: 0, dy: -12))
        }
    }

    @objc private func resultScrolled(_ notification: Notification) { updateFade() }

    private func updateFade() {
        resultFade.isHidden = session.cells.isEmpty || resultBody.frame.height <= resultScroll.contentView.bounds.maxY + 13
    }
}

/// The disposable panel shared with the other ephemeral tools. ⇥ parks the
/// session while the Concept lens holds the panel; `esc` there resumes it.
@MainActor
public final class OmniTipWindowController {
    public let session: OmniTipSession
    public let viewController: OmniTipViewController
    public private(set) var panel: NSPanel?
    public private(set) var isParked = false
    public var onCloseRequested: (() -> Void)?
    public var onFocusLost: (() -> Void)?
    /// Writes plain text to the pasteboard; the host injects it.
    public var onCopy: ((String) -> Void)?
    /// False while a selection edit still owns the clipboard: ↩ then keeps
    /// Tip open for a retry. Tests replace it; the app reads the pasteboard.
    var canCopyResult: @MainActor () -> Bool = { OmniPlainPasteboard.canCopyResult }
    /// ⇥ on a selection: the term and the cue as typed.
    public var onLensRequested: ((_ term: String, _ cue: String) -> Void)?
    private let presentsInterface: Bool
    private var anchorFrame: NSRect?

    public var isVisible: Bool {
        guard !isParked else { return false }
        return presentsInterface ? panel?.isVisible == true : session.isOpen
    }

    public init(session: OmniTipSession, presentsInterface: Bool = true) {
        self.session = session
        viewController = OmniTipViewController(session: session)
        self.presentsInterface = presentsInterface
        session.onChange = { [weak viewController] in viewController?.render() }
        viewController.onCloseRequested = { [weak self] in self?.requestClose() }
        viewController.onCopyRequested = { [weak self] in self?.copyCurrentSelection() }
        viewController.onLensRequested = { [weak self] in self?.requestLens() }
        viewController.onSizeChanged = { [weak self] size in self?.resize(to: size) }
    }

    public func show(input: String = "", reusing reusedPanel: NSPanel? = nil) {
        isParked = false
        session.open(input: input)
        viewController.loadViewIfNeeded()
        viewController.clearUndoHistory()
        attach(to: reusedPanel)
    }

    /// The lens takes the panel; the session keeps its cue, anchors,
    /// volleys, dimming and selection.
    public func park() -> NSPanel? {
        session.park()
        isParked = true
        return relinquishPanelForReplacement()
    }

    /// Back from the lens: the same session in the same panel, no request
    /// for what is already on screen.
    public func resume(reusing reusedPanel: NSPanel?) {
        isParked = false
        viewController.loadViewIfNeeded()
        attach(to: reusedPanel)
        session.resume()
    }

    private func attach(to reusedPanel: NSPanel?) {
        anchorFrame = reusedPanel?.frame
        let visibleFrame = reusedPanel?.screen?.visibleFrame ?? Self.targetVisibleFrame()
        let top = anchorFrame?.maxY ?? visibleFrame.maxY - visibleFrame.height * OmniPadPlacement.topFraction
        viewController.maximumHeight = max(160, top - visibleFrame.minY - 12)
        let width = min(OmniPadPlacement.width, max(1, visibleFrame.width - 24))
        viewController.view.setFrameSize(NSSize(width: width, height: viewController.view.frame.height))
        viewController.render()
        let size = viewController.view.frame.size
        let created = (reusedPanel as? OmniEphemeralPanel) ?? (panel as? OmniEphemeralPanel)
            ?? OmniEphemeralPanel(contentRect: OmniPadPlacement.frame(size: size, visibleFrame: visibleFrame),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
        created.level = .floating
        created.hasShadow = true
        created.isOpaque = false
        created.backgroundColor = .clear
        created.collectionBehavior = [.moveToActiveSpace, .transient]
        created.hidesOnDeactivate = false
        created.isReleasedWhenClosed = false
        created.contentViewController = viewController
        created.initialFirstResponder = viewController.editor
        created.setAccessibilityIdentifier("omni.tip.panel")
        created.onCloseRequested = { [weak self] in self?.requestClose() }
        created.onFocusLost = { [weak self] in self?.requestFocusLoss() }
        created.onCopyRequested = nil
        created.onCopyAllRequested = nil
        created.onCopySelectedRequested = nil
        created.onSubmitRequested = { [weak self] in self?.viewController.submitOrCopy() }
        created.onMoveExpressSelection = { [weak self] offset in
            // The shared panel passes no repeat flag; read it from the key event.
            let repeated = NSApplication.shared.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
            return self?.session.moveSelection(columns: 0, rows: offset, repeated: repeated) ?? false
        }
        panel = created
        if anchorFrame == nil { anchorFrame = OmniPadPlacement.frame(size: size, visibleFrame: visibleFrame) }
        resize(to: size)
        guard presentsInterface else { return }
        created.makeKeyAndOrderFront(nil)
        viewController.focusInput()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    public func relinquishPanelForReplacement() -> NSPanel? {
        let previous = panel
        if let previous = previous as? OmniEphemeralPanel {
            previous.onCloseRequested = nil
            previous.onFocusLost = nil
            previous.onCopyRequested = nil
            previous.onCopySelectedRequested = nil
            previous.onSubmitRequested = nil
            previous.onMoveExpressSelection = nil
        }
        panel = nil
        return previous
    }

    public func dismiss() {
        isParked = false
        session.close()
        viewController.clearUndoHistory()
        panel?.orderOut(nil)
    }

    /// ↩: the selected term as plain text, the pick stored, the tool closed.
    public func copyCurrentSelection() {
        guard !isParked, canCopyResult() else { return }
        guard let text = session.copyText, let onCopy else { return }
        onCopy(text)
        session.noteCopied()
        requestClose()
    }

    /// ⇥: the Concept lens on the selected term, in this panel. Nothing
    /// happens while the lens is unavailable; Tip stays as it is.
    public func requestLens() {
        guard !isParked, session.isOpen, viewController.isLensAvailable(),
              let term = session.selectedCell?.term else { return }
        onLensRequested?(term, session.cue)
    }

    private func resize(to size: NSSize) {
        guard let panel, let anchorFrame else { return }
        panel.setFrame(NSRect(x: anchorFrame.midX - size.width / 2, y: anchorFrame.maxY - size.height,
                              width: size.width, height: size.height), display: true, animate: false)
    }

    private func requestClose() {
        if let onCloseRequested { onCloseRequested() } else { dismiss() }
    }

    private func requestFocusLoss() {
        guard session.isOpen, !isParked else { return }
        if let onFocusLost { onFocusLost() } else { dismiss() }
    }

    private static func targetVisibleFrame() -> NSRect {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
