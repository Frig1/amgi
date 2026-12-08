//
//  MoveDeckSheet.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI
import Theme

/// Target deck picker for moving selected cards/notes from Browse.
struct MoveDeckSheet: View {
    let cardIDs: [CardID]
    let onMoved: () -> Void

    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var decks: [DeckInfo] = []
    @State private var selectedDeckId: DeckID?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if decks.isEmpty {
                    ContentUnavailableView(
                        "No Decks Available",
                        systemImage: "tray",
                        description: Text("Create a deck first.")
                    )
                } else {
                    List(decks) { deck in
                        Button {
                            selectedDeckId = deck.id
                        } label: {
                            HStack(spacing: AmgiSpacing.md) {
                                Image(systemName: selectedDeckId == deck.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedDeckId == deck.id ? palette.accent : palette.textSecondary)
                                Text(deck.name)
                                    .amgiFont(.body)
                                    .foregroundStyle(palette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Change Deck (\(cardIDs.count))")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Move") {
                            Task { await move() }
                        }
                        .disabled(selectedDeckId == nil || cardIDs.isEmpty)
                    }
                }
            }
            .alert(
                "Couldn't move cards",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { msg in
                Text(msg)
            }
            .task { await loadDecks() }
        }
    }

    private func loadDecks() async {
        isLoading = true
        defer { isLoading = false }
        do {
            decks = try await deckClient.fetchAll().filter { !$0.isFiltered }
            if selectedDeckId == nil {
                selectedDeckId = decks.first?.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func move() async {
        guard let targetId = selectedDeckId else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await cardClient.setDeck(cardIDs, targetId)
            store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
            onMoved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
