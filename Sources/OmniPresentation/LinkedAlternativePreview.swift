import Foundation
import HyperOverlayRuntime

/// A local edit of the original selection. The pad may still contain the
/// imported text, or the user may have selected it all and typed the token.
public enum LinkedAlternativePreview {
    public static let token = "/keepfirst"
    public static let title = "Keep first linked alternative"

    public static func matches(_ input: String, selection: String?) -> Bool {
        guard input.contains(token) else { return false }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == token { return true }
        guard let selection else { return false }
        let source = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return false }
        if trimmed.hasSuffix(token) {
            let before = trimmed.dropLast(token.count)
            if before.last?.isWhitespace == true,
               before.trimmingCharacters(in: .whitespacesAndNewlines) == source { return true }
        }
        let after = trimmed.dropFirst(token.count)
        return trimmed.hasPrefix(token) && after.first?.isWhitespace == true
            && after.trimmingCharacters(in: .whitespacesAndNewlines) == source
    }

    /// Reserve malformed standalone invocations for local usage help. A
    /// literal at the end of another command's payload belongs to that command.
    public static func isCommandInput(_ input: String, selection: String?) -> Bool {
        guard input.contains(token) else { return false }
        if matches(input, selection: selection) { return true }
        let words = input.split(whereSeparator: \.isWhitespace)
        let original = selection?.split(whereSeparator: \.isWhitespace)
        let atom = Substring(token)
        if words.first == atom { return original?.first != atom }
        return words.last == atom && original?.last != atom && words.first?.hasPrefix("/") != true
    }

    @MainActor public static func result(for edit: SelectionEdit) -> String? {
        PlainTextCleanup.keepingFirstLinkedAlternative(edit.text, richLinkRanges: edit.links.map(\.range))
    }
}
