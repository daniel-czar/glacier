import Foundation
import OmniCore
import OmniModels
import OmniPresentation
import OSLog

/// A closed set of diagnostic fields. Never log the execution record, a raw
/// error, prompt, response, model selector, URL or user-defined identifier.
struct EphemeralProviderDiagnostic: Sendable {
    let tool: OmniEphemeralToolKind
    let driver: ModelDriverID?
    let kind: ModelFailureKind?
    let cause: ModelFailureCause?
    let limit: Int?
    let usage: ModelUsage?
    let latency: Int?

    init(_ error: ModelBrokerError, tool: OmniEphemeralToolKind) {
        let attempts = error.record?.attempts ?? []
        let attempt = attempts.first { $0.outcome == .failed && $0.identity?.failure != nil }
            ?? attempts.first { $0.identity?.failure != nil }
        let identity = attempt?.identity
        self.tool = tool
        driver = identity?.driverID
        kind = identity?.failure
        cause = identity?.failureCause
        limit = identity?.options.maximumOutputTokens
        usage = attempt?.usage
        latency = attempt?.latencyMilliseconds
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Glacier", category: "EphemeralProvider")

    var summary: String {
        func count(_ value: Int?) -> String { value.map(String.init) ?? "-" }
        return "tool=\(tool.rawValue) driver=\(driver?.rawValue ?? "-") failure=\(kind?.rawValue ?? "settings")"
            + " cause=\(cause?.rawValue ?? "-") limit=\(count(limit)) completion=\(count(usage?.outputTokens))"
            + " reasoning=\(count(usage?.reasoningTokens)) elapsed_ms=\(count(latency))"
    }

    func log() {
        Self.logger.notice("\(summary, privacy: .public)")
    }

    var presentation: EphemeralToolFailure {
        switch cause {
        case .generationTruncated:
            return .init("The model reached its output limit before it could finish.", retryable: true)
        case .requestTooLarge:
            return .init("The request is too large for this model. Try shorter text.")
        case .responseTooLarge:
            return .init("The response is too large to display. Try a narrower request.")
        case .streamBufferOverflow:
            return .init("The app couldn't keep up with the response.", retryable: true)
        case .networkDrop:
            return .init("The connection was interrupted.", retryable: true)
        case .timeout:
            return .init("The request timed out.", retryable: true)
        case nil:
            break
        }
        guard let kind, let driver else { return .init("Check your model settings and connection.") }
        switch kind {
        case .timeout: return .init("The request timed out.", retryable: true)
        case .providerFailure: return .init("The provider couldn't complete this request.", retryable: true)
        case .rateLimited: return .init("The provider is busy. Wait a moment before retrying.", retryable: true)
        case .concurrencyLimit: return .init("Another request is still running.", retryable: true)
        case .invalidResponse: return .init("The provider returned an unusable response.", retryable: true)
        case .contextOrOutputLimit: return .init("The request or response exceeded the model's limit.", retryable: true)
        default:
            let provider = ModelHumanFailure.providerName(displayName: "", driverID: driver)
            return .init("\(provider): \(ModelHumanFailure.reason(kind: kind, driverID: driver)).")
        }
    }
}

extension EphemeralToolFailure {
    static func provider(_ error: ModelBrokerError, tool: OmniEphemeralToolKind) -> Self {
        let diagnostic = EphemeralProviderDiagnostic(error, tool: tool)
        diagnostic.log()
        return diagnostic.presentation
    }
}
