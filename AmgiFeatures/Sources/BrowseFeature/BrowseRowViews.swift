//
//  BrowseRowViews.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import AppShared
import SwiftUI
import Theme

/// Resolves the first cardId for a note lazily on first appear, then shows
/// `CardContextMenu`.
@MainActor
struct NoteContextMenuButton: View {
    let model: BrowseModel
    let noteId: NoteID
    var onSuccess: (() -> Void)?

    @State private var cardId: CardID?

    var body: some View {
        Group {
            if let cardId {
                CardContextMenu(
                    cardId: cardId,
                    noteId: noteId,
                    onSuccess: onSuccess
                )
            } else {
                Image(systemName: "ellipsis.circle")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: noteId) {
            cardId = await model.firstCardID(for: noteId)
        }
    }
}

struct NoteRowView: View {
    @Environment(\.palette) private var palette
    let note: NoteRecord
    let notetypeName: String?
    var cells: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text(note.sfld)
                .amgiFont(.body)
                .lineLimit(1)
            if !cells.isEmpty {
                BrowseRowCellsView(cells: cells)
            } else if let subtitle = composeNoteSubtitle(notetypeName: notetypeName, tags: note.tags) {
                Text(subtitle)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, AmgiSpacing.xxs)
    }
}

struct CardRowView: View {
    @Environment(\.palette) private var palette
    let cardId: CardID
    let card: CardRecord?
    let note: NoteRecord?
    let notetypeName: String?
    var cells: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack(spacing: AmgiSpacing.sm) {
                if let flag = card.map({ UInt32($0.flags) & 0b111 }), flag > 0 {
                    Image(systemName: "flag.fill")
                        .amgiFont(.micro)
                        .foregroundStyle(CardFlag.color(flag))
                }
                Text(note?.sfld ?? "Loading...")
                    .amgiFont(.body)
                    .lineLimit(1)
            }
            if !cells.isEmpty {
                BrowseRowCellsView(cells: cells)
            } else if let subtitle = composeCardSubtitle() {
                Text(subtitle)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, AmgiSpacing.xxs)
    }

    private func composeCardSubtitle() -> String? {
        var parts: [String] = []
        if let notetypeName, !notetypeName.isEmpty {
            if let card {
                parts.append("\(notetypeName) · Card \(card.ord + 1)")
            } else {
                parts.append(notetypeName)
            }
        } else if let card {
            parts.append("Card \(card.ord + 1)")
        }
        if let card, card.queue == -1 {
            parts.append("Suspended")
        } else if let card, card.queue == -2 || card.queue == -3 {
            parts.append("Buried")
        }
        if let tags = note?.tags, !tags.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(tags)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private struct BrowseRowCellsView: View {
    @Environment(\.palette) private var palette
    let cells: [String]

    var body: some View {
        let nonEmpty = cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !nonEmpty.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AmgiSpacing.xs) {
                    ForEach(Array(nonEmpty.enumerated()), id: \.offset) { _, value in
                        Text(value)
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, AmgiSpacing.sm)
                            .padding(.vertical, AmgiSpacing.xxs)
                            .background(palette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: AmgiRadius.small))
                    }
                }
            }
        }
    }
}
