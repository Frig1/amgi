//
//  CustomStudy.swift
//  AnkiKit
//

public import Foundation

public enum CustomStudyCramKind: Int, CaseIterable, Sendable, Identifiable {
    case due = 0
    case new = 1
    case review = 2
    case all = 3

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .due: "Due cards only"
        case .new: "New cards only"
        case .review: "Review cards in random order"
        case .all: "All cards in random order (don't reschedule)"
        }
    }
}

public struct CustomStudyTagDefault: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public var include: Bool
    public var exclude: Bool

    public init(name: String, include: Bool = false, exclude: Bool = false) {
        self.name = name
        self.include = include
        self.exclude = exclude
    }
}

public struct CustomStudyDefaults: Sendable, Equatable {
    public let extendNew: Int
    public let extendReview: Int
    public let availableNew: Int
    public let availableReview: Int
    public let tags: [CustomStudyTagDefault]

    public init(
        extendNew: Int,
        extendReview: Int,
        availableNew: Int,
        availableReview: Int,
        tags: [CustomStudyTagDefault]
    ) {
        self.extendNew = extendNew
        self.extendReview = extendReview
        self.availableNew = availableNew
        self.availableReview = availableReview
        self.tags = tags
    }
}

public enum CustomStudyAction: Sendable, Equatable {
    case increaseNew(Int32)
    case increaseReview(Int32)
    case reviewForgotten(days: UInt32)
    case reviewAhead(days: UInt32)
    case previewNew(days: UInt32)
    case cram(kind: CustomStudyCramKind, limit: UInt32, includeTags: [String], excludeTags: [String])
}
