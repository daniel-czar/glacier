import Foundation

/// Pad-local Paper entry: `/paper cleveland 1988`. The rest is the field.
public enum OmniPaperRoute {
    public static let token = "/paper"

    public static func query(in text: String) -> String? {
        let input = text.drop(while: \.isWhitespace)
        guard input.hasPrefix(token) else { return nil }
        let tail = input.dropFirst(token.count)
        guard tail.isEmpty || tail.first?.isWhitespace == true else { return nil }
        return tail.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
