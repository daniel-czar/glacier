import Foundation
import Testing
@testable import HyperOverlayCore

/// Exercise the legacy decoder independently of any installed shortcuts.
/// Glacier's suggested layout is tested in GlacierModuleKitTests.
func legacyHotKeyManifest() throws -> Data {
    if let path = ProcessInfo.processInfo.environment["HYPER_OVERLAY_TEST_MANIFEST"] {
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }
    let codes = [
        OverlayID.reference: 30, OverlayID.referenceSheet: 33, OverlayID.help: 4,
        OverlayID.space: 49, OverlayID.webSearch: 42, OverlayID.zoxide: 6,
        OverlayID.translate: 37, OverlayID.quickQuestion: 79, OverlayID.semanticTools: 46,
        OverlayID.normalizeNote: 45, OverlayID.capture: 45, OverlayID.pronounce: 32,
        OverlayID.express: 14, OverlayID.clipboard: 39, OverlayID.stash: 16,
        OverlayID.collectAdd: 8, OverlayID.collectNext: 9, OverlayID.collectAll: 11,
        OverlayID.collectClear: 27, OverlayID.equalize: 24, OverlayID.reveal: 15,
        OverlayID.openNaturally: 31, OverlayID.jumpToRoot: 38, OverlayID.editInSublime: 1,
        OverlayID.terminalHere: 17, OverlayID.copyPath: 35, OverlayID.fence: 13, OverlayID.gatherFiles: 5,
    ]
    let rows: [[String: Any]] = codes.map { id, code in
        let enabled = id != OverlayID.referenceSheet && id != OverlayID.normalizeNote
        return ["id": id, "native_implemented": true,
                "native_hotkey": ["key_code": code, "modifiers": ["command", "option", "control", "shift"], "enabled": enabled]]
    }
    return try JSONSerialization.data(withJSONObject: ["overlays": rows])
}

private enum FixtureError: Error {
    case missingOverlay(String)
    case missingNativeHotkey(String)
}

private func mutatedLegacyManifest(
    overlayID: String,
    mutate: (inout [String: Any]) -> Void
) throws -> Data {
    let data = try HostManifestDocument.overlaysData(legacyHotKeyManifest())
    var rows = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    guard let index = rows.firstIndex(where: { $0["id"] as? String == overlayID }) else {
        throw FixtureError.missingOverlay(overlayID)
    }
    guard var nativeHotkey = rows[index]["native_hotkey"] as? [String: Any] else {
        throw FixtureError.missingNativeHotkey(overlayID)
    }

    mutate(&nativeHotkey)
    rows[index]["native_hotkey"] = nativeHotkey
    return try JSONSerialization.data(withJSONObject: rows)
}

@Test func legacyManifestIncludesClipboardWithoutChangingExistingChords() throws {
    let bindings = try HotKeyManifest.decode(legacyHotKeyManifest())

    #expect(bindings.count == 26)
    #expect(Set(bindings.map(\.overlayID)) == OverlayID.hotkeyIDs.subtracting([OverlayID.normalizeNote, OverlayID.referenceSheet]))
    // Collect (H19): C, V, B, - and = on all four Hyper modifiers; 0 unbound.
    // Clear left ⌫ (51): macOS never delivers ⌃⌥⇧⌘⌫ to a global hotkey.
    #expect(bindings.first { $0.overlayID == OverlayID.collectAdd }?.chord.keyCode == 8)
    #expect(bindings.first { $0.overlayID == OverlayID.collectNext }?.chord.keyCode == 9)
    #expect(bindings.first { $0.overlayID == OverlayID.collectAll }?.chord.keyCode == 11)
    #expect(bindings.first { $0.overlayID == OverlayID.collectClear }?.chord.keyCode == 27)
    #expect(!bindings.contains { $0.chord.keyCode == 51 })
    #expect(bindings.first { $0.overlayID == OverlayID.equalize }?.chord.keyCode == 24)
    // The former KM utilities (plan f71f8baac8f0149e); A and Q are retired.
    let keys: [String: UInt32] = [OverlayID.reveal: 15, OverlayID.openNaturally: 31, OverlayID.jumpToRoot: 38,
                                  OverlayID.editInSublime: 1, OverlayID.terminalHere: 17, OverlayID.copyPath: 35,
                                  OverlayID.fence: 13, OverlayID.gatherFiles: 5]
    for (id, keyCode) in keys {
        #expect(bindings.first { $0.overlayID == id }?.chord.keyCode == keyCode, "\(id)")
    }
    #expect(!bindings.contains { $0.chord.keyCode == 0 || $0.chord.keyCode == 12 }, "Hyper+A and Hyper+Q stay unbound")
    #expect(!bindings.contains { $0.chord.keyCode == 29 })
    #expect(!bindings.contains { $0.overlayID == OverlayID.normalizeNote })
    #expect(!bindings.contains { $0.chord.keyCode == 33 })
    #expect(bindings.first { $0.overlayID == OverlayID.reference }?.chord.keyCode == 30)
    #expect(bindings.first { $0.overlayID == OverlayID.capture }?.chord.keyCode == 45)
    #expect(bindings.first { $0.overlayID == OverlayID.pronounce }?.chord.keyCode == 32)
    #expect(bindings.first { $0.overlayID == OverlayID.express }?.chord.keyCode == 14)
    // Stash took Hyper+Y (yank, C92); Clipboard moved to Hyper+' (2026-10-26).
    #expect(bindings.first { $0.overlayID == OverlayID.clipboard }?.chord.keyCode == 39)
    #expect(bindings.first { $0.overlayID == OverlayID.stash }?.chord.keyCode == 16)
    // Karabiner translates the user-facing Hyper+/? chord to Hyper+F18.
    #expect(bindings.first { $0.overlayID == OverlayID.quickQuestion }?.chord.keyCode == 79)
    #expect(!bindings.contains { $0.chord.keyCode == 40 })
}

@Test func decoderRejectsInvalidHotkeyFields() throws {
    let unknownModifier = try mutatedLegacyManifest(overlayID: OverlayID.reference) {
        $0["modifiers"] = ["caps_lock"]
    }
    let invalidKeyCode = try mutatedLegacyManifest(overlayID: OverlayID.reference) {
        $0["key_code"] = 128
    }
    let emptyModifiers = try mutatedLegacyManifest(overlayID: OverlayID.reference) {
        $0["modifiers"] = []
    }
    let duplicateModifier = try mutatedLegacyManifest(overlayID: OverlayID.reference) {
        $0["modifiers"] = ["command", "command"]
    }

    #expect(throws: Error.self) { try HotKeyManifest.decode(unknownModifier) }
    #expect(throws: Error.self) { try HotKeyManifest.decode(invalidKeyCode) }
    #expect(throws: Error.self) { try HotKeyManifest.decode(emptyModifiers) }
    #expect(throws: Error.self) { try HotKeyManifest.decode(duplicateModifier) }
}

/// The owner's manifest moved from a bare array to `{"overlays": [...], "launch": [...]}`.
/// Both forms must decode to the same bindings, on any machine.
@Test func objectFormManifestDecodesLikeTheLegacyArray() throws {
    let rows: [[String: Any]] = OverlayID.hotkeyIDs.sorted().enumerated().map { index, id in
        ["id": id, "native_implemented": true,
         "native_hotkey": ["key_code": index, "modifiers": ["command", "option", "control", "shift"], "enabled": true]]
    }
    let legacy = try HotKeyManifest.decode(JSONSerialization.data(withJSONObject: rows))
    let object = try HotKeyManifest.decode(JSONSerialization.data(withJSONObject: [
        "overlays": rows, "launch": [["bundleID": "com.apple.finder"]],
    ]))

    #expect(legacy.count == OverlayID.hotkeyIDs.count)
    #expect(object == legacy)
    #expect(throws: Error.self) {
        try HotKeyManifest.decode(JSONSerialization.data(withJSONObject: ["launch": []]))
    }
}

@Test func modifierOrderingProducesTheSameChord() {
    let ordered = HotKeyChord(keyCode: 30, modifiers: [.command, .option, .control, .shift])
    let reordered = HotKeyChord(keyCode: 30, modifiers: [.shift, .control, .option, .command])

    #expect(ordered == reordered)
    #expect(ordered.modifiers == [.command, .option, .control, .shift])
}

@Test func reorderedModifiersStillCollideInTheManifest() throws {
    let collision = try mutatedLegacyManifest(overlayID: OverlayID.help) {
        $0["key_code"] = 30
        $0["modifiers"] = ["shift", "control", "option", "command"]
    }

    #expect(throws: Error.self) { try HotKeyManifest.decode(collision) }
}

@Test func disabledBindingsDoNotReserveTheirFormerChord() throws {
    let disabledCollision = try mutatedLegacyManifest(overlayID: OverlayID.normalizeNote) {
        $0["key_code"] = 30
    }

    #expect(try HotKeyManifest.decode(disabledCollision).count == 26)
    let reenabledCollision = try mutatedLegacyManifest(overlayID: OverlayID.normalizeNote) {
        $0["enabled"] = true
    }
    #expect(throws: Error.self) { try HotKeyManifest.decode(reenabledCollision) }
    let invalidDisabledField = try mutatedLegacyManifest(overlayID: OverlayID.normalizeNote) {
        $0["key_code"] = 128
    }
    #expect(throws: Error.self) { try HotKeyManifest.decode(invalidDisabledField) }
}
