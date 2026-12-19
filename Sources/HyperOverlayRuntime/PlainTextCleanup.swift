import Foundation

/// Removes a small set of inline formatting from copied text while preserving its layout.
public enum PlainTextCleanup {
    public static func plainText(_ source: String) -> String {
        guard source.contains(where: { "*_[".contains($0) }) else { return source }
        let document = Document(source)
        return document.render(formatting: document.outerFormatting())
    }

    /// Returns the cleaned text with the first label kept in each slash-separated link chain.
    /// Returns nil when the selection does not contain such a chain.
    public static func keepingFirstLinkedAlternative(
        _ source: String,
        richLinkRanges: [NSRange] = []
    ) -> String? {
        guard source.contains("/"), !richLinkRanges.isEmpty || source.contains("[") else { return nil }
        let document = Document(source, richLinkRanges: richLinkRanges)
        let formatting = document.outerFormatting()
        let omissions = document.alternativeOmissions(ignoring: formatting)
        guard !omissions.isEmpty else { return nil }
        return document.render(formatting: formatting, omitting: omissions)
    }
}

private extension PlainTextCleanup {
    struct Link {
        let source: Range<Int>
        let label: Range<Int>

        var isRich: Bool { source == label }
    }

    struct Document {
        let characters: [Character]
        let literals: [Int: Int]
        let links: [Link]
        let linksByStart: [Int: Link]

        init(_ text: String, richLinkRanges: [NSRange] = []) {
            let characters = Array(text)
            let richLinks = Self.richLinks(in: text, ranges: richLinkRanges)
            var literals = Self.literalSpans(in: characters, richLinks: richLinks)
            let links = Self.findLinks(in: characters, literals: &literals, richLinks: richLinks)
            self.characters = characters
            self.links = links
            self.linksByStart = Dictionary(uniqueKeysWithValues: links.map { ($0.source.lowerBound, $0) })
            self.literals = literals
        }

        func alternativeOmissions(ignoring formatting: Set<Int>) -> [Int: Int] {
            var omissions: [Int: Int] = [:]
            for (first, second) in zip(links, links.dropFirst()) {
                guard !first.label.isEmpty, !second.label.isEmpty else { continue }
                let separator = first.source.upperBound..<second.source.lowerBound
                var hasSlash = false
                var adjacent = true
                for index in separator where !formatting.contains(index) {
                    let character = characters[index]
                    if character == "/", !hasSlash {
                        hasSlash = true
                    } else if !character.isWhitespace || character.isNewline {
                        adjacent = false
                        break
                    }
                }
                if adjacent, hasSlash {
                    omissions[separator.lowerBound] = second.source.upperBound
                }
            }
            return omissions
        }

        func outerFormatting() -> Set<Int> {
            emphasis(in: characters.indices) { index in
                linksByStart[index]?.source.upperBound ?? literals[index]
            }
        }

        func render(formatting: Set<Int>, omitting omissions: [Int: Int] = [:]) -> String {
            var result = ""
            var index = 0
            while index < characters.count {
                if let end = omissions[index] {
                    index = end
                } else if let link = linksByStart[index] {
                    if link.isRich {
                        result += PlainTextCleanup.plainText(String(characters[link.label]))
                    } else {
                        let labelFormatting = emphasis(in: link.label) { literals[$0] }
                        var position = link.label.lowerBound
                        while position < link.label.upperBound {
                            if let end = literals[position], end <= link.label.upperBound {
                                result.append(contentsOf: characters[position..<end])
                                position = end
                                continue
                            }
                            if Self.isEscape(at: position, in: characters, end: link.label.upperBound) {
                                position += 1
                            }
                            if !labelFormatting.contains(position) {
                                result.append(characters[position])
                            }
                            position += 1
                        }
                    }
                    index = link.source.upperBound
                } else {
                    if !formatting.contains(index) {
                        result.append(characters[index])
                    }
                    index += 1
                }
            }
            return result
        }

        private static func richLinks(in text: String, ranges: [NSRange]) -> [Int: Int] {
            guard !ranges.isEmpty else { return [:] }
            let offsets = Dictionary(uniqueKeysWithValues: text.indices.enumerated().map { ($0.element, $0.offset) })
            let utf16Count = text.utf16.count
            var richLinks: [Int: Int] = [:]
            var priorEnd = 0
            for range in ranges.sorted(by: { $0.location < $1.location }) {
                guard range.location >= 0, range.location <= utf16Count, range.length > 0,
                      range.length <= utf16Count - range.location, let link = Range(range, in: text),
                      let start = offsets[link.lowerBound], start >= priorEnd,
                      let end = link.upperBound == text.endIndex ? offsets.count : offsets[link.upperBound] else {
                    continue
                }
                richLinks[start] = end
                priorEnd = end
            }
            return richLinks
        }

        private static func literalSpans(in text: [Character], richLinks: [Int: Int]) -> [Int: Int] {
            // Inline code closes at the next backtick run of the same length.
            // Index those runs first so unmatched backticks do not cause repeated searches.
            var nextRun: [Int: Int] = [:]
            var codeEnd: [Int: Int] = [:]
            var index = text.endIndex
            while index > 0 {
                guard text[index - 1] == "`" else {
                    index -= 1
                    continue
                }
                let end = index
                repeat { index -= 1 } while index > 0 && text[index - 1] == "`"
                let length = end - index
                codeEnd[index] = nextRun.updateValue(end, forKey: length)
            }

            var literals: [Int: Int] = [:]
            let richStarts = richLinks.keys.sorted()
            var nextRich = 0
            var searchStart = 0
            index = 0
            while index < text.count {
                if let end = richLinks[index] {
                    literals[index] = end
                    index = end
                    searchStart = end
                    nextRich += 1
                    continue
                }
                let limit = nextRich < richStarts.count ? richStarts[nextRich] : text.count
                if isEscape(at: index, in: text, end: text.count) {
                    index = min(index + 2, limit)
                    continue
                }
                let marker = text[index]
                if marker == "`" || marker == "~" {
                    let end = runEnd(in: text, from: index)
                    let literalEnd = fencedCodeEnd(in: text, start: index, markerEnd: end)
                        ?? codeEnd[index]
                    if let literalEnd {
                        let clippedEnd = min(literalEnd, limit)
                        literals[index] = clippedEnd
                        index = clippedEnd
                    } else {
                        index = min(end, limit)
                    }
                    continue
                }
                if marker == ":", index > searchStart, index + 2 < limit,
                   text[index + 1] == "/", text[index + 2] == "/" {
                    var start = index
                    while start > searchStart, isSchemeCharacter(text[start - 1]) { start -= 1 }
                    if start < index, text[start].isASCII, text[start].isLetter {
                        var end = index + 3
                        while end < limit, !text[end].isWhitespace,
                              !"<>\"')]|".contains(text[end]), text[end] != "`" {
                            end += 1
                        }
                        // A URL can itself be the visible text of an emphasis run.
                        var last = end
                        while last > index + 3, ".,;:!?".contains(text[last - 1]) { last -= 1 }
                        while last > index + 3, "*_".contains(text[last - 1]) { last -= 1 }
                        // Only trim sentence punctuation to expose a trailing emphasis run.
                        let emphasisEnd = last < end && "*_".contains(text[last]) ? last : end
                        literals[start] = max(index + 3, emphasisEnd)
                        index = max(index + 1, end)
                        continue
                    }
                }
                index += 1
            }
            return literals
        }

        private static func fencedCodeEnd(in text: [Character], start: Int, markerEnd: Int) -> Int? {
            guard markerEnd - start >= 3 else { return nil }
            let marker = text[start]
            var beginning = start
            while beginning > 0, start - beginning < 3, text[beginning - 1] == " " { beginning -= 1 }
            guard beginning == 0 || text[beginning - 1].isNewline else { return nil }

            var cursor = markerEnd
            while cursor < text.count, !text[cursor].isNewline {
                // A backtick fence's info string cannot contain another backtick.
                if marker == "`", text[cursor] == marker { return nil }
                cursor += 1
            }
            while cursor < text.count {
                cursor += 1
                let lineStart = cursor
                while cursor < text.count, cursor - lineStart < 3, text[cursor] == " " { cursor += 1 }
                let candidate = cursor
                if candidate < text.count, text[candidate] == marker {
                    cursor = runEnd(in: text, from: candidate)
                    if cursor - candidate >= markerEnd - start {
                        while cursor < text.count, isInlineSpace(text[cursor]) { cursor += 1 }
                        if cursor == text.count || text[cursor].isNewline { return cursor }
                    }
                }
                while cursor < text.count, !text[cursor].isNewline { cursor += 1 }
            }
            return text.count
        }

        private struct Bracket {
            let start: Int
            var pipe: Int?
        }

        private static func findLinks(
            in text: [Character],
            literals: inout [Int: Int],
            richLinks: [Int: Int]
        ) -> [Link] {
            let parenthesisEnd = destinationParentheses(in: text)
            var links: [Link] = []
            var brackets: [Bracket] = []
            var previousBracket: Bracket?
            var firstPossibleWiki = 0
            var index = 0
            while index < text.count {
                if let end = literals[index] {
                    if richLinks[index] != nil {
                        links.append(Link(source: index..<end, label: index..<end))
                    }
                    index = end
                    previousBracket = nil
                    continue
                }
                if isEscape(at: index, in: text, end: text.count) {
                    index += 2
                    previousBracket = nil
                    continue
                }
                let character = text[index]
                defer { index += 1 }
                if character.isNewline { firstPossibleWiki = index + 1 }
                if character == "[" {
                    brackets.append(Bracket(start: index))
                } else if character == "|", let last = brackets.indices.last, brackets[last].pipe == nil {
                    brackets[last].pipe = index
                }
                guard character == "]", let bracket = brackets.popLast() else {
                    if character != "]" { previousBracket = nil }
                    continue
                }
                let sourceStart = bracket.start
                let isImage = sourceStart > 0 && text[sourceStart - 1] == "!"
                    && !isEscaped(at: sourceStart - 1, in: text)
                let link: Link?
                if let inner = previousBracket, inner.start == sourceStart + 1,
                   sourceStart >= firstPossibleWiki,
                   (inner.pipe ?? index - 1) > inner.start + 1 {
                    let label = (inner.pipe.map { $0 + 1 } ?? (inner.start + 1))..<(index - 1)
                    link = label.isEmpty ? nil : Link(source: sourceStart..<(index + 1), label: label)
                } else if index + 1 < text.count, text[index + 1] == "(",
                          let end = markdownLinkEnd(in: text, after: index + 1, parentheses: parenthesisEnd) {
                    link = Link(source: sourceStart..<end, label: (sourceStart + 1)..<index)
                } else {
                    link = nil
                }
                previousBracket = bracket
                if let link, links.last.map({ $0.source.upperBound <= sourceStart }) ?? true {
                    if isImage {
                        literals[sourceStart - 1] = link.source.upperBound
                    } else {
                        links.append(link)
                    }
                    index = link.source.upperBound - 1
                    previousBracket = nil
                }
            }
            return links
        }

        private static func destinationParentheses(in text: [Character]) -> [Int: Int] {
            var stack: [Int] = []
            var ends: [Int: Int] = [:]
            var cursor = 0
            while cursor < text.count {
                if isEscape(at: cursor, in: text, end: text.count) {
                    cursor += 2
                    continue
                }
                switch text[cursor] {
                case "(":
                    stack.append(cursor)
                case ")":
                    if let start = stack.popLast() { ends[start] = cursor + 1 }
                case let character where character.isWhitespace:
                    stack.removeAll(keepingCapacity: true)
                default:
                    break
                }
                cursor += 1
            }
            return ends
        }

        private static func markdownLinkEnd(
            in text: [Character], after open: Int, parentheses: [Int: Int]
        ) -> Int? {
            var cursor = open + 1
            while cursor < text.count, isInlineSpace(text[cursor]) { cursor += 1 }
            if cursor < text.count, text[cursor] == "<" {
                cursor += 1
                while cursor < text.count, !"<>".contains(text[cursor]), !text[cursor].isNewline {
                    cursor += isEscape(at: cursor, in: text, end: text.count) ? 2 : 1
                }
                guard cursor < text.count, text[cursor] == ">" else { return nil }
                cursor += 1
            } else {
                while cursor < text.count, !text[cursor].isWhitespace, text[cursor] != ")" {
                    if isEscape(at: cursor, in: text, end: text.count) {
                        cursor += 2
                    } else if text[cursor] == "(" {
                        guard let end = parentheses[cursor] else { return nil }
                        cursor = end
                    } else {
                        cursor += 1
                    }
                }
            }

            let destinationEnd = cursor
            while cursor < text.count, isInlineSpace(text[cursor]) { cursor += 1 }
            if cursor < text.count, cursor != destinationEnd, "\"'(".contains(text[cursor]) {
                let closing: Character = text[cursor] == "(" ? ")" : text[cursor]
                cursor += 1
                while cursor < text.count, text[cursor] != closing, !text[cursor].isNewline {
                    cursor += isEscape(at: cursor, in: text, end: text.count) ? 2 : 1
                }
                guard cursor < text.count, text[cursor] == closing else { return nil }
                cursor += 1
                while cursor < text.count, isInlineSpace(text[cursor]) { cursor += 1 }
            }
            return cursor < text.count && text[cursor] == ")" ? cursor + 1 : nil
        }

        private struct Delimiter {
            let start: Int
            let length: Int
            let canClose: Bool
            var end: Int

            var group: Int { (canClose ? 3 : 0) + length % 3 }
        }

        private struct Openers {
            var delimiters: [Delimiter] = []
            // Only the closest opener in each of these six groups can be the match.
            private var groups = Array(repeating: [Int](), count: 6)

            func lastMatch(closingLength: Int, canOpen: Bool) -> Int? {
                var match: Int?
                for group in groups {
                    guard let index = group.last else { continue }
                    let opener = delimiters[index]
                    // Delimiter runs that can both open and close follow Markdown's rule of three.
                    if (opener.canClose || canOpen), (opener.length + closingLength).isMultiple(of: 3),
                       !(opener.length.isMultiple(of: 3) && closingLength.isMultiple(of: 3)) {
                        continue
                    }
                    if match.map({ index > $0 }) ?? true { match = index }
                }
                return match
            }

            mutating func append(_ opener: Delimiter) {
                groups[opener.group].append(delimiters.count)
                delimiters.append(opener)
            }

            mutating func removeLast() {
                let opener = delimiters.removeLast()
                groups[opener.group].removeLast()
            }
        }

        private func emphasis(in range: Range<Int>, skipping: (Int) -> Int?) -> Set<Int> {
            var formatting: Set<Int> = []
            var starOpeners = Openers()
            var underscoreOpeners = Openers()
            var index = range.lowerBound
            var afterNewline = false
            while index < range.upperBound {
                if let end = skipping(index), end <= range.upperBound {
                    index = end
                    afterNewline = false
                    continue
                }
                if Self.isEscape(at: index, in: characters, end: range.upperBound) {
                    index += 2
                    afterNewline = false
                    continue
                }
                let marker = characters[index]
                guard marker == "*" || marker == "_" else {
                    if marker.isNewline {
                        if afterNewline {
                            starOpeners = Openers()
                            underscoreOpeners = Openers()
                        }
                        afterNewline = true
                    } else if !marker.isWhitespace {
                        afterNewline = false
                    }
                    index += 1
                    continue
                }
                afterNewline = false
                let end = min(Self.runEnd(in: characters, from: index), range.upperBound)
                let before = index > range.lowerBound ? characters[index - 1] : " "
                let after = end < range.upperBound ? characters[end] : " "
                let beforePunctuation = Self.isFlankingPunctuation(before)
                let afterPunctuation = Self.isFlankingPunctuation(after)
                let left = !after.isWhitespace && (!afterPunctuation || before.isWhitespace || beforePunctuation)
                let right = !before.isWhitespace && (!beforePunctuation || after.isWhitespace || afterPunctuation)
                let canOpen = left && (marker == "*" || !right || beforePunctuation)
                let canClose = right && (marker == "*" || !left || afterPunctuation)
                if marker == "*" {
                    Self.matchEmphasis(index..<end, canOpen: canOpen, canClose: canClose,
                                       openers: &starOpeners, otherOpeners: &underscoreOpeners,
                                       formatting: &formatting)
                } else {
                    Self.matchEmphasis(index..<end, canOpen: canOpen, canClose: canClose,
                                       openers: &underscoreOpeners, otherOpeners: &starOpeners,
                                       formatting: &formatting)
                }
                index = end
            }
            return formatting
        }

        private static func matchEmphasis(
            _ run: Range<Int>, canOpen: Bool, canClose: Bool,
            openers: inout Openers, otherOpeners: inout Openers,
            formatting: inout Set<Int>
        ) {
            var close = run.lowerBound
            if canClose {
                while close < run.upperBound,
                      let match = openers.lastMatch(closingLength: run.count, canOpen: canOpen) {
                    var opener = openers.delimiters[match]
                    while openers.delimiters.count > match { openers.removeLast() }
                    while let other = otherOpeners.delimiters.last, other.start > opener.start {
                        otherOpeners.removeLast()
                    }
                    let length = min(opener.end - opener.start, run.upperBound - close) >= 2 ? 2 : 1
                    formatting.formUnion((opener.end - length)..<opener.end)
                    formatting.formUnion(close..<(close + length))
                    opener.end -= length
                    close += length
                    if opener.end > opener.start { openers.append(opener) }
                }
            }
            if canOpen, close < run.upperBound {
                openers.append(Delimiter(start: close, length: run.count, canClose: canClose, end: run.upperBound))
            }
        }

        private static func runEnd(in text: [Character], from start: Int) -> Int {
            var end = start + 1
            while end < text.count, text[end] == text[start] { end += 1 }
            return end
        }

        private static func isEscape(at index: Int, in text: [Character], end: Int) -> Bool {
            text[index] == "\\" && index + 1 < end && text[index + 1].isASCII
                && isFlankingPunctuation(text[index + 1])
        }

        private static func isEscaped(at index: Int, in text: [Character]) -> Bool {
            var start = index
            while start > 0, text[start - 1] == "\\" { start -= 1 }
            return (index - start) % 2 == 1
        }

        private static func isInlineSpace(_ character: Character) -> Bool {
            character == " " || character == "\t"
        }

        private static func isSchemeCharacter(_ character: Character) -> Bool {
            character.isASCII && (character.isLetter || character.isNumber || "+-.".contains(character))
        }

        private static func isFlankingPunctuation(_ character: Character) -> Bool {
            character.isPunctuation || character.isSymbol
        }
    }
}
