//
//  BrowseRowViews.swift
//  BrowseFeature
//

import AnkiKit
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.sfld)
                .amgiFont(.body)
                .lineLimit(1)
            if let subtitle = composeNoteSubtitle(notetypeName: notetypeName, tags: note.tags) {
                Text(subtitle)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 2)
    }
}
