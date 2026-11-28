import Foundation
import OmniCore

/// Crossref's answer for one DOI (§6). Only `notFound` means "not in Crossref".
public enum OmniPaperDescription: Sendable, Equatable {
    case found(PaperRecord)
    case notFound
    case failed
}

/// The selected row's meta line (§6): where the typeset fields came from.
public enum OmniPaperMeta: Equatable, Sendable {
    case copied(Date)
    case checkingCrossref
    case crossref
    case openAlexOnly
    case openAlex
}

public struct OmniPaperRow: Equatable, Sendable, Identifiable {
    /// The merged record: what is typeset, copied and stored.
    public let record: PaperRecord
    public let matchedAuthors: Set<Int>
    public let copiedAt: Date?
    public let meta: OmniPaperMeta

    public var id: String { record.key }
    public var isCopied: Bool { copiedAt != nil }
}

/// Paper's interaction: copied papers on every keystroke, the registry
/// cascade after the debounce (in-flight work cancelled on the next edit),
/// then Crossref details for the selected row and the first five.
@MainActor
public final class OmniPaperSession {
    public typealias Search = @Sendable (PaperQuery) async -> PaperSearchOutcome
    public typealias Describe = @Sendable (String) async -> OmniPaperDescription
    /// Stores a copied record with its copy time (again, once Crossref has described it).
    public typealias RecordCopy = @MainActor (PaperRecord, Date) throws -> Void
    public typealias Remove = @MainActor (String, Date) async throws -> (PaperLibraryEntry, Int)?
    public typealias Restore = @MainActor (PaperLibraryEntry, Int) async throws -> Void
    public typealias SaveForm = @MainActor (PaperForm) -> Void

    /// Rows that ask Crossref for details: the selected one and the first five.
    public static let describedRowCount = 5
    /// At most this many Crossref requests in flight (polite pool: 10/s single).
    public static let describeConcurrency = 3

    public var onChange: (@MainActor () -> Void)?
    public private(set) var input = ""
    public private(set) var query = PaperQuery.parse("")
    public private(set) var form: PaperForm
    public private(set) var rows: [OmniPaperRow] = []
    public private(set) var selectedIndex: Int?
    public private(set) var isSearching = false
    public private(set) var outcome: PaperSearchOutcome?
    public private(set) var isOpen = false
    public private(set) var notice: String?
    /// Set when the key or the copied papers could not be read.
    public private(set) var setupNotice: String?

    public var selectedRow: OmniPaperRow? {
        guard let selectedIndex, rows.indices.contains(selectedIndex) else { return nil }
        return rows[selectedIndex]
    }
    public var copyText: String? {
        guard isOpen, !isSaving, let row = selectedRow, row.isCopied || canSearchOnline() else { return nil }
        return PaperCitation.copyText(for: row.record, form: form)
    }
    public var selectedDOIURL: URL? { isOpen && canSearchOnline() ? selectedRow?.record.doiURL : nil }
    /// ⌘⌫ removes a copied row only when it was chosen on purpose (↑↓ or a
    /// click) or the field is empty; otherwise it keeps deleting the line.
    public var canRemoveSelected: Bool {
        isOpen && selectedRow?.isCopied == true && !isSaving
            && (selectionChosen || input.trimmingCharacters(in: .whitespaces).isEmpty)
    }
    public var canUndoRemove: Bool { isOpen && undoSnapshot != nil && !isSaving }
    public var copiedCount: Int { library.count }

    private var library: [PaperLibraryEntry]
    private var copiedRows: [PaperResultRow] = []
    private var details: [String: OmniPaperDescription] = [:]
    /// Lookups that failed this time; not cached, so a later selection asks again.
    private var failedDetails: Set<String> = []
    private var describing: Set<String> = []
    private var describeQueue: [String] = []
    private let search: Search
    private let describe: Describe
    private let recordCopy: RecordCopy
    private let refineCopy: RecordCopy
    private let canSearchOnline: @Sendable () -> Bool
    private let canSuggestSearch: @Sendable () -> Bool
    private let remove: Remove
    private let restore: Restore
    private let saveForm: SaveForm
    private let debounce: Duration
    private var revision: UInt64 = 0
    private var work: Task<Void, Never>?
    private var describeTasks: [String: Task<Void, Never>] = [:]
    private var isSaving = false
    private var selectionChosen = false
    private var undoSnapshot: (entry: PaperLibraryEntry, index: Int)?
    private var online = true
    private var suggestions = false

    public init(
        library: [PaperLibraryEntry],
        form: PaperForm = .citationAndDOI,
        debounce: Duration = .milliseconds(350),
        setupNotice: String? = nil,
        canSearchOnline: @escaping @Sendable () -> Bool = { true },
        canSuggestSearch: @escaping @Sendable () -> Bool = { false },
        search: @escaping Search,
        describe: @escaping Describe,
        recordCopy: @escaping RecordCopy = { _, _ in },
        refineCopy: RecordCopy? = nil,
        remove: @escaping Remove = { _, _ in nil },
        restore: @escaping Restore = { _, _ in },
        saveForm: @escaping SaveForm = { _ in }
    ) {
        self.library = library
        self.form = form
        self.debounce = debounce
        self.setupNotice = setupNotice
        self.canSearchOnline = canSearchOnline
        self.canSuggestSearch = canSuggestSearch
        self.search = search
        self.describe = describe
        self.recordCopy = recordCopy
        self.refineCopy = refineCopy ?? recordCopy
        self.remove = remove
        self.restore = restore
        self.saveForm = saveForm
    }

    public func open(input: String = "") {
        invalidate()
        isOpen = true
        self.input = ""
        notice = nil
        undoSnapshot = nil
        inputChanged(input)
    }

    public func close() {
        invalidate()
        isOpen = false
        input = ""
        query = PaperQuery.parse("")
        rows = []
        copiedRows = []
        outcome = nil
        selectedIndex = nil
        notice = nil
        undoSnapshot = nil
        onChange?()
    }

    public func refreshRequestPolicy() {
        guard isOpen, online != canSearchOnline() || suggestions != canSuggestSearch() else { return }
        inputChanged(input)
    }

    public func cancelRemoteSearch() {
        invalidate()
        outcome = nil
        details.removeAll()
        failedDetails.removeAll()
        rebuildRows(keepingSelection: true)
        onChange?()
    }

    public func inputChanged(_ next: String) {
        guard isOpen else { return }
        invalidate()
        input = next
        notice = nil
        undoSnapshot = nil
        selectionChosen = false
        query = PaperQuery.parse(next)
        online = canSearchOnline()
        suggestions = canSuggestSearch()
        outcome = nil
        refreshCopied()
        rebuildRows(keepingSelection: false)
        guard query.shape != .empty else {
            onChange?()
            return
        }
        guard online else {
            outcome = PaperSearchOutcome(failure: .offline)
            onChange?()
            return
        }
        isSearching = true
        let requestRevision = revision
        let query = self.query
        onChange?()
        work = Task { [weak self, search, debounce] in
            do { try await Task.sleep(for: debounce) } catch { return }
            guard !Task.isCancelled, let self, self.isCurrent(requestRevision) else { return }
            let result = await search(query)
            guard !Task.isCancelled, self.isCurrent(requestRevision) else { return }
            guard self.canSearchOnline() else { self.refreshRequestPolicy(); return }
            self.isSearching = false
            self.outcome = result
            self.rebuildRows(keepingSelection: true)
            self.requestDetails()
            self.onChange?()
        }
    }

    public func moveSelection(by offset: Int) {
        guard isOpen, !rows.isEmpty else { return }
        let index = selectedIndex ?? 0
        selectedIndex = max(0, min(rows.count - 1, index + offset))
        selectionChosen = true
        notice = nil
        undoSnapshot = nil
        requestDetails()
        onChange?()
    }

    public func select(_ index: Int) {
        guard isOpen, rows.indices.contains(index) else { return }
        selectedIndex = index
        selectionChosen = true
        requestDetails()
        onChange?()
    }

    /// ⇥: the next form. It sticks between uses (C169).
    public func cycleForm() {
        guard isOpen else { return }
        form = form.next
        saveForm(form)
        onChange?()
    }

    /// Called after Enter copied: the record joins the copied papers. Enter
    /// copies what is shown; if Crossref had not answered yet, the stored
    /// record is described once more after closing and replaced by the merge.
    @discardableResult
    public func noteCopied() -> Bool {
        guard copyText != nil, let row = selectedRow else { return false }
        let date = Date()
        do {
            try recordCopy(row.record, date)
        } catch {
            notice = "Copied to the clipboard. Could not save to copied papers."
            onChange?()
            return false
        }
        let entry = PaperLibraryEntry(record: row.record, copiedAt: date)
        library.removeAll { $0.record.key == entry.record.key }
        library.insert(entry, at: 0)
        guard canSearchOnline(), row.meta == .checkingCrossref || row.meta == .openAlex,
              let doi = row.record.doi else { return true }
        let record = row.record
        Task { [describe, refineCopy] in
            guard case .found(let crossref) = await describe(doi),
                  let merged = PaperRecord.merged(openAlex: record, crossref: crossref) else { return }
            try? refineCopy(merged, date)
        }
        return true
    }

    /// O54: ⌘⌫ on a copied row removes it at once; ⌘Z puts it back.
    @discardableResult
    public func removeSelected() -> Bool {
        guard canRemoveSelected, let row = selectedRow, let copiedAt = row.copiedAt else { return false }
        let key = row.record.key
        let currentRevision = revision
        isSaving = true
        onChange?()
        Task { [weak self, remove] in
            do {
                let removed = try await remove(key, copiedAt)
                guard let self else { return }
                self.isSaving = false
                self.library.removeAll { $0.record.key == key }
                guard self.isOpen else { return }
                self.refreshCopied()
                self.rebuildRows(keepingSelection: true)
                if let removed, self.revision == currentRevision {
                    self.undoSnapshot = (removed.0, removed.1)
                    self.notice = "Removed from copied papers"
                }
                self.onChange?()
            } catch {
                guard let self else { return }
                self.isSaving = false
                self.notice = "Could not remove this paper. Check the copied-papers file."
                self.onChange?()
            }
        }
        return true
    }

    @discardableResult
    public func undoRemove() -> Bool {
        guard canUndoRemove, let snapshot = undoSnapshot else { return false }
        isSaving = true
        undoSnapshot = nil
        onChange?()
        Task { [weak self, restore] in
            do {
                try await restore(snapshot.entry, snapshot.index)
                guard let self else { return }
                self.isSaving = false
                if !self.library.contains(where: { $0.record.key == snapshot.entry.record.key }) {
                    self.library.insert(snapshot.entry, at: min(snapshot.index, self.library.count))
                }
                guard self.isOpen else { return }
                self.refreshCopied()
                self.rebuildRows(keepingSelection: true)
                self.selectedIndex = self.rows.firstIndex { $0.record.key == snapshot.entry.record.key } ?? self.selectedIndex
                self.notice = "Restored to copied papers"
                self.onChange?()
            } catch {
                guard let self else { return }
                self.isSaving = false
                self.notice = "Could not restore this paper."
                self.onChange?()
            }
        }
        return true
    }

    // MARK: Summary

    /// Registries unreachable and nothing from them: copied papers are the whole answer.
    public var copiedOnly: Bool {
        guard let outcome, outcome.failure != nil else { return false }
        return outcome.rows.isEmpty
    }

    /// The hover reason behind the failure mark.
    public var failureReason: String? { outcome?.failure?.description }

    /// The route line's warning: an action's notice, else (before typing)
    /// what is missing for the registries or the copied papers.
    public var warning: String? { notice ?? setupNotice }

    /// The summary's count phrase: `132 papers`, `arXiv 1706.03762`, `copied papers only`.
    public var summaryDetail: String {
        if copiedOnly { return "copied papers only" }
        if let identifier = query.identifier {
            if outcome?.identifierMissing == true { return "\(identifier.summary) · not found" }
            return identifier.summary
        }
        if query.shape == .empty {
            return library.isEmpty ? "No copied papers yet" : Self.count(library.count, "copied paper")
        }
        // OpenAlex's count already includes a copied paper it also found.
        let registryKeys = Set((outcome?.rows ?? []).map(\.record.key))
        let copiedOutside = rows.filter { $0.isCopied && !registryKeys.contains($0.id) }.count
        let total = max(rows.count, (outcome?.total ?? 0) + copiedOutside)
        if isSearching && rows.isEmpty { return "Searching" }
        return Self.count(total, "paper")
    }

    private static func count(_ value: Int, _ noun: String) -> String {
        let formatted = value.formatted(.number.grouping(.automatic))
        return "\(formatted) \(noun)\(value == 1 ? "" : "s")"
    }

    // MARK: Rows

    private func refreshCopied() {
        if query.shape == .empty {
            copiedRows = library.prefix(25).map { PaperResultRow(record: $0.record, copiedAt: $0.copiedAt) }
            return
        }
        copiedRows = library.compactMap { entry in
            PaperMatcher.libraryMatch(query, entry: entry).map {
                PaperResultRow(record: entry.record, matchedAuthors: $0, copiedAt: entry.copiedAt)
            }
        }
    }

    private func rebuildRows(keepingSelection: Bool) {
        let selectedKey = keepingSelection ? selectedRow?.id : nil
        let copiedKeys = Set(copiedRows.map(\.record.key))
        let registry = (outcome?.rows ?? []).filter { !copiedKeys.contains($0.record.key) }
        rows = copiedRows.map { row in
            OmniPaperRow(record: row.record, matchedAuthors: row.matchedAuthors, copiedAt: row.copiedAt,
                         meta: .copied(row.copiedAt ?? Date()))
        } + registry.map(displayRow)
        selectedIndex = selectedKey.flatMap { key in rows.firstIndex { $0.id == key } } ?? (rows.isEmpty ? nil : 0)
    }

    private func displayRow(_ row: PaperResultRow) -> OmniPaperRow {
        let record = row.record
        if record.details == .crossref {
            return OmniPaperRow(record: record, matchedAuthors: row.matchedAuthors, copiedAt: nil, meta: .crossref)
        }
        guard record.doi != nil else {
            return OmniPaperRow(record: record, matchedAuthors: row.matchedAuthors, copiedAt: nil, meta: .openAlex)
        }
        switch details[record.key] {
        case .found(let crossref)?:
            let merged = PaperRecord.merged(openAlex: record, crossref: crossref) ?? record
            // Crossref's byline may order authors differently; light by family name again.
            let lit = Self.relight(row.matchedAuthors, from: record, onto: merged)
            return OmniPaperRow(record: merged, matchedAuthors: lit, copiedAt: nil, meta: .crossref)
        case .notFound?:
            return OmniPaperRow(record: record, matchedAuthors: row.matchedAuthors, copiedAt: nil, meta: .openAlexOnly)
        case .failed?:
            return OmniPaperRow(record: record, matchedAuthors: row.matchedAuthors, copiedAt: nil, meta: .openAlex)
        case nil:
            let meta: OmniPaperMeta = failedDetails.contains(record.key) ? .openAlex : .checkingCrossref
            return OmniPaperRow(record: record, matchedAuthors: row.matchedAuthors, copiedAt: nil, meta: meta)
        }
    }

    private static func relight(_ matched: Set<Int>, from source: PaperRecord, onto target: PaperRecord) -> Set<Int> {
        let families = Set(matched.compactMap { source.authors.indices.contains($0) ? PaperText.fold(source.authors[$0].family) : nil })
        return Set(target.authors.indices.filter { families.contains(PaperText.fold(target.authors[$0].family)) })
    }

    // MARK: Crossref details

    /// Asks Crossref for the selected row and the first five, once per DOI
    /// for the session, at most three at a time.
    private func requestDetails() {
        guard isOpen, canSearchOnline() else { return }
        var wanted: [OmniPaperRow] = []
        if let selectedRow { wanted.append(selectedRow) }
        wanted += rows.prefix(Self.describedRowCount)
        for row in wanted where row.meta == .checkingCrossref || (row.id == selectedRow?.id && failedDetails.contains(row.id)) {
            let key = row.record.key
            guard details[key] == nil, !describing.contains(key), !describeQueue.contains(key) else { continue }
            if row.id == selectedRow?.id { describeQueue.insert(key, at: 0) } else { describeQueue.append(key) }
        }
        pumpDescribeQueue()
    }

    private func pumpDescribeQueue() {
        while describing.count < Self.describeConcurrency, !describeQueue.isEmpty {
            let key = describeQueue.removeFirst()
            guard let doi = rows.first(where: { $0.record.key == key })?.record.doi
                    ?? outcome?.rows.first(where: { $0.record.key == key })?.record.doi else { continue }
            describing.insert(key)
            describeTasks[key] = Task { [weak self, describe] in
                let answer = await describe(doi)
                guard let self, !Task.isCancelled else { return }
                self.describing.remove(key)
                self.describeTasks[key] = nil
                if answer == .failed { self.failedDetails.insert(key) }
                else {
                    self.failedDetails.remove(key)
                    self.details[key] = answer
                }
                guard self.isOpen else { return }
                self.rebuildRows(keepingSelection: true)
                self.pumpDescribeQueue()
                self.onChange?()
            }
        }
    }

    private func isCurrent(_ candidate: UInt64) -> Bool { isOpen && revision == candidate }

    private func invalidate() {
        revision &+= 1
        work?.cancel()
        work = nil
        isSearching = false
        describeTasks.values.forEach { $0.cancel() }
        describeTasks = [:]
        describing = []
        describeQueue = []
    }
}
