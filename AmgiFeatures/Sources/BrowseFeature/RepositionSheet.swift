//
//  RepositionSheet.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI
import Theme

/// Reposition new cards' queue order (`SortCardsRequest`).
struct RepositionSheet: View {
    let cardIDs: [CardID]
    let onApplied: () -> Void

    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var startText = "0"
    @State private var stepText = "1"
    @State private var randomize = false
    @State private var shiftExisting = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Start position")
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        TextField("0", text: $startText)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                    HStack {
                        Text("Step")
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        TextField("1", text: $stepText)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                    }
                } header: {
                    Text("Position")
                } footer: {
                    Text("Applies to new cards among the \(cardIDs.count) selected cards.")
                }

                Section {
                    Toggle("Randomize order", isOn: $randomize)
                    Toggle("Shift position of existing cards", isOn: $shiftExisting)
                }
            }
            .navigationTitle("Reposition Cards")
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
                        Button("Apply") {
                            Task { await apply() }
                        }
                        .disabled(!canApply)
                    }
                }
            }
            .alert(
                "Couldn't reposition cards",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { msg in
                Text(msg)
            }
            .task {
                if let defaults = try? await cardClient.repositionDefaults() {
                    randomize = defaults.random
                    shiftExisting = defaults.shift
                }
            }
        }
    }

    private var canApply: Bool {
        guard let start = UInt32(startText.trimmingCharacters(in: .whitespaces)),
              let step = UInt32(stepText.trimmingCharacters(in: .whitespaces))
        else { return false }
        return start >= 0 && step >= 1 && !cardIDs.isEmpty
    }

    private func apply() async {
        guard let start = UInt32(startText.trimmingCharacters(in: .whitespaces)),
              let step = UInt32(stepText.trimmingCharacters(in: .whitespaces))
        else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await cardClient.reposition(cardIDs, start, step, randomize, shiftExisting)
            store.apply(CollectionChanges(card: true, studyQueues: true))
            onApplied()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
