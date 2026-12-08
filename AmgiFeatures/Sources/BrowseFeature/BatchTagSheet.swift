//
//  BatchTagSheet.swift
//  BrowseFeature
//

import SwiftUI
import AnkiClients
import AnkiKit
import Dependencies
import Theme

struct BatchTagSheet: View {
    let noteIDs: Set<NoteID>
    let onApplied: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var model = BatchTagModel()
    @State private var mode: BatchTagMode = .add
    @State private var checkedTags: Set<String> = []
    @State private var newTagName: String = ""
    @State private var replacementTag: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Action", selection: $mode) {
                        ForEach(BatchTagMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .add {
                    Section("New tag") {
                        HStack {
                            TextField("Add new tag", text: $newTagName)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button("Add") {
                                let trimmed = newTagName
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                    .replacingOccurrences(of: " ", with: "_")
                                guard !trimmed.isEmpty else { return }
                                checkedTags.insert(trimmed)
                                if !model.allTags.contains(trimmed) {
                                    model.allTags.append(trimmed)
                                    model.allTags.sort()
                                }
                                newTagName = ""
                            }
                            .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else if mode == .replace {
                    Section("Replacement tag") {
                        TextField("New tag name", text: $replacementTag)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }

                Section(mode == .add ? "Existing tags" : "Tags to \(mode.rawValue.lowercased())") {
                    if model.allTags.isEmpty {
                        Text("No tags yet")
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        ForEach(model.allTags, id: \.self) { tag in
                            Button {
                                if checkedTags.contains(tag) {
                                    checkedTags.remove(tag)
                                } else {
                                    checkedTags.insert(tag)
                                }
                            } label: {
                                HStack(spacing: AmgiSpacing.md) {
                                    Image(systemName: checkedTags.contains(tag) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(checkedTags.contains(tag) ? palette.accent : palette.textSecondary)
                                    Text(tag)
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
            }
            .navigationTitle("\(mode.rawValue) tags (\(noteIDs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply() }
                        .disabled(!canApply || model.isApplying)
                }
            }
            .alert(
                "Couldn't update tags",
                isPresented: Binding(
                    get: { model.errorMessage != nil },
                    set: { if !$0 { model.errorMessage = nil } }
                ),
                presenting: model.errorMessage
            ) { _ in
                Button("OK") {}
            } message: { msg in
                Text(msg)
            }
            .task { await model.loadTags() }
        }
    }

    private var canApply: Bool {
        guard !checkedTags.isEmpty else { return false }
        if mode == .replace {
            return !replacementTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    private func apply() {
        Task {
            if await model.apply(
                mode: mode,
                noteIDs: noteIDs,
                tags: checkedTags,
                replaceWith: replacementTag
            ) {
                onApplied()
                dismiss()
            }
        }
    }
}

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.tagClient.getAllTags = { ["grammar", "vocab", "n5", "verb", "adjective"] }
    }
    return BatchTagSheet(noteIDs: [NoteID(1), NoteID(2)], onApplied: {})
}
#endif
