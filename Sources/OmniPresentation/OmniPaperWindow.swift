import AppKit
import OmniCore

/// The field: ↑↓ move the selection, ⇥ steps the form (O51), ⌘O opens the
/// DOI. ⌘⌫ and ⌘Z belong to Paper only while a copied row is selected or a
/// removal can be undone; otherwise they keep their text-editing meaning.
@MainActor
public final class OmniPaperInputView: OmniEphemeralTextView {
    public var onMoveSelection: ((Int) -> Void)?
    public var onNextForm: (() -> Void)?
    public var onOpen: (() -> Void)?
    public var onRemove: (() -> Void)?
    public var onUndoRemove: (() -> Void)?

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleCommandKey(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        guard !hasMarkedText() else { super.keyDown(with: event); return }
        if handleCommandKey(event) { return }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
        if modifiers.isEmpty, event.keyCode == 125 || event.keyCode == 126 {
            onMoveSelection?(event.keyCode == 125 ? 1 : -1)
            return
        }
        if modifiers.isEmpty, event.keyCode == 48 {
            onNextForm?()
            return
        }
        super.keyDown(with: event)
    }

    public override func insertTab(_ sender: Any?) { onNextForm?() }

    private func handleCommandKey(_ event: NSEvent) -> Bool {
        guard !hasMarkedText(), event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return false }
        if event.charactersIgnoringModifiers?.lowercased() == "o" { onOpen?(); return true }
        if event.keyCode == 51, let onRemove { onRemove(); return true }
        if event.charactersIgnoringModifiers?.lowercased() == "z", let onUndoRemove { onUndoRemove(); return true }
        return false
    }
}

@MainActor
public final class OmniPaperViewController: NSViewController, NSTextViewDelegate {
    public static let preferredSize = NSSize(width: OmniPadPlacement.width, height: 300)
    public let editor = OmniPaperInputView()
    public let toolPill = OmniToolPillView(title: "Paper")
    public let routeLabel = NSTextField(labelWithString: "")
    public let keyHintsView = OmniKeyHintsView()
    public let copyButton = OmniPadRunButton()
    public let session: OmniPaperSession
    public var onCloseRequested: (() -> Void)?
    public var onCopyRequested: (() -> Void)?
    public var onOpenRequested: (() -> Void)?
    public var onSizeChanged: ((NSSize) -> Void)?
    public var maximumHeight: CGFloat = 640

    private let inputScroll = NSScrollView()
    private let resultScroll = NSScrollView()
    private let resultBody = OmniPaperFlippedView()
    private let resultDivider = OmniPaperHairline()
    private let footerDivider = OmniPaperHairline()
    private let resultFade = OmniPadResultFade()
    private var rowViews: [OmniPaperRowView] = []
    private var suggestionView: OmniPaperSuggestionView?
    private var suggestionDivider: OmniPaperHairline?
    private var workingIndicator: OmniPadWorkingIndicator?
    private var layoutInProgress = false

    public init(session: OmniPaperSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func loadView() {
        let root = OmniFrostedSurface(frame: NSRect(origin: .zero, size: Self.preferredSize))
        root.autoresizingMask = [.width, .height]
        root.setAccessibilityIdentifier("omni.paper")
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
        editor.placeholderString = "Author year, title words, or a DOI"
        editor.delegate = self
        editor.onEscape = { [weak self] in self?.onCloseRequested?() }
        editor.onSubmit = { [weak self] in self?.onCopyRequested?() }
        editor.onMoveSelection = { [weak self] delta in self?.session.moveSelection(by: delta) }
        editor.onNextForm = { [weak self] in self?.session.cycleForm() }
        editor.onOpen = { [weak self] in self?.onOpenRequested?() }
        editor.setAccessibilityIdentifier("omni.paper.input")
        inputScroll.drawsBackground = false
        inputScroll.hasVerticalScroller = false
        inputScroll.borderType = .noBorder
        inputScroll.documentView = editor

        resultScroll.drawsBackground = false
        resultScroll.hasVerticalScroller = true
        resultScroll.scrollerStyle = .overlay
        resultScroll.borderType = .noBorder
        resultScroll.documentView = resultBody
        resultScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(resultScrolled(_:)),
            name: NSView.boundsDidChangeNotification, object: resultScroll.contentView)
        resultScroll.setAccessibilityIdentifier("omni.paper.results")

        routeLabel.font = .systemFont(ofSize: 13)
        routeLabel.lineBreakMode = .byTruncatingTail
        routeLabel.setAccessibilityIdentifier("omni.paper.route")
        copyButton.symbolName = "doc.on.doc"
        copyButton.setAccessibilityLabel("Copy and close")
        copyButton.toolTip = "Copy and close"
        copyButton.setAccessibilityIdentifier("omni.paper.copy")
        copyButton.onPress = { [weak self] in self?.onCopyRequested?() }
        for child in [inputScroll, toolPill, resultDivider, resultScroll, resultFade,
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

    public func render() {
        guard isViewLoaded else { return }
        if editor.string != session.input { editor.string = session.input }
        tintField()
        editor.onRemove = session.canRemoveSelected ? { [weak self] in _ = self?.session.removeSelected() } : nil
        editor.onUndoRemove = session.canUndoRemove ? { [weak self] in _ = self?.session.undoRemove() } : nil
        rebuildRows()
        routeLabel.attributedStringValue = summary()
        routeLabel.toolTip = session.copiedOnly ? session.failureReason : nil
        let form = session.form
        var hints: [OmniPadKeyHint] = [.init("⇥", form.next.title)]
        if session.selectedDOIURL != nil { hints.append(.init("⌘O", "Open")) }
        hints.append(.init("↩", "Copy and close"))
        keyHintsView.hints = hints
        copyButton.isEnabled = session.copyText != nil
        copyButton.needsDisplay = true
        if session.isSearching {
            if workingIndicator == nil {
                let indicator = OmniPadWorkingIndicator(frame: .zero)
                indicator.setAccessibilityIdentifier("omni.paper.working")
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

    /// The field shows its parse: the year and an identifier in the mode tint.
    private func tintField() {
        guard !editor.hasMarkedText(), let storage = editor.textStorage else { return }
        let length = (storage.string as NSString).length
        guard length > 0 else { return }
        let full = NSRange(location: 0, length: length)
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: OmniFrostedStyle.ink, range: full)
        for range in session.query.tintRanges where NSMaxRange(range) <= length {
            storage.addAttribute(.foregroundColor, value: OmniFrostedStyle.mode, range: range)
        }
        storage.endEditing()
    }

    /// `**Citation + DOI** · 132 papers`, the failure mark when the registries failed.
    private func summary() -> NSAttributedString {
        let text = NSMutableAttributedString()
        if let notice = session.warning {
            let undo = session.canUndoRemove ? "   ⌘Z" : ""
            return NSAttributedString(string: notice + undo, attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: OmniFrostedStyle.warning])
        }
        if session.copiedOnly {
            text.append(NSAttributedString(string: "● ", attributes: [
                .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.systemRed,
                .baselineOffset: 1.5]))
        }
        text.append(NSAttributedString(string: session.form.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.9)]))
        text.append(NSAttributedString(string: " · " + session.summaryDetail, attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: OmniFrostedStyle.secondaryInk]))
        return text
    }

    private func rebuildRows() {
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = []
        suggestionView?.removeFromSuperview()
        suggestionView = nil
        suggestionDivider?.removeFromSuperview()
        suggestionDivider = nil
        if let suggested = session.outcome?.suggestedSearch {
            let header = OmniPaperSuggestionView(search: suggested)
            header.setAccessibilityIdentifier("omni.paper.suggested")
            resultBody.addSubview(header)
            suggestionView = header
            let divider = OmniPaperHairline()
            divider.setAccessibilityIdentifier("omni.paper.suggested-divider")
            resultBody.addSubview(divider)
            suggestionDivider = divider
        }
        for (index, row) in session.rows.enumerated() {
            let selected = index == session.selectedIndex
            let rowView = OmniPaperRowView(row: row, selected: selected, form: session.form)
            rowView.setAccessibilityIdentifier("omni.paper.row.\(index)")
            rowView.onSelect = { [weak self] in self?.session.select(index) }
            resultBody.addSubview(rowView)
            rowViews.append(rowView)
        }
    }

    private func layoutControls() {
        guard isViewLoaded, !layoutInProgress else { return }
        layoutInProgress = true
        defer { layoutInProgress = false }
        let width = view.bounds.width
        let contentWidth = max(1, width - 20)
        let topInset: CGFloat = rowViews.isEmpty && suggestionView == nil ? 0 : 10
        let bottomInset: CGFloat = rowViews.isEmpty && suggestionView == nil ? 0 : 12
        var cursor = topInset
        if let suggestionView, let suggestionDivider {
            suggestionView.frame = NSRect(x: 0, y: cursor, width: contentWidth, height: 28)
            suggestionView.layoutContent()
            cursor += 28
            suggestionDivider.frame = NSRect(x: -10, y: cursor, width: contentWidth + 20, height: OmniFrostedStyle.hairlineWidth)
            cursor += 10
        }
        for row in rowViews {
            let height = row.fittingHeight(width: contentWidth)
            row.frame = NSRect(x: 0, y: cursor, width: contentWidth, height: height)
            row.layoutContent()
            cursor += height + 2
        }
        let bodyHeight = cursor + bottomInset
        resultBody.frame = NSRect(x: 0, y: 0, width: contentWidth, height: bodyHeight)

        editor.frame = NSRect(x: 0, y: 0, width: max(1, width - 36), height: 25)
        OmniToolPillLayout.reserveFirstLine(beside: editor, pill: toolPill, fieldWidth: editor.frame.width)
        editor.textContainer?.containerSize = NSSize(width: editor.frame.width, height: .greatestFiniteMagnitude)
        if let container = editor.textContainer { editor.layoutManager?.ensureLayout(for: container) }
        let textHeight = editor.textContainer.map { editor.layoutManager?.usedRect(for: $0).height ?? 25 } ?? 25
        let fieldHeight = min(96, max(25, ceil(textHeight + 2)))
        let inputHeight = fieldHeight + 27
        let narrow = routeLabel.intrinsicContentSize.width + keyHintsView.fittingWidth + 90 > width
        let footerHeight: CGFloat = narrow ? 70 : 54
        let resultBudget = max(0, maximumHeight - inputHeight - footerHeight)
        let resultHeight = min(400, resultBudget, bodyHeight)
        let height = inputHeight + resultHeight + footerHeight
        if abs(view.bounds.height - height) > 0.5 {
            view.setFrameSize(NSSize(width: width, height: height))
            onSizeChanged?(view.frame.size)
        }
        inputScroll.frame = NSRect(x: 18, y: height - 14 - fieldHeight, width: width - 36, height: fieldHeight)
        editor.frame = NSRect(x: 0, y: 0, width: inputScroll.frame.width, height: max(fieldHeight, textHeight))
        OmniToolPillLayout.place(toolPill, beside: editor, in: inputScroll.frame)
        resultDivider.isHidden = resultHeight == 0
        resultDivider.frame = NSRect(x: 0, y: height - inputHeight, width: width, height: OmniFrostedStyle.hairlineWidth)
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
        if let selectedIndex = session.selectedIndex, rowViews.indices.contains(selectedIndex), resultHeight > 0 {
            resultScroll.contentView.scrollToVisible(rowViews[selectedIndex].frame)
        }
        updateFade()
    }

    @objc private func resultScrolled(_ notification: Notification) { updateFade() }

    private func updateFade() {
        resultFade.isHidden = resultBody.frame.height <= resultScroll.contentView.bounds.maxY + 13
    }
}

@MainActor private final class OmniPaperFlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor private final class OmniPaperHairline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        OmniFrostedStyle.controlLine.setFill()
        bounds.fill()
    }
}

/// A model-suggested query above the registry results.
@MainActor private final class OmniPaperSuggestionView: NSView {
    override var isFlipped: Bool { true }
    let category = NSTextField(labelWithString: "SEARCH")
    let query = NSTextField(labelWithString: "")
    let source = NSTextField(labelWithString: "Model suggestion")

    init(search: String) {
        super.init(frame: .zero)
        category.font = .systemFont(ofSize: 10.5, weight: .semibold)
        category.textColor = OmniFrostedStyle.secondaryInk.withAlphaComponent(0.72)
        let parsed = PaperQuery.parse(search)
        let text = NSMutableAttributedString(string: search, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5), .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.85)])
        for range in parsed.tintRanges where NSMaxRange(range) <= text.length {
            text.addAttribute(.foregroundColor, value: OmniFrostedStyle.mode, range: range)
        }
        query.attributedStringValue = text
        query.lineBreakMode = .byTruncatingTail
        source.font = .systemFont(ofSize: 12)
        source.textColor = OmniFrostedStyle.secondaryInk.withAlphaComponent(0.7)
        source.alignment = .right
        for child in [category, query, source] { addSubview(child) }
        setAccessibilityElement(true)
        setAccessibilityLabel("Model-suggested search: \(search).")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func layoutContent() {
        category.frame = NSRect(x: 8, y: 6, width: 62, height: 16)
        source.frame = NSRect(x: bounds.width - 148, y: 5, width: 140, height: 17)
        query.frame = NSRect(x: 82, y: 4, width: max(1, source.frame.minX - 90), height: 19)
    }
}

/// One paper. Selected: the citation typeset in full at 14 pt, the DOI in
/// mono, the meta line; the part Enter copies carries the selected-text tint.
/// Collapsed: kind · title · initials bylines with the matched names lit ·
/// container · `cited N`.
@MainActor final class OmniPaperRowView: NSView {
    override var isFlipped: Bool { true }
    static let textX: CGFloat = 82
    let row: OmniPaperRow
    let selected: Bool
    let form: PaperForm
    let category = NSTextField(labelWithString: "")
    let cited = NSTextField(labelWithString: "")
    let primary = NSTextField(wrappingLabelWithString: "")
    let secondary = NSTextField(wrappingLabelWithString: "")
    let meta = NSTextField(labelWithString: "")
    private var metaIndicator: OmniPadWorkingIndicator?
    /// BibTeX runs under the `cited` column: its first line is short.
    private var isBibtex = false
    var onSelect: (() -> Void)?

    init(row: OmniPaperRow, selected: Bool, form: PaperForm) {
        self.row = row
        self.selected = selected
        self.form = form
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = selected ? OmniFrostedStyle.selectedFill.cgColor : NSColor.clear.cgColor
        category.stringValue = row.record.kind.title.uppercased()
        category.font = .systemFont(ofSize: 10.5, weight: .semibold)
        category.textColor = OmniFrostedStyle.secondaryInk.withAlphaComponent(0.72)
        cited.stringValue = row.record.citedBy.map { "cited \($0.formatted(.number.grouping(.automatic)))" } ?? ""
        cited.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        cited.textColor = OmniFrostedStyle.secondaryInk.withAlphaComponent(0.7)
        cited.alignment = .right
        for label in [primary, secondary] {
            label.isSelectable = false
            label.maximumNumberOfLines = 0
            label.cell?.wraps = true
        }
        if selected {
            configureTypeset()
        } else {
            configureCollapsed()
        }
        for child in [category, primary, secondary, meta, cited] as [NSView] { addSubview(child) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(row.record.kind.title), \(row.record.title), \(row.record.authors.map(\.fullName).joined(separator: ", "))")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func mouseDown(with event: NSEvent) { onSelect?() }

    static var copyMark: NSColor { NSColor.selectedTextBackgroundColor }

    private func configureTypeset() {
        let parts = PaperCitation.parts(for: row.record, form: form)
        if let bibtex = parts.first(where: { $0.role == .bibtex }) {
            let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
            let marked = NSMutableAttributedString(attributedString: Self.marked(bibtex.text, copied: bibtex.copied,
                font: font, lineHeight: 1.55))
            // A field too long for the row wraps under its opening brace, as the author list does.
            let fieldLine = bibtex.text.split(separator: "\n").dropFirst().first ?? ""
            let brace = fieldLine.firstIndex(of: "{").map { fieldLine.distance(from: fieldLine.startIndex, to: $0) + 1 } ?? 0
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = 1.55
            paragraph.headIndent = CGFloat(brace) * ("M" as NSString).size(withAttributes: [.font: font]).width
            marked.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: marked.length))
            primary.attributedStringValue = marked
            primary.lineBreakMode = .byWordWrapping
            secondary.isHidden = true
            isBibtex = true
        } else {
            if let citation = parts.first(where: { $0.role == .citation }) {
                primary.attributedStringValue = Self.marked(citation.text, copied: citation.copied,
                    font: .systemFont(ofSize: 14), lineHeight: 1.5)
            }
            if let doi = parts.first(where: { $0.role == .doi }) {
                secondary.attributedStringValue = Self.marked(doi.text, copied: doi.copied,
                    font: .monospacedSystemFont(ofSize: 12.5, weight: .regular), lineHeight: 1.5)
            } else {
                secondary.attributedStringValue = NSAttributedString(string: "No DOI for this paper", attributes: [
                    .font: NSFont.systemFont(ofSize: 12), .foregroundColor: OmniFrostedStyle.secondaryInk])
            }
        }
        primary.setAccessibilityIdentifier("omni.paper.citation")
        secondary.setAccessibilityIdentifier("omni.paper.doi")
        meta.font = .systemFont(ofSize: 12)
        meta.textColor = OmniFrostedStyle.secondaryInk
        meta.stringValue = Self.metaText(row.meta)
        meta.setAccessibilityIdentifier("omni.paper.meta")
        if row.meta == .checkingCrossref {
            let indicator = OmniPadWorkingIndicator(frame: .zero)
            addSubview(indicator)
            metaIndicator = indicator
        }
    }

    private func configureCollapsed() {
        primary.attributedStringValue = NSAttributedString(string: row.record.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13.5), .foregroundColor: OmniFrostedStyle.ink])
        primary.maximumNumberOfLines = 1
        primary.lineBreakMode = .byTruncatingTail
        primary.cell?.wraps = false
        secondary.attributedStringValue = Self.byline(row)
        secondary.maximumNumberOfLines = 1
        secondary.lineBreakMode = .byTruncatingTail
        secondary.cell?.wraps = false
        meta.isHidden = true
    }

    static func metaText(_ meta: OmniPaperMeta) -> String {
        switch meta {
        case .copied(let date): "Copied " + date.formatted(.dateTime.day().month(.abbreviated))
        case .checkingCrossref: "Checking Crossref"
        case .crossref: "Details from Crossref"
        case .openAlexOnly: "Details from OpenAlex · not in Crossref"
        case .openAlex: "Details from OpenAlex"
        }
    }

    /// The marked part carries the selected-text tint, run by run, as selected text does.
    static func marked(_ text: String, copied: Bool, font: NSFont, lineHeight: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeight
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: OmniFrostedStyle.ink, .paragraphStyle: paragraph]
        if copied { attributes[.backgroundColor] = copyMark }
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// `W. S. Cleveland, S. J. Devlin · Journal of the American Statistical Association`, matched names lit.
    static func byline(_ row: OmniPaperRow) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let quiet: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: OmniFrostedStyle.secondaryInk]
        let lit: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: OmniFrostedStyle.ink.withAlphaComponent(0.92)]
        let authors = row.record.authors
        let shown = authors.prefix(PaperCitation.authorCap)
        for (index, author) in shown.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: ", ", attributes: quiet)) }
            text.append(NSAttributedString(string: author.initialsName, attributes: row.matchedAuthors.contains(index) ? lit : quiet))
        }
        if authors.count > shown.count { text.append(NSAttributedString(string: " et al.", attributes: quiet)) }
        if let container = row.record.container {
            text.append(NSAttributedString(string: (text.length > 0 ? " · " : "") + container, attributes: quiet))
        }
        return text
    }

    func fittingHeight(width: CGFloat) -> CGFloat {
        guard selected else { return 50 }
        let textWidth = max(1, width - Self.textX - citedWidth - 20)
        var height: CGFloat = 9
        height += Self.height(of: primary, width: isBibtex ? max(1, width - Self.textX - 10) : textWidth)
        if !secondary.isHidden { height += 8 + Self.height(of: secondary, width: textWidth) }
        height += 8 + 16 + 10
        return ceil(height)
    }

    private var citedWidth: CGFloat { cited.stringValue.isEmpty ? 0 : ceil(cited.intrinsicContentSize.width) + 4 }

    private static func height(of label: NSTextField, width: CGFloat) -> CGFloat {
        guard let cell = label.cell else { return 18 }
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height)
    }

    func layoutContent() {
        let x = Self.textX
        let citedW = citedWidth
        category.frame = NSRect(x: 8, y: selected ? 12 : 10, width: 66, height: 16)
        cited.frame = NSRect(x: bounds.width - citedW - 10, y: selected ? 11 : 9, width: citedW, height: 16)
        let textWidth = max(1, bounds.width - x - citedW - 20)
        if selected {
            var y: CGFloat = 9
            let primaryWidth = isBibtex ? max(1, bounds.width - x - 10) : textWidth
            let primaryHeight = Self.height(of: primary, width: primaryWidth)
            primary.frame = NSRect(x: x, y: y, width: primaryWidth, height: primaryHeight)
            y += primaryHeight
            if !secondary.isHidden {
                y += 8
                let secondaryHeight = Self.height(of: secondary, width: textWidth)
                secondary.frame = NSRect(x: x, y: y, width: textWidth, height: secondaryHeight)
                y += secondaryHeight
            }
            y += 8
            if let metaIndicator {
                metaIndicator.frame = NSRect(x: x - 2, y: y, width: 24, height: 16)
                meta.frame = NSRect(x: x + 22, y: y, width: textWidth - 22, height: 16)
            } else {
                meta.frame = NSRect(x: x, y: y, width: textWidth, height: 16)
            }
        } else {
            primary.frame = NSRect(x: x, y: 7, width: textWidth, height: 18)
            secondary.frame = NSRect(x: x, y: 27, width: textWidth, height: 16)
        }
    }
}

/// Uses the same disposable panel as the other ephemeral tools.
@MainActor
public final class OmniPaperWindowController {
    public let session: OmniPaperSession
    public let viewController: OmniPaperViewController
    public private(set) var panel: NSPanel?
    public var onCloseRequested: (() -> Void)?
    public var onFocusLost: (() -> Void)?
    /// Writes plain text to the pasteboard (O52: no RTF).
    public var onCopy: ((String) -> Void)?
    public var onOpenURL: ((URL) -> Void)?
    private let presentsInterface: Bool
    private var anchorFrame: NSRect?

    public var isVisible: Bool { presentsInterface ? panel?.isVisible == true : session.isOpen }

    public init(session: OmniPaperSession, presentsInterface: Bool = true) {
        self.session = session
        viewController = OmniPaperViewController(session: session)
        self.presentsInterface = presentsInterface
        session.onChange = { [weak viewController] in viewController?.render() }
        viewController.onCloseRequested = { [weak self] in self?.requestClose() }
        viewController.onCopyRequested = { [weak self] in self?.copyCurrentSelection() }
        viewController.onOpenRequested = { [weak self] in self?.openCurrentSelection() }
        viewController.onSizeChanged = { [weak self] size in self?.resize(to: size) }
    }

    public func show(input: String = "", reusing reusedPanel: NSPanel? = nil) {
        anchorFrame = reusedPanel?.frame
        session.open(input: input)
        viewController.loadViewIfNeeded()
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
        created.setAccessibilityIdentifier("omni.paper.panel")
        created.onCloseRequested = { [weak self] in self?.requestClose() }
        created.onFocusLost = { [weak self] in self?.requestFocusLoss() }
        created.onCopyRequested = { [weak self] in self?.copyCurrentSelection() }
        created.onSubmitRequested = nil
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
            previous.onSubmitRequested = nil
        }
        panel = nil
        return previous
    }

    public func dismiss() {
        session.close()
        panel?.orderOut(nil)
    }

    /// ↩: copies exactly the marked text, keeps the record, closes.
    public func copyCurrentSelection() {
        guard OmniPlainPasteboard.canCopyResult else { return }
        guard let text = session.copyText else { return }
        onCopy?(text)
        if session.noteCopied() { requestClose() }
    }

    /// ⌘O: opens the DOI link and closes. The host closes without handing
    /// focus back to the origin app, so the browser stays in front.
    public func openCurrentSelection() {
        guard let url = session.selectedDOIURL else { return }
        onOpenURL?(url)
        if session.isOpen { requestClose() }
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
        guard session.isOpen else { return }
        if let onFocusLost { onFocusLost() } else { dismiss() }
    }

    private static func targetVisibleFrame() -> NSRect {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
