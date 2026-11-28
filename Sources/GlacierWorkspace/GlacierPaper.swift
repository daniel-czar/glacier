import Foundation
import OmniAdapters
import OmniCore
import OmniModels
import OmniPresentation
import OmniRun

/// Paper's registry, copied records and optional model suggestion are owned by
/// Glacier's composition and never enter the durable command pipeline.
public enum GlacierPaper {
    public static func libraryURL(environment: GlacierWorkspaceEnvironment) throws -> URL {
        let configuration = environment.configuration
        let root = try OmniDevelopmentRoot(validating: configuration.developmentRoot,
                                           allowedRoot: configuration.allowedRoot,
                                           forbiddenRoots: configuration.forbiddenRoots)
        return try root.containedURL(relativePath: "paper/copied.json")
    }

    @MainActor
    public static func makeSession(environment: GlacierWorkspaceEnvironment, preferences: OmniPreferencesStore) -> OmniPaperSession {
        let store = (try? libraryURL(environment: environment)).map(PaperLibraryStore.init(url:))
        let library = try? store?.load()
        let registryForContact = environment.makePaperRegistry()
        let canSuggest: @Sendable () -> Bool = {
            environment.paperOnlineEnabled() && environment.automaticRequestsEnabled("tool.paper")
                && environment.profileID(PaperSearchGenerator.commandID) != nil
        }
        let suggest: PaperCascade.Suggest = { description in
            guard canSuggest(), description.utf8.count <= 4_096 else { return nil }
            return try await PaperSearchGenerator.generate(
                description: description, broker: environment.modelGenerating,
                runID: "ephemeral-paper-" + UUID().uuidString.lowercased())
        }
        return OmniPaperSession(
            library: library ?? [],
            form: preferences.current.paperForm,
            setupNotice: library == nil ? "Could not read Glacier's copied papers." : nil,
            canSearchOnline: environment.paperOnlineEnabled,
            canSuggestSearch: canSuggest,
            search: { query in
                guard let registry = registryForContact(preferences.current.paperContactEmail) else {
                    return PaperSearchOutcome(failure: .offline)
                }
                return await PaperCascade(registry: registry, suggest: suggest).run(query)
            },
            describe: { doi in
                guard let registry = registryForContact(preferences.current.paperContactEmail) else { return .failed }
                do {
                    return try await registry.crossrefWork(doi: doi).map(OmniPaperDescription.found) ?? .notFound
                } catch {
                    return .failed
                }
            },
            recordCopy: { record, date in
                guard let store else { throw PaperLibraryStoreError.unsafePath }
                try store.record(record, at: date)
            },
            refineCopy: { record, date in
                Task.detached(priority: .utility) { try? store?.refine(record, copiedAt: date) }
            },
            remove: { key, date in
                let removed = try await Task.detached { try store?.remove(key: key, copiedAt: date) }.value
                return removed.map { ($0.entry, $0.index) }
            },
            restore: { entry, index in
                _ = try await Task.detached { try store?.restore(entry, at: index) }.value
            },
            saveForm: { form in _ = try? preferences.update { $0.paperForm = form } }
        )
    }
}
