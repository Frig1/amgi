//
//  BrowseView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
import AppCore
import AppShared
import AnkiKit
import Theme
import SwiftUINavigation

enum BrowseSortOrder: String, CaseIterable, Sendable {
    case dateDesc = "Date (newest)"
    case titleAsc = "Title (A→Z)"
    case templateAsc = "Type (A→Z)"
}

/// Browse container: owns navigation, sheets, selection, and the toolbar,
/// and drives a `BrowseModel` for load/search/paging + note mutations.
/// Rendering is delegated to `BrowseContent`; the model owns all I/O so the
/// View is thin presentation wiring with no direct engine access.
package struct BrowseView: View {
    @State private var model: BrowseModel
    @State private var selectionState = BrowseSelectionState()
    @State private var destination: BrowseDestination?
    @State private var pendingTool: BrowseTool?
    @State private var bulkDueDateSpec = "0"
    @FocusState private var searchFocused: Bool

    package init() {
        _model = State(initialValue: BrowseModel())
    }

    /// Seeded init for previews and tests — `BrowseModel` stays package-internal
    /// so the target's public surface is the four entry views, nothing more.
    init(model: BrowseModel) {
        _model = State(initialValue: model)
    }

    // The body is split into small layered computed views: a single chained
    // expression here blows past the Swift type-checker's time budget, so each
    // layer applies only a few modifiers.
    package var body: some View {
        @Bindable var model = model
        decoratedContent
            .searchable(
                text: $model.searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: model.mode == .notes ? "Search notes..." : "Search cards..."
            )
            .searchFocused($searchFocused)
            .task { await model.loadInitial() }
            // Keyed on mode + assembled query so text, deck, tag, and mode changes all
            // restart one search — SwiftUI cancels the previous run, which is
            // what debounces the typing and keeps a stale result from landing.
            .task(id: "\(model.mode.rawValue)|\(model.sortColumnKey)|\(model.sortDescending)|\(model.searchQuery)") {
                await model.performSearch()
            }
            .onChange(of: model.mode) { _, _ in
                selectionState.exitSelectMode()
            }
            .sensoryFeedback(trigger: selectionState.isSelectMode) { _, entered in
                entered ? .selection : nil
            }
    }

    private var decoratedContent: some View {
        dialogContent
            .navigationTitle("Browse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .toolbarVisibility(selectionState.isSelectMode ? .hidden : .automatic, for: .tabBar)
            .navigationDestination(item: $pendingTool) { tool in
                switch tool {
                case .duplicates: DuplicatesView()
                }
            }
    }

    private var dialogContent: some View {
        sheetContent
            .confirmationDialog(
                "Delete this note?",
                isPresented: Binding($destination.deleteNote),
                presenting: pendingSwipeDelete
            ) { note in
                Button("Delete", role: .destructive) {
                    Task { await model.delete(note.id) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This action cannot be undone.")
            }
            .confirmationDialog(
                "Delete this card?",
                isPresented: Binding($destination.deleteCard),
                presenting: pendingSwipeDeleteCard
            ) { cardId in
                Button("Delete", role: .destructive) {
                    Task { await model.deleteCard(cardId) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This action cannot be undone.")
            }
            .confirmationDialog(
                "Delete \(selectionState.count) \(model.mode == .notes ? "note" : "card")\(selectionState.count == 1 ? "" : "s")?",
                isPresented: $destination.deleteSelected
            ) {
                Button("Delete", role: .destructive) {
                    deleteSelected()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This action cannot be undone.")
            }
            .confirmationDialog(
                "Forget \(selectionState.count) selected item\(selectionState.count == 1 ? "" : "s")?",
                isPresented: $destination.forgetSelected
            ) {
                Button("Forget Progress", role: .destructive) {
                    forgetSelected()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Selected cards will be reset to New.")
            }
            .alert("Set Due Date", isPresented: $destination.setDueDateSelected) {
                TextField("Days (e.g. 0, 1, 3-7, 3!)", text: $bulkDueDateSpec)
                Button("Set") {
                    setDueDateSelected()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("0 = today, 1 = tomorrow, 3-7 = random in range. Append ! to also reset the interval.")
            }
    }

    private var pendingSwipeDelete: NoteRecord? {
        if case .deleteNote(let note) = destination { return note }
        return nil
    }

    private var pendingSwipeDeleteCard: CardID? {
        if case .deleteCard(let cardId) = destination { return cardId }
        return nil
    }

    private var sheetContent: some View {
        BrowseContent(
            model: model,
            selectionState: $selectionState,
            onSwipeDelete: { destination = .deleteNote($0) },
            onSwipeDeleteCard: { destination = .deleteCard($0) }
        )
        .sheet(isPresented: $destination.addNote) {
            AddNoteView {
                Task { await model.performSearch() }
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $destination.addImageOcclusion) {
            AddImageOcclusionNoteView { Task { await model.performSearch() } }
        }
        #endif
        .alert(
            "Some changes didn't apply",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(item: Binding(
            get: {
                if case .findReplaceSelected(let noteIDs) = destination { return NoteBatchBox(noteIDs: noteIDs) }
                return nil
            },
            set: { if $0 == nil, case .findReplaceSelected = destination { destination = nil } }
        )) { box in
            FindReplaceSheet(noteIDs: box.noteIDs) {
                Task { await model.performSearch() }
            }
        }
        .sheet(isPresented: $destination.findReplaceAll) {
            FindReplaceSheet(noteIDs: []) {
                Task { await model.performSearch() }
            }
        }
        .sheet(isPresented: $destination.filterDrawer) {
            BrowseFilterSheet(model: model)
        }
        .sheet(isPresented: $destination.displayColumns) {
            BrowseColumnsSheet(model: model) {
                Task { await model.performSearch(debounce: .zero) }
            }
        }
        .sheet(item: Binding(
            get: {
                if case .batchTag(let noteIDs) = destination { return NoteBatchBox(noteIDs: Array(noteIDs)) }
                return nil
            },
            set: { if $0 == nil, case .batchTag = destination { destination = nil } }
        )) { box in
            BatchTagSheet(noteIDs: Set(box.noteIDs)) {
                Task {
                    selectionState.exitSelectMode()
                    await model.performSearch()
                }
            }
        }
        .sheet(item: Binding(
            get: {
                if case .moveDeck(let cardIDs) = destination { return CardBatchBox(cardIDs: cardIDs) }
                return nil
            },
            set: { if $0 == nil, case .moveDeck = destination { destination = nil } }
        )) { box in
            MoveDeckSheet(cardIDs: box.cardIDs) {
                Task {
                    selectionState.exitSelectMode()
                    await model.performSearch()
                }
            }
        }
        .sheet(item: Binding(
            get: {
                if case .reposition(let cardIDs) = destination { return CardBatchBox(cardIDs: cardIDs) }
                return nil
            },
            set: { if $0 == nil, case .reposition = destination { destination = nil } }
        )) { box in
            RepositionSheet(cardIDs: box.cardIDs) {
                Task {
                    selectionState.exitSelectMode()
                    await model.performSearch()
                }
            }
        }
        .sheet(item: Binding(
            get: {
                if case .changeNotetype(let noteIDs, let sources) = destination {
                    return ChangeNotetypeBox(noteIDs: noteIDs, sourceNotetypes: sources)
                }
                return nil
            },
            set: { if $0 == nil, case .changeNotetype = destination { destination = nil } }
        )) { box in
            ChangeNotetypeSheet(
                noteIDs: box.noteIDs,
                sourceNotetypeID: box.sourceNotetypes.count == 1 ? box.sourceNotetypes.first : nil,
                hasMixedNotetypes: box.sourceNotetypes.count != 1
            ) {
                Task {
                    selectionState.exitSelectMode()
                    await model.performSearch()
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selectionState.isSelectMode {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    selectionState.exitSelectMode()
                }
            }
            selectionToolbar
        } else {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    destination = .filterDrawer
                } label: {
                    Label(
                        "Filters",
                        systemImage: model.hasActiveFilters
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle"
                    )
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Add Note", systemImage: "square.and.pencil") {
                        destination = .addNote
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    Button("Add Image Occlusion", systemImage: "rectangle.on.rectangle") {
                        destination = .addImageOcclusion
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if !model.isCurrentResultEmpty {
                        Section {
                            Button("Select", systemImage: "checkmark.circle") {
                                selectionState.enterSelectMode()
                            }
                        }
                        if model.mode == .notes && model.sortColumnKey.isEmpty {
                            Section {
                                Picker("Sort By", selection: $model.sortOrder) {
                                    ForEach(BrowseSortOrder.allCases, id: \.self) { order in
                                        Text(order.rawValue).tag(order)
                                    }
                                }
                                .pickerStyle(.inline)
                            }
                        }
                    }
                    Section {
                        Button("Display & Sort…", systemImage: "list.bullet.indent") {
                            destination = .displayColumns
                        }
                    }
                    Section {
                        Button("Find", systemImage: "magnifyingglass") {
                            searchFocused = true
                        }
                        .keyboardShortcut("f", modifiers: .command)
                        Button("Find Duplicates", systemImage: "doc.on.doc") {
                            pendingTool = .duplicates
                        }
                        Button("Find & Replace", systemImage: "text.magnifyingglass") {
                            destination = .findReplaceAll
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            Button {
                openBatchTag()
            } label: {
                Label("Tags", systemImage: "tag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button {
                openMoveDeck()
            } label: {
                Label("Deck", systemImage: "folder")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button { applyFlag(1) } label: { Label("Red flag",       systemImage: "flag.fill") }
                Button { applyFlag(2) } label: { Label("Orange flag",    systemImage: "flag.fill") }
                Button { applyFlag(3) } label: { Label("Green flag",     systemImage: "flag.fill") }
                Button { applyFlag(4) } label: { Label("Blue flag",      systemImage: "flag.fill") }
                Button { applyFlag(5) } label: { Label("Pink flag",      systemImage: "flag.fill") }
                Button { applyFlag(6) } label: { Label("Turquoise flag", systemImage: "flag.fill") }
                Button { applyFlag(7) } label: { Label("Purple flag",    systemImage: "flag.fill") }
                Divider()
                Button { applyFlag(0) } label: { Label("Clear flag",     systemImage: "flag.slash") }
            } label: {
                Label("Flag", systemImage: "flag")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Section("Card State") {
                    Button { suspendSelected() } label: { Label("Suspend", systemImage: "pause.circle") }
                    Button { unsuspendSelected() } label: { Label("Unsuspend", systemImage: "play.circle") }
                    Button {
                        bulkDueDateSpec = "0"
                        destination = .setDueDateSelected
                    } label: {
                        Label("Set Due Date…", systemImage: "calendar.badge.clock")
                    }
                    Button { openReposition() } label: { Label("Reposition…", systemImage: "arrow.up.arrow.down") }
                    Button(role: .destructive) { destination = .forgetSelected } label: {
                        Label("Forget", systemImage: "arrow.counterclockwise")
                    }
                }
                Section("Notes") {
                    Button { markSelected(true) } label: { Label("Mark", systemImage: "star.fill") }
                    Button { markSelected(false) } label: { Label("Unmark", systemImage: "star.slash") }
                    Button { openChangeNotetype() } label: {
                        Label("Change Note Type…", systemImage: "rectangle.2.swap")
                    }
                    Button { openFindReplaceSelected() } label: {
                        Label("Find & Replace…", systemImage: "text.magnifyingglass")
                    }
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .disabled(selectionState.isEmpty)
        }
        ToolbarItem(placement: .bottomBar) { Spacer() }
        ToolbarItem(placement: .bottomBar) {
            Button(role: .destructive) {
                destination = .deleteSelected
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .disabled(selectionState.isEmpty)
        }
    }

    // MARK: - Selection actions

    /// Capture the current selection, drop out of select mode for snappy
    /// feedback, then run the batch mutation on the model.
    private func suspendSelected() {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.suspendSelected(selection) }
    }

    private func unsuspendSelected() {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.unsuspendSelected(selection) }
    }

    private func markSelected(_ marked: Bool) {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.markSelected(selection, marked: marked) }
    }

    private func setDueDateSelected() {
        let selection = selectionState
        let spec = bulkDueDateSpec
        selectionState.exitSelectMode()
        Task { await model.setDueDateSelected(selection, spec: spec) }
    }

    private func forgetSelected() {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.forgetSelected(selection) }
    }

    private func openBatchTag() {
        let selection = selectionState
        Task {
            let noteIDs = await model.resolveNoteIDs(from: selection)
            guard !noteIDs.isEmpty else { return }
            destination = .batchTag(Set(noteIDs))
        }
    }

    private func openFindReplaceSelected() {
        let selection = selectionState
        Task {
            let noteIDs = await model.resolveNoteIDs(from: selection)
            guard !noteIDs.isEmpty else { return }
            destination = .findReplaceSelected(noteIDs)
        }
    }

    private func openMoveDeck() {
        let selection = selectionState
        Task {
            let cardIDs = await model.resolveCardIDs(from: selection)
            guard !cardIDs.isEmpty else { return }
            destination = .moveDeck(cardIDs)
        }
    }

    private func openReposition() {
        let selection = selectionState
        Task {
            let cardIDs = await model.resolveCardIDs(from: selection)
            guard !cardIDs.isEmpty else { return }
            destination = .reposition(cardIDs)
        }
    }

    private func openChangeNotetype() {
        let selection = selectionState
        Task {
            let noteIDs = await model.resolveNoteIDs(from: selection)
            guard !noteIDs.isEmpty else { return }
            let sources = await model.sourceNotetypeIDs(for: noteIDs)
            destination = .changeNotetype(noteIDs, sourceNotetypes: sources)
        }
    }

    private func applyFlag(_ value: UInt32) {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.flagSelected(selection, value: value) }
    }

    private func deleteSelected() {
        let selection = selectionState
        selectionState.exitSelectMode()
        Task { await model.deleteSelected(selection) }
    }
}

private struct CardBatchBox: Identifiable {
    let id = UUID()
    let cardIDs: [CardID]
}

private struct NoteBatchBox: Identifiable {
    let id = UUID()
    let noteIDs: [NoteID]
}

private struct ChangeNotetypeBox: Identifiable {
    let id = UUID()
    let noteIDs: [NoteID]
    let sourceNotetypes: Set<NotetypeID>
}
