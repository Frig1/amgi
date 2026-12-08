//
//  BrowseFilterSheet.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import SwiftUI
import Theme

enum BrowseStateFilter: String, CaseIterable, Identifiable, Sendable {
    case due = "is:due"
    case new = "is:new"
    case learning = "is:learn"
    case review = "is:review"
    case suspended = "is:suspended"
    case buried = "is:buried"
    case leech = "is:leech"
    case marked = "tag:marked"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .due: "Due"
        case .new: "New"
        case .learning: "Learning"
        case .review: "Review"
        case .suspended: "Suspended"
        case .buried: "Buried"
        case .leech: "Leech"
        case .marked: "Marked"
        }
    }

    var systemImage: String {
        switch self {
        case .due: "clock"
        case .new: "sparkle"
        case .learning: "flame"
        case .review: "checkmark.circle"
        case .suspended: "pause.circle"
        case .buried: "moon.zzz"
        case .leech: "exclamationmark.bubble"
        case .marked: "star.fill"
        }
    }
}

/// Filter drawer adapted as a sheet for mobile: Saved Searches, Card States,
/// Flags, hierarchical Decks, Note Types, and hierarchical `::` Tags.
struct BrowseFilterSheet: View {
    @Bindable var model: BrowseModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var savedSearches: [SavedSearch] = SavedSearchStore.load()
    @State private var showSaveAlert = false
    @State private var savedSearchName = ""
    @State private var expandedDecks: Set<String> = []
    @State private var expandedTags: Set<String> = []

    var body: some View {
        NavigationStack {
            Form {
                savedSearchesSection
                statesSection
                flagsSection
                decksSection
                notetypesSection
                tagsSection
            }
            .navigationTitle("Filters")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if model.hasActiveFilters {
                        Button("Reset") {
                            model.clearAllFilters()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Save Search", isPresented: $showSaveAlert) {
                TextField("Name (e.g. Today's Leeches)", text: $savedSearchName)
                Button("Save") {
                    savedSearches = SavedSearchStore.add(name: savedSearchName, query: model.searchQuery)
                    savedSearchName = ""
                }
                Button("Cancel", role: .cancel) { savedSearchName = "" }
            } message: {
                Text("Saves \"\(model.searchQuery)\" for one-tap access.")
            }
        }
    }

    // MARK: - Saved Searches

    private var savedSearchesSection: some View {
        Section {
            if !model.searchQuery.isEmpty {
                Button {
                    savedSearchName = ""
                    showSaveAlert = true
                } label: {
                    Label("Save Current Search…", systemImage: "bookmark.badge.plus")
                }
            }

            if savedSearches.isEmpty {
                Text("No saved searches yet.")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            } else {
                ForEach(savedSearches) { item in
                    Button {
                        model.applySavedSearch(item.query)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text(item.name)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                            Text(item.query)
                                .amgiFont(.micro, .monospaced)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            savedSearches = SavedSearchStore.remove(id: item.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        } header: {
            Text("Saved Searches")
        }
    }

    // MARK: - States

    private var statesSection: some View {
        Section("Card State") {
            ForEach(BrowseStateFilter.allCases) { state in
                let isSelected = model.activeStateFilter == state
                Button {
                    model.activeStateFilter = isSelected ? nil : state
                } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Image(systemName: state.systemImage)
                            .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                            .frame(width: 20)
                        Text(state.label)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Flags

    private var flagsSection: some View {
        Section("Flags") {
            ForEach(CardFlag.all.filter { $0 > 0 }, id: \.self) { flag in
                let isSelected = model.activeFlagFilter == flag
                Button {
                    model.activeFlagFilter = isSelected ? nil : flag
                } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Image(systemName: CardFlag.symbol(flag))
                            .foregroundStyle(CardFlag.color(flag))
                            .frame(width: 20)
                        Text(CardFlag.name(flag))
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Decks (hierarchical)

    private var decksSection: some View {
        let nodes = HierarchyNode.build(from: model.allDecks.map(\.name))
        return Section("Decks") {
            if nodes.isEmpty {
                Text("No decks")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            } else {
                ForEach(nodes) { node in
                    HierarchyBranchView(
                        node: node,
                        depth: 0,
                        expanded: $expandedDecks,
                        isSelected: { model.activeDeck?.name == $0 },
                        onSelect: { fullPath in
                            if model.activeDeck?.name == fullPath {
                                model.parentDeck = nil
                                model.activeDeck = nil
                            } else if let deck = model.allDecks.first(where: { $0.name == fullPath }) {
                                let rootName = fullPath.components(separatedBy: "::").first ?? fullPath
                                model.parentDeck = model.allDecks.first(where: { $0.name == rootName }) ?? deck
                                model.activeDeck = deck
                            }
                        }
                    )
                }
            }
        }
    }

    // MARK: - Note Types

    private var notetypesSection: some View {
        let names = model.notetypeNames.values.sorted()
        return Section("Note Types") {
            if names.isEmpty {
                Text("No note types")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            } else {
                ForEach(names, id: \.self) { name in
                    let isSelected = model.activeNotetypeFilter == name
                    Button {
                        model.activeNotetypeFilter = isSelected ? nil : name
                    } label: {
                        HStack {
                            Text(name)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tags (hierarchical)

    private var tagsSection: some View {
        let nodes = HierarchyNode.build(from: model.allTags)
        return Section("Tags") {
            if nodes.isEmpty {
                Text("No tags")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            } else {
                ForEach(nodes) { node in
                    HierarchyBranchView(
                        node: node,
                        depth: 0,
                        expanded: $expandedTags,
                        isSelected: { model.activeTag == $0 },
                        onSelect: { fullPath in
                            model.activeTag = (model.activeTag == fullPath) ? nil : fullPath
                        }
                    )
                }
            }
        }
    }
}

// MARK: - Hierarchical `::` Tree Helper

private struct HierarchyNode: Identifiable {
    let id: String
    let name: String
    let isSelectable: Bool
    var children: [HierarchyNode]

    static func build(from paths: [String]) -> [HierarchyNode] {
        final class Builder {
            let id: String
            let name: String
            var isSelectable = false
            var children: [String: Builder] = [:]
            init(id: String, name: String) {
                self.id = id
                self.name = name
            }
            func freeze() -> HierarchyNode {
                HierarchyNode(
                    id: id,
                    name: name,
                    isSelectable: isSelectable,
                    children: children.values
                        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                        .map { $0.freeze() }
                )
            }
        }

        let root = Builder(id: "", name: "")
        for path in paths where !path.isEmpty {
            let parts = path.components(separatedBy: "::")
            var cursor = root
            var acc = ""
            for part in parts {
                acc = acc.isEmpty ? part : "\(acc)::\(part)"
                if let existing = cursor.children[part] {
                    cursor = existing
                } else {
                    let next = Builder(id: acc, name: part)
                    cursor.children[part] = next
                    cursor = next
                }
            }
            cursor.isSelectable = true
        }
        return root.freeze().children
    }
}

private struct HierarchyBranchView: View {
    let node: HierarchyNode
    let depth: Int
    @Binding var expanded: Set<String>
    let isSelected: (String) -> Bool
    let onSelect: (String) -> Void

    @Environment(\.palette) private var palette

    private var isExpanded: Bool { expanded.contains(node.id) }

    var body: some View {
        Group {
            HStack(spacing: AmgiSpacing.sm) {
                if !node.children.isEmpty {
                    Button {
                        if isExpanded { expanded.remove(node.id) }
                        else { expanded.insert(node.id) }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 20, height: 24)
                    }
                    .buttonStyle(.plain)
                } else {
                    Spacer().frame(width: 20)
                }

                Button {
                    if node.isSelectable {
                        onSelect(node.id)
                    } else if !node.children.isEmpty {
                        if isExpanded { expanded.remove(node.id) }
                        else { expanded.insert(node.id) }
                    }
                } label: {
                    HStack {
                        Text(node.name)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if isSelected(node.id) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(palette.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, CGFloat(depth) * AmgiSpacing.lg)

            if isExpanded {
                ForEach(node.children) { child in
                    HierarchyBranchView(
                        node: child,
                        depth: depth + 1,
                        expanded: $expanded,
                        isSelected: isSelected,
                        onSelect: onSelect
                    )
                }
            }
        }
    }
}
