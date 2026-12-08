//
//  CardInfoSheet.swift
//  AppShared
//

import AnkiClients
public import AnkiKit
import Dependencies
import Foundation
public import SwiftUI
import Theme

/// Detailed card statistics, FSRS memory parameters, and review log history.
/// Shared via `AppShared` so both Review and Browse present the exact same sheet.
public struct CardInfoSheet: View {
    public let cardId: CardID

    private enum LoadState {
        case loading
        case loaded(CardInfo)
        case failed(String)
    }

    @Dependency(\.statsClient) private var statsClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var state: LoadState = .loading

    public init(cardId: CardID) {
        self.cardId = cardId
    }

    public var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    ProgressView()
                case .loaded(let info):
                    content(info)
                case .failed(let errorMessage):
                    ContentUnavailableView {
                        Label("Couldn't load card info", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Try Again") {
                            Task { await load() }
                        }
                    }
                }
            }
            .navigationTitle("Card Info")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: cardId) { await load() }
        }
    }

    private func load() async {
        state = .loading
        do {
            state = .loaded(try await statsClient.fetchCardInfo(cardId))
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    @ViewBuilder
    private func content(_ info: CardInfo) -> some View {
        Form {
            Section("Overview") {
                infoRow("Deck", value: info.deckName)
                if let originalDeck = info.originalDeckName, !originalDeck.isEmpty {
                    infoRow("Original Deck", value: originalDeck)
                }
                infoRow("Note Type", value: info.notetype)
                infoRow("Card Type", value: info.cardType)
                if !info.preset.isEmpty {
                    infoRow("Preset", value: info.preset)
                }
                infoRow("Added", value: Self.formatDate(info.addedDate))
                if let first = info.firstReviewDate {
                    infoRow("First Review", value: Self.formatDate(first))
                }
                if let latest = info.latestReviewDate {
                    infoRow("Latest Review", value: Self.formatDate(latest))
                }
            }

            Section("Scheduling") {
                if let due = info.dueDate {
                    infoRow("Due", value: Self.formatDate(due))
                } else if let position = info.duePosition {
                    infoRow("Position", value: "#\(position)")
                }
                infoRow("Interval", value: Self.formatDays(info.intervalDays))
                if info.easePermille > 0 {
                    infoRow("Ease", value: "\(info.easePermille / 10)%")
                }
                infoRow("Reviews", value: "\(info.reviewCount)")
                infoRow("Lapses", value: "\(info.lapseCount)")
                if info.reviewCount > 0 {
                    infoRow("Average Time", value: Self.formatSeconds(info.averageSeconds))
                    infoRow("Total Time", value: Self.formatSeconds(info.totalSeconds))
                }
            }

            if info.fsrsStability != nil || info.fsrsDifficulty != nil || info.fsrsRetrievability != nil {
                Section("FSRS Memory") {
                    if let stability = info.fsrsStability {
                        infoRow("Stability", value: String(format: "%.1f days", stability))
                    }
                    if let difficulty = info.fsrsDifficulty {
                        infoRow("Difficulty", value: String(format: "%.2f / 10", difficulty))
                    }
                    if let retrievability = info.fsrsRetrievability {
                        infoRow("Retrievability", value: String(format: "%.0f%%", retrievability * 100))
                    }
                    if let desired = info.desiredRetention, desired > 0 {
                        infoRow("Desired Retention", value: String(format: "%.0f%%", desired * 100))
                    }
                }
            }

            Section("Review History (\(info.revlog.count))") {
                if info.revlog.isEmpty {
                    Text("No reviews recorded yet.")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    ForEach(info.revlog.reversed()) { entry in
                        revlogRow(entry)
                    }
                }
            }

            Section("Identifiers") {
                infoRow("Card ID", value: "\(info.cardId.rawValue)")
                infoRow("Note ID", value: "\(info.noteId.rawValue)")
            }
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
            Text(label)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(value)
                .amgiFont(.body, .monospacedDigits)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func revlogRow(_ entry: CardRevlogEntry) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            Text(Self.ratingLabel(entry.buttonChosen))
                .amgiFont(.captionBold)
                .foregroundStyle(ratingColor(entry.buttonChosen))
                .frame(width: 48, alignment: .leading)

            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(Self.formatDateTime(entry.timestamp))
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textPrimary)
                Text(entry.reviewKind.label)
                    .amgiFont(.micro)
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: AmgiSpacing.xxs) {
                Text(Self.formatDurationSeconds(entry.intervalSeconds))
                    .amgiFont(.captionBold, .monospacedDigits)
                    .foregroundStyle(palette.textPrimary)
                Text(Self.formatSeconds(entry.takenSeconds))
                    .amgiFont(.micro, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.vertical, AmgiSpacing.xxs)
    }

    private func ratingColor(_ button: Int) -> Color {
        switch button {
        case 1: palette.danger
        case 2: palette.warning
        case 3: palette.positive
        case 4: palette.info
        default: palette.textSecondary
        }
    }

    private static func ratingLabel(_ button: Int) -> String {
        switch button {
        case 1: "Again"
        case 2: "Hard"
        case 3: "Good"
        case 4: "Easy"
        default: "—"
        }
    }

    private static func formatDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private static func formatDateTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    private static func formatDays(_ days: Int) -> String {
        if days == 0 { return "0 days" }
        if days == 1 { return "1 day" }
        return "\(days) days"
    }

    private static func formatDurationSeconds(_ seconds: Int) -> String {
        if seconds <= 0 { return "0s" }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86_400 { return "\(seconds / 3600)h" }
        let days = seconds / 86_400
        return days == 1 ? "1d" : "\(days)d"
    }

    private static func formatSeconds(_ seconds: Double) -> String {
        if seconds < 60 { return String(format: "%.1fs", seconds) }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return "\(mins)m \(secs)s"
    }
}

#if DEBUG
#Preview {
    prepareDependencies {
        $0.statsClient = .previewValue
    }
    return CardInfoSheet(cardId: CardID(123456))
}
#endif
