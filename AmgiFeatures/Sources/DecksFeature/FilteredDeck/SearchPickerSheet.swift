//
//  SearchPickerSheet.swift
//  DecksFeature
//
//  Interactive picker sheet for building or editing a filtered-deck search
//  using tags, decks, and card-state filters.
//

import SwiftUI
import AppShared
import Theme
import AnkiKit
import AnkiClients
import Dependencies

struct SearchPickerSheet: View {
    /// Existing search string to parse and preselect when opening.
    let initialSearch: String
    /// Receives the updated complete search query and an optional suggested deck name.
    let onDone: (_ query: String, _ suggestedName: String?) -> Void

    @Dependency(\.tagClient) private var tagClient
    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private enum Source: CaseIterable, Identifiable {
        case tags
        case decks
        case states

        var id: Self { self }

        var title: String {
            switch self {
            case .tags: L("Tags")
            case .decks: L("Decks")
            case .states: L("State")
            }
        }
    }

    @State private var source: Source = .tags
    @State private var tagNodes: [SearchPickerNode] = []
    @State private var deckNodes: [SearchPickerNode] = []
    @State private var selection: [SearchPickerNode: SearchPickerMode] = [:]
    @State private var remainder = ""
    @State private var hadInitialSelection = false
    @State private var filter = ""
    @State private var loading = true
    @State private var loadError: String?

    init(
        initialSearch: String = "",
        onDone: @escaping (_ query: String, _ suggestedName: String?) -> Void
    ) {
        self.initialSearch = initialSearch
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(L("Source"), selection: $source) {
                    ForEach(Source.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                list

                if !selection.isEmpty || hadInitialSelection {
                    preview
                }
            }
            .searchable(text: $filter, prompt: L("Find a tag, deck or state"))
            .navigationTitle(L("Choose Cards"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(hadInitialSelection ? L("Done") : L("Add")) {
                        let combined = SearchPicker.combine(selection: selection, remainder: remainder)
                        onDone(combined, SearchPicker.suggestedName(selection))
                        dismiss()
                    }
                    .disabled(!hadInitialSelection && selection.isEmpty)
                }
            }
            .task { await load() }
        }
    }

    private var currentNodes: [SearchPickerNode] {
        switch source {
        case .tags: tagNodes
        case .decks: deckNodes
        case .states: SearchPicker.stateNodes
        }
    }

    @ViewBuilder
    private var list: some View {
        if loading {
            Spacer()
            ProgressView()
            Spacer()
        } else if let loadError {
            ContentUnavailableView(L("Couldn't load"), systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if currentNodes.isEmpty {
            let emptyTitle: String = switch source {
            case .tags: L("No tags")
            case .decks: L("No decks")
            case .states: L("No states")
            }
            ContentUnavailableView(
                emptyTitle,
                systemImage: "tag",
                description: Text("Nothing to choose from yet.", bundle: .module)
            )
        } else {
            let descendantCounts = SearchPicker.selectedDescendantCounts(for: selection)
            List {
                Section {
                    if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                        if source == .states {
                            ForEach(currentNodes) { node in
                                row(node, showPath: false, descendantCounts: descendantCounts)
                            }
                        } else {
                            OutlineGroup(currentNodes, children: \.children) { node in
                                row(node, showPath: false, descendantCounts: descendantCounts)
                            }
                        }
                    } else {
                        ForEach(SearchPicker.matches(filter, in: currentNodes)) { node in
                            row(node, showPath: source != .states, descendantCounts: descendantCounts)
                        }
                    }
                } footer: {
                    Text(
                        source == .states
                            ? L("Tap once to require (✓), again to exclude (⊖), again to clear.")
                            : L("Tap once to include (✓), again to exclude (⊖), again to clear. Picking a parent includes everything under it.")
                    )
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func row(
        _ node: SearchPickerNode,
        showPath: Bool,
        descendantCounts: [SearchPickerNode.ID: Int]
    ) -> some View {
        let mode = selection[node]
        let nestedCount = descendantCounts[node.id] ?? 0
        let accessibilityValue: String = switch mode {
        case .include: L("Included")
        case .exclude: L("Excluded")
        case nil where nestedCount > 0: L("\(nestedCount) selected inside")
        case nil: L("Not selected")
        }
        return Button {
            if let mode {
                selection[node] = mode.next
            } else {
                selection[node] = .include
            }
        } label: {
            HStack(spacing: 12) {
                if let systemImage = node.systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 22)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title)
                        .foregroundStyle(palette.textPrimary)
                    if showPath {
                        Text(node.path.replacingOccurrences(of: "::", with: " › ").replacingOccurrences(of: "_", with: " "))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if mode == nil, nestedCount > 0 {
                    Text("\(nestedCount)")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.accent)
                }
                switch mode {
                case .include:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.positive)
                case .exclude:
                    Image(systemName: "minus.circle.fill").foregroundStyle(palette.danger)
                case nil:
                    Image(systemName: "circle").foregroundStyle(palette.textTertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(node.title))
        .accessibilityValue(Text(accessibilityValue))
    }

    private var preview: some View {
        let combined = SearchPicker.combine(selection: selection, remainder: remainder)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(hadInitialSelection ? L("Search") : L("Adds to search"))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button(L("Clear")) { selection.removeAll() }
                    .amgiFont(.caption)
            }
            Text(combined.isEmpty ? L("Empty search") : combined)
                .amgiFont(.caption)
                .monospaced()
                .foregroundStyle(combined.isEmpty ? palette.textTertiary : palette.textPrimary)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .padding()
        .background(.bar)
    }

    private func load() async {
        let lifecycle = CollectionLifecycle.shared
        guard let token = lifecycle.current else {
            loading = false
            return
        }
        defer { loading = false }
        do {
            async let tags = tagClient.getAllTags()
            async let decks = deckClient.fetchTree()
            let (rawTags, rawDecks) = try await (tags, decks)
            guard !Task.isCancelled, lifecycle.current == token else { return }

            let loadedTags = SearchPicker.tagTree(rawTags)
            let loadedDecks = SearchPicker.deckTree(rawDecks)
            tagNodes = loadedTags
            deckNodes = loadedDecks

            let parsed = SearchPicker.parse(initialSearch, tags: loadedTags, decks: loadedDecks)
            selection = parsed.selection
            remainder = parsed.remainder
            hadInitialSelection = !parsed.selection.isEmpty

            if !parsed.selection.keys.contains(where: { $0.kind == .tag }) {
                if parsed.selection.keys.contains(where: { $0.kind == .deck }) {
                    source = .decks
                } else if parsed.selection.keys.contains(where: { $0.kind == .state }) {
                    source = .states
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard lifecycle.current == token else { return }
            loadError = error.localizedDescription
        }
    }
}
