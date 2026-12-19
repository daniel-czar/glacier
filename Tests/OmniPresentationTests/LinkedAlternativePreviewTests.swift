import AppKit
import OmniCore
@testable import OmniPresentation
import Testing

@MainActor
private func cleanupPad() throws -> OmniCommandPadViewController {
    _ = NSApplication.shared
    let corpus = FrozenContractCorpus()
    let manifest = try CommandManifest(data: corpus.data(named: "manifest"))
    let parser = OmniParser(manifest: manifest, references: try ReferenceRegistry([]))
    let pad = OmniCommandPadViewController(parser: parser)
    pad.loadView()
    return pad
}

@Test @MainActor func keepFirstUsesFullLocalPreviewAndRequiresANewReturn() throws {
    let pad = try cleanupPad()
    let selection = "Done /keepfirst then [[one]] / [[two]]."
    let replacement = String(repeating: "Done /keepfirst then one.\n", count: 40) + "End."
    pad.keepFirstSource = selection
    pad.onSubmit = { _, _ in Issue.record("Selection edit went to durable submission") }
    pad.onKeepFirstRequested = { [weak pad] in pad?.showLinkedAlternativePreview(replacement) }
    var applied: [String] = []
    pad.onApplyLinkedAlternative = { [weak pad] in
        if let text = pad?.result?.body { applied.append(text) }
        pad?.returnToComposing()
    }
    pad.onEscape = { [weak pad] in pad?.returnToComposing() }

    pad.editor.string = selection + " /keepfirst"
    pad.textDidChange(Notification(name: NSText.didChangeNotification))
    pad.editor.onSubmit?(.enterShowHere)
    #expect(pad.mode == .linkedAlternativePreview)
    #expect(pad.result?.body == replacement)
    #expect(pad.resultTextView.string == replacement)
    #expect(pad.resultScrollView?.isHidden == false)
    #expect(pad.keyHintsView.hints == [.init("↩", "Apply"), .init("esc", "Cancel")])

    func key(_ keyCode: UInt16, _ characters: String, flags: NSEvent.ModifierFlags = [], repeated: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: 0, windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: repeated, keyCode: keyCode))
    }

    pad.resultTextView.keyDown(with: try key(36, "\r", repeated: true))
    pad.resultTextView.keyDown(with: try key(36, "\r", flags: .command))
    #expect(applied.isEmpty)
    pad.resultTextView.keyDown(with: try key(53, "\u{1B}"))
    #expect(pad.mode == .composing)
    #expect(applied.isEmpty)

    pad.editor.onSubmit?(.enterShowHere)
    pad.resultTextView.keyDown(with: try key(36, "\r"))
    #expect(applied == [replacement])
    #expect(pad.mode == .composing)
}

@Test @MainActor func keepFirstAppearsInSlashHelpAndRespectsModuleAvailability() throws {
    let pad = try cleanupPad()
    let panel = OmniPanelFactory.makePad(controller: pad, visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 900))
    defer { panel.orderOut(nil) }
    var previewRequests = 0
    pad.onKeepFirstRequested = { previewRequests += 1 }
    pad.onSubmit = { _, _ in Issue.record("Selection edit went to durable submission") }
    func type(_ string: String) {
        pad.editor.string = string
        pad.editor.setSelectedRange(NSRange(location: string.utf16.count, length: 0))
        pad.textDidChange(Notification(name: NSText.didChangeNotification))
    }

    type("/keep")
    #expect(pad.completionChoices.contains { $0.canonicalText == "/keepfirst" })
    type("/keepfirst unexpected payload")
    pad.editor.onSubmit?(.enterShowHere)
    #expect(previewRequests == 0)
    #expect(!pad.runButton.isEnabled)
    pad.isActionAvailable = { $0 != "command.keepfirst" }
    type("/keep")
    #expect(!pad.completionChoices.contains { $0.canonicalText == "/keepfirst" })
    type("/keepfirst")
    pad.editor.onSubmit?(.enterShowHere)
    #expect(previewRequests == 0)
    #expect(!pad.runButton.isEnabled)
}

@Test @MainActor func trailingKeepFirstRemainsLiteralInputForAnExplicitTool() throws {
    let pad = try cleanupPad()
    var expressInput: String?
    pad.onExpressRequested = { expressInput = $0 }
    pad.onKeepFirstRequested = { Issue.record("Literal Express input requested a selection edit") }
    pad.editor.string = "/express explain /keepfirst"
    pad.textDidChange(Notification(name: NSText.didChangeNotification))
    pad.editor.onSubmit?(.enterShowHere)
    #expect(expressInput == "explain /keepfirst")
}
