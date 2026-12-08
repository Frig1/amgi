//
//  BrowseModel+Mutations.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import OSLog

extension BrowseModel {
    // MARK: - Single & Batch Mutations

    func delete(_ id: NoteID) async {
        await runBatch("delete", over: [id]) { try await self.noteClient.delete($0) }
        store.apply(CollectionChanges(card: true, note: true))
    }

    func deleteCard(_ id: CardID) async {
        await runBatch("delete", over: [id]) { try await self.cardClient.removeCards([$0]) }
        store.apply(CollectionChanges(card: true, note: true))
    }

    func suspendSelected(_ selection: BrowseSelectionState) async {
        let cardIDs = await resolveCardIDs(from: selection)
        guard !cardIDs.isEmpty else { return }
        await runBatch("suspend", over: cardIDs) { try await self.cardClient.suspend($0) }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }

    func unsuspendSelected(_ selection: BrowseSelectionState) async {
        let cardIDs = await resolveCardIDs(from: selection)
        guard !cardIDs.isEmpty else { return }
        await runBatch("unsuspend", over: [cardIDs]) { try await self.cardClient.unsuspend($0) }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }

    func markSelected(_ selection: BrowseSelectionState, marked: Bool) async {
        let ids = await resolveNoteIDs(from: selection)
        guard !ids.isEmpty else { return }
        do {
            if marked {
                try await tagClient.addTagToNotes("marked", ids)
            } else {
                try await tagClient.removeTagFromNotes("marked", ids)
            }
            store.apply(CollectionChanges(note: true, tag: true))
        } catch {
            errorMessage = error.localizedDescription
        }
        await performSearch()
    }

    func setDueDateSelected(_ selection: BrowseSelectionState, spec: String) async {
        let trimmed = spec.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let cardIDs = await resolveCardIDs(from: selection)
        guard !cardIDs.isEmpty else { return }
        await runBatch("reschedule", over: cardIDs) { try await self.cardClient.setDueDate($0, trimmed) }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }

    func forgetSelected(_ selection: BrowseSelectionState) async {
        let cardIDs = await resolveCardIDs(from: selection)
        guard !cardIDs.isEmpty else { return }
        await runBatch("forget", over: cardIDs) { try await self.cardClient.resetToNew($0) }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }

    func flagSelected(_ selection: BrowseSelectionState, value: UInt32) async {
        let cardIDs = await resolveCardIDs(from: selection)
        guard !cardIDs.isEmpty else { return }
        await runBatch("flag", over: cardIDs) { try await self.cardClient.flag($0, value) }
        store.apply(CollectionChanges(card: true))
    }

    func deleteSelected(_ selection: BrowseSelectionState) async {
        if mode == .cards && !selection.selectedCardIDs.isEmpty {
            let ids = Array(selection.selectedCardIDs)
            await runBatch("delete", over: [ids]) { try await self.cardClient.removeCards($0) }
        } else {
            let ids = await resolveNoteIDs(from: selection)
            guard !ids.isEmpty else { return }
            await runBatch("delete", over: ids) { try await self.noteClient.delete($0) }
        }
        store.apply(CollectionChanges(card: true, note: true))
    }

    func resolveCardIDs(from selection: BrowseSelectionState) async -> [CardID] {
        switch mode {
        case .cards:
            return Array(selection.selectedCardIDs)
        case .notes:
            return await collectCardIDs(for: selection.selectedNoteIDs)
        }
    }

    func resolveNoteIDs(from selection: BrowseSelectionState) async -> [NoteID] {
        switch mode {
        case .notes:
            return Array(selection.selectedNoteIDs)
        case .cards:
            var seen: Set<NoteID> = []
            var result: [NoteID] = []
            for cid in selection.selectedCardIDs {
                let nid: NoteID?
                if let cached = cardRecords[cid]?.nid {
                    nid = cached
                } else if let fetched = try? await cardClient.getCard(cid) {
                    cardRecords[cid] = fetched
                    nid = fetched.nid
                } else {
                    nid = nil
                }
                if let nid, seen.insert(nid).inserted {
                    result.append(nid)
                }
            }
            return result
        }
    }

    func sourceNotetypeIDs(for noteIDs: [NoteID]) async -> Set<NotetypeID> {
        var result: Set<NotetypeID> = []
        for nid in noteIDs {
            if let existing = allNotes.first(where: { $0.id == nid }) ?? cardParentNotes[nid],
               existing.mid.rawValue != 0 {
                result.insert(existing.mid)
            } else if let fetched = try? await noteClient.fetch(nid) {
                result.insert(fetched.mid)
            }
        }
        return result
    }

    // MARK: - Helpers

    /// Applies `work` to every id, counting failures rather than discarding
    /// them. These were `try?` per item, so in a multi-select batch an
    /// arbitrary subset could fail with zero feedback — the user believed
    /// 100 notes were deleted when some were not.
    private func runBatch<ID>(
        _ verb: String,
        over ids: [ID],
        _ work: (ID) async throws -> Void
    ) async {
        var failures = 0
        var firstError: String?
        for id in ids {
            do {
                try await work(id)
            } catch {
                failures += 1
                if firstError == nil { firstError = error.localizedDescription }
                Log.browse.error("Batch \(verb) failed for one item: \(error)")
            }
        }
        if failures > 0 {
            errorMessage = failures == ids.count
                ? "Couldn't \(verb) \(failures == 1 ? "that item" : "those \(failures) items"): \(firstError ?? "unknown error")"
                : "\(failures) of \(ids.count) items couldn't be \(verb)d: \(firstError ?? "unknown error")"
        }
        await performSearch()
    }

    private func collectCardIDs(for noteIDs: Set<NoteID>) async -> [CardID] {
        var result: [CardID] = []
        result.reserveCapacity(noteIDs.count)
        let cardClient = cardClient
        for nid in noteIDs {
            if let cards = try? await cardClient.fetchByNote(nid) {
                result.append(contentsOf: cards.map(\.id))
            }
        }
        return result
    }
}
