//
//  SearchPicker.swift
//  DecksFeature
//
//  Builds a filtered-deck search by tapping through the collection's tag
//  and deck hierarchies instead of typing names like
//  `Marrow_ED8::Medicine::Endocrinology::18_Thyrotoxicosis_and_thyroiditis`.
//

import SwiftUI
import Theme
import AnkiKit
import AnkiClients
import Dependencies

// MARK: - Model (pure, testable)

/// One row of the tag, deck, or card-state picker. `path` is the exact name
/// or search token Anki stores; `title` is what the row shows.
struct SearchPickerNode: Identifiable, Hashable {
    enum Kind: Hashable { case tag, deck, state }

    let kind: Kind
    let path: String
    let title: String
    let systemImage: String?
    var children: [SearchPickerNode]?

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
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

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
        SearchPickerNode(kind: .state, path: "is:due", title: "Due", systemImage: "clock"),
        SearchPickerNode(kind: .state, path: "is:new", title: "New", systemImage: "sparkle"),
        SearchPickerNode(kind: .state, path: "is:learn", title: "Learning", systemImage: "flame"),
        SearchPickerNode(kind: .state, path: "is:review", title: "Review", systemImage: "checkmark.circle"),
        SearchPickerNode(kind: .state, path: "is:suspended", title: "Suspended", systemImage: "pause.circle"),
        SearchPickerNode(kind: .state, path: "is:buried", title: "Buried", systemImage: "moon.zzz"),
        SearchPickerNode(kind: .state, path: "is:leech", title: "Leech", systemImage: "exclamationmark.bubble"),
        SearchPickerNode(kind: .state, path: "tag:marked", title: "Marked", systemImage: "star.fill"),
    ]

    /// Included states are OR-ed together and AND-ed with included tags/decks
    /// (which are also OR-ed together); excluded items are each negated.
    static func query(_ selection: [SearchPickerNode: SearchPickerMode]) -> String {
        let ordered = selection.sorted { $0.key.id < $1.key.id }
        let includedStates = ordered.filter { $0.value == .include && $0.key.kind == .state }.map(\.key.searchTerm)
        let includedItems = ordered.filter { $0.value == .include && $0.key.kind != .state }.map(\.key.searchTerm)
        let excludes = ordered.filter { $0.value == .exclude }.map { "-\($0.key.searchTerm)" }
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

    /// Parses known tags, decks, and card states from an existing search query.
    /// Unrecognized tokens (like `rated:7`, `prop:d>0.7`, `flag:1`, wildcards)
    /// are preserved untouched in `remainder`.
    static func parse(
        _ query: String,
        tags: [SearchPickerNode],
        decks: [SearchPickerNode],
        states: [SearchPickerNode] = stateNodes
    ) -> ParsedSearch {
        let tokens = tokenize(query)
        let stateMap = Dictionary(states.map { ($0.path.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let tagMap = flattenedMap(tags)
        let deckMap = flattenedMap(decks)

        var selection: [SearchPickerNode: SearchPickerMode] = [:]
        var remaining: [String] = []

        for token in tokens {
            if token == "(" || token == ")" {
                remaining.append(token)
                continue
            }
            let upper = token.uppercased()
            if upper == "OR" || upper == "AND" {
                remaining.append(token)
                continue
            }

            let isExcluded = token.hasPrefix("-")
            let body = isExcluded ? String(token.dropFirst()) : token
            let unquoted = unquoteAndUnescape(body)
            let mode: SearchPickerMode = isExcluded ? .exclude : .include

            if let node = stateMap[unquoted.lowercased()] {
                selection[node] = mode
            } else if let value = extractPrefixedValue("tag:", from: unquoted),
                      let node = tagMap[value.lowercased()] {
                selection[node] = mode
            } else if let value = extractPrefixedValue("deck:", from: unquoted),
                      let node = deckMap[value.lowercased()] {
                selection[node] = mode
            } else {
                remaining.append(token)
            }
        }

        let cleaned = cleanRemainingTokens(remaining)
        return ParsedSearch(selection: selection, remainder: formatTokens(cleaned))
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
                node.title.replacingOccurrences(of: #"^\d+\s+"#, with: "", options: .regularExpression)
            }
        guard !titles.isEmpty else { return nil }
        let joined = titles.prefix(3).joined(separator: " + ")
        return titles.count > 3 ? joined + " + …" : joined
    }

    // MARK: - Parsing helpers

    private static func flattenedMap(_ nodes: [SearchPickerNode]) -> [String: SearchPickerNode] {
        var map: [String: SearchPickerNode] = [:]
        func walk(_ list: [SearchPickerNode]) {
            for node in list {
                let key = node.path.lowercased()
                if map[key] == nil { map[key] = node }
                walk(node.children ?? [])
            }
        }
        walk(nodes)
        return map
    }

    private static func tokenize(_ query: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        var escaping = false

        func flush() {
            guard !current.isEmpty else { return }
            tokens.append(current)
            current = ""
        }

        for ch in query {
            if inQuotes {
                current.append(ch)
                if escaping {
                    escaping = false
                } else if ch == "\\" {
                    escaping = true
                } else if ch == "\"" {
                    inQuotes = false
                }
            } else if ch.isWhitespace {
                flush()
            } else if ch == "(" || ch == ")" {
                flush()
                tokens.append(String(ch))
            } else if ch == "\"" {
                inQuotes = true
                current.append(ch)
            } else {
                current.append(ch)
            }
        }
        flush()
        return tokens
    }

    private static func unquoteAndUnescape(_ text: String) -> String {
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") else {
            return text
        }
        let inner = text.dropFirst().dropLast()
        return unescape(inner)
    }

    private static func unescape(_ text: Substring) -> String {
        var result = ""
        var escaping = false
        for ch in text {
            if escaping {
                result.append(ch)
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else {
                result.append(ch)
            }
        }
        if escaping { result.append("\\") }
        return result
    }

    private static func extractPrefixedValue(_ prefix: String, from text: String) -> String? {
        guard text.lowercased().hasPrefix(prefix) else { return nil }
        let raw = String(text.dropFirst(prefix.count))
        guard !raw.isEmpty else { return nil }
        return unquoteAndUnescape(raw)
    }

    private static func isOperator(_ token: String) -> Bool {
        let upper = token.uppercased()
        return upper == "OR" || upper == "AND"
    }

    private static func cleanRemainingTokens(_ initial: [String]) -> [String] {
        var tokens = initial
        var changed = true
        while changed {
            changed = false
            // 1. Strip dangling OR/AND operators.
            var next: [String] = []
            for i in tokens.indices {
                let tok = tokens[i]
                if isOperator(tok) {
                    let prev = next.last
                    let after = i + 1 < tokens.count ? tokens[i + 1] : nil
                    if prev == nil || after == nil || prev == "(" || after == ")" || prev.map(isOperator) == true || after.map(isOperator) == true {
                        changed = true
                        continue
                    }
                }
                next.append(tok)
            }
            tokens = next

            // 2. Strip empty () groups.
            var noEmpty: [String] = []
            var i = 0
            while i < tokens.count {
                if tokens[i] == "(", i + 1 < tokens.count, tokens[i + 1] == ")" {
                    i += 2
                    changed = true
                    continue
                }
                noEmpty.append(tokens[i])
                i += 1
            }
            tokens = noEmpty

            // 3. Unwrap single-token groups (foo).
            var unwrapped: [String] = []
            i = 0
            while i < tokens.count {
                if tokens[i] == "(",
                   i + 2 < tokens.count,
                   tokens[i + 1] != "(",
                   tokens[i + 1] != ")",
                   tokens[i + 2] == ")" {
                    unwrapped.append(tokens[i + 1])
                    i += 3
                    changed = true
                    continue
                }
                unwrapped.append(tokens[i])
                i += 1
            }
            tokens = unwrapped
        }

        // 4. Drop any unmatched parentheses left over from partial/truncated queries.
        var stack: [Int] = []
        var removeIndices = Set<Int>()
        for (idx, tok) in tokens.enumerated() {
            if tok == "(" {
                stack.append(idx)
            } else if tok == ")" {
                if stack.isEmpty {
                    removeIndices.insert(idx)
                } else {
                    stack.removeLast()
                }
            }
        }
        removeIndices.formUnion(stack)
        if !removeIndices.isEmpty {
            tokens = tokens.enumerated().compactMap { removeIndices.contains($0.offset) ? nil : $0.element }
        }
        return tokens
    }

    private static func formatTokens(_ tokens: [String]) -> String {
        var out = ""
        for tok in tokens {
            if out.isEmpty {
                out = tok
            } else if out.hasSuffix("(") || tok == ")" {
                out.append(tok)
            } else {
                out.append(" ")
                out.append(tok)
            }
        }
        return out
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

// MARK: - Sheet

struct SearchPickerSheet: View {
    /// Existing search string to parse and preselect when opening.
    let initialSearch: String
    /// Receives the updated complete search query and an optional suggested deck name.
    let onDone: (_ query: String, _ suggestedName: String?) -> Void

    @Dependency(\.tagClient) private var tagClient
    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private enum Source: String, CaseIterable, Identifiable {
        case tags = "Tags"
        case decks = "Decks"
        case states = "State"
        var id: String { rawValue }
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
                Picker("Source", selection: $source) {
                    ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                list

                if !selection.isEmpty || hadInitialSelection {
                    preview
                }
            }
            .searchable(text: $filter, prompt: "Find a tag, deck or state")
            .navigationTitle("Choose Cards")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(hadInitialSelection ? "Done" : "Add") {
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
            ContentUnavailableView("Couldn't load", systemImage: "exclamationmark.triangle", description: Text(loadError))
        } else if currentNodes.isEmpty {
            ContentUnavailableView(
                source == .tags ? "No tags" : source == .decks ? "No decks" : "No states",
                systemImage: "tag",
                description: Text("Nothing to choose from yet.")
            )
        } else {
            List {
                Section {
                    if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                        if source == .states {
                            ForEach(currentNodes) { node in
                                row(node, showPath: false)
                            }
                        } else {
                            OutlineGroup(currentNodes, children: \.children) { node in
                                row(node, showPath: false)
                            }
                        }
                    } else {
                        ForEach(SearchPicker.matches(filter, in: currentNodes)) { node in
                            row(node, showPath: source != .states)
                        }
                    }
                } footer: {
                    Text(
                        source == .states
                            ? "Tap once to require (✓), again to exclude (⊖), again to clear."
                            : "Tap once to include (✓), again to exclude (⊖), again to clear. Picking a parent includes everything under it."
                    )
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func row(_ node: SearchPickerNode, showPath: Bool) -> some View {
        let mode = selection[node]
        let nestedCount = node.children != nil ? SearchPicker.selectedDescendantCount(in: node, selection: selection) : 0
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
        .accessibilityValue(
            Text(
                mode == .include
                    ? "Included"
                    : mode == .exclude
                        ? "Excluded"
                        : nestedCount > 0
                            ? "\(nestedCount) selected inside"
                            : "Not selected"
            )
        )
    }

    private var preview: some View {
        let combined = SearchPicker.combine(selection: selection, remainder: remainder)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(hadInitialSelection ? "Search" : "Adds to search")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button("Clear") { selection.removeAll() }
                    .amgiFont(.caption)
            }
            Text(combined.isEmpty ? "Empty search" : combined)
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
        defer { loading = false }
        do {
            async let tags = tagClient.getAllTags()
            async let decks = deckClient.fetchTree()
            let loadedTags = SearchPicker.tagTree(try await tags)
            let loadedDecks = SearchPicker.deckTree(try await decks)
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
        } catch {
            loadError = error.localizedDescription
        }
    }
}
