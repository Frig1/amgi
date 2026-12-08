//
//  BatchTagModel.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation

enum BatchTagMode: String, CaseIterable, Identifiable {
    case add = "Add"
    case remove = "Remove"
    case replace = "Replace"

    var id: String { rawValue }
}

/// Tag listing + batch-apply I/O for the browse multi-select tag sheet.
@Observable
@MainActor
final class BatchTagModel {
    var allTags: [String] = []
    var isApplying = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    func loadTags() async {
        if let tags = try? await tagClient.getAllTags() {
            allTags = tags.sorted()
        }
    }

    func apply(
        mode: BatchTagMode,
        noteIDs: Set<NoteID>,
        tags: Set<String>,
        replaceWith replacementTag: String
    ) async -> Bool {
        isApplying = true
        defer { isApplying = false }
        let ids = Array(noteIDs)
        let sortedTags = tags.sorted()
        let spaceTags = sortedTags.joined(separator: " ")

        do {
            switch mode {
            case .add:
                try await tagClient.addTagToNotes(spaceTags, ids)
            case .remove:
                try await tagClient.removeTagFromNotes(spaceTags, ids)
            case .replace:
                try await tagClient.removeTagFromNotes(spaceTags, ids)
                let cleaned = replacementTag
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: " ", with: "_")
                if !cleaned.isEmpty {
                    try await tagClient.addTagToNotes(cleaned, ids)
                }
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
