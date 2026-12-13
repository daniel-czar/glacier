import Foundation
import OmniAdapters
import OmniCore
import OmniModels
import OmniPresentation
import OmniRun

/// Composes Tip: the `tip.volley` call on the ephemeral tools' model and the
/// picks file under the environment's own root, by the same rule as Emoji's
/// frequent set. Nothing here reads a key; the provider runtime owns the
/// connection.
public enum OmniTip {
    /// `<root>/tip/picks.json`; nil when the root cannot hold it (picks are
    /// then not kept, and the tool still works).
    public static func picksURL(environment: GlacierWorkspaceEnvironment) -> URL? {
        guard let root = try? OmniDevelopmentRoot(validating: environment.configuration.developmentRoot,
                                                  allowedRoot: environment.configuration.allowedRoot),
              let url = try? root.containedURL(relativePath: "tip/picks.json") else { return nil }
        return url
    }

    /// The pause before sending is Quick answer's.
    public static var pause: Duration { OmniEphemeralToolKind.quickQuestion.descriptor.debounce }

    /// Settings' line under Tip: what leaves the machine and what stays.
    public static let settingsFooter = "The words you type are sent to the model. The terms you pick are kept on this Mac."

    /// Settings' wording for the picks: a count, or that the file needs a look.
    public static func picksStatus(environment: GlacierWorkspaceEnvironment) -> String {
        guard let url = picksURL(environment: environment) else { return "Not kept: the support folder cannot hold the picks file" }
        return describePicks(TipPickStore(url: url))
    }

    static func describePicks(_ store: TipPickStore) -> String {
        guard let picks = try? store.load() else { return "Could not read tip/picks.json" }
        switch picks.count {
        case 0: return "None yet"
        case 1: return "1 term"
        default: return "\(picks.count.formatted(.number.grouping(.automatic))) terms"
        }
    }

    /// A pick that could not be written (the file changed underneath, its
    /// folder cannot be made, it is malformed or from a newer build). Copy and
    /// close are not affected; the failure is logged as other non-fatal
    /// failures are. It names no term or cue.
    public static func logPickNotKept(_ error: any Error) {
        FileHandle.standardError.write(Data("glacier tip: pick not kept: \(error)\n".utf8))
    }

    /// `volley` replaces the model call (tests); the picks file is the real one.
    @MainActor
    public static func makeSession(environment: GlacierWorkspaceEnvironment, preferences: OmniPreferencesStore? = nil,
                                   pause: Duration = OmniTip.pause, volley: OmniTipSession.Volley? = nil,
                                   pickNotKept: @escaping @MainActor (any Error) -> Void = { OmniTip.logPickNotKept($0) }) -> OmniTipSession {
        let store = picksURL(environment: environment).map(TipPickStore.init(url:))
        var library: [TipPick] = []
        var notice: String?
        do {
            library = try store?.load() ?? []
        } catch {
            // Never replaced: picks wait in the file until it is readable again.
            library = []
            notice = "Could not read your picks. Check tip/picks.json."
        }
        let runtime = environment.providerRuntime
        let kind = OmniEphemeralToolKind.tip
        return OmniTipSession(
            library: library,
            debounce: pause,
            setupNotice: notice,
            automaticRequestsEnabled: { environment.automaticRequestsEnabled("tool.tip") },
            volley: volley ?? { request, alsoShown in
                guard let runtime else { throw EphemeralToolFailure(kind.missingConnectionMessage) }
                do {
                    return try await TipVolleyGenerator.generate(
                        request, alsoShown: alsoShown, broker: runtime,
                        runID: "ephemeral-tip-" + UUID().uuidString.lowercased(),
                        profileID: environment.profileID(TipVolleyGenerator.commandID)
                            ?? preferences?.current.ephemeralProfileID ?? ProviderRuntimeCatalog.cerebrasFastProfileID)
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as TipVolleyError {
                    throw EphemeralToolFailure(failureReason(error))
                } catch let error as ModelBrokerError {
                    if case .cancelled = error { throw CancellationError() }
                    let attempts = error.record?.attempts ?? []
                    let failure = attempts.first(where: { $0.outcome == .failed })?.identity?.failure
                        ?? attempts.compactMap { $0.identity?.failure }.first
                    let driver = attempts.first(where: { $0.outcome == .failed })?.identity?.driverID
                        ?? attempts.first?.identity?.driverID ?? .cerebrasHTTP
                    let message = failure.map { ModelHumanFailure.reason(kind: $0, driverID: driver) }
                        ?? "model settings need attention"
                    throw EphemeralToolFailure("Provider: \(message). Edit the cue to try again.")
                } catch {
                    // Remote errors may echo the cue. Never show their text.
                    throw EphemeralToolFailure(kind.unavailableMessage)
                }
            },
            recordPick: { term, gloss, cue, near in
                // Written on ↩, before the panel closes, so the next Tip
                // reads it at once. Typing never waits on the file.
                guard let store else { return }
                do {
                    try store.record(term: term, gloss: gloss, cue: cue, near: near)
                } catch {
                    pickNotKept(error)
                }
            }
        )
    }

    static func failureReason(_ error: TipVolleyError) -> String {
        switch error {
        case .invalidReply: "The model's answer could not be read, twice. Edit the cue to try again."
        case .tooFewItems(let count):
            "Only \(count) usable \(count == 1 ? "guess" : "guesses") came back. Edit the cue to try again."
        }
    }
}
