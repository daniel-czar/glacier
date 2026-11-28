import OmniCore
@testable import OmniModels
import Testing

private struct StanceShapeProvider: ModelProvider {
    let descriptor: ModelProviderDescriptor
    let reply: String

    func generate(_ request: ModelGenerationRequest) async throws -> ModelProviderResponse {
        ModelProviderResponse(text: reply)
    }
}

@Test func bothBrokerShapeValidatorsRequireVersionedStanceStructure() async throws {
    let old = #"{"positions":[{"title":"Accept","approach":"Yes."},{"title":"Decline","approach":"No."}],"noticed":[]}"#
    let current = #"{"schemaVersion":2,"positions":[{"title":"Accept","approach":"Yes.","kind":"accept"},{"title":"Decline","approach":"No.","kind":"decline"}],"considerations":[]}"#
    let constraint = ModelOutputConstraint(shape: .stanceConsiderationsV2, maximumCharacters: 8_000)
    #expect(!ProviderRuntimeBroker.valid(old, for: constraint))
    #expect(ProviderRuntimeBroker.valid(current, for: constraint))
    let policy = ModelRuntimePolicy(version: "stance-v2-test", commands: [
        .init(commandID: "decide.stance", primary: [.init(providerClass: .capableRemote)])
    ])
    let bad = StanceShapeProvider(descriptor: .init(providerID: "a-old", providerClass: .capableRemote, isRemote: true), reply: old)
    let good = StanceShapeProvider(descriptor: .init(providerID: "b-current", providerClass: .capableRemote, isRemote: true), reply: current)
    let result = try await ModelBroker(policy: policy, providers: [bad, good]).execute(
        .init(runID: "stance-v2", commandID: "decide.stance", prompt: "p", offline: false, outputConstraint: constraint)
    )
    #expect(result.response.text == current)
    #expect(result.record.attempts.map(\.outcome) == [.failed, .succeeded])
}
