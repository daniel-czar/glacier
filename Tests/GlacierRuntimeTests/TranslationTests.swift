import Foundation
import OmniCore
import OmniModels
import OmniPresentation
import Testing
@testable import GlacierWorkspace

@Test func translationDefaultsToDetectedSourceAndEnglish() throws {
    let options = TranslationOptions.defaultToEnglish
    #expect(options.sourceLanguageCode == nil)
    #expect(options.targetLanguageCode == "en")
    #expect(TranslationOptions(sourceLanguageCode: "auto").sourceLanguageCode == nil)
    let input = ModuleInput(canonicalText: "/translate Hallo", rawText: "Hallo", payloadText: "Hallo")
    let prompt = try LanguagePromptBuilder().prompt(for: .translation, input: input)
    #expect(prompt.contains("Detect the predominant source language"))
    #expect(prompt.contains("Translate into English (en)"))
    #expect(prompt.contains("Preserve code identifiers, names, numbers"))
    #expect(!prompt.contains("German input becomes English"))
}

@Test func translationExplicitTargetAndEphemeralOptions() throws {
    let input = ModuleInput(canonicalText: "/translate:de Hello", rawText: "Hello", payloadText: "Hello",
                            tokenValues: ["/translate": .langcode("de")])
    let prompt = try LanguagePromptBuilder().prompt(for: .translation, input: input)
    #expect(prompt.contains("Translate into German (de)"))
    let configured = try LanguagePromptBuilder(translationOptions: .init(sourceLanguageCode: "fr", targetLanguageCode: "en"))
        .prompt(for: .translation, input: ModuleInput(canonicalText: "/translate Bonjour", rawText: "Bonjour", payloadText: "Bonjour"))
    #expect(configured.contains("The source language is French (fr)"))
    #expect(configured.contains("Translate into English (en)"))
    let provided = try LanguagePromptBuilder(
        translationOptions: .init(targetLanguageCode: "en"),
        translationOptionsProvider: { .init(sourceLanguageCode: "auto", targetLanguageCode: "de") }
    ).prompt(for: .translation, input: ModuleInput(canonicalText: "/translate Hello", rawText: "Hello", payloadText: "Hello"))
    #expect(provided.contains("Translate into German (de)"))
    let request = try OmniEphemeralTools.request(for: .translation, text: "Bonjour print(x) 42",
                                                  profileOverride: "custom-translation",
                                                  translationOptions: .init(targetLanguageCode: "en"))
    #expect(request.commandID == "translate")
    #expect(request.prompt.contains("Translate into English (en)"))
    #expect(request.dispatch?.selection?.profileID == "custom-translation")
}

@Test func ephemeralToolsMapARememberedAllToolsChoiceLikeASavedOne() throws {
    let fast = ProviderRuntimeCatalog.cerebrasFastProfileID
    func sent(_ kind: OmniEphemeralToolKind, saved: String?, remembered: String?) throws -> String? {
        let override = OmniEphemeralTools.profileOverride(for: kind, saved: saved, remembered: remembered)
        return try OmniEphemeralTools.request(for: kind, text: "Hallo", profileOverride: override).dispatch?.selection?.profileID
    }
    // No saved route: the remembered Qwen choice still leaves each tool its own tuning.
    #expect(try sent(.translation, saved: nil, remembered: fast) == ProviderRuntimeCatalog.cerebrasFastLowProfileID)
    #expect(try sent(.conceptLens, saved: nil, remembered: fast) == ProviderRuntimeCatalog.cerebrasConceptHighProfileID)
    #expect(try sent(.quickQuestion, saved: nil, remembered: fast) == fast)
    // Another model goes to every tool; a saved route is sent as saved.
    let other = ProviderRuntimeCatalog.openRouterGPTOSSProfileID
    #expect(try sent(.translation, saved: nil, remembered: other) == other)
    #expect(try sent(.translation, saved: fast, remembered: fast) == fast)
    // Nothing chosen keeps the tool's own profile.
    #expect(try sent(.translation, saved: nil, remembered: nil) == ProviderRuntimeCatalog.cerebrasFastLowProfileID)
    #expect(try sent(.conceptLens, saved: nil, remembered: nil) == ProviderRuntimeCatalog.cerebrasConceptHighProfileID)
}

@Test func expressValidatesMeaningAnchorAndBothGroups() throws {
    let good = """
    {"meaning":"I do not know","force":"statement of uncertainty","fixed":"","ambiguity":""}
    {"group":"close","phrase":"I don't know.","cue":""}
    {"group":"broader","phrase":"I can't answer that.","cue":"focuses on ability to answer"}
    """
    let result = try OmniExpressModelProducer.finalResult(from: good)
    #expect(result.contains("I don't know."))
    let missingAnchor = good.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
    #expect(throws: ExpressResultError.self) {
        _ = try OmniExpressModelProducer.finalResult(from: missingAnchor)
    }
    let request = OmniExpressModelProducer.request(text: "Hello", profileID: "express-profile")
    #expect(request.commandID == "express.alternatives")
    #expect(request.dispatch?.selection?.profileID == "express-profile")
    #expect(request.prompt.contains("Always write every alternative phrase in English (en)"))
    #expect(request.prompt.contains("including when the user's text is already in English"))
    #expect(request.prompt.contains("Write the meaning anchor and every option cue in the same output language"))
    #expect(!request.prompt.contains("plain English meaning"))
}

@Test func expressPromptFollowsSelectedPairAndModeWithoutChangingTranslate() throws {
    let pair = OmniLanguagePair(primary: "fr", secondary: "it")
    let primary = OmniExpressModelProducer.request(text: "Bonjour", languages: pair)
    #expect(primary.prompt.contains("Always write every alternative phrase in French (fr)"))
    #expect(primary.prompt.contains("Rephrase primary-language input naturally."))
    let oneLanguage = OmniExpressModelProducer.request(text: "Hello", languages: .init(primary: "en", secondary: "en"))
    #expect(!oneLanguage.prompt.contains("do not translate it into English"))
    let paired = OmniExpressModelProducer.request(text: "Bonjour", languages: pair, outputMode: .paired)
    #expect(paired.prompt.contains("If it is French (fr), write every alternative phrase in Italian (it)"))
    #expect(paired.prompt.contains("otherwise write every alternative phrase in French (fr)"))
    let defaultTranslation = try LanguagePromptBuilder().prompt(for: .translation,
        input: ModuleInput(canonicalText: "/translate Hallo", rawText: "Hallo", payloadText: "Hallo"))
    #expect(defaultTranslation.contains("Translate into English (en)"))
}

private func expressLine(_ fields: [String: String]) throws -> String {
    String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
}

private func expressAnswer(meaning: String = "I do not know", phrase: String = "I don't know.",
                           cue: String = "focuses on ability to answer") throws -> String {
    try [
        expressLine(["meaning": meaning, "force": "statement of uncertainty", "fixed": "", "ambiguity": ""]),
        expressLine(["group": "close", "phrase": phrase, "cue": ""]),
        expressLine(["group": "broader", "phrase": "I can't answer that.", "cue": cue]),
    ].joined(separator: "\n")
}

private func expressFailureMessage(_ error: any Error) -> String? {
    (OmniExpressModelProducer.failure(for: error) as? EphemeralToolFailure)?.userMessage
}

@Test func expressOutputGuardsMatchThePanelAndSayTooLong() throws {
    let longest = OmniExpressProjection.maximumPhraseLength
    #expect(longest == 8_192 && OmniExpressProjection.maximumCueLength == 300)
    #expect(OmniExpressModelProducer.maximumAnchorFieldLength == longest)
    #expect(try OmniExpressModelProducer.finalResult(from: expressAnswer(phrase: String(repeating: "x", count: longest)))
        .contains(String(repeating: "x", count: longest)))
    #expect(throws: ExpressResultError.alternativeTooLong) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(phrase: String(repeating: "x", count: longest + 1)))
    }
    let paragraphs = try OmniExpressModelProducer.finalResult(from: expressAnswer(phrase: "First paragraph.\n\nSecond paragraph."))
    #expect(OmniExpressProjection.decodeFinal(paragraphs)?.options.first?.phrase == "First paragraph.\n\nSecond paragraph.")
    #expect(throws: ExpressResultError.invalidOutput) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(phrase: "Carriage\rreturn"))
    }
    _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(cue: String(repeating: "c", count: 300)))
    #expect(throws: ExpressResultError.cueTooLong) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(cue: String(repeating: "c", count: 301)))
    }
    #expect(throws: ExpressResultError.invalidOutput) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(cue: "one\ntwo"))
    }
    // The anchor stays internal: it may run long and keep line breaks, but
    // never a carriage return or NUL.
    _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(meaning: String(repeating: "m", count: longest)))
    _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(meaning: "First idea.\nSecond idea."))
    #expect(throws: ExpressResultError.anchorTooLong) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(meaning: String(repeating: "m", count: longest + 1)))
    }
    for banned in ["First\ridea.", "First\0idea."] {
        #expect(throws: ExpressResultError.invalidOutput) {
            _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(meaning: banned))
        }
    }
}

@Test func expressPreservesParagraphsAcrossRecordBoundaries() async throws {
    let phrase = "First paragraph.\n\nSecond paragraph."
    let records = try expressAnswer(phrase: phrase).components(separatedBy: "\n")
    try #require(records.count == 3)
    let request = OmniExpressModelProducer.request(text: phrase)
    #expect(request.prompt.contains("preserve useful paragraph breaks"))

    for separator in ["\n", "\r\n"] {
        let answer = ["", " \t", records[0], records[1], "  ", records[2], ""]
            .joined(separator: separator)
        let final = try OmniExpressModelProducer.finalResult(from: answer)
        let result = try #require(OmniExpressProjection.decodeFinal(final))
        #expect(result.options.first?.phrase == phrase)

        let stream = ExpressStreamProjection()
        let events = await stream.ingest(answer)
        #expect(OmniExpressProjection.decodeStreaming(events.joined()) == result.options)
    }
}

@Test func expressWaitsForTheSecondHalfOfASplitCRLF() async throws {
    let answer = try expressAnswer()
    let records = answer.components(separatedBy: "\n")
    try #require(records.count == 3)
    let stream = ExpressStreamProjection()
    let prefix = await stream.ingest(records[0] + "\r\n" + records[1] + "\r")
    #expect(prefix.isEmpty)
    let first = await stream.ingest("\n\t\r\n" + records[2] + "\r")
    #expect(first.count == 1)
    let last = await stream.ingest("\n")
    #expect(last.count == 1)
    let final = try OmniExpressModelProducer.finalResult(from: answer)
    let result = try #require(OmniExpressProjection.decodeFinal(final))
    #expect(OmniExpressProjection.decodeStreaming((first + last).joined()) == result.options)
}

@Test func expressBlankLinesStillCountTowardsTheAnswerLimit() async throws {
    let padding = String(repeating: " ", count: OmniExpressModelProducer.maximumAnswerCharacters - 1) + "\n"
    let answer = try expressAnswer()
    let stream = ExpressStreamProjection()
    let blank = await stream.ingest(padding)
    let events = await stream.ingest(answer + "\n")
    #expect(blank.isEmpty)
    #expect(events.isEmpty)
    #expect(throws: ExpressResultError.invalidOutput) {
        _ = try OmniExpressModelProducer.finalResult(from: padding + answer)
    }
}

@Test func expressStreamRejectsOversizedFieldsAndMalformedRecords() async throws {
    let malformed = try expressAnswer().replacingOccurrences(of: "\n", with: "\r\nnot JSON\r\n")
    let tooLong = String(repeating: "x", count: OmniExpressProjection.maximumPhraseLength + 1)
    let longCue = String(repeating: "x", count: OmniExpressProjection.maximumCueLength + 1)
    let oversized = try expressAnswer(phrase: tooLong)
    for answer in [malformed, oversized] {
        let stream = ExpressStreamProjection()
        let events = await stream.ingest(answer + "\r\n")
        #expect(events.isEmpty)
    }
    #expect(throws: ExpressResultError.invalidOutput) {
        _ = try OmniExpressModelProducer.finalResult(from: malformed)
    }
    let stream = ExpressStreamProjection()
    let events = try await stream.ingest(expressAnswer(cue: longCue) + "\r\n")
    #expect(events.count == 1)
    #expect(throws: ExpressResultError.cueTooLong) {
        _ = try OmniExpressModelProducer.finalResult(from: expressAnswer(cue: longCue))
    }
}

@Test func expressLongestInputRewrittenSixWaysFitsEveryGuard() async throws {
    // German output for a 4,096-character English source runs about a third longer.
    let phrase = String(repeating: "Wort ", count: 1_100).trimmingCharacters(in: .whitespaces)
    #expect(4_096 < phrase.count && phrase.count < OmniExpressProjection.maximumPhraseLength)
    let lines = try [expressLine(["meaning": phrase, "force": "statement", "fixed": phrase, "ambiguity": ""])]
        + (0..<6).map { index in
            try expressLine(["group": index < 3 ? "close" : "broader", "phrase": "\(index) \(phrase)",
                             "cue": index < 3 ? "" : String(repeating: "Ton", count: 100)])
        }
    let answer = lines.joined(separator: "\n")
    #expect(answer.count > 16_000)
    #expect(answer.count <= OmniExpressModelProducer.maximumAnswerCharacters)
    let final = try OmniExpressModelProducer.finalResult(from: answer)
    let result = try #require(OmniExpressProjection.decodeFinal(final))
    #expect(result.options.count == 6)
    #expect(final.count <= OmniExpressProjection.maximumEventCharacters)

    let stream = ExpressStreamProjection()
    var events: [String] = []
    var rest = Substring(answer + "\n")
    while !rest.isEmpty {
        events += await stream.ingest(String(rest.prefix(97)))
        rest = rest.dropFirst(97)
    }
    #expect(OmniExpressProjection.decodeStreaming(events.joined()) == result.options)
    #expect(events.joined().count <= OmniExpressProjection.maximumEventCharacters)
}

@Test func expressDefaultsToItsOwnProfileAndKeepsAnExplicitChoice() throws {
    let express = ProviderRuntimeCatalog.cerebrasExpressProfileID
    #expect(OmniExpressModelProducer.request(text: "Hello").dispatch?.selection?.profileID == express)
    // A route saved for Express (a per-tool choice included) is sent as saved.
    let fastLow = ProviderRuntimeCatalog.cerebrasFastLowProfileID
    #expect(OmniExpressModelProducer.request(text: "Hello", profileID: fastLow).dispatch?.selection?.profileID == fastLow)
    let budget = try #require(ProviderRuntimeCatalog.profile(express)?.options.maximumOutputTokens)
    #expect(budget == 16_384)
}

@Test func expressRequestDescriptorAndFailuresFollowTheLengthRule() throws {
    let request = OmniExpressModelProducer.request(text: "Hello")
    #expect(request.outputConstraint.maximumCharacters == OmniExpressModelProducer.maximumAnswerCharacters)
    #expect(request.outputConstraint.maximumCharacters > 6 * OmniExpressProjection.maximumPhraseLength)
    #expect(request.prompt.contains("A cue is at most 100 characters."))
    #expect(!request.prompt.contains("A phrase is at most"))
    #expect(request.prompt.contains("Keep meaning and fixed below 500 characters, force below 200, ambiguity below 300."))
    let descriptor = OmniEphemeralToolKind.express.descriptor
    #expect(descriptor.maximumInputCharacters == 4_096)
    #expect(descriptor.maximumOutputCharacters == OmniExpressProjection.maximumEventCharacters)

    #expect(expressFailureMessage(ExpressResultError.alternativeTooLong)
        == "Express returned an alternative that is too long.")
    #expect(expressFailureMessage(ExpressResultError.cueTooLong)
        == "Express returned a cue that is too long.")
    #expect(expressFailureMessage(ExpressResultError.anchorTooLong)
        == "Express returned a meaning anchor that is too long.")
    #expect(expressFailureMessage(ExpressResultError.invalidOutput)
        == "Express returned no usable alternatives.")
    func brokerFailure(_ kind: ModelFailureKind) -> ModelBrokerError {
        .failed(ModelExecutionRecord(runtimePolicyVersion: "6.0.0", commandID: "express.alternatives", runID: "r", offline: false, attempts: [
            .init(providerID: "cerebras/cerebras-fast-low", providerClass: .fastHosted, outcome: .failed, detail: "failed",
                  identity: .init(attemptID: "g#1", profileID: "cerebras-fast-low", profileRevision: 1, connectionID: "cerebras",
                                  driverID: .cerebrasHTTP, expectedAuthRoute: .cerebrasAPIKey, requestedModel: "qwen-3.8-27b",
                                  failure: kind)),
        ]))
    }
    #expect(expressFailureMessage(brokerFailure(.contextOrOutputLimit))
        == "The request or response exceeded the model's limit.")
    #expect(expressFailureMessage(brokerFailure(.timeout))
        == "The request timed out.")
    #expect(OmniExpressModelProducer.failure(for: CancellationError()) is CancellationError)
}
