import OmniCore
import OmniModels
import Testing

@Test func stanceFinalizationPersistsOnlySupportedConsiderations() throws {
    let source = "Sam wrote that Lewis made a mess. Lewis is copied on the email."
    let instruction = "Address the work without echoing the personal criticism"
    let result = StanceResult(positions: [
        .init(title: "Accept the review", approach: "Review the material.", kind: .accept),
        .init(title: "Decline the review", approach: "Decline without a reason.", kind: .decline)
    ], considerations: [
        .init(instruction: "Mention the board's anger", quote: "the board is angry"),
        .init(instruction: instruction, quote: "Lewis made a mess"),
        .init(instruction: instruction, quote: "Lewis is copied")
    ])
    let stored = try #require(StanceResult.parse(LanguageWorkflow.stance.finalize(result.canonicalJSON, sourceText: source)))
    #expect(stored.isV2)
    #expect(stored.positions == result.positions)
    #expect(stored.considerations == [.init(instruction: instruction, quote: "Lewis made a mess")])
    #expect(!stored.canonicalJSON.contains("the board is angry"))
}

@Test func stanceFinalizationWithoutSourceCannotRetainProposedEvidence() throws {
    let result = StanceResult(positions: [
        .init(title: "Accept", approach: "Accept.", kind: .accept),
        .init(title: "Decline", approach: "Decline.", kind: .decline)
    ], considerations: [.init(instruction: "Address the criticism", quote: "the criticism")])
    let stored = try #require(StanceResult.parse(LanguageWorkflow.stance.finalize(result.canonicalJSON)))
    #expect(stored.positions == result.positions)
    #expect(stored.considerations.isEmpty)
}
