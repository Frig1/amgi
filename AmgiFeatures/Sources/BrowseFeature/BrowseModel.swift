//
//  BrowseModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import AppCore
import AppShared
import AnkiClients
import AnkiBackend
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import OSLog

enum BrowseMode: String, CaseIterable, Identifiable, Sendable {
    case notes = "Notes"
    case cards = "Cards"

    var id: String { rawValue }
}

/// Data state + load/search/mutation logic for the Browse screen. Mirrors
/// `DeckListModel`: the View owns navigation, sheets, selection, and the
/// toolbar, while the model owns I/O, paging, and query assembly so that
/// logic is testable in isolation and the View stays a thin presentation
/// wiring layer.
@Observable
@MainActor
final class BrowseModel {
    var searchText = ""
    var mode: BrowseMode = .notes
    /// Surfaced when a batch mutation partially or wholly fails.
    var errorMessage: String?
    var allNotes: [NoteRecord] = []
    var notes: [NoteRecord] = [] {
        didSet { if !isPatchingInPlace { resort() } }
    }
    var allCardIDs: [CardID] = []
    var visibleCardIDs: [CardID] = []
    var cardRecords: [CardID: CardRecord] = [:]
    var cardParentNotes: [NoteID: NoteRecord] = [:]
    /// Set only across `fetchNoteDetails`' single-element write. Filling a stub
    /// replaces one row's content without changing the list's membership, and
    /// re-sorting there ran a full sort *per row* as stubs filled during a
    /// scroll. Every other write to `notes` still re-sorts.
    private var isPatchingInPlace = false
    var allDecks: [DeckInfo] = []
    /// The top-level parent deck selected (stays set even when drilling into subdecks).
    var parentDeck: DeckInfo?
    /// The actual deck filter applied (could be parent or a subdeck).
    var activeDeck: DeckInfo?
    var isLoading = false
    /// True when the last search threw, so the empty state can say "search
    /// failed" rather than "no results".
    private(set) var searchFailed = false
    var hasMorePages = true
    var allTags: [String] = []
    var activeTag: String?
    var activeStateFilter: BrowseStateFilter?
    var activeFlagFilter: UInt32?
    var activeNotetypeFilter: String?
    var sortOrder: BrowseSortOrder = .dateDesc {
        didSet { resort() }
    }
    var availableColumns: [BrowseColumnInfo] = []
    var visibleColumnKeys: [String] = BrowsePreferences.loadVisibleColumns() {
        didSet {
            BrowsePreferences.saveVisibleColumns(visibleColumnKeys)
            rowDataByID = [:]
            configuredSignature = ""
        }
    }
    var sortColumnKey: String = BrowsePreferences.loadSortColumn() {
        didSet { BrowsePreferences.saveSortColumn(sortColumnKey) }
    }
    var sortDescending: Bool = BrowsePreferences.loadSortDescending() {
        didSet { BrowsePreferences.saveSortDescending(sortDescending) }
    }
    var rowDataByID: [Int64: BrowseRowData] = [:]
    @ObservationIgnored private var configuredSignature = ""
    @ObservationIgnored private var configureTask: (signature: String, task: Task<Void, Never>)?
    @ObservationIgnored private var searchGeneration = 0
    var notetypeNames: [NotetypeID: String] = [:] {
        didSet { if sortOrder == .templateAsc { resort() } }
    }

    /// First card of each note, resolved lazily by the row context menu.
    /// Cached here rather than in per-row `@State` so a row scrolling out and
    /// back doesn't re-issue the backend lookup.
    ///
    /// `@ObservationIgnored` on purpose: rows hold the resolved value in their
    /// own `@State` and reach this only through `firstCardID(for:)`. Observed,
    /// one row's entry landing would invalidate the menu button of every other
    /// row reading the dictionary — N writes fanning out to N rows on a scroll.
    @ObservationIgnored private var firstCardIDs: [NoteID: CardID] = [:]

    private let pageSize = 50

    @ObservationIgnored @Dependency(\.noteClient) var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) var store
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.cardClient) var cardClient
    @ObservationIgnored @Dependency(\.tagClient) var tagClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService

    // MARK: - Derived

    /// Stored, not computed: `body` reads this on every pass, and a computed
    /// property would re-sort the whole loaded list each time — including once
    /// per row as `fetchNoteDetails` fills in stubs during a scroll.
    private(set) var sortedNotes: [NoteRecord] = []

    private func resort() {
        guard sortColumnKey.isEmpty else {
            sortedNotes = notes
            return
        }
        switch sortOrder {
        case .dateDesc:
            sortedNotes = notes.sorted { $0.mod > $1.mod }
        case .titleAsc:
            sortedNotes = notes.sorted {
                $0.sfld.localizedCaseInsensitiveCompare($1.sfld) == .orderedAscending
            }
        case .templateAsc:
            sortedNotes = notes.sorted { (notetypeNames[$0.mid] ?? "") < (notetypeNames[$1.mid] ?? "") }
        }
    }

    var topLevelDecks: [DeckInfo] {
        allDecks.filter { !$0.name.contains("::") }
    }

    /// Direct children of the parent deck (shown as the second filter row).
    var childDecks: [DeckInfo] {
        guard let parent = parentDeck else { return [] }
        let prefix = parent.name + "::"
        return allDecks.filter { deck in
            guard deck.name.hasPrefix(prefix) else { return false }
            let remainder = deck.name.dropFirst(prefix.count)
            return !remainder.contains("::")
        }
    }

    // MARK: - Loading

    /// Everything the screen needs that isn't the note list itself. The list is
    /// driven separately by `.task(id: searchQuery)`, which also covers the
    /// first load — searching here too would issue the same query twice.
    func loadInitial() async {
        await loadDecks()
        allTags = ((try? await tagClient.getAllTags()) ?? []).sorted()
        let notetypes = notetypesService
        if let pairs = try? await backendOffload({ try notetypes.getNotetypeNames() }) {
            notetypeNames = Dictionary(uniqueKeysWithValues: pairs.map { ($0.id, $0.name) })
        }
        await ensureColumnsLoaded()
    }

    func ensureColumnsLoaded() async {
        guard availableColumns.isEmpty else { return }
        if let cols = try? await noteClient.allBrowserColumns() {
            availableColumns = cols
        }
    }

    func loadDecks() async {
        do {
            allDecks = try await deckClient.fetchAll()
        } catch {
            allDecks = []
        }
    }

    /// The full query the note list reflects. Drive `performSearch` from
    /// `.task(id: searchQuery)` so a change cancels the in-flight search
    /// instead of racing it.
    var searchQuery: String { buildQuery() }

    /// Runs the current query after a debounce.
    ///
    /// Both waits are cancellation points, and that is what makes this safe to
    /// re-enter: driven from `.task(id:)`, a superseded call is cancelled
    /// either during the sleep (so it never hits the backend) or before it can
    /// write results. Without those guards, typing "hello" issued five
    /// searches and the list showed whichever *returned* last.
    func performSearch(debounce: Duration = .milliseconds(250)) async {
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
        }

        searchGeneration &+= 1
        let gen = searchGeneration
        isLoading = true
        defer {
            if searchGeneration == gen {
                isLoading = false
            }
        }
        let query = buildQuery()
        let currentMode = mode
        let sortCol = sortColumnKey
        let reverse = sortDescending
        do {
            switch currentMode {
            case .notes:
                let results: [NoteRecord]
                if sortCol.isEmpty {
                    results = try await noteClient.search(query, nil)
                } else {
                    let ids = try await noteClient.searchSortedNoteIDs(query, sortCol, reverse)
                    results = ids.map {
                        NoteRecord(
                            id: $0, guid: "", mid: NotetypeID(0), mod: 0,
                            tags: "", flds: "", sfld: "Loading...", csum: 0
                        )
                    }
                }
                guard !Task.isCancelled, searchGeneration == gen else { return }
                searchFailed = false
                firstCardIDs = [:]
                rowDataByID = [:]
                allNotes = results
                notes = Array(results.prefix(pageSize))
                hasMorePages = results.count > pageSize
            case .cards:
                let ids = try await noteClient.searchSortedCardIDs(query, sortCol.isEmpty ? nil : sortCol, reverse)
                guard !Task.isCancelled, searchGeneration == gen else { return }
                searchFailed = false
                firstCardIDs = [:]
                rowDataByID = [:]
                cardRecords = [:]
                cardParentNotes = [:]
                allCardIDs = ids
                visibleCardIDs = Array(ids.prefix(pageSize))
                hasMorePages = ids.count > pageSize
            }
        } catch {
            guard !Task.isCancelled, searchGeneration == gen else { return }
            // An empty list on failure is indistinguishable from "no matches",
            // so record the difference for the empty state to read.
            searchFailed = true
            allNotes = []
            notes = []
            allCardIDs = []
            visibleCardIDs = []
            hasMorePages = false
        }
    }

    func loadNextPage() async {
        guard hasMorePages, !isLoading else { return }
        switch mode {
        case .notes:
            let loaded = notes.count
            let nextBatch = Array(allNotes.dropFirst(loaded).prefix(pageSize))
            notes.append(contentsOf: nextBatch)
            hasMorePages = notes.count < allNotes.count
        case .cards:
            let loaded = visibleCardIDs.count
            let nextBatch = Array(allCardIDs.dropFirst(loaded).prefix(pageSize))
            visibleCardIDs.append(contentsOf: nextBatch)
            hasMorePages = visibleCardIDs.count < allCardIDs.count
        }
    }

    func fetchCardDetails(id: CardID) async {
        if cardRecords[id] == nil, let card = try? await cardClient.getCard(id) {
            cardRecords[id] = card
            if cardParentNotes[card.nid] == nil, let note = try? await noteClient.fetch(card.nid) {
                cardParentNotes[card.nid] = note
            }
        }
        await fetchRowCellsIfNeeded(for: id.rawValue)
    }

    func fetchRowCellsIfNeeded(for id: Int64) async {
        let expectedMode = mode
        let expectedColumns = visibleColumnKeys
        guard !expectedColumns.isEmpty, rowDataByID[id] == nil else { return }
        let signature = "\(expectedMode == .notes)|\(expectedColumns.joined(separator: ","))"
        if configuredSignature != signature {
            let task: Task<Void, Never>
            if let active = configureTask, active.signature == signature {
                task = active.task
            } else {
                let showNotes = expectedMode == .notes
                let noteClient = noteClient
                let newTask = Task<Void, Never> {
                    _ = try? await noteClient.configureBrowser(showNotes, expectedColumns)
                }
                configureTask = (signature, newTask)
                task = newTask
            }
            await task.value
            guard mode == expectedMode, visibleColumnKeys == expectedColumns else { return }
            configuredSignature = signature
            if configureTask?.signature == signature {
                configureTask = nil
            }
        }
        if let row = try? await noteClient.browserRow(id),
           mode == expectedMode,
           visibleColumnKeys == expectedColumns {
            rowDataByID[id] = row
        }
    }

    func toggleVisibleColumn(_ key: String) {
        if let idx = visibleColumnKeys.firstIndex(of: key) {
            visibleColumnKeys.remove(at: idx)
        } else {
            visibleColumnKeys.append(key)
        }
    }

    func resetDisplayPreferences() {
        visibleColumnKeys = BrowsePreferences.defaultVisibleColumns
        sortColumnKey = ""
        sortDescending = true
        sortOrder = .dateDesc
    }

    func columnLabel(for key: String) -> String {
        if let col = availableColumns.first(where: { $0.key == key }) {
            return col.label(notesMode: mode == .notes)
        }
        return key
    }

    var isCurrentResultEmpty: Bool {
        mode == .notes ? notes.isEmpty : visibleCardIDs.isEmpty
    }

    /// Lazy-fetch full note details for a stub and update the arrays in place.
    ///
    /// Patches `sortedNotes` directly rather than re-sorting: a stub fill
    /// replaces one row's content without changing which notes are in the
    /// list, and re-sorting here ran a full sort per row filled during a
    /// scroll — under `.titleAsc` that also reordered rows under the user's
    /// finger mid-scroll.
    func fetchNoteDetails(id: NoteID) async {
        guard let fullNote = try? await noteClient.fetch(id) else { return }
        if let idx = notes.firstIndex(where: { $0.id == id }) {
            isPatchingInPlace = true
            notes[idx] = fullNote
            isPatchingInPlace = false
        }
        if let idx = allNotes.firstIndex(where: { $0.id == id }) {
            allNotes[idx] = fullNote
        }
        if let idx = sortedNotes.firstIndex(where: { $0.id == id }) {
            sortedNotes[idx] = fullNote
        }
    }

    /// Resolves (once) the first card of a note, for the row context menu.
    /// Returns the cached value when it's already known, so a row scrolling
    /// out and back doesn't re-issue the lookup.
    func firstCardID(for noteId: NoteID) async -> CardID? {
        if let cached = firstCardIDs[noteId] { return cached }
        guard let cardId = (try? await cardClient.fetchByNote(noteId))?.first?.id else {
            return nil
        }
        firstCardIDs[noteId] = cardId
        return cardId
    }

    /// Resolve a possibly-stub note to its full record before navigation.
    /// This runs from a synchronous SwiftUI `navigationDestination` closure
    /// that can't await, so it falls back to the model's already-loaded
    /// arrays (kept current by `fetchNoteDetails`) rather than an async
    /// backend fetch.
    func resolved(_ note: NoteRecord) -> NoteRecord {
        guard note.sfld == "Loading..." else { return note }
        return notes.first(where: { $0.id == note.id })
            ?? allNotes.first(where: { $0.id == note.id })
            ?? note
    }

    // MARK: - Query

    var hasActiveFilters: Bool {
        activeDeck != nil || activeTag != nil || activeStateFilter != nil
            || activeFlagFilter != nil || activeNotetypeFilter != nil
    }

    var activeFilterCount: Int {
        [
            activeDeck != nil,
            activeTag != nil,
            activeStateFilter != nil,
            activeFlagFilter != nil,
            activeNotetypeFilter != nil,
        ].filter { $0 }.count
    }

    func clearAllFilters() {
        parentDeck = nil
        activeDeck = nil
        activeTag = nil
        activeStateFilter = nil
        activeFlagFilter = nil
        activeNotetypeFilter = nil
    }

    func applySavedSearch(_ query: String) {
        clearAllFilters()
        searchText = query
    }

    func buildQuery() -> String {
        var parts: [String] = []
        if let deck = activeDeck {
            parts.append(DeckSearch.term(deck.name))
        }
        if let tag = activeTag {
            parts.append(DeckSearch.tagTerm(tag))
        }
        if let state = activeStateFilter {
            parts.append(state.rawValue)
        }
        if let flag = activeFlagFilter {
            parts.append("flag:\(flag)")
        }
        if let notetype = activeNotetypeFilter {
            parts.append(DeckSearch.notetypeTerm(notetype))
        }
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            parts.append(trimmed)
        }
        return parts.joined(separator: " ")
    }
}
