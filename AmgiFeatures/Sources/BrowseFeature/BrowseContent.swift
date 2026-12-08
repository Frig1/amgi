//
//  BrowseContent.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import AppShared
import SwiftUI
import Theme

/// Pure rendering for the Browse screen: the note list (with select-mode,
/// swipe-to-delete, and paging hooks) plus the deck/tag filter bar. Reads
/// state from the model and drives mutations through it, but owns no I/O of
/// its own — so it renders in a `#Preview` from a seeded model.
struct BrowseContent: View {
    @Environment(\.palette) private var palette
    @Bindable var model: BrowseModel
    @Binding var selectionState: BrowseSelectionState
    let onSwipeDelete: (NoteRecord) -> Void
    var onSwipeDeleteCard: (CardID) -> Void = { _ in }

    var body: some View {
        statefulContent
            .safeAreaInset(edge: .top) {
                filterBar
            }
    }

    @ViewBuilder
    private var statefulContent: some View {
        if model.isCurrentResultEmpty && !model.isLoading && model.searchText.isEmpty
            && !model.hasActiveFilters {
            ContentUnavailableView(
                model.mode == .notes ? "Browse Notes" : "Browse Cards",
                systemImage: "magnifyingglass",
                description: Text("Search by content, tags, or filter by deck.")
            )
        } else if model.isCurrentResultEmpty && !model.isLoading && model.searchFailed {
            ContentUnavailableView {
                Label("Search Failed", systemImage: "exclamationmark.triangle")
            } description: {
                Text("The collection couldn't be searched.")
            } actions: {
                Button("Try Again") {
                    Task { await model.performSearch(debounce: .zero) }
                }
            }
        } else if model.isCurrentResultEmpty && !model.isLoading {
            ContentUnavailableView.search(text: model.searchText)
        } else if model.mode == .notes {
            noteList
        } else {
            cardList
        }
    }

    // MARK: - Note List

    private var noteList: some View {
        List(selection: listSelection) {
            ForEach(model.sortedNotes, id: \.id) { note in
                noteRow(note)
                    // Marked notes stand out as in Anki's browser.
                    .listRowBackground(NoteMark.isMarked(tags: note.tags) ? NoteMark.rowBackground : nil)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            onSwipeDelete(note)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }

            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
        .environment(\.editMode, editMode)
        #endif
    }

    /// The system list selection, so select mode gets the platform's own
    /// checkmarks, tap-to-toggle, VoiceOver traits and two-finger drag to
    /// select a run of notes. iOS only: on macOS a selectable list would
    /// change what a click on a note row does.
    ///
    /// Writes outside select mode are dropped: tapping a row's
    /// `NavigationLink` also selects that row, and keeping it would leave a
    /// selection behind on the way back. Select mode itself only turns on
    /// through edit mode — the menu, the long press, or the two-finger drag,
    /// which switches editing on before it selects.
    private var listSelection: Binding<Set<NoteID>>? {
        #if os(iOS)
        Binding(
            get: { selectionState.selectedNoteIDs },
            set: { ids in
                guard selectionState.isSelectMode else { return }
                selectionState.selectedNoteIDs = ids
            }
        )
        #else
        nil
        #endif
    }

    #if os(iOS)
    /// Select mode and the list's edit mode are one state. The Select menu
    /// item and the long press turn it on from our side; a two-finger drag
    /// turns it on from the list's side.
    private var editMode: Binding<EditMode> {
        Binding(
            get: { selectionState.isSelectMode ? .active : .inactive },
            set: { mode in
                if mode.isEditing {
                    selectionState.beginSelecting()
                } else {
                    selectionState.exitSelectMode()
                }
            }
        )
    }
    #endif

    @ViewBuilder
    private func noteRow(_ note: NoteRecord) -> some View {
        let cells = model.rowDataByID[note.id.rawValue]?.cells ?? []
        HStack {
            if selectionState.isSelectMode {
                // The list draws the checkmark and owns tap-to-toggle and the
                // selected trait, so the row is just the note.
                NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid], cells: cells)
                    .onAppear { onRowAppear(note) }
            } else {
                HStack {
                    NavigationLink {
                        NoteEditingDestinationView(note: model.resolved(note)) {
                            Task { await model.performSearch() }
                        }
                    } label: {
                        NoteRowView(note: note, notetypeName: model.notetypeNames[note.mid], cells: cells)
                            .onAppear { onRowAppear(note) }
                    }
                    NoteContextMenuButton(model: model, noteId: note.id) {
                        Task { await model.performSearch() }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        selectionState.enterSelectMode(preselect: note.id)
                    }
                )
                // The long press is the only way into select mode, and it's
                // not a gesture VoiceOver can perform — expose it as a named
                // action in the rotor as well.
                .accessibilityAction(named: "Select") {
                    selectionState.enterSelectMode(preselect: note.id)
                }
            }
        }
    }

    /// Lazy-load stub notes when they scroll on screen, and page in the next
    /// batch as the last row appears.
    private var cardList: some View {
        List(selection: cardListSelection) {
            ForEach(model.visibleCardIDs, id: \.self) { cardId in
                let card = model.cardRecords[cardId]
                let note = card.flatMap { model.cardParentNotes[$0.nid] }
                cardRow(cardId: cardId, card: card, note: note)
                    .listRowBackground(note.map { NoteMark.isMarked(tags: $0.tags) } == true ? NoteMark.rowBackground : nil)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            onSwipeDeleteCard(cardId)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }

            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        #if os(iOS)
        .environment(\.editMode, editMode)
        #endif
    }

    private var cardListSelection: Binding<Set<CardID>>? {
        #if os(iOS)
        Binding(
            get: { selectionState.selectedCardIDs },
            set: { ids in
                guard selectionState.isSelectMode else { return }
                selectionState.selectedCardIDs = ids
            }
        )
        #else
        nil
        #endif
    }

    @ViewBuilder
    private func cardRow(cardId: CardID, card: CardRecord?, note: NoteRecord?) -> some View {
        let notetypeName = note.flatMap { model.notetypeNames[$0.mid] }
        let cells = model.rowDataByID[cardId.rawValue]?.cells ?? []
        let rowView = CardRowView(cardId: cardId, card: card, note: note, notetypeName: notetypeName, cells: cells)
            .onAppear { onCardRowAppear(cardId) }

        HStack {
            if selectionState.isSelectMode {
                rowView
            } else {
                HStack {
                    if let note {
                        NavigationLink {
                            NoteEditingDestinationView(note: note) {
                                Task { await model.performSearch() }
                            }
                        } label: {
                            rowView
                        }
                    } else {
                        rowView
                    }
                    CardContextMenu(cardId: cardId, noteId: note?.id) {
                        Task { await model.performSearch() }
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        selectionState.enterSelectMode(preselectCard: cardId)
                    }
                )
                .accessibilityAction(named: "Select") {
                    selectionState.enterSelectMode(preselectCard: cardId)
                }
            }
        }
    }

    private func onCardRowAppear(_ cardId: CardID) {
        if model.cardRecords[cardId] == nil {
            Task { await model.fetchCardDetails(id: cardId) }
        }
        if cardId == model.visibleCardIDs.last {
            Task { await model.loadNextPage() }
        }
    }

    private func onRowAppear(_ note: NoteRecord) {
        if note.sfld == "Loading..." {
            Task { await model.fetchNoteDetails(id: note.id) }
        }
        Task { await model.fetchRowCellsIfNeeded(for: note.id.rawValue) }
        if note.id == model.notes.last?.id {
            Task { await model.loadNextPage() }
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        VStack(spacing: 0) {
            Picker("Browse Mode", selection: $model.mode) {
                ForEach(BrowseMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, AmgiSpacing.xs)
            .padding(.bottom, AmgiSpacing.xs)

            if !model.allDecks.isEmpty {
                deckFilterBar
            }
            if !model.allTags.isEmpty {
                tagChipRow
            }
            if model.activeStateFilter != nil || model.activeFlagFilter != nil || model.activeNotetypeFilter != nil {
                activeFilterChipsRow
            }
        }
        .background(.bar)
    }

    private var activeFilterChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AmgiSpacing.sm) {
                if let state = model.activeStateFilter {
                    removableChip(label: state.label) { model.activeStateFilter = nil }
                }
                if let flag = model.activeFlagFilter {
                    removableChip(label: CardFlag.name(flag)) { model.activeFlagFilter = nil }
                }
                if let notetype = model.activeNotetypeFilter {
                    removableChip(label: notetype) { model.activeNotetypeFilter = nil }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, AmgiSpacing.sm)
        }
    }

    private func removableChip(label: String, onRemove: @escaping () -> Void) -> some View {
        Button(action: onRemove) {
            HStack(spacing: AmgiSpacing.xs) {
                Text(label)
                    .amgiFont(.caption)
                Image(systemName: "xmark.circle.fill")
                    .amgiFont(.micro)
            }
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.xs)
            .background(palette.accent)
            .foregroundStyle(.white)
            .clipShape(Capsule())
        }
        .buttonStyle(.pressScale)
    }

    private var tagChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(label: "All", isSelected: model.activeTag == nil) {
                    model.activeTag = nil
                }
                ForEach(model.allTags, id: \.self) { tag in
                    chipButton(label: tag, isSelected: model.activeTag == tag) {
                        model.activeTag = (model.activeTag == tag) ? nil : tag
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private var deckFilterBar: some View {
        VStack(spacing: 0) {
            // Top-level deck chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chipButton(label: "All", isSelected: model.activeDeck == nil) {
                        model.parentDeck = nil
                        model.activeDeck = nil
                    }
                    ForEach(model.topLevelDecks) { deck in
                        chipButton(
                            label: deck.name,
                            isSelected: model.parentDeck?.id == deck.id && model.activeDeck?.id == deck.id
                        ) {
                            model.parentDeck = deck
                            model.activeDeck = deck
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }

            // Subdeck row — stays visible as long as a parent with children is selected
            if !model.childDecks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // "All" chip = parent deck (includes subdecks)
                        chipButton(
                            label: "All",
                            isSelected: model.activeDeck?.id == model.parentDeck?.id,
                            small: true
                        ) {
                            model.activeDeck = model.parentDeck
                        }
                        ForEach(model.childDecks) { child in
                            chipButton(
                                label: shortName(child.name),
                                isSelected: model.activeDeck?.id == child.id,
                                small: true
                            ) {
                                model.activeDeck = child
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func chipButton(
        label: String,
        isSelected: Bool,
        small: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .amgiFont(small ? .caption : .body)
                .padding(.horizontal, small ? 10 : 12)
                .padding(.vertical, small ? 4 : 6)
                .background(isSelected ? palette.accent : palette.surface)
                .foregroundStyle(isSelected ? .white : palette.textPrimary)
                .clipShape(Capsule())
        }
        .buttonStyle(.pressScale)
    }

    private func shortName(_ fullName: String) -> String {
        String(fullName.split(separator: "::").last ?? Substring(fullName))
    }
}

#if DEBUG
#Preview {
    // Seed the model directly: BrowseContent has no `.task`, so the sample
    // notes aren't overwritten by a load, and no live backend is touched.
    let model = BrowseModel()
    model.notes = [
        NoteRecord(id: NoteID(1), guid: "g1", mid: NotetypeID(1), mod: 1_700_000_300,
                   tags: "vocab", flds: "", sfld: "안녕하세요 — hello", csum: 0),
        NoteRecord(id: NoteID(2), guid: "g2", mid: NotetypeID(1), mod: 1_700_000_200,
                   tags: "marked grammar", flds: "", sfld: "Bonjour le monde", csum: 0),
        NoteRecord(id: NoteID(3), guid: "g3", mid: NotetypeID(2), mod: 1_700_000_100,
                   flds: "", sfld: "The quick brown fox jumps over the lazy dog", csum: 0),
    ]
    model.allNotes = model.notes
    model.hasMorePages = false
    model.notetypeNames = [NotetypeID(1): "Basic", NotetypeID(2): "Cloze"]
    model.allTags = ["vocab", "grammar", "marked"]
    return NavigationStack {
        BrowseContent(
            model: model,
            selectionState: .constant(BrowseSelectionState()),
            onSwipeDelete: { _ in }
        )
        .navigationTitle("Browse")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
