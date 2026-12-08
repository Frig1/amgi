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

    private enum LoadState {
        case loading
        case loaded([DeckInfo])
        case failed(String)
    }

    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var loadState: LoadState = .loading
    @State private var selectedDeckId: DeckID?
    @State private var isSaving = false
    @State private var moveError: String?

    var body: some View {
        NavigationStack {
            Group {
                switch loadState {
                case .loading:
                    ProgressView()
                case .loaded(let decks) where decks.isEmpty:
                    ContentUnavailableView(
                        "No Decks Available",
                        systemImage: "tray",
                        description: Text("Create a deck first.")
                    )
                case .loaded(let decks):
                    List(decks) { deck in
                        let parts = deck.name.components(separatedBy: "::")
                        let depth = max(0, parts.count - 1)
                        let leaf = parts.last ?? deck.name
                        Button {
                            selectedDeckId = deck.id
                        } label: {
                            HStack(spacing: AmgiSpacing.md) {
                                Image(systemName: selectedDeckId == deck.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedDeckId == deck.id ? palette.accent : palette.textSecondary)
                                Text(leaf)
                                    .amgiFont(.body)
                                    .foregroundStyle(palette.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.leading, CGFloat(depth) * AmgiSpacing.lg)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn't load decks", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") {
                            Task { await loadDecks() }
                        }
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
                isPresented: Binding(get: { moveError != nil }, set: { if !$0 { moveError = nil } }),
                presenting: moveError
            ) { _ in
                Button("OK") {}
            } message: { msg in
                Text(msg)
            }
            .task { await loadDecks() }
        }
    }

    private func loadDecks() async {
        loadState = .loading
        do {
            let fetched = try await deckClient.fetchAll().filter { !$0.isFiltered }
            loadState = .loaded(fetched)
            if selectedDeckId == nil {
                selectedDeckId = fetched.first?.id
            }
        } catch {
            loadState = .failed(error.localizedDescription)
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
            moveError = error.localizedDescription
        }
    }
}
