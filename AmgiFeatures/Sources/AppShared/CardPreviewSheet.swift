//
//  CardPreviewSheet.swift
//  AppShared
//

import AmgiCardWeb
import AnkiClients
public import AnkiKit
import AnkiServices
import Dependencies
import Foundation
public import SwiftUI
import Theme
import WebKit

/// Renders an existing note's cards (Front / Back, with media and template CSS)
/// from Browse or the Note Editor.
public struct CardPreviewSheet: View {
    public let noteId: NoteID?
    public let initialCardId: CardID?

    private enum Side: String, CaseIterable, Identifiable {
        case front = "Front"
        case back = "Back"
        var id: String { rawValue }
    }

    private enum PreviewState {
        case loading
        case empty
        case rendered(RenderedCard)
        case failed(String)
    }

    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.cardRenderingService) private var cardRenderingService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    @State private var cardIDs: [CardID] = []
    @State private var selectedIndex = 0
    @State private var side: Side = .front
    @State private var previewState: PreviewState = .loading

    private var currentCardId: CardID? {
        cardIDs.indices.contains(selectedIndex) ? cardIDs[selectedIndex] : nil
    }

    public init(noteId: NoteID?, initialCardId: CardID? = nil) {
        self.noteId = noteId
        self.initialCardId = initialCardId
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerControls
                Divider()
                contentArea
            }
            .background(palette.background)
            .navigationTitle("Preview")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await loadCards() }
            .task(id: currentCardId) {
                guard let currentCardId else { return }
                await renderCard(currentCardId)
            }
        }
    }

    private var headerControls: some View {
        VStack(spacing: AmgiSpacing.sm) {
            if cardIDs.count > 1 {
                HStack {
                    Button {
                        selectedIndex = max(0, selectedIndex - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Previous card")
                    .disabled(selectedIndex == 0)

                    Spacer()
                    Text("Card \(selectedIndex + 1) of \(cardIDs.count)")
                        .amgiFont(.captionBold, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                    Spacer()

                    Button {
                        selectedIndex = min(cardIDs.count - 1, selectedIndex + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .accessibilityLabel("Next card")
                    .disabled(selectedIndex >= cardIDs.count - 1)
                }
            }

            Picker("Side", selection: $side) {
                ForEach(Side.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
    }

    @ViewBuilder
    private var contentArea: some View {
        switch previewState {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let errorMessage):
            ContentUnavailableView {
                Label("Couldn't render preview", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Try Again") {
                    if let currentCardId {
                        Task { await renderCard(currentCardId) }
                    } else {
                        Task { await loadCards() }
                    }
                }
            }
        case .rendered(let rendered):
            let bodyHTML = CardHTMLRewriter.rewrite(side == .front ? rendered.frontHTML : rendered.backHTML)
            PreviewWebView(
                bodyHTML: bodyHTML,
                cardCSS: rendered.cardCSS,
                isDarkMode: colorScheme == .dark
            )
        case .empty:
            ContentUnavailableView(
                "No Cards",
                systemImage: "rectangle.slash",
                description: Text("This note has no generated cards.")
            )
        }
    }

    private func loadCards() async {
        previewState = .loading
        do {
            if let noteId {
                let cards = try await cardClient.fetchByNote(noteId)
                cardIDs = cards.map(\.id)
            }
            if cardIDs.isEmpty, let initialCardId {
                cardIDs = [initialCardId]
            }
            if let initialCardId, let idx = cardIDs.firstIndex(of: initialCardId) {
                selectedIndex = idx
            }
            if cardIDs.isEmpty {
                previewState = .empty
            }
        } catch {
            guard !Task.isCancelled else { return }
            previewState = .failed(error.localizedDescription)
        }
    }

    private func renderCard(_ cardId: CardID) async {
        previewState = .loading
        let service = cardRenderingService
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try service.renderCard(cardId)
            }.value
            guard !Task.isCancelled else { return }
            previewState = .rendered(result)
        } catch {
            guard !Task.isCancelled else { return }
            previewState = .failed(error.localizedDescription)
        }
    }
}

private struct PreviewWebView: UIViewRepresentable {
    let bodyHTML: String
    let cardCSS: String
    let isDarkMode: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator.schemeHandler, forURLScheme: "amgi-asset")
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let textColor = isDarkMode ? "#f5f5f5" : "#1a1a1a"
        let scheme = isDarkMode ? "dark" : "light"
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
        <meta name="color-scheme" content="\(scheme)">
        <style>
        body {
            margin: 0;
            padding: 20px 16px;
            font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            color: \(textColor);
            background: transparent;
            word-wrap: break-word;
        }
        img { max-width: 100%; height: auto; }
        \(cardCSS)
        </style>
        </head>
        <body class="card \(isDarkMode ? "nightMode night_mode" : "")">
        \(bodyHTML)
        </body>
        </html>
        """
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: URL(string: "amgi-asset://card/"))
        }
    }

    @MainActor
    final class Coordinator {
        let schemeHandler = PreviewAssetSchemeHandler()
        var lastHTML: String?
    }
}

@MainActor
private final class PreviewAssetSchemeHandler: NSObject, WKURLSchemeHandler {
    @Dependency(\.mediaClient) private var mediaClient
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let mediaRoot = mediaClient.folderURL()
        let bundleRoot = Bundle.main.resourceURL
        guard let fileURL = CardAssetPath.resolve(url: url, mediaRoot: mediaRoot, bundleRoot: bundleRoot) else {
            respond(to: urlSchemeTask, url: url, statusCode: 204, mimeType: "text/plain", data: Data())
            return
        }
        let key = ObjectIdentifier(urlSchemeTask)
        let mimeType = CardAssetPath.mimeType(for: fileURL)
        tasks[key] = Task { [weak self] in
            let data = try? await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: fileURL, options: .mappedIfSafe)
            }.value
            guard let self, self.tasks[key] != nil, !Task.isCancelled else { return }
            self.tasks[key] = nil
            if let data {
                self.respond(to: urlSchemeTask, url: url, statusCode: 200, mimeType: mimeType, data: data)
            } else {
                self.respond(to: urlSchemeTask, url: url, statusCode: 404, mimeType: "text/plain", data: Data())
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }

    private func respond(
        to task: any WKURLSchemeTask,
        url: URL,
        statusCode: Int,
        mimeType: String,
        data: Data
    ) {
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mimeType,
                "Content-Length": String(data.count),
                "Cache-Control": "no-cache",
            ]
        ) else {
            task.didFailWithError(URLError(.badServerResponse))
            return
        }
        task.didReceive(response)
        if !data.isEmpty { task.didReceive(data) }
        task.didFinish()
    }
}
