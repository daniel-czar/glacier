import Foundation
import OmniCore
@testable import OmniModels
import Testing

@Test func oldInvocationSelectionsDecodeAsDeliberateChoices() throws {
    let old = #"{"profileID":"cerebras-stance","permitsAPIRoute":false}"#
    let decoded = try JSONDecoder().decode(ModelInvocationSelection.self, from: Data(old.utf8))
    #expect(!decoded.isWorkflowDefault)
    #expect(decoded.profileID == ProviderRuntimeCatalog.cerebrasStanceProfileID)
    let workflow = ModelInvocationSelection(profileID: ProviderRuntimeCatalog.cerebrasStanceProfileID, isWorkflowDefault: true)
    #expect(try JSONDecoder().decode(ModelInvocationSelection.self, from: JSONEncoder().encode(workflow)) == workflow)
    let encodedOld = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
    #expect(!encodedOld.contains("isWorkflowDefault"))
}

@Test func qualifiedWorkflowDefaultRunsAloneAndUnqualifiedChoiceDoesNotFallBackOnline() throws {
    let preferred = ProviderRuntimeCatalog.cerebrasStanceProfileID
    let dispatch = ModelDispatchContext(generationID: "workflow-1", selection: .init(profileID: preferred, isWorkflowDefault: true))
    let qualified = try RoutingHarness(qualifications: standardQualifications() + [qualification(preferred, "draft.email")]).broker()
    let chosen = try qualified.resolve(commandID: "draft.email", offline: false, dispatch: dispatch)
    #expect(chosen.selectionSource == .policyDefault)
    #expect(chosen.selectedProfileID == preferred)
    #expect(chosen.effectiveProfileID == preferred)
    #expect(chosen.candidates.map(\.profileID) == [preferred])

    let unqualified = try RoutingHarness(qualifications: standardQualifications(excluding: [preferred])).broker()
    let skipped = try unqualified.resolve(commandID: "draft.email", offline: false, dispatch: dispatch)
    #expect(skipped.effectiveProfileID == nil)
    #expect(skipped.candidates.map(\.profileID) == [preferred])
    guard case .excluded(.unqualified, _) = skipped.candidates[0].verdict else {
        Issue.record("an unqualified workflow preference must not dispatch")
        return
    }
}

@Test func explicitAndSavedChoicesPrecedeWorkflowDefault() throws {
    let preferred = ProviderRuntimeCatalog.cerebrasStanceProfileID
    let settings = settingsDocument(revision: 2, commands: [.init(commandID: "draft.email", savedProfileID: ProviderRuntimeCatalog.cerebrasCarefulProfileID)])
    let broker = try RoutingHarness().broker(settings: settings)
    let workflow = try broker.resolve(commandID: "draft.email", offline: false, dispatch: .init(generationID: "g", selection: .init(profileID: preferred, isWorkflowDefault: true)))
    #expect(workflow.selectionSource == .savedCommandOptIn(settingsRevision: 2))
    #expect(workflow.effectiveProfileID == ProviderRuntimeCatalog.cerebrasCarefulProfileID)
    let explicit = try broker.resolve(commandID: "draft.email", offline: false, dispatch: .init(generationID: "g", selection: .init(profileID: ProviderRuntimeCatalog.cerebrasFastProfileID)))
    #expect(explicit.selectionSource == .invocationOverride(generationID: "g"))
    #expect(explicit.effectiveProfileID == ProviderRuntimeCatalog.cerebrasFastProfileID)
}

@Test func workflowDefaultRespectsOfflineAndCannotPermitAnAPIRoute() throws {
    let broker = try RoutingHarness().broker()
    let preferred = ModelDispatchContext(generationID: "g", selection: .init(profileID: ProviderRuntimeCatalog.cerebrasStanceProfileID, isWorkflowDefault: true))
    let offline = try broker.resolve(commandID: "draft.message", offline: true, dispatch: preferred)
    #expect(offline.selectionSource == .policyDefault)
    #expect(offline.effectiveProfileID == ProviderRuntimeCatalog.localFastProfileID)
    guard case .excluded(.offlineExcludesRemote, _) = offline.candidates[0].verdict else {
        Issue.record("offline must exclude the remote workflow preference")
        return
    }
    let apiSettings = settingsDocument(connections: connectionsEnabling(ProviderRuntimeCatalog.openAIAPIConnectionID, credential: .environmentVariable(name: "TEST_API_KEY")))
    let apiBroker = try RoutingHarness().broker(settings: apiSettings)
    let api = try apiBroker.resolve(commandID: "draft.email", offline: false, dispatch: .init(generationID: "g", selection: .init(profileID: ProviderRuntimeCatalog.openAIAPICapableProfileID, permitsAPIRoute: true, isWorkflowDefault: true)))
    #expect(api.apiTransition == nil)
    #expect(api.effectiveProfileID == nil)
    guard case .excluded(.requiresExplicitSelection, _) = api.candidates[0].verdict else {
        Issue.record("a workflow preference cannot authorize an optional API route")
        return
    }
}
