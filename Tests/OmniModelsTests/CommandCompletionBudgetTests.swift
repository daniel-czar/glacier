import OmniCore
import OmniModels
import Testing

@Test func commandBudgetsRespectModelChoiceAndExplicitLimits() async throws {
    let fast = ProviderRuntimeCatalog.cerebrasFastProfileID
    let lens = ProviderRuntimeCatalog.cerebrasConceptHighProfileID
    let cases: [(String, String, Int)] = [
        ("answer.quick", fast, 8_192),
        ("think.structure", fast, 8_192),
        ("think.expand", fast, 8_192),
        ("think.meaning", lens, 16_384),
        ("think.meaning", fast, 16_384),
        ("map.draw", lens, 16_384),
        ("map.draw", fast, 16_384),
        ("translate", fast, 16_384),
        ("translate", ProviderRuntimeCatalog.cerebrasFastLowProfileID, 16_384),
        ("express.alternatives", ProviderRuntimeCatalog.cerebrasFastLowProfileID, 16_384),
        ("tip.volley", fast, 4_096),
        ("title.slug", fast, 1_200)
    ]
    for (command, profile, expected) in cases {
        let reply = command == "translate" ? "1. Guten Morgen" : "test-reply"
        let harness = try RoutingHarness(scripts: [.cerebrasHTTP: [.success(text: reply)]])
        let store = ProviderRuntimeBrokerStore(broker: try harness.broker())
        let result = try await store.executeOnce(generationRequest(command, selection: .init(profileID: profile)))
        let call = try #require(await harness.driver(.cerebrasHTTP).calls().first)
        #expect(call.profile.id == profile)
        #expect(call.profile.options.maximumOutputTokens == expected)
        #expect(call.profile.options.reasoning == ProviderRuntimeCatalog.profile(profile)?.options.reasoning)
        #expect(result.record.attempts.last?.identity?.options == call.profile.options)
    }
    let settings = settingsDocument(profiles: [.init(profileID: fast, options: .init(maximumOutputTokens: 700))])
    let harness = try RoutingHarness()
    let result = try await harness.broker(settings: settings).execute(generationRequest("answer.quick", selection: .init(profileID: fast)))
    #expect(result.record.attempts.last?.identity?.options.maximumOutputTokens == 700)
}

@Test func commandBudgetQualificationNeverTransfersEvidenceToLargerRequests() async throws {
    let fast = ProviderRuntimeCatalog.cerebrasFastProfileID
    let old = qualification(fast, "answer.quick")
    let harness = try RoutingHarness(qualifications: [old])
    let store = ProviderRuntimeBrokerStore(broker: try harness.broker())
    let automatic = generationRequest("answer.quick")
    let legacy = try await store.execute(automatic)
    #expect(legacy.record.attempts.last?.identity?.options.maximumOutputTokens == 1_200)
    #expect(legacy.record.attempts.last?.identity?.qualificationEvidence == old.evidenceReference)

    let explicit = try await store.executeOnce(generationRequest("answer.quick", selection: .init(profileID: fast)))
    #expect(explicit.record.attempts.last?.identity?.options.maximumOutputTokens == 8_192)
    #expect(explicit.record.attempts.last?.identity?.qualificationEvidence == nil)

    let trial = try await store.beginQualificationTrial(profileID: fast, commandIDs: ["answer.quick"], maximumAttempts: 1)
    let during = try await store.execute(automatic)
    #expect(during.record.attempts.last?.identity?.options.maximumOutputTokens == 8_192)
    #expect(during.record.attempts.last?.identity?.qualificationEvidence == trial.evidenceReference)
    let reverted = try await store.execute(automatic)
    #expect(reverted.record.attempts.last?.identity?.options.maximumOutputTokens == 1_200)

    let admitted = try await store.recordQualification(commandID: "answer.quick", profileID: fast, evidenceReference: "synthetic-new-budget")
    #expect(admitted.qualificationBinding != old.qualificationBinding)
    let updated = try await store.execute(automatic)
    #expect(updated.record.attempts.last?.identity?.options.maximumOutputTokens == 8_192)
    #expect(updated.record.attempts.last?.identity?.qualificationEvidence == admitted.evidenceReference)
    let calls = await harness.driver(.cerebrasHTTP).calls()
    #expect(calls.map(\.profile.options.maximumOutputTokens) == [1_200, 8_192, 8_192, 1_200, 8_192])
}
