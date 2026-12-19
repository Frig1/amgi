//
//  Scheduler+Proto.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 12.05.2026.
//

package import AnkiKit
package import AnkiProto
import Foundation

// MARK: - Rating

package func protoRating(_ rating: Rating) -> Anki_Scheduler_CardAnswer.Rating {
    switch rating {
    case .again: .again
    case .hard:  .hard
    case .good:  .good
    case .easy:  .easy
    }
}

// MARK: - CardRecord

package extension CardRecord {
    init(_ proto: Anki_Cards_Card) {
        self.init(
            id: CardID(proto.id),
            nid: NoteID(proto.noteID),
            did: DeckID(proto.deckID),
            ord: Int32(proto.templateIdx),
            mod: proto.mtimeSecs,
            usn: proto.usn,
            type: Int16(proto.ctype),
            queue: Int16(proto.queue),
            due: proto.due,
            ivl: Int32(proto.interval),
            factor: Int32(proto.easeFactor),
            reps: Int32(proto.reps),
            lapses: Int32(proto.lapses),
            left: Int32(proto.remainingSteps),
            odue: proto.originalDue,
            odid: DeckID(proto.originalDeckID),
            flags: Int32(proto.flags),
            data: proto.customData
        )
    }
}

extension CardRecord: BridgeDecodable {
    package typealias Proto = Anki_Cards_Card
}

// MARK: - SchedulingState seconds

package func scheduledSecs(_ state: Anki_Scheduler_SchedulingState) -> UInt32 {
    switch state.kind {
    case .normal(let n):
        return normalScheduledSecs(n)
    case .filtered(let f):
        switch f.kind {
        case .rescheduling(let r): return normalScheduledSecs(r.originalState)
        case .preview(let p):      return p.scheduledSecs
        case .none:                return 0
        }
    case .none:
        return 0
    }
}

package func normalScheduledSecs(_ normal: Anki_Scheduler_SchedulingState.Normal) -> UInt32 {
    switch normal.kind {
    case .new: return 0
    case .learning(let s):  return s.scheduledSecs
    case .review(let s):    return s.scheduledDays * 86400
    case .relearning(let s): return s.learning.scheduledSecs
    case .none: return 0
    }
}

// MARK: - Interval formatting

package func formatInterval(_ secs: UInt32) -> String {
    if secs < 60 { return "\(secs)s" }
    let mins = secs / 60
    if mins < 60 { return "\(mins)m" }
    let hours = ((Double(secs) / 3600.0) * 10).rounded() / 10
    if hours < 24.0 { return "\(formatDecimal(hours))h" }
    let days = Double(secs) / 86400.0
    let roundedDays = Int(days.rounded())
    if roundedDays < 30 { return "\(roundedDays)d" }
    let months = ((days / 30.0) * 10).rounded() / 10
    if months < 12.0 { return "\(formatDecimal(months))mo" }
    let years = ((days / 365.0) * 10).rounded() / 10
    return "\(formatDecimal(years))y"
}

private let posixLocale = Locale(identifier: "en_US_POSIX")

private func formatDecimal(_ value: Double) -> String {
    let text = String(format: "%.1f", locale: posixLocale, value)
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}
