import AppKit
import Foundation
import GlacierConfiguration
import GlacierConnections
import GlacierModuleKit
import HyperOverlayRuntime
import OmniAdapters
import OmniCore
import OmniModels
import OmniPresentation
import Testing
@testable import GlacierRuntime
@testable import GlacierWorkspace

private struct TipNoSecrets: SecretStore {
    func insert(_ secret: String, account: UUID) throws { throw CancellationError() }
    func read(account: UUID) throws -> String { throw CancellationError() }
    func remove(account: UUID) throws { throw CancellationError() }
}

/// Counts every attempt to reach the network; none is expected.
private final class TipNetworkCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var calls: [String] { lock.withLock { recorded } }
    func record(_ request: URLRequest) { lock.withLock { recorded.append((request.url?.host ?? "?") + (request.url?.path ?? "")) } }
}

private struct TipNoNetwork: ConnectionNetworkTransport {
    let calls: TipNetworkCalls
    func exchange(_ request: URLRequest) async throws -> ModelHTTPExchange { calls.record(request); throw CancellationError() }
    func stream(_ request: URLRequest) async throws -> ModelHTTPByteStream { calls.record(request); throw CancellationError() }
}

private final class TipNoSelection: OmniSelectionSnapshotProvider, @unchecked Sendable {
    func accessibilityPermissionIsGranted() -> Bool { true }
    @MainActor func frontmostApplication() -> OmniSelectionApplication? { nil }
    func selection(in application: OmniSelectionApplication, maximumTextLength: Int) async -> OmniSelectionSourceResult { .empty }
}

@MainActor private final class TipNoLocation: OmniWeatherLocationProviding {
    func locate() async throws -> WeatherPlace { throw WeatherLocationFailure.denied }
    func cancel() {}
}

/// Counts `tip.volley` calls; a held call waits for `release`, ignoring
/// cancellation as a provider that cannot stop would.
private final class TipVolleyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [TipVolleyRequest] = []
    private var holding = false
    var requests: [TipVolleyRequest] { lock.withLock { calls } }
    var isHolding: Bool { lock.withLock { holding } }
    func record(_ request: TipVolleyRequest) { lock.withLock { calls.append(request) } }
    func hold(_ value: Bool) { lock.withLock { holding = value } }
}

private let tipVolley = TipVolley(groups: [
    .init(side: .names, guesses: [TipGuess(term: "Omeprazol", gloss: "acid blocker, PPI"),
                                  TipGuess(term: "Pantoprazol", gloss: "acid blocker, PPI"),
                                  TipGuess(term: "Iberogast", gloss: "herbal, upset stomach")]),
    .init(side: .umbrellas, guesses: [TipGuess(term: "Antazida", gloss: "antacids")]),
    .init(side: .nearby, guesses: [TipGuess(term: "Sodbrennen", gloss: "heartburn")]),
])

private let lensJSON = #"{"name":"Antacids","field":"Pharmacology","definition":"Medicines that neutralise stomach acid.","parents":["Gastrointestinal drugs"],"siblings":["PPIs","H2 blockers"],"children":["Magnesium hydroxide"],"related":["Heartburn"],"nearMisses":[{"name":"PPIs","distinction":"suppress acid production"}]}"#

@MainActor private func pressTab(_ pad: OmniCommandPadViewController) {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                 characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
    pad.editor.keyDown(with: event)
}

@MainActor private func typeInPad(_ pad: OmniCommandPadViewController, _ text: String) {
    pad.loadViewIfNeeded()
    pad.editor.string = text
    pad.editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
    pad.textDidChange(Notification(name: NSText.didChangeNotification))
}

@MainActor private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
}

/// Every tool the controller can show; one tool on screen means one of these.
@MainActor private func visibleTools(_ controller: OmniNativeWorkspaceController) -> [String] {
    let tools: [(String, Bool)] = [
        ("ephemeral", controller.ephemeralTool?.isVisible == true), ("recall", controller.recallTool?.isVisible == true),
        ("emoji", controller.emojiTool?.isVisible == true), ("characters", controller.charactersTool?.isVisible == true),
        ("stash", controller.stashTool?.isVisible == true), ("ratio", controller.ratioTool?.isVisible == true),
        ("map", controller.mapTool?.isVisible == true), ("weather", controller.weatherTool?.isVisible == true),
        ("qr", controller.qrTool?.isVisible == true), ("regex", controller.regexTool?.isVisible == true),
        ("paper", controller.paperTool?.isVisible == true), ("tip", controller.tipTool?.isVisible == true),
    ]
    return tools.filter(\.1).map(\.0)
}

/// The same workspace with no provider runtime: the composition of a host
/// with no model at all.
private func withoutProvider(_ base: GlacierWorkspaceEnvironment) -> GlacierWorkspaceEnvironment {
    GlacierWorkspaceEnvironment(configuration: base.configuration, store: base.store, service: base.service,
        modelGenerating: base.modelGenerating, providerRuntime: nil, platform: base.platform, settings: base.settings,
        stashStack: base.stashStack, findIndex: base.findIndex, isInstalled: base.isInstalled, ownsStatusItem: base.ownsStatusItem,
        usesSampleReplies: base.usesSampleReplies, translationOptions: base.translationOptions, profileID: base.profileID,
        automaticRequestsEnabled: base.automaticRequestsEnabled, shortcutLabel: base.shortcutLabel,
        remoteServicesEnabled: base.remoteServicesEnabled, recallEnvironment: base.recallEnvironment)
}

@Test func tipJoinsTheRegistryAndPolicyWithoutATextRequest() {
    let descriptor = OmniEphemeralToolKind.tip.descriptor
    #expect(descriptor.id == "tip")
    #expect(descriptor.title == "Tip")
    #expect(descriptor.inputPlaceholder == "A few words around it, any language")
    #expect(descriptor.quickLaunch == OmniQuickLaunch(letters: "tt", title: "Tip", toolID: "tip"))
    #expect(descriptor.debounce == OmniEphemeralToolKind.quickQuestion.descriptor.debounce)
    #expect(OmniTip.pause == .milliseconds(350))
    #expect(throws: EphemeralToolFailure.self) { try OmniEphemeralTools.request(for: .tip, text: "book summary thing back") }
    #expect(ModelProviderPolicy.v6.commandIDs.contains("tip.volley"))
    #expect(OmniEphemeralToolKind.quickLaunchRegistry.map(\.letters).last == "tt")
    // The three registration sites all know `tip.volley`.
    #expect(ModuleRegistry.builtIn.descriptor(for: "tool.tip")?.modelCommandID == "tip.volley")
    #expect(ModuleRegistry.builtIn.descriptor(for: "tool.tip")?.networkRequirement == .remoteAI)
    #expect(ProviderRuntimeCatalog.routineCommandIDs.contains("tip.volley"))
    #expect(ProviderRuntimeCatalog.profile(ProviderRuntimeCatalog.cerebrasFastProfileID)?.eligibleCommandIDs.contains("tip.volley") == true)
}

@Test func tipRouteUsesTheExactTokenAndKeepsTheCueLiteral() {
    #expect(OmniTipRoute.cue(in: "/tip") == "")
    #expect(OmniTipRoute.cue(in: "  /tip  medicine de name magen /offline ") == "medicine de name magen /offline")
    #expect(OmniTipRoute.cue(in: "/tipping point") == nil)
    #expect(OmniTipRoute.cue(in: "a /tip") == nil)
}

@Test func tipSettingsRowsCountPicksAndCarryTheFooter() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("glacier-tip-settings-\(UUID().uuidString)/tip/picks.json")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
    let store = TipPickStore(url: url)
    #expect(OmniTip.describePicks(store) == "None yet")
    try store.record(term: "blurb", gloss: nil, cue: "book summary thing back", near: [])
    #expect(OmniTip.describePicks(store) == "1 term")
    try store.record(term: "synopsis", gloss: nil, cue: "plot short", near: [])
    #expect(OmniTip.describePicks(store) == "2 terms")
    try Data("not picks".utf8).write(to: url)
    #expect(OmniTip.describePicks(store) == "Could not read tip/picks.json")
    #expect(OmniTip.settingsFooter == "The words you type are sent to the model. The terms you pick are kept on this Mac.")
    let rows = GlacierSettingsController.tipRows(picks: "2 terms")
    #expect(rows.map(\.text) == ["Tip", "Picked terms: 2 terms", OmniTip.settingsFooter])
    #expect(rows.map(\.bold) == [true, false, false])
}

@Suite(.serialized) struct TipIntegrationTests {
    fileprivate struct Harness {
        let controller: OmniNativeWorkspaceController
        let composition: GlacierComposition
        let environment: GlacierWorkspaceEnvironment
        let counter: TipVolleyCounter
        let network: TipNetworkCalls
        /// Calls made while the fixture was composed, before the test body.
        let networkBaseline: Int
        let copied: () -> [String]
        let restored: () -> Int

        /// Requests made since the test body started.
        var networkSinceStart: [String] { Array(network.calls.dropFirst(networkBaseline)) }

        /// Settings as Settings changes them: the snapshot, then the open surfaces.
        @MainActor func change(_ edit: (inout GlacierSettings) -> Void) async {
            var settings = composition.snapshot.read()
            edit(&settings)
            await composition.applyRuntimePolicy(settings)
            controller.refreshActionAvailability()
        }
    }

    /// The production composition with temporary state, no network and no
    /// keys. Tip and the Concept lens generate automatically unless
    /// `automatic` is false (Glacier's default is off). Readiness is cleared
    /// unless `clearReadiness` is false, since no connection is configured:
    /// availability then follows the module settings alone.
    @MainActor private func withTip(
        automatic: Bool = true,
        lensAutomatic: Bool = true,
        settleNetwork: Bool = false,
        clearReadiness: Bool = true,
        volley: (@Sendable (TipVolleyRequest) throws -> TipVolley)? = { _ in tipVolley },
        workspace: (GlacierWorkspaceEnvironment) -> GlacierWorkspaceEnvironment = { $0 },
        _ body: @MainActor (Harness) async throws -> Void
    ) async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("glacier-tip-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")
        let paths = try GlacierPaths(home: home, supportOverride: root.appendingPathComponent("Glacier"))
        let network = TipNetworkCalls()
        let composition = try await GlacierComposition.make(paths: paths, home: home, hostActions: GlacierHostActions(),
            applicationRoots: [], network: TipNoNetwork(calls: network), secrets: TipNoSecrets(),
            platform: RecordingPlatformAdapter(), fileEffect: { _, _ in throw CancellationError() })
        var settings = composition.snapshot.read()
        settings.modules["tip"] = .init(enabled: true, automaticRequests: automatic)
        settings.modules["concept-lens"] = .init(enabled: true, automaticRequests: lensAutomatic)
        await composition.applyRuntimePolicy(settings)
        if clearReadiness { composition.snapshot.setUnavailable([:]) }
        let environment = workspace(composition.workspace)
        let counter = TipVolleyCounter()
        var copied: [String] = []
        var restored = 0
        var fake: OmniTipSession.Volley?
        if let volley {
            fake = { request, _ in
                counter.record(request)
                while counter.isHolding { try? await Task.sleep(for: .milliseconds(2)) }
                return try volley(request)
            }
        }
        let tipVolleyFake = fake
        let controller = OmniNativeWorkspaceController(
            environment: environment,
            foreground: ForegroundArbitrator(allowedOverlays: ["omni-editing", "omni-attached", "omni-ephemeral", "omni-capture"]),
            presentsInterface: false,
            selectionCapture: NativeSelectionCapture(provider: TipNoSelection()),
            notifications: RecordingOmniNotificationClient(availability: .unavailable(reason: "fixture")),
            ownsApplicationMenu: false,
            pasteboardWriter: { copied.append($0) }, restoreOrigin: { restored += 1 },
            focusOrigin: FocusOriginTracker(frontmostProcessID: { nil }),
            ephemeralProducers: [
                .translation: { _, _ in "1. translated" }, .quickQuestion: { _, _ in "answer" },
                .conceptLens: { _, _ in lensJSON }, .express: { _, _ in "1. said" },
            ],
            mapProducer: { _, _ in OmniMapSamples.document(for: .tree) },
            tipSessionFactory: { OmniTip.makeSession(environment: environment, pause: .zero, volley: tipVolleyFake) },
            weatherSessionFactory: {
                OmniWeatherSession(location: TipNoLocation(), geocode: { _, _ in throw URLError(.notConnectedToInternet) },
                                   forecast: { _ in throw URLError(.notConnectedToInternet) })
            }
        )
        controller.canInvoke = { composition.snapshot.permits($0) }
        if settleNetwork {
            // The idle fixture checks the loopback model service on its own
            // (before any Tip action); let that land before the baseline.
            for _ in 0..<50 where network.calls.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            try await Task.sleep(for: .milliseconds(30))
        }
        let harness = Harness(controller: controller, composition: composition, environment: environment, counter: counter,
                              network: network, networkBaseline: network.calls.count, copied: { copied }, restored: { restored })
        do {
            try await body(harness)
        } catch {
            controller.stop()
            _ = await composition.service.shutdown()
            throw error
        }
        controller.stop()
        _ = await composition.service.shutdown()
    }

    @Test @MainActor func tipOpensFromSlashRouteAndFromTtAbbreviation() async throws {
        try await withTip(settleNetwork: true) { h in
            let controller = h.controller
            let pad = controller.quickPadController
            pad.loadViewIfNeeded()
            typeInPad(pad, "/tip medicine de name magen")
            #expect(pad.footerState.routeLine == .outcome("Tip · opens native panel"))
            let beforeTip = h.network.calls.count
            pad.editor.onSubmit?(.enterShowHere)
            let slash = try #require(controller.tipTool)
            #expect(controller.visibleEphemeralToolID == "tip")
            #expect(slash.session.input == "medicine de name magen")
            try await waitUntil { !slash.session.cells.isEmpty }
            #expect(h.counter.requests.first == TipVolleyRequest(cue: "medicine de name magen", near: [], not: []))
            #expect(h.network.calls.count == beforeTip, "opening Tip and its volley reach no network: \(h.network.calls)")
            controller.dismissEphemeralTool(restoreFocus: false)
            #expect(controller.tipTool == nil && !slash.session.isOpen)

            typeInPad(pad, "tt")
            #expect(pad.matchedQuickLaunch?.toolID == "tip")
            #expect(pad.matchedQuickLaunch?.title == "Tip")
            pressTab(pad)
            let tab = try #require(controller.tipTool)
            #expect(tab.session.input.isEmpty)
            #expect(tab.session.cells.isEmpty && tab.viewController.gridView.cellViews.isEmpty, "opened empty: no result region")
            #expect(tab.viewController.editor.placeholderString == "A few words around it, any language")
            #expect(tab.viewController.toolPill.title == "Tip")
            #expect(pad.editor.string.isEmpty)
            #expect(h.copied().isEmpty)
            #expect(await h.environment.store.recentRuns(limit: 10).isEmpty)
            // Typing in the pad may run its own route check (a loopback model-list
            // probe); nothing else, and never the cue.
            #expect(h.networkSinceStart.allSatisfy { $0 == "127.0.0.1/api/tags" }, "\(h.networkSinceStart)")
        }
    }

    @Test @MainActor func tabHandsTheTermToTheLensAndEscReturnsOnceThenCloses() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.session.select(3)
            #expect(tip.session.selectedCell?.term == "Antazida")
            let cells = tip.session.cells
            let panel = tip.panel

            tip.viewController.editor.insertTab(nil)
            let lens = try #require(controller.ephemeralTool)
            #expect(lens.session.descriptor.id == "concept-lens")
            #expect(lens.session.input == "Antazida")
            #expect(lens.viewController.origin == OmniToolOrigin(tool: "Tip", detail: "medicine de name magen"))
            #expect(!lens.viewController.originChip.isHidden)
            #expect(lens.viewController.provenance == nil)
            #expect(lens.viewController.keyHintsView.hints.last == .init("esc", "Back to Tip"))
            #expect(lens.panel === panel, "the lens opens in Tip's panel")
            #expect(controller.tipTool == nil && controller.parkedTip === tip)
            #expect(visibleTools(controller) == ["ephemeral"])
            #expect(controller.visibleEphemeralToolID == "concept-lens")
            try await waitUntil { lens.session.conceptLens != nil }
            #expect(lens.session.conceptLens?.map != nil, "the lens runs as usual")

            lens.viewController.editor.onEscape?()
            #expect(controller.tipTool === tip && controller.parkedTip == nil)
            #expect(controller.ephemeralTool == nil && !lens.session.isOpen)
            #expect(visibleTools(controller) == ["tip"])
            #expect(tip.panel === panel && panel?.contentViewController === tip.viewController)
            #expect(tip.session.input == "medicine de name magen")
            #expect(tip.session.cells == cells && tip.session.selectedCell?.term == "Antazida")
            #expect(!tip.session.isDimmed && !tip.session.isRequesting)
            try await Task.sleep(for: .milliseconds(30))
            #expect(h.counter.requests.count == 1, "no new request on return")
            #expect(h.restored() == 0)

            tip.viewController.editor.onEscape?()
            #expect(controller.tipTool == nil && !tip.session.isOpen)
            #expect(visibleTools(controller).isEmpty)
            #expect(h.restored() == 1)
        }
    }

    @Test @MainActor func aLensOpenedTheOrdinaryWayIsUnchanged() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(await controller.beginEphemeralTool(.conceptLens))
            let lens = try #require(controller.ephemeralTool)
            #expect(lens.viewController.origin == nil && lens.viewController.originChip.isHidden)
            #expect(lens.viewController.keyHintsView.hints.last == .init("esc", "Close"))
            lens.viewController.editor.onEscape?()
            #expect(controller.ephemeralTool == nil && visibleTools(controller).isEmpty)
            #expect(h.restored() == 1)
        }
    }

    @Test @MainActor func anotherToolOrClickAwayFromTheTipLensDiscardsTip() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            var tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            #expect(controller.parkedTip === tip)
            #expect(await controller.beginEphemeralTool(.translation))
            #expect(controller.parkedTip == nil && !tip.session.isOpen)
            #expect(controller.ephemeralTool?.session.descriptor.id == "translate")
            #expect(controller.ephemeralTool?.session.input == "Omeprazol", "the lens's field travels as any lens field does")
            #expect(visibleTools(controller) == ["ephemeral"])

            #expect(controller.beginTip(input: "medicine de name magen"))
            tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            let lens = try #require(controller.ephemeralTool)
            lens.onFocusLost?()
            #expect(controller.parkedTip == nil && controller.ephemeralTool == nil && !tip.session.isOpen)
            #expect(visibleTools(controller).isEmpty)
        }
    }

    @Test @MainActor func tipAndEveryOtherToolLeaveOneToolOnScreen() async throws {
        try await withTip { h in
            let controller = h.controller
            for kind in OmniEphemeralToolKind.allCases where kind != .tip {
                #expect(controller.beginTip(input: "medicine de name magen"))
                let tip = try #require(controller.tipTool)
                #expect(visibleTools(controller) == ["tip"], "Tip after \(kind)")
                #expect(await controller.beginEphemeralTool(kind), "\(kind) from Tip")
                #expect(visibleTools(controller).count == 1, "\(kind) from Tip: \(visibleTools(controller))")
                #expect(controller.visibleEphemeralToolID == kind.descriptor.id)
                #expect(controller.tipTool == nil && !tip.session.isOpen)
                if let field = controller.ephemeralTool?.session.input {
                    #expect(field.isEmpty, "a Tip cue is not carried into \(kind)")
                }
                #expect(controller.beginTip(input: "medicine de name magen"))
                #expect(visibleTools(controller) == ["tip"], "Tip from \(kind)")
                controller.dismissEphemeralTool(restoreFocus: false)
                #expect(visibleTools(controller).isEmpty)
            }
        }
    }

    @Test @MainActor func copyUsesThePasteboardSeamKeepsThePickAndAnOverlappingCueAnswersAtOnce() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "book summary thing back"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.session.select(1)
            let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                         characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            tip.viewController.editor.keyDown(with: enter)
            #expect(h.copied() == ["Pantoprazol"])
            #expect(controller.tipTool == nil && h.restored() == 1)
            let url = try #require(OmniTip.picksURL(environment: h.environment))
            // Under Glacier's own support root, in a private file.
            #expect(url.resolvingSymlinksInPath().path
                    == h.composition.paths.support.appendingPathComponent("tip/picks.json").resolvingSymlinksInPath().path)
            #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
            let picks = try TipPickStore(url: url).load()
            #expect(picks.map(\.term) == ["Pantoprazol"])
            #expect(picks.first?.cue == "book summary thing back" && picks.first?.gloss == "acid blocker, PPI")
            #expect(OmniTip.picksStatus(environment: h.environment) == "1 term")

            #expect(controller.beginTip(input: "summary of a book"))
            let again = try #require(controller.tipTool)
            #expect(again.session.cells.first?.term == "Pantoprazol", "Picked answers before the model")
            #expect(again.session.groups.first?.label == "Picked")
            #expect(again.session.summaryLine == "Pantoprazol · picked before")
        }
    }

    @Test @MainActor func noProviderShowsTheFixedMissingConnectionMessageAndPickedStillWorks() async throws {
        try await withTip(settleNetwork: true, volley: nil, workspace: withoutProvider) { h in
            let url = try #require(OmniTip.picksURL(environment: h.environment))
            try TipPickStore(url: url).record(term: "blurb", gloss: "back-cover summary", cue: "book summary thing back", near: [])
            #expect(h.controller.beginTip(input: "book cover text"))
            let tip = try #require(h.controller.tipTool)
            #expect(tip.session.cells.map(\.term) == ["blurb"])
            try await waitUntil { tip.session.failure != nil }
            #expect(tip.session.failure == "Tip needs a configured language provider. Your picks still answer.")
            #expect(tip.session.failure == OmniEphemeralToolKind.tip.missingConnectionMessage)
            #expect(tip.session.cells.map(\.term) == ["blurb"])
            #expect(tip.viewController.routeLabel.toolTip == tip.session.failure)
            #expect(tip.viewController.routeLabel.stringValue == "● blurb · picked before")
            #expect(h.networkSinceStart.isEmpty, "Tip's request path sends and probes nothing: \(h.networkSinceStart)")
        }
    }

    @Test @MainActor func anUnconfiguredConnectionNamesNoRawProviderText() async throws {
        // The real broker with no connection configured: a fixed reason, never the cue.
        try await withTip(settleNetwork: true, volley: nil) { h in
            #expect(h.controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(h.controller.tipTool)
            try await waitUntil { tip.session.failure != nil }
            let failure = try #require(tip.session.failure)
            // The default connection is off: the broker's fixed wording, never its detail.
            #expect(failure == "Cerebras: connection is off.")
            #expect(!tip.session.canRetry)
            #expect(!failure.contains("magen"))
            #expect(tip.session.cells.isEmpty && tip.session.summaryLine == "No guesses")
            #expect(h.networkSinceStart.isEmpty, "Tip's request path sends and probes nothing: \(h.networkSinceStart)")
        }
    }

    @Test @MainActor func aStaleLensReturnLeavesTheCurrentToolAlone() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            let lens = try #require(controller.ephemeralTool)
            let returnToTip = try #require(lens.onReturnRequested)
            #expect(await controller.beginEphemeralTool(.translation))
            let translate = try #require(controller.ephemeralTool)
            returnToTip()
            #expect(controller.ephemeralTool === translate && translate.isVisible)
            #expect(visibleTools(controller) == ["ephemeral"] && controller.tipTool == nil)
        }
    }

    @Test @MainActor func aPickThatCannotBeWrittenIsReportedNotSwallowed() async throws {
        try await withTip { h in
            let url = try #require(OmniTip.picksURL(environment: h.environment))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("not picks".utf8).write(to: url)
            var reported: [String] = []
            let session = OmniTip.makeSession(environment: h.environment, pause: .zero, volley: { _, _ in tipVolley },
                                              pickNotKept: { reported.append(String(describing: $0)) })
            session.open(input: "medicine de name magen")
            try await waitUntil { !session.cells.isEmpty }
            session.noteCopied()
            #expect(reported == [TipPickStoreError.malformed.description])
            #expect(!reported.joined().contains("Omeprazol"), "the report names no term")
            session.close()
        }
    }

    @Test @MainActor func aMalformedPicksFileIsReportedAndNeverReplaced() async throws {
        try await withTip { h in
            let url = try #require(OmniTip.picksURL(environment: h.environment))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let garbage = Data("not picks".utf8)
            try garbage.write(to: url)
            #expect(OmniTip.picksStatus(environment: h.environment) == "Could not read tip/picks.json")
            #expect(h.controller.beginTip())
            let tip = try #require(h.controller.tipTool)
            #expect(tip.session.warning == "Could not read your picks. Check tip/picks.json.")
            tip.session.inputChanged("medicine de name magen")
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.copyCurrentSelection()
            #expect(h.copied() == ["Omeprazol"])
            #expect(try Data(contentsOf: url) == garbage)
        }
    }

    // MARK: Glacier's availability rules

    @Test @MainActor func tipModuleOffClosesTypedSlashAndShortcutRoutes() async throws {
        try await withTip { h in
            let controller = h.controller
            let pad = controller.quickPadController
            pad.loadViewIfNeeded()
            await h.change { $0.modules["tip"] = .init(enabled: false, automaticRequests: true) }
            #expect(!h.composition.snapshot.permits("tool.tip"))
            #expect(!h.composition.snapshot.permits("command.tip"))
            #expect(!pad.quickLaunchTools.contains { $0.toolID == "tip" }, "tt is not offered")
            typeInPad(pad, "tt")
            #expect(pad.matchedQuickLaunch == nil)
            #expect(!controller.beginQuickLaunch(.tip))
            #expect(!(await controller.beginEphemeralTool(.tip)), "the shortcut route")
            #expect(!controller.beginTip(input: "medicine de name magen"))

            // The `/tip` completion follows `tool.tip` too (OmniCommandPadTests).
            typeInPad(pad, "/tip medicine de name magen")
            #expect(pad.footerState.routeLine == .attention("Tip is unavailable. See Settings."))
            #expect(!pad.footerState.runEnabled)
            pad.editor.onSubmit?(.enterShowHere)
            #expect(controller.tipTool == nil && visibleTools(controller).isEmpty)
            #expect(pad.footerState.routeLine == .notice("Tip is unavailable. See Settings."))
            #expect(h.counter.requests.isEmpty)

            await h.change { $0.modules["tip"] = .init(enabled: true, automaticRequests: true) }
            #expect(pad.quickLaunchTools.contains { $0.toolID == "tip" })
            #expect(h.composition.snapshot.permits("command.tip"))
            typeInPad(pad, "tt")
            #expect(pad.matchedQuickLaunch?.toolID == "tip")
        }
    }

    @Test @MainActor func tipModuleOffClosesAnOpenTipAndDropsTheRequestInFlight() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            h.counter.hold(true)
            tip.session.inputChanged("medicine de name magen tablets")
            try await waitUntil { tip.session.isRequesting }
            await h.change { $0.modules["tip"] = .init(enabled: false, automaticRequests: true) }
            #expect(controller.tipTool == nil && !tip.session.isOpen)
            #expect(visibleTools(controller).isEmpty)
            h.counter.hold(false)
            try await Task.sleep(for: .milliseconds(40))
            #expect(tip.session.cells.isEmpty && !tip.session.isRequesting, "the late reply never lands")
            #expect(h.copied().isEmpty)
        }
    }

    @Test @MainActor func tipModuleOffDiscardsAParkedTipAndTheLensClosesOnEsc() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            let lens = try #require(controller.ephemeralTool)
            #expect(controller.parkedTip === tip)
            await h.change { $0.modules["tip"] = .init(enabled: false, automaticRequests: true) }
            #expect(controller.parkedTip == nil && !tip.session.isOpen)
            #expect(controller.ephemeralTool === lens && lens.isVisible, "the lens itself is still available")
            #expect(lens.viewController.origin == nil && lens.viewController.originChip.isHidden)
            #expect(lens.viewController.keyHintsView.hints.last == .init("esc", "Close"))
            lens.viewController.editor.onEscape?()
            #expect(controller.ephemeralTool == nil && controller.tipTool == nil)
            #expect(visibleTools(controller).isEmpty)
            #expect(h.restored() == 1)
        }
    }

    /// The real readiness path, as on first run: Tip's module is on, but no
    /// connection is ready for its model. Nothing claims the module is off or
    /// that picks still answer; the pad says Tip will not open, and why to look.
    @Test @MainActor func withNoReadyConnectionThePadTellsTheTruthAboutTip() async throws {
        try await withTip(clearReadiness: false, volley: nil) { h in
            let controller = h.controller
            let pad = controller.quickPadController
            pad.loadViewIfNeeded()
            #expect(h.composition.snapshot.read().modules["tip"]?.enabled == true, "the module is on")
            #expect(!h.composition.snapshot.permits("tool.tip"), "no connection is ready for Tip's model")
            #expect(h.composition.snapshot.unavailableActions()["tool.tip"] != nil)
            #expect(!pad.quickLaunchTools.contains { $0.toolID == "tip" })
            #expect(!controller.beginTip(input: "medicine de name magen"))
            #expect(!(await controller.beginEphemeralTool(.tip)))

            typeInPad(pad, "/tip medicine de name magen")
            #expect(pad.footerState.routeLine == .attention("Tip is unavailable. See Settings."))
            #expect(!pad.footerState.runEnabled && !pad.footerState.submits)
            pad.editor.onSubmit?(.enterShowHere)
            #expect(controller.tipTool == nil && visibleTools(controller).isEmpty)
            #expect(pad.footerState.routeLine == .notice("Tip is unavailable. See Settings."))
            #expect(h.counter.requests.isEmpty)
        }
    }

    @Test @MainActor func lensModuleOffWhileTipIsParkedReturnsToTip() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.session.select(3)
            let cells = tip.session.cells
            let panel = tip.panel
            tip.requestLens()
            let lens = try #require(controller.ephemeralTool)
            #expect(controller.parkedTip === tip)
            await h.change { $0.modules["concept-lens"] = .init(enabled: false, automaticRequests: true) }
            #expect(controller.ephemeralTool == nil && !lens.session.isOpen, "the unavailable lens goes")
            #expect(controller.tipTool === tip && controller.parkedTip == nil && tip.isVisible, "Tip, still available, comes back")
            #expect(tip.panel === panel)
            #expect(tip.session.cells == cells && tip.session.selectedCell?.term == "Antazida")
            #expect(visibleTools(controller) == ["tip"])
            #expect(!tip.viewController.keyHintsView.hints.contains(.init("⇥", "Lens")))
            try await Task.sleep(for: .milliseconds(30))
            #expect(h.counter.requests.count == 1, "no request for what is on screen")
        }
    }

    @Test @MainActor func lensAndTipModulesOffTogetherDiscardTheParkedTip() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            #expect(controller.parkedTip === tip)
            await h.change {
                $0.modules["concept-lens"] = .init(enabled: false, automaticRequests: true)
                $0.modules["tip"] = .init(enabled: false, automaticRequests: true)
            }
            #expect(controller.ephemeralTool == nil && controller.tipTool == nil && controller.parkedTip == nil)
            #expect(!tip.session.isOpen && visibleTools(controller).isEmpty)
        }
    }

    @Test @MainActor func settingsRowsCountThePicksAnewOnEveryRead() async throws {
        // `GlacierSettingsController.show()` refreshes, and `refresh()` builds
        // Tip's rows from `tipRows(environment:)`; the controller itself needs a
        // running desktop owner, so this drives the function it calls.
        try await withTip { h in
            #expect(GlacierSettingsController.tipRows(environment: h.environment).map(\.text)
                    == ["Tip", "Picked terms: None yet", OmniTip.settingsFooter])
            let url = try #require(OmniTip.picksURL(environment: h.environment))
            try TipPickStore(url: url).record(term: "blurb", gloss: nil, cue: "book summary thing back", near: [])
            #expect(GlacierSettingsController.tipRows(environment: h.environment)[1].text == "Picked terms: 1 term")
            try TipPickStore(url: url).record(term: "synopsis", gloss: nil, cue: "plot short", near: [])
            #expect(GlacierSettingsController.tipRows(environment: h.environment)[1].text == "Picked terms: 2 terms")
        }
    }

    @Test @MainActor func lensModuleOffKeepsTipInItsPanelAndHidesTheLensHint() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            #expect(tip.viewController.keyHintsView.hints.contains(.init("⇥", "Lens")))
            await h.change { $0.modules["concept-lens"] = .init(enabled: false, automaticRequests: true) }
            #expect(controller.tipTool === tip && tip.isVisible)
            #expect(!tip.viewController.keyHintsView.hints.contains(.init("⇥", "Lens")))
            tip.viewController.editor.insertTab(nil)
            #expect(controller.tipTool === tip && controller.parkedTip == nil && controller.ephemeralTool == nil)
            #expect(tip.session.isOpen && tip.session.input == "medicine de name magen")
        }
    }

    @Test @MainActor func modelSessionInvalidationClosesTipAndALensOpenedFromIt() async throws {
        try await withTip { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            var tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            controller.invalidateModelSessions()
            #expect(controller.tipTool == nil && !tip.session.isOpen)

            #expect(controller.beginTip(input: "medicine de name magen"))
            tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.requestLens()
            #expect(controller.parkedTip === tip)
            controller.invalidateModelSessions()
            #expect(controller.ephemeralTool == nil && controller.parkedTip == nil && !tip.session.isOpen)
            #expect(visibleTools(controller).isEmpty)
        }
    }

    @Test @MainActor func manualModeIsTheDefaultAndCommandReturnAsks() async throws {
        try await withTip(automatic: false) { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await Task.sleep(for: .milliseconds(40))
            #expect(h.counter.requests.isEmpty, "nothing leaves while automatic requests are off")
            #expect(tip.viewController.keyHintsView.hints == [.init("↩", "Guess"), .init("⌘↩", "Guess")])
            let commandReturn = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0,
                                                 context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
            tip.viewController.editor.keyDown(with: commandReturn)
            try await waitUntil { !tip.session.cells.isEmpty }
            #expect(h.counter.requests.count == 1)

            // Turning automatic requests on asks for a cue that is waiting.
            tip.session.inputChanged("medicine de name magen tablets")
            #expect(tip.session.isDimmed)
            await h.change { $0.modules["tip"] = .init(enabled: true, automaticRequests: true) }
            try await waitUntil { !tip.session.isDimmed }
            #expect(h.counter.requests.map(\.cue) == ["medicine de name magen", "medicine de name magen tablets"])
        }
    }

    @Test @MainActor func aLensInItsDefaultManualModeOpensWaitingAndEscStillReturns() async throws {
        try await withTip(lensAutomatic: false) { h in
            let controller = h.controller
            #expect(controller.beginTip(input: "medicine de name magen"))
            let tip = try #require(controller.tipTool)
            try await waitUntil { !tip.session.cells.isEmpty }
            tip.session.select(3)
            let cells = tip.session.cells
            tip.viewController.editor.insertTab(nil)
            let lens = try #require(controller.ephemeralTool)
            #expect(lens.session.input == "Antazida")
            try await Task.sleep(for: .milliseconds(40))
            #expect(lens.session.conceptLens == nil && lens.session.phase == .empty, "an ordinary manual lens waits for ↩")
            #expect(lens.viewController.keyHintsView.hints.first == .init("↩", "Generate"))
            #expect(lens.viewController.keyHintsView.hints.last == .init("esc", "Back to Tip"))
            lens.viewController.editor.onEscape?()
            #expect(controller.tipTool === tip && controller.ephemeralTool == nil)
            #expect(tip.session.cells == cells && tip.session.selectedCell?.term == "Antazida")
            #expect(h.counter.requests.count == 1)
        }
    }
}

/// A local model on the loopback service: answers the model list and one
/// generation with a JSON volley, and keeps what it was sent.
private actor TipLocalModel: ConnectionNetworkTransport {
    private var bodies: [String] = []
    private var tags = 0

    func exchange(_ request: URLRequest) async throws -> ModelHTTPExchange {
        guard let url = request.url, url.host == "127.0.0.1" || url.host == "localhost" else { throw ConnectionError.unsafeDestination }
        if request.httpMethod == "GET", url.path.hasSuffix("/api/tags") {
            tags += 1
            return ModelHTTPExchange(statusCode: 200, body: Data(#"{"models":[{"model":"qwen3:8b"}]}"#.utf8))
        }
        guard request.httpMethod == "POST", url.path.hasSuffix("/api/generate") else { throw ConnectionError.unsafeDestination }
        bodies.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self))
        let volley = #"{"names":[{"t":"Omeprazol","g":"acid blocker, PPI"},{"t":"Pantoprazol","g":"acid blocker"}],"words":[{"t":"Magenmittel","g":"stomach remedy"}],"umbrellas":[{"t":"Antazida","g":"antacids"}],"nearby":[{"t":"Sodbrennen","g":"heartburn"}]}"#
        let object: [String: Any] = ["model": "qwen3:8b", "response": volley, "done": true, "prompt_eval_count": 8, "eval_count": 6]
        return ModelHTTPExchange(statusCode: 200, body: try JSONSerialization.data(withJSONObject: object))
    }

    func stream(_ request: URLRequest) async throws -> ModelHTTPByteStream { throw ConnectionError.unsafeDestination }

    var generateBodies: [String] { bodies }
    var tagProbes: Int { tags }
}

/// The working path end to end: Tip's chosen profile readies `tool.tip`, the
/// real broker routes `tip.volley` to it, the request carries the cue and the
/// validated volley lands.
@Test @MainActor func aConfiguredLocalModelAnswersTipThroughTheRealBroker() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("glacier-tip-local-\(UUID())").resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let network = TipLocalModel()
    let paths = try GlacierPaths(home: root, supportOverride: root.appendingPathComponent("Glacier"))
    let composition = try await GlacierComposition.make(paths: paths, home: root, hostActions: GlacierHostActions(),
        applicationRoots: [], network: network, secrets: TipNoSecrets(),
        platform: RecordingPlatformAdapter(), fileEffect: { _, _ in throw CancellationError() })
    #expect(!composition.snapshot.permits("tool.tip"), "no ready connection: Tip is unavailable")
    let route = ModelCommandRouteSettings(commandID: "tip.volley", savedProfileID: ProviderRuntimeCatalog.localFastProfileID)
    let candidate = await composition.connections.runtimeSettings(commands: [route])
    try await composition.broker.applySettings(candidate)
    composition.snapshot.setProfiles([route])
    await composition.refreshReadiness()
    var settings = composition.snapshot.read()
    settings.modules["tip"] = .init(enabled: true, automaticRequests: true)
    await composition.applyRuntimePolicy(settings)
    #expect(composition.snapshot.permits("tool.tip"), "readiness follows the profile chosen for tip.volley")
    #expect(composition.snapshot.permits("command.tip"))

    let session = OmniTip.makeSession(environment: composition.workspace, pause: .zero)
    session.open(input: "medicine de name magen")
    for _ in 0..<400 where session.cells.isEmpty && session.failure == nil { try await Task.sleep(for: .milliseconds(5)) }
    #expect(session.failure == nil, "\(session.failure ?? "")")
    #expect(session.cells.map(\.term) == ["Omeprazol", "Pantoprazol", "Magenmittel", "Antazida", "Sodbrennen"])
    let bodies = await network.generateBodies
    #expect(bodies.count == 1)
    #expect(bodies.first?.contains("medicine de name magen") == true, "the cue goes to the chosen local model")
    session.close()
    _ = await composition.service.shutdown()
}
