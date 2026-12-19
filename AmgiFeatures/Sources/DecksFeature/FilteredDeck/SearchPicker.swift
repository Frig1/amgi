//
//  SearchPicker.swift
//  DecksFeature
//
//  Builds and edits a filtered-deck search by tapping through the collection's
//  tag, deck, and card-state hierarchies instead of typing raw Anki queries like
//  `Marrow_ED8::Medicine::Endocrinology::18_Thyrotoxicosis_and_thyroiditis`.
//

import AnkiKit
import Theme

// MARK: - Model (pure, testable)

/// One row of the tag, deck, or card-state picker. `path` is the exact name
/// or search token Anki stores; `title` is what the row shows.
struct SearchPickerNode: Identifiable, Hashable {
    enum Kind: Hashable { case tag, deck, state }

    let kind: Kind
    let path: String
    let title: String
    let systemImage: String?
    let children: [SearchPickerNode]?

    var id: String { "\(kind)|\(path)" }

    init(
        kind: Kind,
        path: String,
        title: String,
        systemImage: String? = nil,
        children: [SearchPickerNode]? = nil
    ) {
        self.kind = kind
        self.path = path
        self.title = title
        self.systemImage = systemImage
        self.children = children
    }

    // Identity is the path; children don't take part, so a node found by
    // search equals the same node reached through the tree.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.kind == rhs.kind && lhs.path == rhs.path
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(path)
    }

    /// `tag:x` matches x and every tag nested under it; `deck:"x"` matches
    /// x and its subdecks — so picking a parent selects its whole branch.
    /// Card states (`is:due`, `tag:marked`, etc.) are already search terms.
    var searchTerm: String {
        switch kind {
        case .tag: SearchPicker.tagTerm(path)
        case .deck: DeckSearch.term(path)
        case .state: path
        }
    }
}

struct ParsedSearch: Equatable {
    var selection: [SearchPickerNode: SearchPickerMode]
    var remainder: String
}

enum SearchPickerMode: Hashable {
    case include
    case exclude

    var next: SearchPickerMode? {
        switch self {
        case .include: .exclude
        case .exclude: nil
        }
    }
}

enum SearchPicker {
    /// Readable label for one `::` segment: `18_Thyrotoxicosis_and_thyroiditis`
    /// → `18 Thyrotoxicosis and thyroiditis`.
    static func title(for segment: String) -> String {
        segment.replacingOccurrences(of: "_", with: " ")
    }

    /// Folds flat `A::B::C` tag names into a tree, keeping every level
    /// selectable. Sorted case-insensitively at each level.
    static func tagTree(_ tags: [String]) -> [SearchPickerNode] {
        final class Box {
            var children: [String: Box] = [:]
            var order: [String] = []
            func child(_ key: String) -> Box {
                if let existing = children[key] { return existing }
                let made = Box()
                children[key] = made
                order.append(key)
                return made
            }
        }
        let root = Box()
        for tag in tags {
            var box = root
            for segment in tag.split(separator: "::", omittingEmptySubsequences: true) {
                box = box.child(String(segment))
            }
        }
        func build(_ box: Box, prefix: String) -> [SearchPickerNode] {
            box.order
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { key in
                    let path = prefix.isEmpty ? key : "\(prefix)::\(key)"
                    let kids = build(box.children[key]!, prefix: path)
                    return SearchPickerNode(
                        kind: .tag,
                        path: path,
                        title: title(for: key),
                        children: kids.isEmpty ? nil : kids
                    )
                }
        }
        return build(root, prefix: "")
    }

    /// Normal decks only — filtered decks can't feed another filtered deck.
    static func deckTree(_ nodes: [DeckTreeNode]) -> [SearchPickerNode] {
        nodes
            .filter { !$0.isFiltered }
            .map { node in
                let kids = deckTree(node.children)
                return SearchPickerNode(
                    kind: .deck,
                    path: node.fullName,
                    title: node.name,
                    children: kids.isEmpty ? nil : kids
                )
            }
    }

    static func tagTerm(_ tag: String) -> String {
        let needsQuotes = tag.contains { " ()\"".contains($0) }
        guard needsQuotes else { return "tag:\(tag)" }
        let escaped = tag
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"tag:\(escaped)\""
    }

    static let stateNodes: [SearchPickerNode] = [
        SearchPickerNode(kind: .state, path: "is:due", title: L("Due"), systemImage: "clock"),
        SearchPickerNode(kind: .state, path: "is:new", title: L("New"), systemImage: "sparkle"),
        SearchPickerNode(kind: .state, path: "is:learn", title: L("Learning"), systemImage: "flame"),
        SearchPickerNode(kind: .state, path: "is:review", title: L("Review"), systemImage: "checkmark.circle"),
        SearchPickerNode(kind: .state, path: "is:suspended", title: L("Suspended"), systemImage: "pause.circle"),
        SearchPickerNode(kind: .state, path: "is:buried", title: L("Buried"), systemImage: "moon.zzz"),
        SearchPickerNode(kind: .state, path: "is:leech", title: L("Leech"), systemImage: "exclamationmark.bubble"),
        SearchPickerNode(kind: .state, path: "tag:marked", title: L("Marked"), systemImage: "star.fill"),
    ]

    /// Included states are OR-ed together and AND-ed with included tags/decks
    /// (which are also OR-ed together); excluded items are each negated.
    static func query(_ selection: [SearchPickerNode: SearchPickerMode]) -> String {
        let ordered = selection.sorted { $0.key.id < $1.key.id }
        var includedStates: [String] = []
        var includedItems: [String] = []
        var excludes: [String] = []
        for (node, mode) in ordered {
            switch mode {
            case .include where node.kind == .state:
                includedStates.append(node.searchTerm)
            case .include:
                includedItems.append(node.searchTerm)
            case .exclude:
                excludes.append("-\(node.searchTerm)")
            }
        }
        var parts: [String] = []
        switch includedStates.count {
        case 0: break
        case 1: parts.append(includedStates[0])
        default: parts.append("(" + includedStates.joined(separator: " OR ") + ")")
        }
        switch includedItems.count {
        case 0: break
        case 1: parts.append(includedItems[0])
        default: parts.append("(" + includedItems.joined(separator: " OR ") + ")")
        }
        parts.append(contentsOf: excludes)
        return parts.joined(separator: " ")
    }

    /// Combines the picker's structured selection with any unparsed search text.
    static func combine(selection: [SearchPickerNode: SearchPickerMode], remainder: String) -> String {
        let picked = query(selection)
        let extra = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
        return [picked, extra].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Counts how many descendants of `node` are currently selected.
    static func selectedDescendantCount(
        in node: SearchPickerNode,
        selection: [SearchPickerNode: SearchPickerMode]
    ) -> Int {
        guard let children = node.children else { return 0 }
        var total = 0
        for child in children {
            if selection[child] != nil { total += 1 }
            total += selectedDescendantCount(in: child, selection: selection)
        }
        return total
    }

    /// Precomputes the selected-descendant count for every ancestor node in
    /// O(|selection| × depth), avoiding recursive walks per rendered row.
    static func selectedDescendantCounts(
        for selection: [SearchPickerNode: SearchPickerMode]
    ) -> [SearchPickerNode.ID: Int] {
        guard !selection.isEmpty else { return [:] }
        var counts: [SearchPickerNode.ID: Int] = [:]
        for node in selection.keys where node.kind == .tag || node.kind == .deck {
            var path = node.path[...]
            while let range = path.range(of: "::", options: .backwards) {
                path = path[..<range.lowerBound]
                if !path.isEmpty {
                    counts["\(node.kind)|\(path)", default: 0] += 1
                }
            }
        }
        return counts
    }

    /// A deck name built from what was included, preferring tag/deck names
    /// over card-state labels, e.g. "Endocrinology + 2022".
    static func suggestedName(_ selection: [SearchPickerNode: SearchPickerMode]) -> String? {
        let included = selection.filter { $0.value == .include }.keys
        let nonStates = included.filter { $0.kind != .state }
        let source = nonStates.isEmpty ? Array(included) : Array(nonStates)
        let titles = source
            .sorted { $0.id < $1.id }
            .map { node in
                // Drop a leading "NN " chapter/system number for the name.
                node.title.replacing(/^\d+\s+/, with: "")
            }
        guard !titles.isEmpty else { return nil }
        let joined = titles.prefix(3).joined(separator: " + ")
        return titles.count > 3 ? joined + " + …" : joined
    }

    /// Every node whose title or path contains `text`, flattened.
    static func matches(_ text: String, in nodes: [SearchPickerNode]) -> [SearchPickerNode] {
        var out: [SearchPickerNode] = []
        func walk(_ list: [SearchPickerNode]) {
            for node in list {
                if node.title.localizedCaseInsensitiveContains(text)
                    || node.path.localizedCaseInsensitiveContains(text) {
                    out.append(node)
                }
                walk(node.children ?? [])
            }
        }
        walk(nodes)
        return out
    }
}
