//
//  QuickTagSheet.swift
//  AppShared
//

import AnkiClients
public import AnkiKit
import Dependencies
import Foundation
public import SwiftUI
import Theme

/// Quick tag editor for a single note — used from Review's card actions menu
/// and Browse's row menu so users can add/remove tags without opening the full
/// note editor.
public struct QuickTagSheet: View {
    public let noteId: NoteID
    public let onSaved: () -> Void

    private enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
    }

    @Dependency(\.tagClient) private var tagClient
    @Dependency(\.noteClient) private var noteClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var allTags: [String] = []
    @State private var originalTags: Set<String> = []
    @State private var selectedTags: Set<String> = []
    @State private var searchText = ""
    @State private var newTagName = ""
    @State private var loadState: LoadState = .loading
    @State private var isSaving = false
    @State private var saveError: String?

    public init(noteId: NoteID, onSaved: @escaping () -> Void = {}) {
        self.noteId = noteId
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            Group {
                switch loadState {
                case .loading:
                    ProgressView()
                case .ready:
                    formContent
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn't load tags", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") {
                            Task { await load() }
                        }
                    }
                }
            }
            .navigationTitle("Edit Tags")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $searchText, prompt: "Filter tags")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") {
                            Task { await save() }
                        }
                        .disabled(loadState != .ready || selectedTags == originalTags)
                    }
                }
            }
            .alert(
                "Couldn't update tags",
                isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } }),
                presenting: saveError
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
            .task(id: noteId) { await load() }
        }
    }

    private var formContent: some View {
        Form {
            Section("New tag") {
                HStack(spacing: AmgiSpacing.sm) {
                    TextField("Add new tag", text: $newTagName)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .onSubmit { addNewTag() }
                    Button("Add") { addNewTag() }
                        .disabled(trimmedNewTag.isEmpty)
                }
            }

            if !activeSelectedList.isEmpty {
                Section("On this note (\(activeSelectedList.count))") {
                    ForEach(activeSelectedList, id: \.self) { tag in
                        tagRow(tag)
                    }
                }
            }

            Section("All tags") {
                if unselectedFilteredTags.isEmpty {
                    Text(allTags.isEmpty ? "No tags in collection yet." : "No matching tags.")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    ForEach(unselectedFilteredTags, id: \.self) { tag in
                        tagRow(tag)
                    }
                }
            }
        }
    }

    private func tagRow(_ tag: String) -> some View {
        let isSelected = selectedTags.contains(tag)
        return Button {
            if isSelected {
                selectedTags.remove(tag)
            } else {
                selectedTags.insert(tag)
            }
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                Text(tag)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var trimmedNewTag: String {
        newTagName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
    }

    private var activeSelectedList: [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return selectedTags
            .filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
            .sorted()
    }

    private var unselectedFilteredTags: [String] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return allTags
            .filter { !selectedTags.contains($0) }
            .filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
    }

    private func addNewTag() {
        let tag = trimmedNewTag
        guard !tag.isEmpty else { return }
        selectedTags.insert(tag)
        if !allTags.contains(tag) {
            allTags.append(tag)
            allTags.sort()
        }
        newTagName = ""
    }

    private func load() async {
        loadState = .loading
        do {
            async let tagsFetch = tagClient.getAllTags()
            async let noteFetch = noteClient.fetch(noteId)
            let fetchedTags = try await tagsFetch
            let note = try await noteFetch
            let noteTags = Set(
                (note?.tags ?? "")
                    .split(whereSeparator: \.isWhitespace)
                    .map(String.init)
            )
            originalTags = noteTags
            selectedTags = noteTags
            allTags = Array(Set(fetchedTags).union(noteTags)).sorted()
            loadState = .ready
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let toAdd = selectedTags.subtracting(originalTags).sorted()
        let toRemove = originalTags.subtracting(selectedTags).sorted()
        do {
            for tag in toAdd {
                try await tagClient.addTagToNotes(tag, [noteId])
            }
            for tag in toRemove {
                try await tagClient.removeTagFromNotes(tag, [noteId])
            }
            store.apply(CollectionChanges(note: true, tag: true))
            onSaved()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview {
    prepareDependencies {
        $0.tagClient.getAllTags = { ["vocab", "grammar", "korean::topik1", "marked"] }
        $0.noteClient.fetch = { id in
            NoteRecord(id: id, guid: "g1", mid: NotetypeID(1), mod: 0, tags: "vocab", flds: "", sfld: "Test", csum: 0)
        }
    }
    return QuickTagSheet(noteId: NoteID(1))
}
#endif
