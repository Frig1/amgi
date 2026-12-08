//
//  BulkOperations.swift
//  AnkiKit
//

public import Foundation

public struct RepositionDefaults: Sendable, Equatable {
    public let random: Bool
    public let shift: Bool

    public init(random: Bool, shift: Bool) {
        self.random = random
        self.shift = shift
    }
}

public struct ChangeNotetypeInfoData: Sendable, Equatable {
    public let oldFieldNames: [String]
    public let oldTemplateNames: [String]
    public let newFieldNames: [String]
    public let newTemplateNames: [String]
    public let oldNotetypeId: NotetypeID
    public let newNotetypeId: NotetypeID
    public let currentSchema: Int64
    public let oldNotetypeName: String
    public let isCloze: Bool
    public let defaultNewFields: [Int32]
    public let defaultNewTemplates: [Int32]

    public init(
        oldFieldNames: [String],
        oldTemplateNames: [String],
        newFieldNames: [String],
        newTemplateNames: [String],
        oldNotetypeId: NotetypeID,
        newNotetypeId: NotetypeID,
        currentSchema: Int64,
        oldNotetypeName: String,
        isCloze: Bool,
        defaultNewFields: [Int32],
        defaultNewTemplates: [Int32]
    ) {
        self.oldFieldNames = oldFieldNames
        self.oldTemplateNames = oldTemplateNames
        self.newFieldNames = newFieldNames
        self.newTemplateNames = newTemplateNames
        self.oldNotetypeId = oldNotetypeId
        self.newNotetypeId = newNotetypeId
        self.currentSchema = currentSchema
        self.oldNotetypeName = oldNotetypeName
        self.isCloze = isCloze
        self.defaultNewFields = defaultNewFields
        self.defaultNewTemplates = defaultNewTemplates
    }
}

public struct ChangeNotetypeInput: Sendable, Equatable {
    public let noteIds: [NoteID]
    public let newFields: [Int32]
    public let newTemplates: [Int32]
    public let oldNotetypeId: NotetypeID
    public let newNotetypeId: NotetypeID
    public let currentSchema: Int64
    public let oldNotetypeName: String
    public let isCloze: Bool

    public init(
        noteIds: [NoteID],
        newFields: [Int32],
        newTemplates: [Int32],
        oldNotetypeId: NotetypeID,
        newNotetypeId: NotetypeID,
        currentSchema: Int64,
        oldNotetypeName: String,
        isCloze: Bool
    ) {
        self.noteIds = noteIds
        self.newFields = newFields
        self.newTemplates = newTemplates
        self.oldNotetypeId = oldNotetypeId
        self.newNotetypeId = newNotetypeId
        self.currentSchema = currentSchema
        self.oldNotetypeName = oldNotetypeName
        self.isCloze = isCloze
    }
}
