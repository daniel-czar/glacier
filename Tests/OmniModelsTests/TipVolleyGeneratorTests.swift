import Foundation
import OmniCore
import Testing
@testable import OmniModels

private actor ScriptedVolley: ModelGenerating {
    enum Step: Sendable {
        case reply(String)
        case fail
    }

    private let steps: [Step]
    private var received: [ModelGenerationRequest] = []

    init(_ steps: [Step]) { self.steps = steps }

    func requests() -> [ModelGenerationRequest] { received }

    func execute(_ request: ModelGenerationRequest) async throws -> ModelBrokerResult {
        let index = received.count
        received.append(request)
        switch steps[min(index, steps.count - 1)] {
        case .reply(let text):
            return ModelBrokerResult(response: ModelProviderResponse(text: text), record: record(request, .succeeded))
        case .fail:
            throw ModelBrokerError.failed(record(request, .failed))
        }
    }

    private func record(_ request: ModelGenerationRequest, _ outcome: ModelAttemptOutcome) -> ModelExecutionRecord {
        ModelExecutionRecord(
            runtimePolicyVersion: "test", commandID: request.commandID, runID: request.runID, offline: request.offline,
            styleGuide: request.styleGuide, contextGuides: request.contextGuides,
            attempts: [ModelAttemptRecord(providerID: "fixture", providerClass: .localCapable, outcome: outcome,
                                          latencyMilliseconds: 1, usage: ModelUsage(inputTokens: 1, outputTokens: 1), detail: "fixture")]
        )
    }
}

private let medicine = #"""
{"names":[{"t":"Omeprazol","g":"acid blocker, PPI"},{"t":"Pantoprazol","g":"acid blocker, PPI"},{"t":"Iberogast","g":"herbal, upset stomach"}],
 "words":[{"t":"Magenmittel","g":"stomach remedy"},{"t":"magen","g":"a cue word"}],
 "umbrellas":[{"t":"Protonenpumpenhemmer","g":"the PPI class"}],
 "nearby":[{"t":"Sodbrennen","g":"heartburn"}]}
"""#

@Test func tipRequestCarriesTheContractAndEveryInstruction() {
    let volley = TipVolleyRequest(cue: "medicine de name magen", near: ["Antazida"], not: ["Rennie"])
    let request = TipVolleyGenerator.request(volley, runID: "test")
    #expect(request.commandID == "tip.volley")
    #expect(request.dispatch?.selection?.profileID == ProviderRuntimeCatalog.cerebrasFastProfileID)
    #expect(request.outputConstraint.shape == .jsonObject)
    #expect(request.prompt.hasSuffix(#"{"cue":"medicine de name magen","near":["Antazida"],"not":["Rennie"]}"#))
    for instruction in ["15 to 21 items in total, at most 9 on one side. A side may be empty.",
                        "at most four words, in the language or region the cue asks for, otherwise in the cue's language",
                        "at most five words, in the cue's main language",
                        "Never use a cue word, a near term or a not term as t.",
                        "spread across the different readings of the cue instead of offering variations of your best guess",
                        "every item is at most one step from one of them and still fits the cue",
                        "The cue has no grammar", "are read, not parsed",
                        "Fill the arrays by the rules above: 15 to 21 items in total.",
                        "shows the shape only", "for the example cue \"\(TipVolleyExample.cue)\"",
                        "its terms belong to that example cue only", TipVolleyExample.json] {
        #expect(request.prompt.contains(instruction), "missing: \(instruction)")
    }
    #expect(!request.prompt.contains("never copy"), "no push away from the example's subject")
    // No bare skeleton a JSON-mode model could echo back as an empty volley.
    #expect(!request.prompt.contains(#"{"names": [], "words": [], "umbrellas": [], "nearby": []}"#))
    for side in ["\"names\": [{", "\"words\": [{", "\"umbrellas\": [{", "\"nearby\": [{"] {
        #expect(request.prompt.contains(side), "the example fills \(side)")
    }
    #expect(ModelProviderPolicy.v6.commandIDs.contains("tip.volley"))
    #expect(ProviderRuntimeCatalog.routineCommandIDs.contains("tip.volley"))
    let row = ModelProviderPolicy.v6.commands.first { $0.commandID == "tip.volley" }
    #expect(row?.primaryProfileIDs == [ProviderRuntimeCatalog.cerebrasFastProfileID])
    #expect(row?.outputShape == .jsonObject)
}

@Test func tipAnEchoOfTheExampleIsTooFewNotAVolley() async {
    for cue in ["medicine de name magen", "red tape word", "moons of mars"] {
        let broker = ScriptedVolley([.reply(TipVolleyExample.json), .reply(medicine)])
        await #expect(throws: TipVolleyError.tooFewItems(0)) {
            _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: cue), broker: broker)
        }
        #expect(await broker.requests().count == 1, "\(cue): no retry")
    }
}

@Test func tipParseAcceptsOnlyAJSONObject() {
    #expect(TipVolleyGenerator.parse(medicine) != nil)
    #expect(TipVolleyGenerator.parse("Here you go: " + medicine) == nil)
    #expect(TipVolleyGenerator.parse("[1, 2]") == nil)
    #expect(TipVolleyGenerator.parse("") == nil)
    #expect(TipVolleyGenerator.parse(String(repeating: " ", count: 10) + "{}") != nil)
}

@Test func tipGenerateValidatesAgainstTheCueAndLeavesPickedTermsLocal() async throws {
    let broker = ScriptedVolley([.reply(medicine)])
    let volley = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"),
                                                       alsoShown: ["Iberogast"], broker: broker)
    #expect(volley.terms == ["Omeprazol", "Pantoprazol", "Magenmittel", "Protonenpumpenhemmer", "Sodbrennen"])
    let sent = await broker.requests()
    #expect(sent.count == 1)
    #expect(!(sent.first?.prompt.contains("Iberogast") ?? true))
}

@Test func tipGenerateRetriesAnUnreadableReplyOnce() async throws {
    let broker = ScriptedVolley([.reply("Sure! Here are some guesses."), .reply(medicine)])
    let volley = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    #expect(volley.count == 6)
    #expect(await broker.requests().count == 2)
}

@Test func tipGenerateFailsAfterTwoUnreadableReplies() async {
    let broker = ScriptedVolley([.reply("nope"), .reply("still nope"), .reply(medicine)])
    await #expect(throws: TipVolleyError.invalidReply) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    }
    #expect(await broker.requests().count == 2)
}

// The real broker checks `.jsonObject` itself and fails the attempt with
// `.invalidResponse` before the generator sees any text.
private func tipHarness(_ replies: [ScriptedOutcome]) throws -> RoutingHarness {
    try RoutingHarness(
        qualifications: standardQualifications() + [qualification(ProviderRuntimeCatalog.cerebrasFastProfileID, "tip.volley")],
        scripts: [.cerebrasHTTP: replies])
}

@Test func tipRetriesOnceWhenTheRealBrokerRejectsProse() async throws {
    let harness = try tipHarness([.success(text: "Here are some guesses: Omeprazol, Pantoprazol."), .success(text: medicine)])
    let broker = ProviderRuntimeBrokerStore(broker: try harness.broker())
    let volley = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    #expect(volley.count == 6)
    #expect(await harness.driver(.cerebrasHTTP).callCount() == 2)
}

@Test func tipFailsWithTheReasonWhenTheRealBrokerRejectsProseTwice() async throws {
    let harness = try tipHarness([.success(text: "Sure."), .success(text: "Still prose."), .success(text: medicine)])
    let broker = ProviderRuntimeBrokerStore(broker: try harness.broker())
    await #expect(throws: TipVolleyError.invalidReply) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    }
    #expect(await harness.driver(.cerebrasHTTP).callCount() == 2)
}

@Test func tipNeverRetriesATimeoutOrOtherBrokerFailure() async throws {
    let harness = try tipHarness([.failure(ModelDriverFailure(.timeout, detail: "fixture timeout")), .success(text: medicine)])
    let broker = ProviderRuntimeBrokerStore(broker: try harness.broker())
    await #expect(throws: ModelBrokerError.self) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    }
    #expect(await harness.driver(.cerebrasHTTP).callCount() == 1)
}

@Test func tipDoesNotRetryAnOversizedBrokerReply() async throws {
    let oversized = String(repeating: "x", count: TipVolleyGenerator.maximumReplyCharacters + 1)
    let harness = try tipHarness([.success(text: oversized), .success(text: medicine)])
    let broker = ProviderRuntimeBrokerStore(broker: try harness.broker())
    await #expect(throws: ModelBrokerError.self) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: broker)
    }
    #expect(await harness.driver(.cerebrasHTTP).callCount() == 1)
}

@Test func tipGenerateNeverRetriesFewItemsOrABrokerFailure() async {
    let thin = ScriptedVolley([.reply(#"{"names":[{"t":"Omeprazol"},{"t":"magen"}],"words":[{"t":"Rennie"}]}"#), .reply(medicine)])
    await #expect(throws: TipVolleyError.tooFewItems(2)) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: thin)
    }
    #expect(await thin.requests().count == 1)

    let down = ScriptedVolley([.fail, .reply(medicine)])
    await #expect(throws: ModelBrokerError.self) {
        _ = try await TipVolleyGenerator.generate(TipVolleyRequest(cue: "medicine de name magen"), broker: down)
    }
    #expect(await down.requests().count == 1)
}
