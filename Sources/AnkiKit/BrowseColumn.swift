//
//  BrowseColumn.swift
//  AnkiKit
//

public import Foundation

public struct BrowseColumnInfo: Sendable, Equatable, Identifiable, Hashable {
    public var id: String { key }
    public let key: String
    public let cardsModeLabel: String
    public let notesModeLabel: String
    public let isSortableInCardsMode: Bool
    public let isSortableInNotesMode: Bool

    public init(
        key: String,
        cardsModeLabel: String,
        notesModeLabel: String,
        isSortableInCardsMode: Bool,
        isSortableInNotesMode: Bool
    ) {
        self.key = key
        self.cardsModeLabel = cardsModeLabel
        self.notesModeLabel = notesModeLabel
        self.isSortableInCardsMode = isSortableInCardsMode
        self.isSortableInNotesMode = isSortableInNotesMode
    }

    public func label(notesMode: Bool) -> String {
        let preferred = notesMode ? notesModeLabel : cardsModeLabel
        return preferred.isEmpty ? (notesMode ? cardsModeLabel : notesModeLabel) : preferred
    }
}

public enum BrowseRowColor: Int, Sendable, Equatable {
    case `default` = 0
    case marked = 1
    case suspended = 2
    case flagRed = 3
    case flagOrange = 4
    case flagGreen = 5
    case flagBlue = 6
    case flagPink = 7
    case flagTurquoise = 8
    case flagPurple = 9
    case buried = 10
}

public struct BrowseRowData: Sendable, Equatable {
    public let cells: [String]
    public let color: BrowseRowColor

    public init(cells: [String], color: BrowseRowColor) {
        self.cells = cells
        self.color = color
    }
}
