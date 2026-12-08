//
//  CustomStudySheet.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI
import Theme

/// Mobile equivalent of Anki Desktop's "Custom Study" dialog, exposing all
/// six built-in study presets for a regular deck.
struct CustomStudySheet: View {
    let deckId: DeckID
    let deckName: String
    let onCompleted: (_ customStudyDeck: DeckInfo?) -> Void

    enum Preset: Int, CaseIterable, Identifiable {
        case increaseNew
        case increaseReview
        case reviewForgotten
        case reviewAhead
        case previewNew
        case cramByTagOrState

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .increaseNew: "Increase today's new card limit"
            case .increaseReview: "Increase today's review card limit"
            case .reviewForgotten: "Review forgotten cards"
            case .reviewAhead: "Review ahead"
            case .previewNew: "Preview new cards"
            case .cramByTagOrState: "Study by card state or tag"
            }
        }

        var subtitle: String {
            switch self {
            case .increaseNew: "Add extra new cards to today's quota."
            case .increaseReview: "Add extra review cards to today's quota."
            case .reviewForgotten: "Re-study cards rated Again in the last N days."
            case .reviewAhead: "Study cards due in the next N days."
            case .previewNew: "Preview cards added in the last N days."
            case .cramByTagOrState: "Create a custom session filtered by state and tags."
            }
        }
    }

    private enum LoadState {
        case loading
        case loaded(CustomStudyDefaults)
        case failed(String)
    }

    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var preset: Preset = .reviewAhead
    @State private var loadState: LoadState = .loading
    @State private var errorMessage: String?
    @State private var isSubmitting = false

    @State private var newDeltaText = "20"
    @State private var reviewDeltaText = "50"
    @State private var daysText = "1"
    @State private var cramKind: CustomStudyCramKind = .due
    @State private var cramLimitText = "100"
    @State private var includeTags: Set<String> = []
    @State private var excludeTags: Set<String> = []
    @State private var tagSearch = ""

    private var loadedDefaults: CustomStudyDefaults? {
        if case .loaded(let d) = loadState { return d }
        return nil
    }

    var body: some View {
        NavigationStack {
            Group {
                switch loadState {
                case .loading:
                    ProgressView()
                case .loaded(let defaults):
                    form(defaults)
                case .failed(let loadError):
                    ContentUnavailableView {
                        Label("Couldn't load custom study", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Try Again") {
                            Task { await loadDefaults(force: true) }
                        }
                    }
                }
            }
            .navigationTitle("Custom Study")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Button("Start") {
                            Task { await submit() }
                        }
                        .disabled(!canSubmit || loadedDefaults == nil)
                    }
                }
            }
            .alert(
                "Couldn't start custom study",
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
            .task { await loadDefaults() }
        }
    }

    @ViewBuilder
    private func form(_ defaults: CustomStudyDefaults) -> some View {
        Form {
            Section {
                ForEach(Preset.allCases) { item in
                    Button {
                        withAnimation(AmgiMotion.quick) {
                            preset = item
                        }
                    } label: {
                        HStack(alignment: .top, spacing: AmgiSpacing.md) {
                            Image(systemName: preset == item ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(preset == item ? palette.accent : palette.textSecondary)
                            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                                Text(item.title)
                                    .amgiFont(.body)
                                    .foregroundStyle(palette.textPrimary)
                                Text(item.subtitle)
                                    .amgiFont(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        .padding(.vertical, AmgiSpacing.xxs)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Preset")
            }

            Section("Options") {
                optionsContent(defaults)
            }

            if preset == .cramByTagOrState && !defaults.tags.isEmpty {
                tagFilterSections(defaults.tags)
            }
        }
    }

    @ViewBuilder
    private func optionsContent(_ defaults: CustomStudyDefaults) -> some View {
        switch preset {
        case .increaseNew:
            numberRow("Increase new limit by", text: $newDeltaText, unit: "cards")
            if defaults.availableNew > 0 {
                Text("\(defaults.availableNew) new cards available in this deck.")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        case .increaseReview:
            numberRow("Increase review limit by", text: $reviewDeltaText, unit: "cards")
            if defaults.availableReview > 0 {
                Text("\(defaults.availableReview) review cards available in this deck.")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        case .reviewForgotten:
            numberRow("Forgotten in the last", text: $daysText, unit: "days")
        case .reviewAhead:
            numberRow("Review ahead by", text: $daysText, unit: "days")
        case .previewNew:
            numberRow("Added in the last", text: $daysText, unit: "days")
        case .cramByTagOrState:
            Picker("Cards", selection: $cramKind) {
                ForEach(CustomStudyCramKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            numberRow("Select up to", text: $cramLimitText, unit: "cards")
        }
    }

    @ViewBuilder
    private func tagFilterSections(_ tags: [CustomStudyTagDefault]) -> some View {
        let query = tagSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = tags.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }

        Section("Filter by tag") {
            TextField("Search tags", text: $tagSearch)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

            ForEach(filtered) { tag in
                HStack(spacing: AmgiSpacing.sm) {
                    Text(tag.name)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    tagModeButton(
                        title: "Include",
                        isActive: includeTags.contains(tag.name),
                        activeColor: palette.positive
                    ) {
                        toggleInclude(tag.name)
                    }
                    tagModeButton(
                        title: "Exclude",
                        isActive: excludeTags.contains(tag.name),
                        activeColor: palette.danger
                    ) {
                        toggleExclude(tag.name)
                    }
                }
            }
        }
    }

    private func tagModeButton(
        title: String,
        isActive: Bool,
        activeColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .amgiFont(.micro)
                .padding(.horizontal, AmgiSpacing.sm)
                .padding(.vertical, AmgiSpacing.xs)
                .background(isActive ? activeColor.opacity(0.18) : palette.surface)
                .foregroundStyle(isActive ? activeColor : palette.textSecondary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func numberRow(_ label: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(label)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer()
            TextField("1", text: text)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Text(unit)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func toggleInclude(_ tag: String) {
        if includeTags.contains(tag) {
            includeTags.remove(tag)
        } else {
            includeTags.insert(tag)
            excludeTags.remove(tag)
        }
    }

    private func toggleExclude(_ tag: String) {
        if excludeTags.contains(tag) {
            excludeTags.remove(tag)
        } else {
            excludeTags.insert(tag)
            includeTags.remove(tag)
        }
    }

    private var canSubmit: Bool {
        switch preset {
        case .increaseNew: parsePositiveInt(newDeltaText) != nil
        case .increaseReview: parsePositiveInt(reviewDeltaText) != nil
        case .reviewForgotten, .reviewAhead, .previewNew: parsePositiveInt(daysText) != nil
        case .cramByTagOrState: parsePositiveInt(cramLimitText) != nil
        }
    }

    private func parsePositiveInt(_ text: String) -> Int? {
        guard let v = Int(text.trimmingCharacters(in: .whitespaces)),
              (1...9999).contains(v)
        else { return nil }
        return v
    }

    private func loadDefaults(force: Bool = false) async {
        if !force, case .loaded = loadState { return }
        loadState = .loading
        do {
            let loaded = try await deckClient.customStudyDefaults(deckId)
            loadState = .loaded(loaded)
            if loaded.extendNew > 0 { newDeltaText = String(loaded.extendNew) }
            if loaded.extendReview > 0 { reviewDeltaText = String(loaded.extendReview) }
            includeTags = Set(loaded.tags.filter(\.include).map(\.name))
            excludeTags = Set(loaded.tags.filter(\.exclude).map(\.name))
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    private func submit() async {
        guard let action = buildAction() else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await deckClient.customStudy(deckId, action)
            store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
            var sessionDeck: DeckInfo?
            if createsFilteredSessionDeck {
                let allDecks = (try? await deckClient.fetchAll()) ?? []
                sessionDeck = allDecks.first { $0.isFiltered && $0.name == "Custom Study Session" }
            }
            onCompleted(sessionDeck)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var createsFilteredSessionDeck: Bool {
        switch preset {
        case .increaseNew, .increaseReview: false
        case .reviewForgotten, .reviewAhead, .previewNew, .cramByTagOrState: true
        }
    }

    private func buildAction() -> CustomStudyAction? {
        switch preset {
        case .increaseNew:
            guard let v = parsePositiveInt(newDeltaText) else { return nil }
            return .increaseNew(Int32(clamping: v))
        case .increaseReview:
            guard let v = parsePositiveInt(reviewDeltaText) else { return nil }
            return .increaseReview(Int32(clamping: v))
        case .reviewForgotten:
            guard let v = parsePositiveInt(daysText) else { return nil }
            return .reviewForgotten(days: UInt32(clamping: v))
        case .reviewAhead:
            guard let v = parsePositiveInt(daysText) else { return nil }
            return .reviewAhead(days: UInt32(clamping: v))
        case .previewNew:
            guard let v = parsePositiveInt(daysText) else { return nil }
            return .previewNew(days: UInt32(clamping: v))
        case .cramByTagOrState:
            guard let limit = parsePositiveInt(cramLimitText) else { return nil }
            return .cram(
                kind: cramKind,
                limit: UInt32(clamping: limit),
                includeTags: includeTags.sorted(),
                excludeTags: excludeTags.sorted()
            )
        }
    }
}

#if DEBUG
#Preview {
    prepareDependencies {
        $0.deckClient = .previewValue
    }
    return CustomStudySheet(deckId: DeckID(1), deckName: "Korean") { _ in }
}
#endif
