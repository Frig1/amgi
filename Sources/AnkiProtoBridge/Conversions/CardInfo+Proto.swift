//
//  CardInfo+Proto.swift
//  AnkiProtoBridge
//

package import AnkiKit
package import AnkiProto
import Foundation

extension CardInfo: BridgeDecodable {
    package init(_ proto: Anki_Stats_CardStatsResponse) {
        self.init(
            cardId: CardID(proto.cardID),
            noteId: NoteID(proto.noteID),
            deckName: proto.deck,
            originalDeckName: proto.hasOriginalDeck ? proto.originalDeck : nil,
            addedDate: Date(timeIntervalSince1970: TimeInterval(proto.added)),
            firstReviewDate: proto.hasFirstReview ? Date(timeIntervalSince1970: TimeInterval(proto.firstReview)) : nil,
            latestReviewDate: proto.hasLatestReview ? Date(timeIntervalSince1970: TimeInterval(proto.latestReview)) : nil,
            dueDate: proto.hasDueDate ? Date(timeIntervalSince1970: TimeInterval(proto.dueDate)) : nil,
            duePosition: proto.hasDuePosition ? Int(proto.duePosition) : nil,
            intervalDays: Int(proto.interval),
            easePermille: Int(proto.ease),
            reviewCount: Int(proto.reviews),
            lapseCount: Int(proto.lapses),
            averageSeconds: Double(proto.averageSecs),
            totalSeconds: Double(proto.totalSecs),
            cardType: proto.cardType,
            notetype: proto.notetype,
            preset: proto.preset,
            fsrsStability: proto.hasMemoryState ? Double(proto.memoryState.stability) : nil,
            fsrsDifficulty: proto.hasMemoryState ? Double(proto.memoryState.difficulty) : nil,
            fsrsRetrievability: proto.hasFsrsRetrievability ? Double(proto.fsrsRetrievability) : nil,
            desiredRetention: proto.hasDesiredRetention ? Double(proto.desiredRetention) : nil,
            revlog: proto.revlog.enumerated().map { idx, entry in
                let kind: CardRevlogEntry.ReviewKind = switch entry.reviewKind {
                case .learning: .learning
                case .review: .review
                case .relearning: .relearning
                case .filtered: .filtered
                case .manual: .manual
                case .rescheduled: .rescheduled
                case .UNRECOGNIZED: .unknown
                }
                return CardRevlogEntry(
                    id: entry.time &* 1000 &+ Int64(idx),
                    timestamp: Date(timeIntervalSince1970: TimeInterval(entry.time)),
                    reviewKind: kind,
                    buttonChosen: Int(entry.buttonChosen),
                    intervalSeconds: Int(entry.interval),
                    easePermille: Int(entry.ease),
                    takenSeconds: Double(entry.takenSecs),
                    fsrsStability: entry.hasMemoryState ? Double(entry.memoryState.stability) : nil,
                    fsrsDifficulty: entry.hasMemoryState ? Double(entry.memoryState.difficulty) : nil,
                    lastIntervalSeconds: Int(entry.lastInterval)
                )
            }
        )
    }
}
