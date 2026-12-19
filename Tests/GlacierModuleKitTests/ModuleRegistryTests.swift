import Foundation
import GlacierConfiguration
import GlacierModuleKit
import Testing

@Test func builtInCatalogueCoversToolsAndExcludesZoxide() {
    let registry = ModuleRegistry.builtIn
    let tools = registry.descriptors.filter { $0.kind == .ephemeralTool }
    #expect(tools.count == 16)
    #expect(Set(tools.compactMap { $0.typedAliases.first }) ==
            Set(["qq", "tr", "ln", "pr", "ex", "rc", "em", "st", "ra", "mp", "ch", "we", "qr", "rx", "pa", "tt"]))
    #expect(registry.resolveSlash("/paper", settings: .init()).actionID == "tool.paper")
    #expect(registry.resolveTyped("cl", settings: .init()).actionID == "clipboard.history")
    #expect(registry.descriptor(for: "native.jump-to-root") != nil)
    #expect(registry.descriptor(for: "rail.switch") == nil)
    #expect(!registry.descriptors.contains { $0.moduleID == "rail" })
    #expect(!registry.descriptors.contains { $0.id.contains("zoxide") })
    #expect(registry.resolveSlash("/retrieve", settings: .init()).actionID == "command.find")
}

@Test func tipIsAModelToolWithTypedSlashAndShortcutRoutesUnderOneModule() throws {
    let registry = ModuleRegistry.builtIn
    let tool = try #require(registry.descriptor(for: "tool.tip"))
    #expect(tool.moduleID == "tip" && tool.kind == .ephemeralTool && tool.hasShortcut)
    #expect(tool.networkRequirement == .remoteAI && tool.modelCommandID == "tip.volley")
    let slash = try #require(registry.descriptor(for: "command.tip"))
    #expect(slash.moduleID == "tip" && slash.modelCommandID == nil && slash.networkRequirement == .remoteAI)
    var settings = GlacierSettings()
    #expect(registry.resolveTyped("tt", settings: settings) == .init(actionID: "tool.tip", status: .available))
    #expect(registry.resolveSlash("/tip", settings: settings) == .init(actionID: "command.tip", status: .available))

    settings.modules["tip"] = GlacierModuleSettings(enabled: false)
    #expect(registry.resolveTyped("tt", settings: settings).status == .disabledModule)
    #expect(registry.resolveSlash("/tip", settings: settings).status == .disabledModule)
    #expect(registry.resolveAction("tool.tip", settings: settings).status == .disabledModule)
    #expect(registry.shortcutState(for: "tool.tip", settings: settings).status == .disabledModule)

    settings.modules["tip"] = GlacierModuleSettings(enabled: true)
    settings.shortcuts["tool.tip"] = GlacierShortcutSettings(enabled: false, chord: nil)
    #expect(registry.resolveTyped("tt", settings: settings).status == .available, "shortcut-off is not module-off")
    #expect(registry.shortcutState(for: "tool.tip", settings: settings).status == .disabledShortcut)

    settings.ai.offline = true
    #expect(registry.resolveTyped("tt", settings: settings).status == .unavailable("Offline mode"))
    #expect(registry.resolveSlash("/tip", settings: settings).status == .unavailable("Offline mode"))
    settings.ai.offline = false
    settings.ai.paused = true
    #expect(registry.resolveTyped("tt", settings: settings).status == .unavailable("AI paused"))
}

@Test func disablingModuleClosesEveryRouteButDisablingShortcutDoesNot() throws {
    let registry = ModuleRegistry.builtIn
    var settings = GlacierSettings()
    settings.modules["translation"] = GlacierModuleSettings(enabled: false)
    let chord = try GlacierShortcutChord(keyCode: 37, modifiers: [.command, .option])
    settings.shortcuts["tool.translate"] = GlacierShortcutSettings(enabled: true, chord: chord)
    #expect(registry.resolveTyped("tr", settings: settings).status == .disabledModule)
    #expect(registry.resolveSlash("/translate", settings: settings).status == .disabledModule)
    #expect(registry.resolveAction("tool.translate", settings: settings).status == .disabledModule)
    #expect(registry.resolveShortcut(chord, settings: settings,
                                     registered: ["tool.translate"]).status == .disabledModule)
    #expect(!registry.helpEntries(settings: settings).contains { $0.descriptor.id == "tool.translate" })
    #expect(registry.helpEntries(settings: settings, includeDisabled: true)
        .first { $0.descriptor.id == "tool.translate" }?.status == .disabledModule)

    settings.modules["translation"] = GlacierModuleSettings(enabled: true)
    settings.shortcuts["tool.translate"] = GlacierShortcutSettings(enabled: false, chord: chord)
    #expect(registry.resolveTyped("tr", settings: settings).status == .available)
    #expect(registry.resolveSlash("/translate", settings: settings).status == .available)
    #expect(registry.shortcutState(for: "tool.translate", settings: settings).status == .disabledShortcut)

    settings.shortcuts["tool.translate"] = GlacierShortcutSettings(enabled: true, chord: chord)
    settings.shortcuts["launcher.open"] = GlacierShortcutSettings(enabled: true, chord: chord)
    settings.modules["translation"] = GlacierModuleSettings(enabled: false)
    #expect(registry.shortcutConflicts(settings: settings).isEmpty)
    #expect(registry.resolveShortcut(chord, settings: settings,
                                     registered: ["launcher.open"]).actionID == "launcher.open")
}

@Test func helpNeverClaimsAnUnregisteredOrConflictingBinding() throws {
    let registry = ModuleRegistry.builtIn
    var settings = GlacierSettings()
    let chord = try GlacierShortcutChord(keyCode: 49, modifiers: [.command, .option])
    #expect(registry.shortcutState(for: "launcher.open", settings: settings).status == .disabledShortcut)
    settings.shortcuts["launcher.open"] = GlacierShortcutSettings(enabled: true, chord: chord)
    #expect(registry.shortcutState(for: "launcher.open", settings: settings).status == .unregisteredShortcut)
    #expect(registry.helpEntries(settings: settings).first { $0.descriptor.id == "launcher.open" }?.registeredChord == nil)
    #expect(registry.helpEntries(settings: settings, registeredShortcuts: ["launcher.open"])
        .first { $0.descriptor.id == "launcher.open" }?.registeredChord == chord)

    settings.shortcuts["help.pin"] = GlacierShortcutSettings(enabled: true, chord: chord)
    #expect(registry.shortcutConflicts(settings: settings)[chord] == ["launcher.open", "help.pin"])
    #expect(registry.resolveShortcut(chord, settings: settings,
                                     registered: ["launcher.open", "help.pin"]).status == .conflictingShortcut)
    #expect(registry.helpEntries(settings: settings, registeredShortcuts: ["launcher.open", "help.pin"])
        .first { $0.descriptor.id == "launcher.open" }?.registeredChord == nil)
}

@Test func offlineAndAIPauseOnlyGateRelevantActions() {
    let registry = ModuleRegistry.builtIn
    var settings = GlacierSettings()
    settings.ai.paused = true
    #expect(registry.resolveTyped("qq", settings: settings).status == .unavailable("AI paused"))
    #expect(registry.resolveTyped("em", settings: settings).status == .available)
    #expect(registry.resolveTyped("we", settings: settings).status == .available)
    settings.ai.paused = false
    settings.ai.offline = true
    #expect(registry.resolveTyped("we", settings: settings).status == .available)
    #expect(registry.resolveTyped("qr", settings: settings).status == .available)
    #expect(registry.resolveTyped("pr", settings: settings).status == .available)
    #expect(registry.resolveSlash("/slug", settings: settings).status == .unavailable("Offline mode"))
    #expect(registry.resolveSlash("/offline", settings: settings).status == .available)
}

@Test func duplicateRoutesAreRejectedBeforeRuntime() {
    let first = ModuleDescriptor(id: "a", moduleID: "one", title: "A", kind: .ephemeralTool,
                                 typedAliases: ["aa"])
    let second = ModuleDescriptor(id: "b", moduleID: "two", title: "B", kind: .ephemeralTool,
                                  typedAliases: ["aa"])
    #expect(throws: ModuleRegistryError.duplicateTypedAlias("aa")) {
        try ModuleRegistry(descriptors: [first, second])
    }
}

@Test func suggestedHyperLayoutHasNoZoxideAndNoDuplicateChords() throws {
    let proposed = try SuggestedHyperPreset.applying(to: GlacierSettings())
    #expect(ModuleRegistry.builtIn.shortcutConflicts(settings: proposed).isEmpty)
    #expect(proposed.shortcuts.values.allSatisfy { $0.chord?.keyCode != 6 })
    #expect(proposed.shortcuts["tool.quick-question"] == nil)
    #expect(proposed.shortcuts["rail.switch"] == nil)
    #expect(ModuleRegistry.builtIn.shortcutState(for: "launcher.open", settings: proposed).status == .unregisteredShortcut)
}

@Test func suggestedHyperLayoutAssignsTToTipAndRetiresTheOldTerminalBinding() throws {
    let registry = ModuleRegistry.builtIn
    let hyperT = try GlacierShortcutChord(keyCode: 17, modifiers: [.command, .option, .control, .shift])
    let fresh = try SuggestedHyperPreset.applying(to: GlacierSettings())
    #expect(fresh.shortcuts["native.terminal"] == nil)
    #expect(registry.resolveShortcut(hyperT, settings: fresh, registered: []).status == .unregisteredShortcut)

    var previous = GlacierSettings()
    previous.shortcuts["native.terminal"] = .init(enabled: true, chord: hyperT)
    let reloaded = try SuggestedHyperPreset.applying(to: previous)
    #expect(reloaded.shortcuts == fresh.shortcuts)
    #expect(registry.resolveShortcut(hyperT, settings: reloaded, registered: ["tool.tip"]) ==
        .init(actionID: "tool.tip", status: .available))
}

@Test func suggestedHyperLayoutClearsDisabledTerminalTAndOtherPresetCollisions() throws {
    let modifiers: [GlacierShortcutModifier] = [.command, .option, .control, .shift]
    var settings = GlacierSettings()
    settings.shortcuts["native.terminal"] = .init(enabled: false, chord: try .init(keyCode: 17, modifiers: modifiers))
    let disabled = try SuggestedHyperPreset.applying(to: settings)
    #expect(disabled.shortcuts["native.terminal"] == nil)

    let hyperR = try GlacierShortcutChord(keyCode: 15, modifiers: modifiers)
    settings.shortcuts["native.terminal"] = .init(enabled: true, chord: hyperR)
    let proposed = try SuggestedHyperPreset.applying(to: settings)
    #expect(proposed.shortcuts["native.terminal"] == nil)
    #expect(proposed.shortcuts["native.reveal"]?.chord == hyperR)
    #expect(ModuleRegistry.builtIn.shortcutConflicts(settings: proposed).isEmpty)
}

@Test func suggestedHyperLayoutPreservesANonconflictingTerminalShortcut() throws {
    let custom = try GlacierShortcutChord(keyCode: 17, modifiers: [.control, .option])
    var settings = GlacierSettings()
    settings.shortcuts["native.terminal"] = .init(enabled: true, chord: custom)
    let proposed = try SuggestedHyperPreset.applying(to: settings)
    #expect(proposed.shortcuts["native.terminal"] == settings.shortcuts["native.terminal"])
    #expect(ModuleRegistry.builtIn.shortcutConflicts(settings: proposed).isEmpty)
}

@Test func textCleanupActionsAreLocalAndOnlyTheShortcutRequiresOptIn() throws {
    let registry = ModuleRegistry.builtIn
    var settings = GlacierSettings()
    settings.ai.offline = true
    settings.ai.paused = true
    #expect(registry.descriptor(for: "native.plain-text")?.title == "Plain text")
    #expect(registry.resolveSlash("/keepfirst", settings: settings) ==
        .init(actionID: "command.keepfirst", status: .available))
    #expect(registry.shortcutState(for: "native.plain-text", settings: settings).status == .disabledShortcut)
    settings = try SuggestedHyperPreset.applying(to: settings)
    #expect(settings.shortcuts["native.plain-text"]?.chord ==
        (try GlacierShortcutChord(keyCode: 29, modifiers: [.command, .option, .control, .shift])))
    #expect(settings.shortcuts["command.keepfirst"] == nil)
    settings.modules["text-cleanup"] = .init(enabled: false)
    #expect(registry.resolveAction("native.plain-text", settings: settings).status == .disabledModule)
    #expect(registry.resolveSlash("/keepfirst", settings: settings).status == .disabledModule)
}
