import AppKit
import ApplicationServices

/// A pending edit tied to the selection that originally supplied its text.
@MainActor
public final class SelectionEdit {
    public struct Link: Equatable, Sendable {
        /// UTF-16 range relative to `text`.
        public let range: NSRange
        public let url: URL
    }

    public let text: String
    public let links: [Link]

    private let target: PasteTarget
    private let original: SelectionEditSnapshot
    private let effects: SelectionEditEffects
    private var dispatched = false
    public private(set) static var replacementInProgress = false
    private static var activeClipboard: SelectionEditClipboard?
    private static var restoredClipboardRevisions: [NSPasteboard.Name: Int] = [:]

    /// AppKit can run a modal loop during termination, preventing the
    /// ordinary main-actor cleanup from resuming. Keep the same bounded
    /// delivery window in that loop and restore before the host exits.
    static func finishBeforeTermination(_ reply: @escaping @MainActor () -> Void) {
        guard let clipboard = activeClipboard, clipboard.ownsRevision else { return reply() }
        let deadline = Date(timeIntervalSinceNow: SelectionEditPasteAcknowledgement.timeout)
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated {
                clipboard.restore()
                reply()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    /// Reserve only the temporary revision. A newer copy ends ownership.
    public static func isStagingPaste(on board: NSPasteboard.Name) -> Bool {
        guard let clipboard = activeClipboard, clipboard.pasteboard.name == board else { return false }
        return clipboard.ownsRevision
    }

    /// Clipboard history skips the original copy when a selection edit puts
    /// it back. This keeps its original bytes and source classification.
    public static func isRestoredClipboardRevision(_ revision: Int, on board: NSPasteboard.Name) -> Bool {
        restoredClipboardRevisions[board] == revision
    }

    static func recordRestoredClipboardRevision(_ revision: Int, on board: NSPasteboard.Name) {
        restoredClipboardRevisions[board] = revision
    }

    private init(target: PasteTarget, original: SelectionEditSnapshot, effects: SelectionEditEffects) {
        self.target = target
        self.original = original
        self.effects = effects
        text = original.text
        links = original.links
    }

    /// Reads the origin through Accessibility. A launcher may already have
    /// activated our own process by the time it asks for the origin's selection.
    public static func capture(from target: NSRunningApplication,
                               isCurrent: @MainActor () -> Bool = { true }) async -> SelectionEdit? {
        guard let pinned = PasteTarget(target.processIdentifier),
              let application = pinned.application, target.isEqual(application) else { return nil }
        return await capture(target: pinned, effects: .system, isCurrent: isCurrent)
    }

    static func capture(target: PasteTarget, effects: SelectionEditEffects,
                        isCurrent: @MainActor () -> Bool = { true }) async -> SelectionEdit? {
        guard isCurrent(), !Task.isCancelled, effects.trusted(), effects.available(target),
              let frontmost = effects.frontmostPID(),
              frontmost == target.pid || frontmost == ProcessInfo.processInfo.processIdentifier,
              let selection = await effects.capture(target.pid), !selection.text.isEmpty,
              effects.frontmostPID() == frontmost, effects.available(target), isCurrent(), !Task.isCancelled
        else { return nil }
        return SelectionEdit(target: target, original: selection, effects: effects)
    }

    /// Dispatches a single native paste once the caller has returned focus to
    /// the editor. The result reports dispatch, since editors own the paste.
    public func replace(with text: String, isCurrent: @MainActor () -> Bool = { true }) async -> Bool {
        guard !text.isEmpty, !dispatched, !Self.replacementInProgress else { return false }
        Self.replacementInProgress = true
        defer { Self.replacementInProgress = false }

        func canPost() -> Bool {
            isCurrent() && !Task.isCancelled && effects.trusted() && effects.available(target)
                && effects.frontmostPID() == target.pid
        }

        func selectionMatches() -> Bool {
            guard canPost(), let current = effects.read(target.pid, !original.links.isEmpty) else { return false }
            return original.matches(current) && canPost()
        }

        guard canPost(), await effects.waitForRelease(), selectionMatches(),
              let clipboard = SelectionEditClipboard(effects.clipboard) else { return false }
        Self.activeClipboard = clipboard
        defer {
            clipboard.restore()
            Self.activeClipboard = nil
        }

        let failure = await effects.paste(target, { clipboard.stage(text) }, {
            guard canPost() else { return false }
            // TargetedPaste checks before writing and again immediately before
            // posting. The clipboard snapshot may have taken time to read.
            guard clipboard.hasStaged else { return true }
            return clipboard.ownsRevision && selectionMatches() && clipboard.ownsRevision
        })
        guard failure == nil else { return false }

        dispatched = true
        await effects.acknowledgement.wait(for: original, in: target.pid, replacementLength: text.utf16.count,
                                           whileCurrent: { clipboard.ownsRevision && effects.available(target) })
        return true
    }
}

@MainActor
struct SelectionEditEffects {
    var trusted: () -> Bool
    var available: (PasteTarget) -> Bool
    var frontmostPID: () -> pid_t?
    var capture: (pid_t) async -> SelectionEditSnapshot?
    var read: (pid_t, _ includeLinks: Bool) -> SelectionEditSnapshot?
    var waitForRelease: () async -> Bool
    var paste: (PasteTarget, @MainActor () -> Bool, @MainActor () -> Bool) async -> TargetedPasteFailure?
    var acknowledgement: SelectionEditPasteAcknowledgement
    var clipboard: SelectionEditPasteboard

    static var system: Self {
        Self(
            trusted: { AXIsProcessTrusted() },
            available: { $0.application != nil },
            frontmostPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            capture: { await SelectionEditAX.capture($0) },
            read: { SelectionEditAX.read($0, includeLinks: $1) },
            waitForRelease: { await CollectSystemEffects.waitForModifiersToLift() },
            paste: { target, write, isCurrent in
                await TargetedPaste.perform(into: target, policy: .requireFrontmost,
                                            hide: {}, write: write, isCurrent: isCurrent)
            },
            acknowledgement: .system,
            clipboard: .general
        )
    }
}

@MainActor
struct SelectionEditPasteAcknowledgement {
    static let timeout: TimeInterval = 2
    var now: () -> ContinuousClock.Instant = { ContinuousClock().now }
    var hasCollapsed: (SelectionEditSnapshot, pid_t, Int) async -> Bool
    var pause: () async -> Void

    static var system: Self {
        Self(
            hasCollapsed: { selection, pid, replacementLength in
                await Task.detached {
                    SelectionEditAX.hasCollapsedAfterPaste(selection, in: pid, replacementLength: replacementLength)
                }.value
            },
            pause: {
                // Dispatch cannot be recalled. Cancellation must leave the
                // native target time to read its payload.
                await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
            }
        )
    }

    func wait(for selection: SelectionEditSnapshot, in pid: pid_t, replacementLength: Int,
              whileCurrent: () -> Bool) async {
        let deadline = now().advanced(by: .seconds(Self.timeout))
        while now() < deadline, whileCurrent() {
            if await hasCollapsed(selection, pid, replacementLength) { return }
            guard whileCurrent(), now() < deadline else { return }
            await pause()
        }
    }
}

/// Immutable references used only for equality after crossing the capture worker's boundary.
struct SelectionEditSnapshot: @unchecked Sendable {
    enum Anchor: Equatable, Sendable {
        case characters(NSRange)
        case markers(start: Data, end: Data)
    }

    let window: AXUIElement
    let element: AXUIElement
    let anchor: Anchor
    let text: String
    let links: [SelectionEdit.Link]

    func matches(_ other: Self) -> Bool {
        CFEqual(window, other.window) && CFEqual(element, other.element)
            && anchor == other.anchor && text.utf16.elementsEqual(other.text.utf16)
            && (links.isEmpty || links == other.links)
    }
}

enum SelectionEditAX {
    private static let maximumLength = 16_384
    private static let messageTimeout: Float = 0.12

    static func capture(_ pid: pid_t) async -> SelectionEditSnapshot? {
        await withCheckedContinuation { continuation in
            let completion = SelectionEditCaptureCompletion(continuation)
            Task.detached(priority: .userInitiated) {
                completion.resume(with: read(pid, includeLinks: true))
            }
            Task.detached(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(500))
                completion.resume(with: nil)
            }
        }
    }

    static func read(_ pid: pid_t, includeLinks: Bool) -> SelectionEditSnapshot? {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, messageTimeout)
        guard let window = axElement(attribute(kAXFocusedWindowAttribute, app).1),
              let element = axElement(attribute(kAXFocusedUIElementAttribute, app).1) else { return nil }
        _ = AXUIElementSetMessagingTimeout(element, messageTimeout)
        var elementPID: pid_t = 0
        var windowPID: pid_t = 0
        guard AXUIElementGetPid(window, &windowPID) == .success, windowPID == pid,
              AXUIElementGetPid(element, &elementPID) == .success, elementPID == pid,
              canEdit(element) else { return nil }
        guard let selection = readSelection(
            includeLinks: includeLinks,
            attribute: { attribute($0, element) },
            parameterized: { parameterized($0, element, $1) },
            focusMatches: {
                guard let currentWindow = axElement(attribute(kAXFocusedWindowAttribute, app).1),
                      let currentElement = axElement(attribute(kAXFocusedUIElementAttribute, app).1) else { return false }
                return CFEqual(window, currentWindow) && CFEqual(element, currentElement)
            }
        ) else { return nil }
        return SelectionEditSnapshot(window: window, element: element, anchor: selection.anchor,
                                     text: selection.text, links: selection.links)
    }

    static func hasCollapsedAfterPaste(_ selection: SelectionEditSnapshot, in pid: pid_t,
                                       replacementLength: Int) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, messageTimeout)
        guard let window = axElement(attribute(kAXFocusedWindowAttribute, app).1),
              let element = axElement(attribute(kAXFocusedUIElementAttribute, app).1),
              CFEqual(window, selection.window), CFEqual(element, selection.element) else { return false }
        _ = AXUIElementSetMessagingTimeout(element, messageTimeout)
        return hasCollapsedAfterPaste(
            selection.anchor, replacementLength: replacementLength,
            attribute: { attribute($0, element) },
            parameterized: { parameterized($0, element, $1) }
        )
    }

    static func hasCollapsedAfterPaste(_ anchor: SelectionEditSnapshot.Anchor, replacementLength: Int,
                                       attribute: AttributeRead, parameterized: ParameterizedRead) -> Bool {
        guard hasAtMostOneSelection(attribute) else { return false }
        switch anchor {
        case .characters(let original):
            guard replacementLength >= 0, original.location <= Int.max - replacementLength,
                  let caret = characterRange(attribute(kAXSelectedTextRangeAttribute).1) else { return false }
            return caret == NSRange(location: original.location + replacementLength, length: 0)
        case .markers:
            guard let marker = attribute("AXSelectedTextMarkerRange").1,
                  CFGetTypeID(marker) == AXTextMarkerRangeGetTypeID() else { return false }
            return parameterized("AXLengthForTextMarkerRange", marker) as? Int == 0
        }
    }

    private static func canEdit(_ element: AXUIElement) -> Bool {
        let secure = kAXSecureTextFieldSubrole as String
        let (roleResult, roleValue) = attribute(kAXRoleAttribute, element)
        guard roleResult == .success, let role = roleValue as? String, role != secure else { return false }
        let (subroleResult, subroleValue) = attribute(kAXSubroleAttribute, element)
        if subroleResult == .success {
            guard let subrole = subroleValue as? String, subrole != secure else { return false }
        } else if !isAbsent(subroleResult) {
            return false
        }

        let (enabledResult, enabled) = attribute(kAXEnabledAttribute, element)
        guard enabledResult == .success ? enabled as? Bool == true : isAbsent(enabledResult) else { return false }
        let (editableResult, editable) = attribute("AXIsEditable", element)
        if editableResult == .success { return editable as? Bool == true }
        guard isAbsent(editableResult) else { return false }
        if isSettable(kAXSelectedTextAttribute, element) { return true }
        return [kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String].contains(role)
            && isSettable(kAXValueAttribute, element)
    }

    typealias AttributeRead = (String) -> (AXError, CFTypeRef?)
    typealias ParameterizedRead = (String, CFTypeRef) -> CFTypeRef?
    typealias Selection = (anchor: SelectionEditSnapshot.Anchor, text: String, links: [SelectionEdit.Link])

    static func readSelection(includeLinks: Bool, attribute: AttributeRead,
                              parameterized: ParameterizedRead, focusMatches: () -> Bool) -> Selection? {
        guard let location = selectionLocation(attribute) else { return nil }
        let text: String
        let attributedTextAttribute: String
        switch location.anchor {
        case .characters(let range):
            guard range.length <= maximumLength else { return nil }
            let (result, directValue) = attribute(kAXSelectedTextAttribute)
            let selected: String?
            if result == .success {
                selected = directValue as? String
            } else if isAbsent(result) {
                selected = parameterized(kAXStringForRangeParameterizedAttribute, location.value) as? String
            } else {
                return nil
            }
            guard let selected, selected.utf16.count == range.length else { return nil }
            text = selected
            attributedTextAttribute = kAXAttributedStringForRangeParameterizedAttribute
        case .markers:
            guard let length = parameterized("AXLengthForTextMarkerRange", location.value) as? Int,
                  length > 0, length <= maximumLength,
                  let selected = parameterized("AXStringForTextMarkerRange", location.value) as? String,
                  selected.utf16.count == length else { return nil }
            text = selected
            attributedTextAttribute = "AXAttributedStringForTextMarkerRange"
        }

        let links = includeLinks ? readLinks(parameterized(attributedTextAttribute, location.value), text: text) : []
        // Text and formatting reads can outlast a selection change within
        // the same editor, including a move to identical text elsewhere.
        guard focusMatches(), selectionLocation(attribute)?.anchor == location.anchor else { return nil }
        return (location.anchor, text, links)
    }

    private static func hasAtMostOneSelection(_ attribute: AttributeRead) -> Bool {
        let (result, value) = attribute(kAXSelectedTextRangesAttribute)
        if result == .success, let ranges = value as? [Any] { return ranges.count <= 1 }
        return isAbsent(result)
    }

    private static func selectionLocation(_ attribute: AttributeRead)
        -> (anchor: SelectionEditSnapshot.Anchor, value: CFTypeRef)? {
        guard hasAtMostOneSelection(attribute) else { return nil }
        let (result, value) = attribute(kAXSelectedTextRangeAttribute)
        if result == .success {
            guard let value, let range = characterRange(value) else { return nil }
            if range.length > 0 { return (.characters(range), value) }
        } else if !isAbsent(result) {
            return nil
        }

        // A web editor may expose its location only as opaque text markers.
        guard let value = attribute("AXSelectedTextMarkerRange").1,
              CFGetTypeID(value) == AXTextMarkerRangeGetTypeID() else { return nil }
        let range = unsafeDowncast(value, to: AXTextMarkerRange.self)
        guard let start = markerData(AXTextMarkerRangeCopyStartMarker(range)),
              let end = markerData(AXTextMarkerRangeCopyEndMarker(range)) else { return nil }
        return (.markers(start: start, end: end), value)
    }

    private static func characterRange(_ value: CFTypeRef?) -> NSRange? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cfRange, &range),
              range.location >= 0, range.length >= 0, range.location <= Int.max - range.length else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    private static func markerData(_ marker: AXTextMarker?) -> Data? {
        guard let marker else { return nil }
        let length = AXTextMarkerGetLength(marker)
        guard length > 0, length <= maximumLength else { return nil }
        return Data(bytes: AXTextMarkerGetBytePtr(marker), count: length)
    }

    private static func readLinks(_ attributedText: CFTypeRef?, text: String) -> [SelectionEdit.Link] {
        guard let value = attributedText as? NSAttributedString,
              value.string.utf16.elementsEqual(text.utf16) else { return [] }
        var links: [SelectionEdit.Link] = []
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .milliseconds(100))
        value.enumerateAttributes(in: NSRange(location: 0, length: value.length), options: []) { attributes, range, stop in
            guard clock.now < deadline else { stop.pointee = true; return }
            let link = attributes[.link] ?? attributes[NSAttributedString.Key("AXLink")]
            let url: URL?
            if let linkElement = axElement(link as CFTypeRef?) {
                _ = AXUIElementSetMessagingTimeout(linkElement, messageTimeout)
                url = self.url(from: attribute(kAXURLAttribute, linkElement).1)
            } else {
                url = self.url(from: link)
            }
            guard let url else { return }
            if let previous = links.last, previous.url == url, NSMaxRange(previous.range) == range.location {
                links[links.count - 1] = SelectionEdit.Link(range: NSUnionRange(previous.range, range), url: url)
            } else {
                links.append(SelectionEdit.Link(range: range, url: url))
            }
        }
        return links
    }

    private static func url(from value: Any?) -> URL? {
        let url = value as? URL ?? (value as? String).flatMap { URL(string: $0) }
        guard let url, url.scheme != nil else { return nil }
        return url
    }

    private static func axElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func attribute(_ name: String, _ element: AXUIElement) -> (AXError, CFTypeRef?) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (error, error == .success ? value : nil)
    }

    private static func parameterized(_ name: String, _ element: AXUIElement, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value)
        return error == .success ? value : nil
    }

    private static func isSettable(_ name: String, _ element: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        let error = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return error == .success && settable.boolValue
    }

    private static func isAbsent(_ error: AXError) -> Bool {
        error == .attributeUnsupported || error == .noValue || error == .notImplemented
    }
}

/// AX has a per-message timeout. A slow editor can hit the overall capture
/// deadline first, in which case its eventual snapshot is discarded.
private final class SelectionEditCaptureCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<SelectionEditSnapshot?, Never>?

    init(_ continuation: CheckedContinuation<SelectionEditSnapshot?, Never>) {
        self.continuation = continuation
    }

    func resume(with result: SelectionEditSnapshot?) {
        let pending = lock.withLock {
            let pending = continuation
            continuation = nil
            return pending
        }
        pending?.resume(returning: result)
    }
}

@MainActor
enum SelectionEditPasteItem {
    /// Rich editors may apply the insertion point's link and styling to a
    /// string-only paste. Offer neutral rich representations while leaving
    /// plain editors an exact string.
    static func make(text: String) -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string), item.setData(rtf(text), forType: .rtf) else { return nil }
        // HTML parsing cannot represent a NUL. The other formats can.
        if !text.utf8.contains(0), !item.setData(html(text), forType: .html) { return nil }
        return item
    }

    private static func rtf(_ text: String) -> Data {
        // Encoding each code unit keeps CR, CRLF and paragraph separators
        // exact. AppKit's RTF writer converts these to paragraph breaks.
        var rtf = #"{\rtf1\ansi\uc0 "#
        for unit in text.utf16 {
            rtf += "\\u\(Int16(bitPattern: unit)) "
        }
        rtf += "}"
        return Data(rtf.utf8)
    }

    private static func html(_ text: String) -> Data {
        var html = #"<html><head><meta charset="utf-8" /></head><body><span style="font-weight: normal; font-style: normal; text-decoration: none; white-space: pre-wrap">"#
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": html += "&amp;"
            case "<": html += "&lt;"
            case ">": html += "&gt;"
            case "\r": html += "&#13;"
            case "\n": html += "&#10;"
            case "\t": html += "&#9;"
            default: html.unicodeScalars.append(scalar)
            }
        }
        html += "</span></body></html>"
        return Data(html.utf8)
    }
}

@MainActor
struct SelectionEditPasteboard {
    var name: NSPasteboard.Name
    var revision: () -> Int
    var types: () -> [NSPasteboard.PasteboardType]?
    var items: () -> [NSPasteboardItem]?
    var prepare: (_ temporary: Bool) -> Int
    var write: ([NSPasteboardItem]) -> Bool

    static var general: Self {
        let pasteboard = NSPasteboard.general
        func mayRead() -> Bool {
            if #available(macOS 15.4, *) { return pasteboard.accessBehavior != .alwaysDeny }
            return true
        }
        return Self(
            name: pasteboard.name,
            revision: { pasteboard.changeCount },
            types: { mayRead() ? pasteboard.types : nil },
            items: { mayRead() ? pasteboard.pasteboardItems : nil },
            prepare: { _ in pasteboard.prepareForNewContents(with: .currentHostOnly) },
            write: { pasteboard.writeObjects($0) }
        )
    }
}

@MainActor
private final class SelectionEditClipboard {
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    let pasteboard: SelectionEditPasteboard
    private let originalRevision: Int
    private let originalItems: [NSPasteboardItem]
    private var stagedRevision: Int?

    var hasStaged: Bool { stagedRevision != nil }
    var ownsRevision: Bool { stagedRevision == pasteboard.revision() }

    init?(_ pasteboard: SelectionEditPasteboard) {
        self.pasteboard = pasteboard
        originalRevision = pasteboard.revision()
        let types = pasteboard.types()
        guard types?.contains(Self.concealed) != true, types?.contains(Self.transient) != true,
              let items = pasteboard.items() ?? (types?.isEmpty == true ? [] : nil),
              items.allSatisfy({ !$0.types.contains(Self.concealed) && !$0.types.contains(Self.transient) })
        else { return nil }
        var copies: [NSPasteboardItem] = []
        for item in items {
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), copy.setData(data, forType: type) else { return nil }
            }
            copies.append(copy)
        }
        guard originalRevision == pasteboard.revision() else { return nil }
        originalItems = copies
    }

    func stage(_ text: String) -> Bool {
        guard originalRevision == pasteboard.revision(),
              let item = SelectionEditPasteItem.make(text: text) else { return false }
        let marker = Data(UUID().uuidString.utf8)
        guard item.setData(marker, forType: RecallPasteboardMarker.type),
              item.setData(Data(), forType: Self.transient),
              originalRevision == pasteboard.revision() else { return false }
        stagedRevision = pasteboard.prepare(true)
        guard ownsRevision, pasteboard.write([item]) else { return false }
        let writtenRevision = pasteboard.revision()
        guard pasteboard.items()?.first?.data(forType: RecallPasteboardMarker.type) == marker,
              writtenRevision == pasteboard.revision() else { return false }
        stagedRevision = writtenRevision
        return true
    }

    func restore() {
        guard ownsRevision else { return }
        let restoredRevision = pasteboard.prepare(false)
        guard restoredRevision == pasteboard.revision(),
              originalItems.isEmpty || pasteboard.write(originalItems),
              restoredRevision == pasteboard.revision() else { return }
        SelectionEdit.recordRestoredClipboardRevision(restoredRevision, on: pasteboard.name)
    }
}
