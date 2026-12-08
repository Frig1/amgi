//
//  NotetypeRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 08.05.2026.
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

// MARK: - getNotetypeNames

extension Request where Response == [NotetypeNameId] {
    /// Lists every notetype as `(id, name)` — the lightweight listing
    /// used by pickers and the templates browser.
    public static var notetypeNames: Self {
        .empty(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.getNotetypeNames,
            decode: { bytes in
                let resp = try Anki_Notetypes_NotetypeNames(serializedBytes: bytes)
                return resp.entries.map(NotetypeNameId.init)
            }
        )
    }
}

// MARK: - getNotetype

extension Request where Response == Notetype {
    /// Fetches the full notetype (config, fields, templates) by id.
    public static func notetype(for id: NotetypeID) -> Self {
        .decoded(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.getNotetype,
            encode: {
                var req = Anki_Notetypes_NotetypeId()
                req.ntid = id.rawValue
                return try req.serializedData()
            }
        )
    }
}

// MARK: - updateNotetype / removeNotetype

extension Request where Response == Void {
    /// Persists a modified notetype.
    public static func updateNotetype(_ notetype: Notetype) -> Self {
        Self(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.updateNotetype,
            encode: { try notetype.toProto().serializedData() },
            decode: { _ in () }
        )
    }

    /// Removes a notetype and every card based on it.
    public static func removeNotetype(id: NotetypeID) -> Self {
        Self(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.removeNotetype,
            encode: {
                var req = Anki_Notetypes_NotetypeId()
                req.ntid = id.rawValue
                return try req.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Changes notes from one notetype to another using field/template index maps.
    public static func changeNotetype(_ input: ChangeNotetypeInput) -> Self {
        Self(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.changeNotetype,
            encode: {
                var req = Anki_Notetypes_ChangeNotetypeRequest()
                req.noteIds = input.noteIds.map(\.rawValue)
                req.newFields = input.newFields
                req.newTemplates = input.newTemplates
                req.oldNotetypeID = input.oldNotetypeId.rawValue
                req.newNotetypeID = input.newNotetypeId.rawValue
                req.currentSchema = input.currentSchema
                req.oldNotetypeName = input.oldNotetypeName
                req.isCloze = input.isCloze
                return try req.serializedData()
            },
            decode: { _ in () }
        )
    }
}

// MARK: - getChangeNotetypeInfo

extension Request where Response == ChangeNotetypeInfoData {
    public static func changeNotetypeInfo(oldNotetypeId: NotetypeID, newNotetypeId: NotetypeID) -> Self {
        Self(
            serviceId: ServiceID.notetypes,
            methodId: NotetypesMethod.getChangeNotetypeInfo,
            encode: {
                var req = Anki_Notetypes_GetChangeNotetypeInfoRequest()
                req.oldNotetypeID = oldNotetypeId.rawValue
                req.newNotetypeID = newNotetypeId.rawValue
                return try req.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Notetypes_ChangeNotetypeInfo(serializedBytes: bytes)
                return ChangeNotetypeInfoData(
                    oldFieldNames: resp.oldFieldNames,
                    oldTemplateNames: resp.oldTemplateNames,
                    newFieldNames: resp.newFieldNames,
                    newTemplateNames: resp.newTemplateNames,
                    oldNotetypeId: NotetypeID(resp.input.oldNotetypeID),
                    newNotetypeId: NotetypeID(resp.input.newNotetypeID),
                    currentSchema: resp.input.currentSchema,
                    oldNotetypeName: resp.input.oldNotetypeName,
                    isCloze: resp.input.isCloze,
                    defaultNewFields: resp.input.newFields,
                    defaultNewTemplates: resp.input.newTemplates
                )
            }
        )
    }
}
