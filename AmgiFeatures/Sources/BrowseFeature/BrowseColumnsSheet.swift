//
//  BrowseColumnsSheet.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import SwiftUI
import Theme

/// Customizable sort field/direction and visible metadata columns for Browse rows.
struct BrowseColumnsSheet: View {
    @Bindable var model: BrowseModel
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var notesMode: Bool { model.mode == .notes }

    private var sortableColumns: [BrowseColumnInfo] {
        model.availableColumns.filter {
            notesMode ? $0.isSortableInNotesMode : $0.isSortableInCardsMode
        }
    }

    private var displayableColumns: [BrowseColumnInfo] {
        model.availableColumns.filter { $0.key != "noteFld" }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sort") {
                    Picker("Sort by", selection: $model.sortColumnKey) {
                        Text("Default").tag("")
                        ForEach(sortableColumns) { col in
                            Text(col.label(notesMode: notesMode)).tag(col.key)
                        }
                    }

                    if !model.sortColumnKey.isEmpty {
                        Toggle("Descending", isOn: $model.sortDescending)
                    } else if notesMode {
                        Picker("Quick order", selection: $model.sortOrder) {
                            ForEach(BrowseSortOrder.allCases, id: \.self) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                    }
                }

                Section {
                    if displayableColumns.isEmpty {
                        Text("Loading columns…")
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        ForEach(displayableColumns) { col in
                            let enabled = model.visibleColumnKeys.contains(col.key)
                            Button {
                                model.toggleVisibleColumn(col.key)
                            } label: {
                                HStack {
                                    Text(col.label(notesMode: notesMode))
                                        .amgiFont(.body)
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    if enabled {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Visible Fields")
                } footer: {
                    Text("Chosen fields appear as compact badges under each row.")
                }
            }
            .navigationTitle("Display & Sort")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        model.resetDisplayPreferences()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onChanged()
                        dismiss()
                    }
                }
            }
            .task {
                await model.ensureColumnsLoaded()
            }
        }
    }
}
