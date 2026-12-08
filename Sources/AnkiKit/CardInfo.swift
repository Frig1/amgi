//
//  CardInfo.swift
//  AnkiKit
//

public import Foundation

public struct CardRevlogEntry: Sendable, Equatable, Identifiable {
    public enum ReviewKind: Int, Sendable, Equatable {
        case learning = 0
        case review = 1
        case relearning = 2
        case filtered = 3
        case manual = 4
        case rescheduled = 5
        case unknown = -1

        public var label: String {
            switch self {
            case .learning: "Learn"
            case .review: "Review"
            case .relearning: "Relearn"
            case .filtered: "Filtered"
            case .manual: "Manual"
            case .rescheduled: "Rescheduled"
            case .unknown: "Other"
            }
        }
    }

    public let id: Int64
    public let timestamp: Date
    public let reviewKind: ReviewKind
    public let buttonChosen: Int
    public let intervalSeconds: Int
    public let easePermille: Int
    public let takenSeconds: Double
    public let fsrsStability: Double?
    public let fsrsDifficulty: Double?
    public let lastIntervalSeconds: Int

    public init(
        id: Int64,
        timestamp: Date,
        reviewKind: ReviewKind,
        buttonChosen: Int,
        intervalSeconds: Int,
        easePermille: Int,
        takenSeconds: Double,
        fsrsStability: Double? = nil,
        fsrsDifficulty: Double? = nil,
        lastIntervalSeconds: Int = 0
    ) {
        self.id = id
        self.timestamp = timestamp
        self.reviewKind = reviewKind
        self.buttonChosen = buttonChosen
        self.intervalSeconds = intervalSeconds
        self.easePermille = easePermille
        self.takenSeconds = takenSeconds
        self.fsrsStability = fsrsStability
        self.fsrsDifficulty = fsrsDifficulty
        self.lastIntervalSeconds = lastIntervalSeconds
    }
}

public struct CardInfo: Sendable, Equatable {
    public let cardId: CardID
    public let noteId: NoteID
    public let deckName: String
    public let originalDeckName: String?
    public let addedDate: Date
    public let firstReviewDate: Date?
    public let latestReviewDate: Date?
    public let dueDate: Date?
    public let duePosition: Int?
    public let intervalDays: Int
    public let easePermille: Int
    public let reviewCount: Int
    public let lapseCount: Int
    public let averageSeconds: Double
    public let totalSeconds: Double
    public let cardType: String
    public let notetype: String
    public let preset: String
    public let fsrsStability: Double?
    public let fsrsDifficulty: Double?
    public let fsrsRetrievability: Double?
    public let desiredRetention: Double?
    public let revlog: [CardRevlogEntry]

    public init(
        cardId: CardID,
        noteId: NoteID,
        deckName: String,
        originalDeckName: String? = nil,
        addedDate: Date,
        firstReviewDate: Date? = nil,
        latestReviewDate: Date? = nil,
        dueDate: Date? = nil,
        duePosition: Int? = nil,
        intervalDays: Int,
        easePermille: Int,
        reviewCount: Int,
        lapseCount: Int,
        averageSeconds: Double,
        totalSeconds: Double,
        cardType: String,
        notetype: String,
        preset: String = "",
        fsrsStability: Double? = nil,
        fsrsDifficulty: Double? = nil,
        fsrsRetrievability: Double? = nil,
        desiredRetention: Double? = nil,
        revlog: [CardRevlogEntry] = []
    ) {
        self.cardId = cardId
        self.noteId = noteId
        self.deckName = deckName
        self.originalDeckName = originalDeckName
        self.addedDate = addedDate
        self.firstReviewDate = firstReviewDate
        self.latestReviewDate = latestReviewDate
        self.dueDate = dueDate
        self.duePosition = duePosition
        self.intervalDays = intervalDays
        self.easePermille = easePermille
        self.reviewCount = reviewCount
        self.lapseCount = lapseCount
        self.averageSeconds = averageSeconds
        self.totalSeconds = totalSeconds
        self.cardType = cardType
        self.notetype = notetype
        self.preset = preset
        self.fsrsStability = fsrsStability
        self.fsrsDifficulty = fsrsDifficulty
        self.fsrsRetrievability = fsrsRetrievability
        self.desiredRetention = desiredRetention
        self.revlog = revlog
    }
}

#if DEBUG
extension CardInfo {
    public static let sample = CardInfo(
        cardId: CardID(123456),
        noteId: NoteID(654321),
        deckName: "Korean::Vocabulary",
        addedDate: Date(timeIntervalSinceNow: -86400 * 30),
        firstReviewDate: Date(timeIntervalSinceNow: -86400 * 28),
        latestReviewDate: Date(timeIntervalSinceNow: -86400 * 3),
        dueDate: Date(timeIntervalSinceNow: 86400 * 4),
        intervalDays: 7,
        easePermille: 2500,
        reviewCount: 5,
        lapseCount: 1,
        averageSeconds: 4.2,
        totalSeconds: 21.0,
        cardType: "Recognition",
        notetype: "Basic",
        preset: "Default",
        fsrsStability: 14.3,
        fsrsDifficulty: 5.4,
        fsrsRetrievability: 0.91,
        desiredRetention: 0.90,
        revlog: [
            CardRevlogEntry(
                id: 1,
                timestamp: Date(timeIntervalSinceNow: -86400 * 3),
                reviewKind: .review,
                buttonChosen: 3,
                intervalSeconds: 86400 * 7,
                easePermille: 2500,
                takenSeconds: 3.8,
                fsrsStability: 14.3,
                fsrsDifficulty: 5.4,
                lastIntervalSeconds: 86400 * 3
            ),
            CardRevlogEntry(
                id: 2,
                timestamp: Date(timeIntervalSinceNow: -86400 * 6),
                reviewKind: .learning,
                buttonChosen: 3,
                intervalSeconds: 86400 * 3,
                easePermille: 2500,
                takenSeconds: 4.5
            ),
        ]
    )
}
#endif
