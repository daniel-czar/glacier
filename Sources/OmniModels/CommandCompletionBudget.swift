import OmniCore

/// A single model choice can serve tools with different output requirements.
/// Leave custom selectors, explicit options and non-Cerebras routes alone.
extension ModelProfile {
    func withCommandBudget(_ commandID: String) -> ModelProfile {
        guard connectionID == ProviderRuntimeCatalog.cerebrasConnectionID,
              let preset = ProviderRuntimeCatalog.profile(id),
              modelSelector == preset.modelSelector, options == preset.options,
              let current = options.maximumOutputTokens else { return self }
        let minimum: Int
        switch commandID {
        case "tip.volley":
            minimum = 4_096 // One JSON response includes up to 21 multilingual terms and glosses.
        case "answer.quick", "think.structure", "think.expand":
            minimum = 8_192
        case "think.meaning":
            minimum = 16_384
        case "map.draw":
            minimum = 16_384
        case "translate", "express.alternatives", "draft.email", "draft.message", "decide.stance", "regex.write":
            minimum = 16_384
        default:
            return self // Keep small, bounded outputs such as slugs and search queries small.
        }
        guard current < minimum else { return self }
        // A per-request ceiling doesn't rename the profile in the settings picker.
        let adjusted = ModelGenerationOptions(reasoning: options.reasoning, maximumOutputTokens: minimum,
                                              temperature: options.temperature)
        return ModelProfile(id: id, connectionID: connectionID, displayName: displayName, modelSelector: modelSelector,
                            options: adjusted, capabilities: capabilities, eligibleCommandIDs: eligibleCommandIDs,
                            revision: revision)
    }
}

extension ModelProviderRegistry {
    /// Apply the same effective options to preflight, dispatch and receipts.
    /// Automatic routes may have evidence only for the old, smaller ceiling.
    /// In that case run exactly that profile until the new limit qualifies.
    func commandProfile(_ id: String, settings: ProviderRuntimeSettings, commandID: String,
                        source: ModelSelectionSource? = nil) -> ModelProfile? {
        guard let base = effectiveProfile(id, settings: settings) else { return nil }
        guard settings.profile(id)?.options == nil else { return base }
        let enlarged = base.withCommandBudget(commandID)
        if source == .policyDefault, enlarged != base,
           let shape = policy.command(named: commandID)?.outputShape,
           !isQualified(commandID: commandID, profile: enlarged, outputShape: shape),
           isQualified(commandID: commandID, profile: base, outputShape: shape) {
            return base
        }
        return enlarged
    }
}
