import AppKit
import Foundation
import GlacierConfiguration
import GlacierConnections
@testable import GlacierRuntime
import GlacierWorkspace
import HyperOverlayRuntime
import OmniAdapters
import OmniCore
import OmniModels
import OmniPresentation
import Testing

private let syntheticDOI = "10.2345/synthetic-paper"
private let syntheticRecord = PaperRecord(doi: syntheticDOI, title: "Synthetic Graphs",
    authors: [PaperAuthor(given: "Taylor", family: "River")], year: 2020, kind: .article, details: .openAlex)

private struct PaperTestKey: PaperKeyStoring {
    func hasKey() -> Bool { true }
    func read() -> String? { "synthetic-test-key" }
    func save(_ key: String) throws { throw CancellationError() }
    func remove() throws { throw CancellationError() }
}

private actor PaperTestTransport: ConnectionNetworkTransport {
    private static let openAlexRecord = """
        {"id":"https://openalex.org/W12345","doi":"https://doi.org/10.2345/synthetic-paper",
         "title":"Synthetic Graphs","publication_year":2020,"cited_by_count":27,"type":"article",
         "authorships":[{"author":{"display_name":"Taylor River"}}]}
        """
    private static let crossrefRecord = #"{"message":{"DOI":"10.2345/synthetic-paper","title":["Synthetic Graphs"],"type":"journal-article","author":[{"family":"River","given":"Taylor"}],"issued":{"date-parts":[[2020]]},"page":"1-9"}}"#
    private(set) var requests: [URLRequest] = []
    private(set) var registryRequests: [URLRequest] = []
    private var pending: CheckedContinuation<Void, Never>?
    private let holdFirstRequest: Bool
    private let allowModel: Bool

    init(holdFirstRequest: Bool = false, allowModel: Bool = false) {
        self.holdFirstRequest = holdFirstRequest
        self.allowModel = allowModel
    }

    func exchange(_ request: URLRequest) async throws -> ModelHTTPExchange {
        requests.append(request)
        guard let url = request.url else { throw ConnectionError.unsafeDestination }
        if url.host == "api.openalex.org" || url.host == "api.crossref.org" {
            registryRequests.append(request)
            if holdFirstRequest, registryRequests.count == 1 {
                await withCheckedContinuation { pending = $0 }
            }
        }
        switch (request.httpMethod, url.host) {
        case ("GET", "api.openalex.org"):
            if url.path.hasPrefix("/works/https://doi.org/") { return Self.reply(Self.openAlexRecord) }
            let filter = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "filter" }?.value
            if filter?.contains("raw_author_name.search:river") == true {
                return Self.reply("{\"results\":[\(Self.openAlexRecord)],\"meta\":{\"count\":1}}")
            }
            return Self.reply(#"{"results":[],"meta":{"count":0}}"#)
        case ("GET", "api.crossref.org"):
            return url.path == "/works/\(syntheticDOI)" ? Self.reply(Self.crossrefRecord) : Self.reply(#"{"message":{"items":[]}}"#)
        case ("GET", "127.0.0.1") where url.path == "/api/tags":
            return Self.reply(#"{"models":[{"model":"qwen3:8b"}]}"#)
        case ("POST", "127.0.0.1") where allowModel:
            return Self.reply(#"{"model":"qwen3:8b","response":"{\"search\":\"river 2020 synthetic\"}","done":true,"prompt_eval_count":10,"eval_count":8}"#)
        default:
            throw ConnectionError.unsafeDestination
        }
    }

    func stream(_ request: URLRequest) async throws -> ModelHTTPByteStream {
        throw ConnectionError.unsafeDestination
    }

    var isHolding: Bool { pending != nil }

    func release() {
        pending?.resume()
        pending = nil
    }

    private static func reply(_ body: String) -> ModelHTTPExchange {
        ModelHTTPExchange(statusCode: 200, body: Data(body.utf8))
    }
}

@MainActor private func paperComposition(root: URL, network: PaperTestTransport,
                                         keys: (any PaperKeyStoring)? = PaperTestKey()) async throws -> GlacierComposition {
    _ = NSApplication.shared
    let paths = try GlacierPaths(home: root, supportOverride: root.appendingPathComponent("Glacier"))
    return try await GlacierComposition.make(paths: paths, home: root, hostActions: GlacierHostActions(),
        applicationRoots: [], network: network, paperKeys: keys, platform: RecordingPlatformAdapter(),
        fileEffect: { _, _ in throw CancellationError() })
}

@MainActor private func editPaperPad(_ pad: OmniCommandPadViewController, _ text: String) {
    pad.loadViewIfNeeded()
    pad.editor.string = text
    pad.textDidChange(Notification(name: NSText.didChangeNotification, object: pad.editor))
    pad.editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
}

@MainActor private func pressPaperTab(_ pad: OmniCommandPadViewController) throws {
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
    pad.editor.keyDown(with: event)
}

@MainActor private func waitForPaper(_ predicate: () async -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while !(await predicate()), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    let satisfied = await predicate()
    try #require(satisfied)
}

@Suite(.serialized)
struct PaperIntegrationTests {
    @Test @MainActor func typedRoutesUseProductionCompositionAndCopyWithoutDurableRuns() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("paper-routes-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let network = PaperTestTransport()
        let app = try await paperComposition(root: root, network: network)
        var copies: [String] = []
        var opened: [URL] = []
        let native = OmniNativeWorkspaceController(environment: app.workspace,
            foreground: ForegroundArbitrator(allowedOverlays: ["omni-editing", "omni-attached", "omni-ephemeral"]),
            presentsInterface: false, notifications: RecordingOmniNotificationClient(availability: .unavailable(reason: "fixture")),
            ownsApplicationMenu: false, pasteboardWriter: { copies.append($0) }, restoreOrigin: {},
            focusOrigin: FocusOriginTracker(frontmostProcessID: { nil }), paperURLOpener: { opened.append($0) })
        native.canInvoke = { app.snapshot.permits($0) }
        defer { native.stop() }
        try native.preferences.update { $0.paperContactEmail = "research+paper@example.test" }

        let pad = native.quickPadController
        editPaperPad(pad, "pa")
        #expect(pad.matchedQuickLaunch?.toolID == "paper")
        try pressPaperTab(pad)
        let tab = try #require(native.paperTool)
        #expect(tab.session.input.isEmpty)
        #expect(tab.viewController.editor.placeholderString == "Author year, title words, or a DOI")
        #expect(await network.registryRequests.isEmpty)
        native.dismissEphemeralTool(restoreFocus: false)

        editPaperPad(pad, "/paper \(syntheticDOI)")
        pad.editor.onSubmit?(.enterShowHere)
        let slash = try #require(native.paperTool)
        #expect(native.visibleEphemeralToolID == "paper")
        #expect(slash.session.input == syntheticDOI)
        try await waitForPaper { slash.session.selectedRow?.meta == .crossref }
        let requests = await network.registryRequests
        #expect(requests.compactMap { $0.url?.host } == ["api.openalex.org", "api.crossref.org"])
        #expect(requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.scheme == "https" })
        #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-test-key")
        #expect(requests.first?.url?.query?.contains("synthetic-test-key") == false)
        #expect(requests.first?.url?.query?.contains("mailto") == false)
        #expect(requests.last?.value(forHTTPHeaderField: "Authorization") == nil)
        let mailto = requests.last?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
            .queryItems?.first { $0.name == "mailto" }?.value
        #expect(mailto == "research+paper@example.test")
        #expect(slash.session.selectedRow?.record.citedBy == 27)
        #expect(slash.session.selectedRow?.record.firstPage == "1")
        slash.session.cycleForm()
        slash.session.cycleForm()
        slash.copyCurrentSelection()
        #expect(copies == ["https://doi.org/\(syntheticDOI)"])
        #expect(native.paperTool == nil)
        #expect(opened.isEmpty)

        let store = PaperLibraryStore(url: try GlacierPaper.libraryURL(environment: app.workspace))
        let record = try #require(try store.load().first?.record)
        #expect(record.citedBy == 27)
        #expect(record.lastPage == "9")
        let relaunch = GlacierPaper.makeSession(environment: app.workspace, preferences: .forEnvironment(app.workspace))
        relaunch.open()
        #expect(relaunch.form == .doi)
        #expect(relaunch.rows.first?.isCopied == true)
        #expect(await app.store.recentRuns(limit: 10).isEmpty)
        _ = await app.service.shutdown()
    }

    @Test @MainActor func offlineAndModuleRevocationCancelPendingRemoteResults() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("paper-revoke-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let network = PaperTestTransport(holdFirstRequest: true)
        let app = try await paperComposition(root: root, network: network)
        let store = PaperLibraryStore(url: try GlacierPaper.libraryURL(environment: app.workspace))
        try store.record(syntheticRecord)
        let native = OmniNativeWorkspaceController(environment: app.workspace,
            foreground: ForegroundArbitrator(allowedOverlays: ["omni-editing", "omni-attached", "omni-ephemeral"]),
            presentsInterface: false, notifications: RecordingOmniNotificationClient(availability: .unavailable(reason: "fixture")),
            ownsApplicationMenu: false, pasteboardWriter: { _ in }, restoreOrigin: {},
            focusOrigin: FocusOriginTracker(frontmostProcessID: { nil }))
        native.canInvoke = { app.snapshot.permits($0) }
        defer { native.stop() }
        #expect(native.beginPaper(input: syntheticDOI))
        let paper = try #require(native.paperTool)
        do { try await waitForPaper { await network.isHolding } }
        catch { await network.release(); throw error }

        var settings = app.snapshot.read()
        settings.ai.offline = true
        await app.applyRuntimePolicy(settings)
        native.refreshActionAvailability()
        #expect(paper.session.isOpen)
        #expect(paper.session.copiedOnly)
        #expect(paper.session.rows.count == 1)
        #expect(paper.session.selectedRow?.isCopied == true)
        #expect(paper.session.selectedDOIURL == nil)
        #expect(!paper.session.isSearching)
        #expect(app.workspace.makePaperRegistry()(nil) == nil)
        settings.modules["paper"] = .init(enabled: false)
        await app.applyRuntimePolicy(settings)
        native.refreshActionAvailability()
        #expect(native.paperTool == nil)
        #expect(!paper.session.isOpen)
        await network.release()

        let pad = native.quickPadController
        editPaperPad(pad, "/paper \(syntheticDOI)")
        pad.editor.onSubmit?(.enterShowHere)
        #expect(native.paperTool == nil)
        #expect(!app.snapshot.permits("command.paper"))
        #expect(!app.snapshot.permits("tool.paper"))
        editPaperPad(pad, "pa")
        #expect(pad.matchedQuickLaunch == nil)
        #expect(await network.registryRequests.count == 1)
        #expect(await app.store.recentRuns(limit: 10).isEmpty)
        _ = await app.service.shutdown()
    }

    @Test @MainActor func optionalModelUsesOnlyTheSavedConnectionAndReturnsARegistryRecord() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("paper-suggestion-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let network = PaperTestTransport(allowModel: true)
        let app = try await paperComposition(root: root, network: network)
        let preferences = OmniPreferencesStore(url: nil)
        let session = GlacierPaper.makeSession(environment: app.workspace, preferences: preferences)
        session.open(input: "a vague description of an article about charts")
        try await waitForPaper { !session.isSearching }
        #expect(session.rows.isEmpty)
        #expect(session.outcome?.suggestedSearch == nil)
        #expect(await network.requests.allSatisfy { $0.httpMethod == "GET" })

        let route = ModelCommandRouteSettings(commandID: "paper.search", savedProfileID: ProviderRuntimeCatalog.localFastProfileID)
        try await app.broker.applySettings(app.connections.runtimeSettings(commands: [route]))
        app.snapshot.setProfiles([route])
        var settings = app.snapshot.read()
        settings.modules["paper"] = .init(automaticRequests: true)
        await app.applyRuntimePolicy(settings)
        session.refreshRequestPolicy()
        try await waitForPaper { !session.isSearching }
        #expect(session.outcome?.suggestedSearch == "river 2020 synthetic")
        #expect(session.selectedRow?.record.title == "Synthetic Graphs")
        let posts = await network.requests.filter { $0.httpMethod == "POST" }
        #expect(posts.compactMap { $0.url?.host } == ["127.0.0.1"])
        #expect(await app.store.recentRuns(limit: 10).isEmpty)
        session.close()
        _ = await app.service.shutdown()
    }

    @Test @MainActor func previewPaperUsesOnlyItsLocalHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("paper-preview-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let network = PaperTestTransport()
        let app = try await paperComposition(root: root, network: network, keys: nil)
        let store = PaperLibraryStore(url: try GlacierPaper.libraryURL(environment: app.workspace))
        try store.record(syntheticRecord)
        let session = GlacierPaper.makeSession(environment: app.workspace, preferences: .forEnvironment(app.workspace))
        session.open(input: syntheticDOI)
        #expect(app.paperKeys == nil)
        #expect(session.selectedRow?.isCopied == true)
        #expect(session.copiedOnly)
        #expect(session.selectedDOIURL == nil)
        #expect(!session.isSearching)
        #expect(await network.requests.isEmpty)
        session.close()
        _ = await app.service.shutdown()
    }
}

@Test func paperModelTransportRejectsAnOptedOutLease() throws {
    var settings = GlacierSettings()
    settings.modules["paper"] = .init(automaticRequests: true)
    let state = RuntimeSnapshot(settings)
    state.setProfiles([.init(commandID: "paper.search", savedProfileID: ProviderRuntimeCatalog.localFastProfileID)])
    let lease = state.modelLease("paper.search")
    let endpoint = try #require(URL(string: "http://127.0.0.1:11434/api/generate"))
    try GlacierModelAuthority.$paperSearchLease.withValue(lease) {
        try state.checkAI(endpoint)
        settings.modules["paper"] = .init(automaticRequests: false)
        state.replace(settings)
        #expect(throws: CancellationError.self) { try state.checkAI(endpoint) }
        settings.modules["paper"] = .init(automaticRequests: true)
        state.replace(settings)
        #expect(throws: CancellationError.self) { try state.checkAI(endpoint) }
    }
    try state.checkAI(endpoint)
}

@Test func paperRefinementUpdatesOnlyItsExactCopyAndPreservesPosition() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("paper-history-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let store = PaperLibraryStore(url: root.appendingPathComponent("copied.json"))
    let first = Date(timeIntervalSinceReferenceDate: 100.5)
    let second = first.addingTimeInterval(0.1)
    var enriched = syntheticRecord
    enriched.firstPage = "1"
    try store.record(syntheticRecord, at: first)
    try store.record(syntheticRecord, at: second)
    #expect(throws: PaperLibraryStoreError.self) { try store.remove(key: syntheticRecord.key, copiedAt: first) }
    try store.refine(enriched, copiedAt: first)
    #expect(try store.load().first?.record.firstPage == nil)
    try store.refine(enriched, copiedAt: second)
    #expect(try store.load().first?.record.firstPage == "1")
    _ = try store.remove(key: syntheticRecord.key)
    try store.refine(enriched, copiedAt: second)
    #expect(try store.load().isEmpty)
    let modes = try FileManager.default.attributesOfItem(atPath: store.url.path)
    #expect((modes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
}
