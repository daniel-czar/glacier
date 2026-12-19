import OmniCore
import OmniModels
import OmniPresentation
@testable import GlacierWorkspace
import Testing

@Test func ephemeralFailureDiagnosticExcludesRequestAndProviderContent() throws {
    let sensitive = "private content in echoed fields"
    func diagnostic(_ cause: ModelFailureCause?, _ kind: ModelFailureKind = .contextOrOutputLimit) -> EphemeralProviderDiagnostic {
        let identity = ModelAttemptIdentity(
            attemptID: sensitive, profileID: sensitive, profileRevision: 1, connectionID: sensitive,
            driverID: .cerebrasHTTP, expectedAuthRoute: .cerebrasAPIKey, requestedModel: sensitive,
            resolvedModel: sensitive, options: .init(reasoning: .high, maximumOutputTokens: 16_384),
            failure: kind, failureCause: cause, nativeReference: sensitive
        )
        let record = ModelExecutionRecord(
            runtimePolicyVersion: "6", commandID: sensitive, runID: sensitive, offline: false,
            attempts: [.init(providerID: sensitive, providerClass: .fastHosted, outcome: .failed,
                             latencyMilliseconds: 350, usage: .init(outputTokens: 16_384, reasoningTokens: 16_380),
                             detail: sensitive, identity: identity)]
        )
        return .init(.failed(record), tool: .conceptLens)
    }

    let truncation = diagnostic(.generationTruncated)
    #expect(truncation.presentation.retryable)
    #expect(truncation.presentation.userMessage.contains("output limit"))
    #expect(truncation.summary.contains("cause=generationTruncated limit=16384 completion=16384 reasoning=16380 elapsed_ms=350"))
    let request = diagnostic(.requestTooLarge)
    #expect(!request.presentation.retryable)
    #expect(request.presentation.userMessage.contains("shorter text"))
    #expect(!diagnostic(.responseTooLarge).presentation.retryable)
    #expect(diagnostic(.networkDrop, .providerFailure).presentation.retryable)
    #expect(diagnostic(.timeout, .timeout).presentation.retryable)
    #expect(!diagnostic(nil, .authRequired).presentation.retryable)
    #expect(!diagnostic(nil, .quotaExhausted).presentation.retryable)
    for cause in ModelFailureCause.allCases {
        let failure = diagnostic(cause)
        #expect(!failure.summary.contains(sensitive))
        #expect(!failure.presentation.userMessage.contains(sensitive))
        #expect(!failure.presentation.userMessage.contains("Edit the text"))
    }
    let missing = EphemeralProviderDiagnostic(.invalidSettings(sensitive), tool: .quickQuestion)
    #expect(!missing.presentation.retryable)
    #expect(!missing.presentation.userMessage.contains(sensitive))
    #expect(!missing.summary.contains(sensitive))
    #expect(missing.summary.contains("completion=- reasoning=-"))
}

@Test func ephemeralLanguageGuardsAgreeAcrossWindowAndRequest() throws {
    for tool in [OmniEphemeralToolKind.quickQuestion, .translation, .conceptLens] {
        let request = try OmniEphemeralTools.request(for: tool, text: "question")
        #expect(request.outputConstraint.maximumCharacters == tool.descriptor.maximumOutputCharacters)
    }
    #expect(OmniEphemeralToolKind.translation.descriptor.maximumOutputCharacters > 4 * 4_096)
    #expect(OmniEphemeralToolKind.quickQuestion.descriptor.maximumOutputCharacters == 16_384)
}
