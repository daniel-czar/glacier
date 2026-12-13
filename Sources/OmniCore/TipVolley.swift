import Foundation

/// Tip: a few loose cue words in, a volley of guesses out, from four sides.
/// The model is the engine; everything in this file is the deterministic
/// form around it: the contract, its validation, the pick cache's match rule
/// and the grid's packing.

/// The four sides, in their fixed drawing order. A side with nothing to say
/// is not drawn.
public enum TipSide: String, CaseIterable, Sendable, Codable {
    case names
    case words
    case umbrellas
    case nearby

    public var label: String {
        switch self {
        case .names: "Names"
        case .words: "Words"
        case .umbrellas: "Umbrellas"
        case .nearby: "Nearby"
        }
    }
}

/// One cell's content: the term at full weight and an optional gloss.
public struct TipGuess: Equatable, Hashable, Sendable {
    public let term: String
    public let gloss: String?

    public init(term: String, gloss: String? = nil) {
        self.term = term
        self.gloss = gloss
    }
}

/// One validated volley: the non-empty sides in fixed order.
public struct TipVolley: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
        public let side: TipSide
        public let guesses: [TipGuess]

        public init(side: TipSide, guesses: [TipGuess]) {
            self.side = side
            self.guesses = guesses
        }
    }

    public let groups: [Group]

    public init(groups: [Group]) {
        // Fixed order, silent sides dropped, whatever the caller passed.
        self.groups = TipSide.allCases.compactMap { side in
            let guesses = groups.filter { $0.side == side }.flatMap(\.guesses)
            return guesses.isEmpty ? nil : Group(side: side, guesses: guesses)
        }
    }

    public var count: Int { groups.reduce(0) { $0 + $1.guesses.count } }
    public var terms: [String] { groups.flatMap { $0.guesses.map(\.term) } }
    public func guesses(for side: TipSide) -> [TipGuess] { groups.first { $0.side == side }?.guesses ?? [] }
}

/// The `tip.volley` input: `{ "cue": …, "near": […], "not": […] }`.
public struct TipVolleyRequest: Equatable, Sendable, Codable {
    public let cue: String
    public let near: [String]
    public let not: [String]

    public init(cue: String, near: [String] = [], not: [String] = []) {
        self.cue = cue
        self.near = near
        self.not = not
    }

    /// The JSON the prompt carries; sorted keys are the contract's order.
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "{\"cue\":\"\",\"near\":[],\"not\":[]}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Folding and word rules shared by validation and the pick match.
public enum TipText {
    /// Case and diacritics folded, whitespace collapsed: `Säure  Blocker` → `saure blocker`.
    public static func fold(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Folded words for the pick match: anything that is not a letter or a
    /// digit separates. `Magen-Darm-Mittel` → `magen`, `darm`, `mittel`.
    public static func words(_ value: String) -> [String] {
        fold(value).split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
    }

    /// Hyphens and the en dash, which join words like a space does.
    private static func isHyphen(_ character: Character) -> Bool {
        character == "-" || character == "\u{2010}" || character == "\u{2011}" || character == "\u{2013}"
    }

    /// Runs of these become one space in a key: whitespace, hyphens, en dash.
    private static func separatesKey(_ character: Character) -> Bool {
        character.isWhitespace || isHyphen(character)
    }

    /// What a key sheds at its leading edge: opening brackets and quotes
    /// (`(blurb`, `"blurb`). A leading `.` stays: `.NET` is not `net`.
    private static let leadingEdge = CharacterSet(charactersIn: "\"'([{«»„“”‘’")
    /// What a key sheds at its trailing edge: `.,;:!?` and closing brackets
    /// and quotes (`blurb.`, `blurb)`, `faang,`). `#` and `+` stay: `C#`, `C++`.
    private static let trailingEdge = CharacterSet(charactersIn: ".,;:!?\"')]}«»“”‘’")

    private static func sheds(_ character: Character, _ set: CharacterSet) -> Bool {
        character.isWhitespace || character.unicodeScalars.allSatisfy(set.contains)
    }

    /// The identity two terms share when they are the same guess: case and
    /// diacritics folded, opening brackets and quotes shed at the front,
    /// closing ones and `.,;:!?` at the end, runs of whitespace, hyphens and
    /// en dashes one space, every inner symbol kept. `Back-cover copy`,
    /// `back cover copy` and `(back-cover copy)` are one term; `C#`, `C++` and
    /// `C` are three, and `.NET` is not `net`. A term of separators or edge
    /// punctuation only has an empty key and is dropped as empty. Display
    /// text never changes.
    public static func key(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var key = Substring(folded.split(whereSeparator: separatesKey).joined(separator: " "))
        while let first = key.first, sheds(first, leadingEdge) { key = key.dropFirst() }
        while let last = key.last, sheds(last, trailingEdge) { key = key.dropLast() }
        return key.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The cue's words as keys, for "never a cue word": each whitespace-split
    /// token, its parts split on `/` and hyphens when a part has three letters
    /// or more, and the token without a possessive `'s` when that stem has
    /// three letters or more. `pill/tablet` gives `tablet`, `magen-darm` gives
    /// `darm`, `Rennie's` gives `rennie`; `objective-c` does not give `c`,
    /// `it's` does not give `it`, and `c#` stays `c#`.
    public static func cueWords(_ cue: String) -> [String] {
        var words: [String] = []
        for token in cue.split(whereSeparator: \.isWhitespace).map(String.init) {
            var forms = [token]
            // The stem keeps its hyphens, so `magen-darm's` still gives `darm`.
            var trimmed = Substring(token.lowercased())
            while let last = trimmed.last, sheds(last, trailingEdge) { trimmed = trimmed.dropLast() }
            for suffix in ["'s", "’s"] where trimmed.hasSuffix(suffix) {
                let stem = String(trimmed.dropLast(suffix.count))
                if key(stem).count >= 3 { forms.append(stem) }
            }
            for form in forms {
                words.append(key(form))
                let parts = form.split(whereSeparator: { $0 == "/" || isHyphen($0) }).map { key(String($0)) }
                if parts.count > 1 { words += parts.filter { $0.count >= 3 } }
            }
        }
        var seen: Set<String> = []
        return words.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The cue as typed, without the whitespace that does not change it.
    public static func normalizedCue(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A display term: trimmed, inner whitespace collapsed, case kept.
    public static func display(_ value: String) -> String { normalizedCue(value) }

    /// Send when the cue has at least two words or six characters.
    public static func isSendable(_ cue: String) -> Bool {
        let normalized = normalizedCue(cue)
        return normalized.split(separator: " ").count >= 2 || normalized.count >= 6
    }
}

/// The prompt's one shape example: one item per side for a cue far from
/// typical cues. Its terms belong to that example cue only; a reply of
/// nothing but them is an echo (`isEcho`), and otherwise none is dropped.
public enum TipVolleyExample {
    public struct Item: Sendable, Equatable {
        public let side: TipSide
        public let term: String
        public let gloss: String
    }

    public static let cue = "small moon red planet"
    public static let items: [Item] = [
        Item(side: .names, term: "Phobos", gloss: "larger moon of Mars"),
        Item(side: .words, term: "moonlet", gloss: "a very small moon"),
        Item(side: .umbrellas, term: "natural satellite", gloss: "what it is"),
        Item(side: .nearby, term: "Deimos", gloss: "the other Martian moon"),
    ]

    public static var termKeys: Set<String> { Set(items.map { TipText.key($0.term) }) }

    /// The example as the prompt shows it, keys in drawing order.
    public static var json: String {
        let sides = TipSide.allCases.map { side in
            let entries = items.filter { $0.side == side }.map { #"{"t": "\#($0.term)", "g": "\#($0.gloss)"}"# }
            return #""\#(side.rawValue)": [\#(entries.joined(separator: ", "))]"#
        }
        return "{" + sides.joined(separator: ", ") + "}"
    }

    /// A validated volley echoes the example when it holds something and
    /// every term is one of the example's terms, on any side. Real content
    /// keeps them all: a true answer about the example's subject (`moons of
    /// mars`) sits on exactly the example's sides, and a stray one is harmless.
    public static func isEcho(_ volley: TipVolley) -> Bool {
        let keys = termKeys
        return volley.count > 0 && volley.terms.allSatisfy { keys.contains(TipText.key($0)) }
    }
}

/// The app's check on a reply. Unknown keys are ignored. An item whose `t`
/// is empty, longer than 40 characters or more than four words is dropped;
/// a gloss longer than 40 characters is dropped and its term kept. Terms are
/// compared by `TipText.key` (case and diacritics folded, symbols kept); a
/// duplicate across sides is dropped (the earlier side wins), and so is
/// anything equal to a cue word, the whole cue, an anchor or a shown term.
/// A side keeps at most nine. What is left, if it is nothing but the prompt
/// example's terms, is an echo and comes back empty.
public enum TipVolleyValidator {
    public static let maximumTermCharacters = 40
    public static let maximumTermWords = 4
    public static let maximumGlossCharacters = 40
    public static let maximumPerSide = 9
    /// Fewer than this many items is a failure (failure mark, Picked stays).
    public static let minimumItems = 3

    /// `alsoShown` are terms on screen that a request does not carry in
    /// `not` (Picked, for a base volley): they are removed here like `not` terms.
    public static func validate(_ object: [String: Any], request: TipVolleyRequest, alsoShown: [String] = []) -> TipVolley {
        var excluded = Set(TipText.cueWords(request.cue))
        excluded.insert(TipText.key(request.cue))
        for term in request.near + request.not + alsoShown { excluded.insert(TipText.key(term)) }
        excluded.remove("")
        var seen: Set<String> = []
        var groups: [TipVolley.Group] = []
        for side in TipSide.allCases {
            guard let items = object[side.rawValue] as? [Any] else { continue }
            var guesses: [TipGuess] = []
            for case let item as [String: Any] in items {
                // Past the cap a side says nothing more; a later side may still use the term.
                if guesses.count == maximumPerSide { break }
                guard let raw = item["t"] as? String else { continue }
                let term = TipText.display(raw)
                guard !term.isEmpty, term.count <= maximumTermCharacters,
                      term.split(separator: " ").count <= maximumTermWords else { continue }
                var gloss = (item["g"] as? String).map(TipText.display)
                if let value = gloss, value.isEmpty || value.count > maximumGlossCharacters { gloss = nil }
                let key = TipText.key(term)
                guard !key.isEmpty, !excluded.contains(key), seen.insert(key).inserted else { continue }
                guesses.append(TipGuess(term: term, gloss: gloss))
            }
            if !guesses.isEmpty { groups.append(TipVolley.Group(side: side, guesses: guesses)) }
        }
        let volley = TipVolley(groups: groups)
        // Nothing but the prompt's example is an echo: the ordinary too-few failure.
        return TipVolleyExample.isEcho(volley) ? TipVolley(groups: []) : volley
    }
}

/// A stored pick: the tool's cache, kept on this Mac.
public struct TipPick: Codable, Equatable, Sendable {
    public var term: String
    public var gloss: String?
    public var cue: String
    public var near: [String]
    public var pickedAt: Date
    public var count: Int

    public init(term: String, gloss: String? = nil, cue: String, near: [String] = [], pickedAt: Date, count: Int = 1) {
        self.term = term
        self.gloss = gloss
        self.cue = cue
        self.near = near
        self.pickedAt = pickedAt
        self.count = max(1, count)
    }
}

/// The pick cache's rules: fold both cues, drop words under three letters, a
/// pick matches on one shared word; shared words first, then recency; three
/// shown.
public enum TipPicks {
    public static let shownLimit = 3
    public static let minimumWordLength = 3
    public static let capacity = 1_000

    public static func significantWords(_ cue: String) -> Set<String> {
        Set(TipText.words(cue).filter { $0.count >= minimumWordLength })
    }

    /// A pick with its cue's words folded once, so a keystroke does not fold
    /// every stored cue again.
    public struct IndexedPick: Equatable, Sendable {
        public let pick: TipPick
        public let words: Set<String>

        public init(_ pick: TipPick) {
            self.pick = pick
            words = TipPicks.significantWords(pick.cue)
        }
    }

    public static func indexed(_ picks: [TipPick]) -> [IndexedPick] { picks.map(IndexedPick.init) }

    public static func matching(_ cue: String, in picks: [TipPick], limit: Int = shownLimit) -> [TipPick] {
        matching(cue, in: indexed(picks), limit: limit)
    }

    public static func matching(_ cue: String, in picks: [IndexedPick], limit: Int = shownLimit) -> [TipPick] {
        let typed = significantWords(cue)
        guard !typed.isEmpty, limit > 0 else { return [] }
        let scored: [(offset: Int, pick: TipPick, shared: Int)] = picks.enumerated().compactMap { offset, indexed in
            let shared = typed.intersection(indexed.words).count
            return shared >= 1 ? (offset, indexed.pick, shared) : nil
        }
        return scored.sorted { left, right in
            if left.shared != right.shared { return left.shared > right.shared }
            if left.pick.pickedAt != right.pick.pickedAt { return left.pick.pickedAt > right.pick.pickedAt }
            return left.offset < right.offset
        }.prefix(limit).map(\.pick)
    }

    /// Records a copy. The same term again (folded) counts up; its cue,
    /// anchors and time take the latest, a new gloss replaces the old one.
    /// The latest pick is first.
    public static func recording(term: String, gloss: String?, cue: String, near: [String], at date: Date,
                                 into picks: [TipPick], capacity: Int = capacity) -> [TipPick] {
        let display = TipText.display(term)
        let key = TipText.key(display)
        guard !key.isEmpty else { return picks }
        var result = picks
        let cue = TipText.normalizedCue(cue)
        if let index = result.firstIndex(where: { TipText.key($0.term) == key }) {
            var pick = result.remove(at: index)
            pick.term = display
            if let gloss, !gloss.isEmpty { pick.gloss = gloss }
            pick.cue = cue
            pick.near = near
            pick.pickedAt = date
            pick.count += 1
            result.insert(pick, at: 0)
        } else {
            result.insert(TipPick(term: display, gloss: gloss, cue: cue, near: near, pickedAt: date), at: 0)
        }
        return Array(result.prefix(max(1, capacity)))
    }
}

/// Where a cell sits in its group's rows: three columns, a term wider than
/// one cell takes two, then three.
public struct TipGridPlacement: Equatable, Sendable {
    public let index: Int
    public let column: Int
    public let span: Int

    public init(index: Int, column: Int, span: Int) {
        self.index = index
        self.column = column
        self.span = span
    }
}

public enum TipGridMove: Equatable, Sendable {
    case to(Int)
    /// ↓ on the last row: the request for More.
    case pastLastRow
    case none
}

/// The grid's arithmetic: three cells to a row, the two-cell rule, in-order
/// packing, and arrow moves across groups.
public enum TipGrid {
    public static let columns = 3

    /// The cells a term needs: one when it fits, else two, else three. A
    /// term wider than three cells still takes three and wraps there; it is
    /// never cut. `termWidth` is the width the drawn label needs for one line,
    /// compared exactly with the label's width in `span` cells.
    public static func span(termWidth: Double, cellsWidth: Double, columns: Int = columns,
                            columnGap: Double, horizontalPadding: Double) -> Int {
        let count = max(1, columns)
        for span in 1..<count where termWidth <= labelWidth(span: span, cellsWidth: cellsWidth, columns: count,
                                                             columnGap: columnGap, horizontalPadding: horizontalPadding) {
            return span
        }
        return count
    }

    /// The label's width inside a cell `span` columns wide.
    public static func labelWidth(span: Int, cellsWidth: Double, columns: Int = columns,
                                  columnGap: Double, horizontalPadding: Double) -> Double {
        let count = max(1, columns)
        let column = (cellsWidth - Double(count - 1) * columnGap) / Double(count)
        return Double(span) * column + Double(span - 1) * columnGap - horizontalPadding
    }

    /// In-order packing: a cell that does not fit what is left of a row
    /// starts the next one, so the model's order within a side is kept.
    public static func pack(spans: [Int], columns: Int = columns) -> [[TipGridPlacement]] {
        let count = max(1, columns)
        var rows: [[TipGridPlacement]] = []
        var row: [TipGridPlacement] = []
        var column = 0
        for (index, raw) in spans.enumerated() {
            let span = min(max(1, raw), count)
            if column + span > count {
                rows.append(row)
                row = []
                column = 0
            }
            row.append(TipGridPlacement(index: index, column: column, span: span))
            column += span
            if column == count {
                rows.append(row)
                row = []
                column = 0
            }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    /// ←→ step in reading order; ↑↓ move to the cell of the next row that
    /// covers the current column (else the nearest), across groups. ↓ on the
    /// last row is `pastLastRow`.
    public static func move(from index: Int, columns dx: Int, rows dy: Int, in rows: [[TipGridPlacement]]) -> TipGridMove {
        let flat = rows.flatMap { $0 }
        guard let first = flat.first else { return .none }
        guard let position = flat.firstIndex(where: { $0.index == index }) else { return .to(first.index) }
        if dx != 0 {
            let target = position + dx
            return flat.indices.contains(target) ? .to(flat[target].index) : .none
        }
        guard dy != 0, let rowIndex = rows.firstIndex(where: { $0.contains { $0.index == index } }) else { return .none }
        let current = flat[position]
        let target = rowIndex + dy
        if target >= rows.count { return dy > 0 ? .pastLastRow : .none }
        guard target >= 0 else { return .none }
        let candidates = rows[target]
        if let covering = candidates.first(where: { $0.column <= current.column && current.column < $0.column + $0.span }) {
            return .to(covering.index)
        }
        let centre = Double(current.column) + Double(current.span) / 2
        let nearest = candidates.min { left, right in
            abs(Double(left.column) + Double(left.span) / 2 - centre) < abs(Double(right.column) + Double(right.span) / 2 - centre)
        }
        return nearest.map { .to($0.index) } ?? .none
    }
}
