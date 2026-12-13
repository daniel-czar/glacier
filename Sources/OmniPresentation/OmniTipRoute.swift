import Foundation

/// Pad-local Tip entry: `/tip medicine de name magen`. The rest is the cue.
public enum OmniTipRoute {
    public static let token = "/tip"
    /// Why `/tip` does not open, true in every state: the module may be off,
    /// or the app offline, AI paused, or no connection ready for its model.
    public static let unavailableNotice = "Tip is unavailable. See Settings."

    public static func cue(in text: String) -> String? {
        let input = text.drop(while: \.isWhitespace)
        guard input.hasPrefix(token) else { return nil }
        let tail = input.dropFirst(token.count)
        guard tail.isEmpty || tail.first?.isWhitespace == true else { return nil }
        return tail.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
