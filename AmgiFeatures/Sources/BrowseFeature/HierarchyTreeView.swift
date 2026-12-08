//
//  HierarchyTreeView.swift
//  BrowseFeature
//

import SwiftUI
import Theme

/// Parses Anki `::`-delimited hierarchies (decks or tags) into a navigable tree.
struct HierarchyNode: Identifiable {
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

struct HierarchyBranchView: View {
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
                        if isExpanded { expanded.remove(node.id) } else { expanded.insert(node.id) }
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
                        if isExpanded { expanded.remove(node.id) } else { expanded.insert(node.id) }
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
