//
//  ChangeNotetypeSheet.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI
import Theme

/// Change Note Type sheet with field and template mapping.
struct ChangeNotetypeSheet: View {
    let noteIDs: [NoteID]
    let sourceNotetypeID: NotetypeID?
    let hasMixedNotetypes: Bool
    let onChanged: () -> Void

    @Dependency(\.notetypesClient) private var notetypesClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var allNotetypes: [NotetypeNameId] = []
    @State private var targetNotetypeId: NotetypeID?
    @State private var info: ChangeNotetypeInfoData?
    @State private var fieldMapping: [Int32] = []
    @State private var templateMapping: [Int32] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if hasMixedNotetypes || sourceNotetypeID == nil {
                    ContentUnavailableView(
                        "Select One Note Type",
                        systemImage: "square.stack.3d.up.slash",
                        description: Text("All selected notes must use the same note type to change it.")
                    )
                } else if isLoading && allNotetypes.isEmpty {
                    ProgressView()
                } else if allNotetypes.isEmpty {
                    ContentUnavailableView(
                        "No Other Note Types",
                        systemImage: "square.stack.3d.up.slash",
                        description: Text("Create another note type before changing these notes.")
                    )
                } else {
                    formContent
                }
            }
            .navigationTitle("Change Note Type")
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
                        Button("Save") {
                            Task { await apply() }
                        }
                        .disabled(
                            info == nil
                            || noteIDs.isEmpty
                            || hasMixedNotetypes
                            || targetNotetypeId == sourceNotetypeID
                        )
                    }
                }
            }
            .alert(
                "Couldn't change note type",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { msg in
                Text(msg)
            }
            .task { await loadInitial() }
            .task(id: targetNotetypeId) {
                await loadMappingInfo()
            }
        }
    }

    private var formContent: some View {
        Form {
            if let info {
                Section("Current") {
                    HStack {
                        Text("Note Type")
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Text(info.oldNotetypeName)
                            .foregroundStyle(palette.textPrimary)
                    }
                    HStack {
                        Text("Selected Notes")
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Text("\(noteIDs.count)")
                            .amgiFont(.body, .monospacedDigits)
                            .foregroundStyle(palette.textPrimary)
                    }
                }
            }

            Section("New Note Type") {
                Picker("Target", selection: $targetNotetypeId) {
                    ForEach(allNotetypes) { item in
                        Text(item.name).tag(Optional(item.id))
                    }
                }
            }

            if let info {
                Section("Field Mapping") {
                    ForEach(Array(info.newFieldNames.enumerated()), id: \.offset) { newIdx, newName in
                        if newIdx < fieldMapping.count {
                            Picker(newName, selection: $fieldMapping[newIdx]) {
                                Text("(Nothing)").tag(Int32(-1))
                                ForEach(Array(info.oldFieldNames.enumerated()), id: \.offset) { oldIdx, oldName in
                                    Text(oldName).tag(Int32(oldIdx))
                                }
                            }
                        }
                    }
                }

                if !info.isCloze && !templateMapping.isEmpty && !info.newTemplateNames.isEmpty {
                    Section("Card Mapping") {
                        ForEach(Array(info.newTemplateNames.enumerated()), id: \.offset) { newIdx, newName in
                            if newIdx < templateMapping.count {
                                Picker(newName, selection: $templateMapping[newIdx]) {
                                    Text("(Nothing)").tag(Int32(-1))
                                    ForEach(Array(info.oldTemplateNames.enumerated()), id: \.offset) { oldIdx, oldName in
                                        Text(oldName).tag(Int32(oldIdx))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func loadInitial() async {
        guard let sourceNotetypeID, !hasMixedNotetypes else {
            isLoading = false
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await notetypesClient.listAll()
                .filter { $0.id != sourceNotetypeID }
                .sorted { $0.name < $1.name }
            allNotetypes = list
            if targetNotetypeId == nil {
                targetNotetypeId = list.first?.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMappingInfo() async {
        guard let sourceNotetypeID, let targetNotetypeId, !hasMixedNotetypes else { return }
        info = nil
        fieldMapping = []
        templateMapping = []
        do {
            let fetched = try await notetypesClient.getChangeNotetypeInfo(sourceNotetypeID, targetNotetypeId)
            guard !Task.isCancelled else { return }
            info = fetched
            fieldMapping = fetched.defaultNewFields
            templateMapping = fetched.defaultNewTemplates
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func apply() async {
        guard let info else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let input = ChangeNotetypeInput(
                noteIds: noteIDs,
                newFields: fieldMapping,
                newTemplates: templateMapping,
                oldNotetypeId: info.oldNotetypeId,
                newNotetypeId: info.newNotetypeId,
                currentSchema: info.currentSchema,
                oldNotetypeName: info.oldNotetypeName,
                isCloze: info.isCloze
            )
            try await notetypesClient.changeNotetype(input)
            store.apply(CollectionChanges(card: true, note: true, notetype: true, studyQueues: true))
            onChanged()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
