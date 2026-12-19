import AppKit
import ApplicationServices
@testable import HyperOverlayRuntime
import Testing

@Suite(.serialized) @MainActor struct SelectionEditTests {
    @Test func captureCanReadOriginWhileHostOwnsFocusWithoutUsingClipboard() async throws {
        let fixture = try SelectionEditFixture()
        fixture.frontmost = ProcessInfo.processInfo.processIdentifier
        let edit = try #require(await fixture.capture())

        #expect(edit.text == "🧭 label")
        #expect(edit.links.map(\.range) == [NSRange(location: 3, length: 5)])
        #expect(fixture.clipboardLog.isEmpty)
        #expect(await !edit.replace(with: "label"))
        #expect(fixture.posts.isEmpty)
    }

    @Test func captureRefusesUntrustedEmptyOrChangedForeground() async throws {
        let fixture = try SelectionEditFixture()
        fixture.trusted = false
        #expect(await fixture.capture() == nil)

        fixture.trusted = true
        let original = fixture.selection
        fixture.selection = nil
        #expect(await fixture.capture() == nil)

        fixture.selection = original
        fixture.onCapture = { fixture.frontmost = nil }
        #expect(await fixture.capture() == nil)
        #expect(fixture.clipboardLog.isEmpty)
    }

    @Test func equalVisibleTextStillPastesOnceAndRestoresEveryItem() async throws {
        let fixture = try SelectionEditFixture()
        let previous = fixture.clipboardContents()
        let edit = try #require(await fixture.capture())

        #expect(await edit.replace(with: edit.text))
        #expect(fixture.posts == [edit.text])
        #expect(fixture.postedTypes == [.string, .rtf, .html, RecallPasteboardMarker.type,
                                        NSPasteboard.PasteboardType("org.nspasteboard.TransientType")])
        #expect(fixture.clipboardContents() == previous)
        #expect(SelectionEdit.isRestoredClipboardRevision(fixture.revision, on: fixture.boardName))
        #expect(!SelectionEdit.isRestoredClipboardRevision(fixture.revision - 1, on: fixture.boardName))
        #expect(!SelectionEdit.isRestoredClipboardRevision(fixture.revision, on: .general))
        #expect(await !edit.replace(with: edit.text))
        #expect(fixture.posts == [edit.text])
    }

    @Test func sameTextAtAnotherRangeOrInAnotherEditorDoesNotPaste() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        let original = try #require(fixture.selection)
        fixture.selection = SelectionEditSnapshot(
            window: original.window, element: original.element,
            anchor: .characters(NSRange(location: 27, length: original.text.utf16.count)),
            text: original.text, links: original.links
        )
        #expect(await !edit.replace(with: "updated"))

        fixture.selection = SelectionEditSnapshot(
            window: original.window, element: AXUIElementCreateApplication(30),
            anchor: original.anchor, text: original.text, links: original.links
        )
        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardLog.isEmpty)
    }

    @Test func changedRichLinksAndLostAvailabilityCancelBeforeWriting() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        let original = try #require(fixture.selection)
        fixture.selection = SelectionEditSnapshot(window: original.window, element: original.element,
                                                  anchor: original.anchor, text: original.text, links: [])
        #expect(await !edit.replace(with: "updated"))

        fixture.selection = original
        var current = true
        fixture.onRelease = { current = false }
        #expect(await !edit.replace(with: "updated", isCurrent: { current }))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardLog.isEmpty)
    }

    @Test func selectionChangedDuringStagingRestoresClipboardWithoutPasting() async throws {
        let fixture = try SelectionEditFixture()
        let previous = fixture.clipboardContents()
        let edit = try #require(await fixture.capture())
        fixture.onStage = { fixture.selection = nil }

        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardContents() == previous)
    }

    @Test func newerClipboardWinsBeforeStagingAndAfterDispatch() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        fixture.beforeWrite = { fixture.copyFromAnotherApp("newer before") }
        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.items.first?.string(forType: .string) == "newer before")

        fixture.beforeWrite = nil
        fixture.onWaitForPaste = { fixture.copyFromAnotherApp("newer after") }
        fixture.acknowledgeAtAttempt = nil
        #expect(await edit.replace(with: "updated"))
        #expect(fixture.posts == ["updated"])
        #expect(fixture.acknowledgementAttempts == 1)
        #expect(fixture.items.first?.string(forType: .string) == "newer after")
        #expect(!SelectionEdit.isRestoredClipboardRevision(fixture.revision, on: fixture.boardName))
    }

    @Test func dispatchedPasteKeepsPayloadUntilAcknowledgementEvenIfCancelled() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        let previous = fixture.clipboardContents()
        fixture.acknowledgeAtAttempt = 3

        let replacement = Task { await edit.replace(with: "updated") }
        fixture.onWaitForPaste = {
            #expect(SelectionEdit.replacementInProgress)
            #expect(fixture.items.first?.string(forType: .string) == "updated")
            replacement.cancel()
        }
        #expect(await replacement.value)
        #expect(!SelectionEdit.replacementInProgress)
        #expect(fixture.acknowledgementAttempts == 3)
        #expect(fixture.clipboardContents() == previous)
    }

    @Test func stagedRevisionReservesOnlyItsBoardUntilANewerCopyArrives() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        fixture.onWaitForPaste = {
            #expect(SelectionEdit.isStagingPaste(on: fixture.boardName))
            #expect(!SelectionEdit.isStagingPaste(on: .init("another-board")))
            fixture.copyFromAnotherApp("newer")
            #expect(!SelectionEdit.isStagingPaste(on: fixture.boardName))
        }
        #expect(await edit.replace(with: "selection edit"))
        #expect(fixture.items.first?.string(forType: .string) == "newer")
        #expect(!SelectionEdit.isStagingPaste(on: fixture.boardName))
    }

    @Test func unacknowledgedDispatchRestoresClipboardAfterTheDeadline() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        let previous = fixture.clipboardContents()
        fixture.acknowledgeAtAttempt = nil
        fixture.onWaitForPaste = {
            #expect(fixture.items.first?.string(forType: .string) == "updated")
        }

        #expect(await edit.replace(with: "updated"))
        #expect(fixture.acknowledgementAttempts == 4)
        #expect(fixture.acknowledgementElapsed == .seconds(2))
        #expect(fixture.clipboardContents() == previous)
    }

    @Test func snapshotRechecksRangeAndMultipleSelectionsAfterReadingText() {
        let original = NSRange(location: 12, length: 4)
        let moved = NSRange(location: 27, length: 4)
        var current = original
        var selectionCount = 1
        var onSelectedText: () -> Void = {}
        let read: SelectionEditAX.AttributeRead = { name in
            switch name {
            case kAXSelectedTextRangeAttribute: return (.success, selectionAXRange(current))
            case kAXSelectedTextRangesAttribute:
                return (.success, Array(repeating: selectionAXRange(current), count: selectionCount) as CFArray)
            case kAXSelectedTextAttribute:
                onSelectedText()
                return (.success, "same" as CFString)
            default: return (.attributeUnsupported, nil)
            }
        }

        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: { _, _ in nil }, focusMatches: { true })?.anchor
                == .characters(original))
        onSelectedText = { current = moved }
        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: { _, _ in nil }, focusMatches: { true }) == nil)

        current = original
        onSelectedText = { selectionCount = 2 }
        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: { _, _ in nil }, focusMatches: { true }) == nil)
    }

    @Test func snapshotRechecksBothMarkerEndpointsAfterReadingText() {
        var marker = selectionAXMarkers(start: 1, end: 4)
        var onSelectedText: () -> Void = {}
        let read: SelectionEditAX.AttributeRead = { name in
            name == "AXSelectedTextMarkerRange" ? (.success, marker) : (.attributeUnsupported, nil)
        }
        let parameterized: SelectionEditAX.ParameterizedRead = { name, _ in
            switch name {
            case "AXLengthForTextMarkerRange": return NSNumber(value: 4)
            case "AXStringForTextMarkerRange":
                onSelectedText()
                return "same" as CFString
            default: return nil
            }
        }

        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: parameterized, focusMatches: { true })?.anchor
                == .markers(start: Data([1]), end: Data([4])))
        onSelectedText = { marker = selectionAXMarkers(start: 1, end: 9) }
        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: parameterized, focusMatches: { true }) == nil)
        marker = selectionAXMarkers(start: 1, end: 4)
        onSelectedText = { marker = selectionAXMarkers(start: 2, end: 4) }
        #expect(SelectionEditAX.readSelection(includeLinks: false, attribute: read,
                                              parameterized: parameterized, focusMatches: { true }) == nil)
    }

    @Test func pasteAcknowledgementUsesOnlyTheExpectedCaretOrMarkerLength() {
        let anchor = SelectionEditSnapshot.Anchor.characters(NSRange(location: 12, length: 4))
        var caret = NSRange(location: 15, length: 0)
        var requested: [String] = []
        let read: SelectionEditAX.AttributeRead = { name in
            requested.append(name)
            if name == kAXSelectedTextRangeAttribute { return (.success, selectionAXRange(caret)) }
            return (.attributeUnsupported, nil)
        }
        let parameterized: SelectionEditAX.ParameterizedRead = { name, _ in
            requested.append(name)
            return nil
        }
        #expect(!SelectionEditAX.hasCollapsedAfterPaste(anchor, replacementLength: 2, attribute: read,
                                                        parameterized: parameterized))
        caret = NSRange(location: 14, length: 0)
        #expect(SelectionEditAX.hasCollapsedAfterPaste(anchor, replacementLength: 2, attribute: read,
                                                       parameterized: parameterized))
        #expect(Set(requested) == [kAXSelectedTextRangesAttribute, kAXSelectedTextRangeAttribute])
    }

    @Test func failedTemporaryWriteRestoresClipboardAndDoesNotPost() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        let previous = fixture.clipboardContents()
        fixture.failStage = true

        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardContents() == previous)
    }

    @Test func concealedClipboardIsLeftUntouched() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        fixture.items.first?.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let previous = fixture.clipboardContents()

        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardContents() == previous)
        #expect(fixture.clipboardLog == ["types"])
    }

    @Test func missingItemsAreAcceptedOnlyForKnownEmptyClipboard() async throws {
        let fixture = try SelectionEditFixture()
        let edit = try #require(await fixture.capture())
        fixture.itemsReadable = false
        let previous = fixture.clipboardContents()

        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)
        #expect(fixture.clipboardContents() == previous)

        fixture.items = []
        fixture.typesReadable = false
        #expect(await !edit.replace(with: "updated"))
        #expect(fixture.posts.isEmpty)

        fixture.typesReadable = true
        fixture.onStage = { fixture.itemsReadable = true }
        #expect(await edit.replace(with: "updated"))
        #expect(fixture.posts == ["updated"])
        #expect(fixture.items.isEmpty)
    }

    @Test(arguments: ["Bold link", " \tfirst\nsecond\r\nlast\rx  \u{00A0} 🧭 &<>\\{}\u{2029}\t  "])
    func appKitPasteStripsFormattingAndOneUndoRestoresIt(replacement: String) throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let prefix = "Before|"
        let suffix = "|After"
        let selected = "Bold link"
        let baseFont = NSFont.systemFont(ofSize: 17)
        let boldFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        let emphasized = NSFontManager.shared.convert(boldFont, toHaveTrait: .italicFontMask)
        let url = try #require(URL(string: "https://example.com"))
        let original = NSMutableAttributedString(string: prefix + selected + suffix,
                                                 attributes: [.font: baseFont, .foregroundColor: NSColor.systemTeal])
        let selection = NSRange(location: prefix.utf16.count, length: selected.utf16.count)
        original.addAttributes([.font: emphasized, .link: url, .foregroundColor: NSColor.systemRed, .underlineStyle: 1],
                               range: selection)

        let editor = SelectionPasteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        editor.allowsUndo = true
        editor.isRichText = true
        let storage = try #require(editor.textStorage)
        storage.setAttributedString(original)
        editor.setSelectedRange(selection)

        let item = try #require(SelectionEditPasteItem.make(text: replacement))
        #expect(board.writeObjects([item]))
        let undo = try #require(editor.undoManager)
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let pasted = editor.readSelection(from: board)
        undo.endUndoGrouping()

        try #require(pasted)
        try #require(editor.string.utf16.elementsEqual((prefix + replacement + suffix).utf16))
        let inserted = NSRange(location: selection.location, length: replacement.utf16.count)
        storage.enumerateAttributes(in: inserted) { attributes, _, _ in
            #expect(attributes[.link] == nil)
            #expect(attributes[.underlineStyle] == nil)
            #expect(attributes[.foregroundColor] == nil)
            if let font = attributes[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: font)
                #expect(traits.intersection([.boldFontMask, .italicFontMask]).isEmpty)
            }
        }
        let before = NSRange(location: 0, length: selection.location)
        let after = NSRange(location: NSMaxRange(inserted), length: suffix.utf16.count)
        let originalAfter = NSRange(location: NSMaxRange(selection), length: suffix.utf16.count)
        #expect(storage.attributedSubstring(from: before).isEqual(to: original.attributedSubstring(from: before)))
        #expect(storage.attributedSubstring(from: after).isEqual(to: original.attributedSubstring(from: originalAfter)))

        #expect(undo.canUndo)
        undo.undo()
        #expect(storage.isEqual(to: original))
        #expect(!undo.canUndo)
    }

    @Test(arguments: [" \t <a href=\"https://example.com\">literal</a>\r\n🧭 &  \n", " \t\r\n "])
    func htmlKeepsWhitespaceAndTreatsMarkupAndURLsAsText(replacement: String) throws {
        let item = try #require(SelectionEditPasteItem.make(text: replacement))
        #expect(item.string(forType: .string) == replacement)
        let data = try #require(item.data(forType: .html))
        let reader = SelectionPasteHTMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        try #require(parser.parse())

        #expect(reader.text.utf16.elementsEqual(replacement.utf16))
        #expect(reader.elements == ["html", "head", "meta", "body", "span"])
        #expect(reader.spanStyle?.contains("white-space: pre-wrap") == true)
    }
}

private func selectionAXRange(_ range: NSRange) -> AXValue? {
    var cfRange = CFRange(location: range.location, length: range.length)
    return AXValueCreate(.cfRange, &cfRange)
}

private func selectionAXMarkers(start: UInt8, end: UInt8) -> AXTextMarkerRange {
    var startByte = start
    var endByte = end
    return AXTextMarkerRangeCreateWithBytes(nil, &startByte, 1, &endByte, 1)
}

private final class SelectionPasteHTMLReader: NSObject, XMLParserDelegate {
    var text = ""
    var elements: [String] = []
    var spanStyle: String?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        elements.append(elementName)
        if elementName == "span" { spanStyle = attributeDict["style"] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundIgnorableWhitespace whitespaceString: String) {
        text += whitespaceString
    }
}

@MainActor
private final class SelectionPasteTextView: NSTextView {
    private let pasteUndoManager = UndoManager()

    override var undoManager: UndoManager? { pasteUndoManager }
}

@MainActor
private final class SelectionEditFixture {
    let target: PasteTarget
    let boardName = NSPasteboard.Name("selection-edit-tests-\(UUID().uuidString)")
    let startTime = ContinuousClock().now
    var frontmost: pid_t?
    var trusted = true
    var selection: SelectionEditSnapshot?
    var onCapture: (() -> Void)?
    var onRelease: (() -> Void)?
    var beforeWrite: (() -> Void)?
    var onStage: (() -> Void)?
    var onWaitForPaste: (() -> Void)?
    var failStage = false
    var acknowledgeAtAttempt: Int? = 1
    var acknowledgementAttempts = 0
    var acknowledgementElapsed: Duration = .zero

    var revision = 0
    var typesReadable = true
    var itemsReadable = true
    var items: [NSPasteboardItem] = []
    var clipboardLog: [String] = []
    private(set) var postedTypes: Set<NSPasteboard.PasteboardType> = []
    private(set) var posts: [String] = []

    init() throws {
        let app = NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
        }
        target = try #require(PasteTarget(app?.processIdentifier))
        frontmost = target.pid
        let text = "🧭 label"
        let link = SelectionEdit.Link(range: NSRange(location: 3, length: 5),
                                      url: try #require(URL(string: "https://example.com")))
        selection = SelectionEditSnapshot(
            window: AXUIElementCreateApplication(1), element: AXUIElementCreateApplication(20),
            anchor: .characters(NSRange(location: 13, length: text.utf16.count)),
            text: text, links: [link]
        )
        let first = NSPasteboardItem()
        first.setString("clipboard before", forType: .string)
        first.setData(Data([0, 27, 21]), forType: .rtf)
        let second = NSPasteboardItem()
        second.setString("A second item", forType: .string)
        items = [first, second]
    }

    func capture() async -> SelectionEdit? {
        await SelectionEdit.capture(target: target, effects: SelectionEditEffects(
            trusted: { self.trusted },
            available: { _ in true },
            frontmostPID: { self.frontmost },
            capture: { _ in
                self.onCapture?()
                return self.selection
            },
            read: { _, _ in self.selection },
            waitForRelease: {
                self.onRelease?()
                return true
            },
            paste: { _, write, isCurrent in
                guard isCurrent() else { return .superseded }
                self.beforeWrite?()
                guard write() else { return .writeFailed }
                guard isCurrent() else { return .superseded }
                let item = self.items.first
                self.postedTypes = Set(item?.types ?? [])
                if let string = item?.string(forType: .string) { self.posts.append(string) }
                return nil
            },
            acknowledgement: SelectionEditPasteAcknowledgement(
                now: { self.startTime.advanced(by: self.acknowledgementElapsed) },
                hasCollapsed: { _, _, _ in
                    self.acknowledgementAttempts += 1
                    self.onWaitForPaste?()
                    return self.acknowledgementAttempts == self.acknowledgeAtAttempt
                },
                pause: { self.acknowledgementElapsed += .milliseconds(500) }
            ),
            clipboard: SelectionEditPasteboard(
                name: self.boardName,
                revision: { self.revision },
                types: {
                    self.clipboardLog.append("types")
                    return self.typesReadable ? self.items.flatMap(\.types) : nil
                },
                items: {
                    self.clipboardLog.append("read")
                    return self.itemsReadable ? self.items : nil
                },
                prepare: { temporary in
                    self.clipboardLog.append(temporary ? "temporary" : "restore")
                    self.items = []
                    self.revision += 1
                    return self.revision
                },
                write: { items in
                    guard items.first?.types.contains(RecallPasteboardMarker.type) == true else {
                        self.items = items
                        return true
                    }
                    guard !self.failStage else { return false }
                    self.items = items
                    self.onStage?()
                    return true
                }
            )
        ))
    }

    func clipboardContents() -> [[NSPasteboard.PasteboardType: Data]] {
        items.map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }
    }

    func copyFromAnotherApp(_ text: String) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        revision += 1
        items = [item]
    }
}
