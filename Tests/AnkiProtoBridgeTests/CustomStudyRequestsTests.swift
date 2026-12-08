//
//  CustomStudyRequestsTests.swift
//  AnkiProtoBridgeTests
//

import Testing
import Foundation
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend
import AnkiProto
private import SwiftProtobuf

@Suite struct CustomStudyRequestsTests {
    @Test func customStudyDefaults_encodes_and_decodes() throws {
        let envelope: Request<CustomStudyDefaults> = .customStudyDefaults(deckId: DeckID(7))
        let req = try Anki_Scheduler_CustomStudyDefaultsRequest(serializedBytes: envelope.body)
        #expect(req.deckID == 7)
        #expect(envelope.serviceId == ServiceID.scheduler)
        #expect(envelope.methodId == SchedulerMethod.customStudyDefaults)

        var resp = Anki_Scheduler_CustomStudyDefaultsResponse()
        resp.extendNew = 15
        resp.extendReview = 40
        resp.availableNew = 90
        resp.availableReview = 55
        var tag = Anki_Scheduler_CustomStudyDefaultsResponse.Tag()
        tag.name = "vocab"
        tag.include = true
        resp.tags = [tag]
        let decoded = try envelope.decode(try resp.serializedData())
        #expect(decoded.extendNew == 15)
        #expect(decoded.extendReview == 40)
        #expect(decoded.tags.count == 1)
        #expect(decoded.tags[0].name == "vocab")
        #expect(decoded.tags[0].include == true)
    }

    @Test func customStudy_cram_encodes_correctly() throws {
        let envelope: Request<Void> = .customStudy(
            deckId: DeckID(9),
            action: .cram(kind: .all, limit: 50, includeTags: ["a"], excludeTags: ["b"])
        )
        #expect(envelope.serviceId == ServiceID.scheduler)
        #expect(envelope.methodId == SchedulerMethod.customStudy)
        let proto = try Anki_Scheduler_CustomStudyRequest(serializedBytes: envelope.body)
        #expect(proto.deckID == 9)
        #expect(proto.cram.kind == .all)
        #expect(proto.cram.cardLimit == 50)
        #expect(proto.cram.tagsToInclude == ["a"])
        #expect(proto.cram.tagsToExclude == ["b"])
    }
}
