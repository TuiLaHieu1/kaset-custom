import FoundationModels
import os
import SwiftUI

// MARK: - LyricsPollLease

/// Lyrics views can be on screen at the same time (main window sidebar, Now Playing, mini
/// player) and share the playback WebView's lyrics poll, so only the last one to disappear
/// stops it.
@MainActor
enum LyricsPollLease {
    private static var holders = 0

    static func acquire() {
        self.holders += 1
    }

    static func release() {
        self.holders = max(0, self.holders - 1)
        if self.holders == 0 {
            SingletonPlayerWebView.shared.stopLyricsPoll()
        }
    }
}

// MARK: - LyricsView

/// Right sidebar panel displaying lyrics for the current track.
struct LyricsView: View {
    @Environment(PlayerService.self) private var playerService
    @Environment(SyncedLyricsService.self) private var syncedLyricsService

    let client: any YTMusicClientProtocol
    var showsHeader = true
    var preferredWidth: CGFloat? = 280
    /// Draws the glass panel behind the lyrics; the Now Playing view turns it off.
    var showsPanel = true

    @State private var lastLoadedVideoId: String?
    @State private var isLoadingFallback = false

    // AI explanation state (type-erased storage for macOS 15 compatibility)
    @State private var lyricsSummaryStorage: Any?
    @State private var partialSummaryStorage: Any?
    @State private var isExplaining = false
    @State private var showExplanation = false
    @State private var explanationError: String?

    @available(macOS 26.0, *)
    private var lyricsSummary: LyricsSummary? {
        get { self.lyricsSummaryStorage as? LyricsSummary }
        nonmutating set { self.lyricsSummaryStorage = newValue }
    }

    @available(macOS 26.0, *)
    private var partialSummary: LyricsSummary.PartiallyGenerated? {
        get { self.partialSummaryStorage as? LyricsSummary.PartiallyGenerated }
        nonmutating set { self.partialSummaryStorage = newValue }
    }

    private let logger = DiagnosticsLogger.ai

    /// Namespace for glass effect morphing.
    @Namespace private var lyricsNamespace

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 0) {
                if self.showsHeader {
                    self.headerView

                    Divider()
                        .opacity(0.3)
                }

                // Content
                self.contentView
            }
            .frame(width: self.preferredWidth)
            .compatGlass(interactive: true, in: .rect(cornerRadius: 20, style: .continuous), isEnabled: self.showsPanel)
            .compatGlassID("lyricsPanel", in: self.lyricsNamespace)
        }
        .compatGlassTransition(.materialize)
        .onChange(of: self.playerService.currentTrack?.videoId) { _, newVideoId in
            if let videoId = newVideoId, videoId != self.lastLoadedVideoId {
                // Reset explanation when track changes
                self.lyricsSummaryStorage = nil
                self.partialSummaryStorage = nil
                self.showExplanation = false
                self.explanationError = nil
                Task {
                    await self.loadLyrics(for: videoId)
                }
            }
        }
        .task {
            if let videoId = playerService.currentTrack?.videoId {
                await self.loadLyrics(for: videoId)
            }
        }
        .onChange(of: self.syncedLyricsService.currentLyrics) { _, newLyrics in
            self.updateLyricsPolling(for: newLyrics)
        }
        .onDisappear {
            LyricsPollLease.release()
        }
        .onAppear {
            LyricsPollLease.acquire()
            self.updateLyricsPolling(for: self.syncedLyricsService.currentLyrics)
        }
    }

    private func updateLyricsPolling(for result: LyricResult) {
        if case let .synced(synced) = result {
            SingletonPlayerWebView.shared.startLyricsPoll(lineRanges: synced.bridgeLineRanges)
        } else {
            SingletonPlayerWebView.shared.stopLyricsPoll()
            self.playerService.currentLyricsLineIndex = nil
            self.playerService.currentLyricsDisplayTimeMs = nil
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 8) {
            if self.showsPanel {
                HStack(spacing: 2) {
                    Button {
                        // Already showing lyrics
                    } label: {
                        Text(String(localized: "Lyrics"))
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.quaternary.opacity(0.65), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(AppAnimation.smooth) {
                            self.playerService.showQueue = true
                        }
                    } label: {
                        Text(String(localized: "Up Next"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(2)
                .background(.quaternary.opacity(0.35), in: Capsule())
            } else {
                Text(String(localized: "Lyrics"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            Spacer()

            // Explain button (AI-powered)
            if self.syncedLyricsService.currentLyrics.isAvailable {
                Button {
                    if self.showExplanation {
                        self.showExplanation = false
                    } else if self.lyricsSummaryStorage != nil {
                        self.showExplanation = true
                    } else if #available(macOS 26.0, *) {
                        Task {
                            await self.explainLyrics()
                        }
                    }
                } label: {
                    Group {
                        if self.isExplaining {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.6)
                                .frame(width: 12, height: 12)
                        } else {
                            Image(systemName: self.showExplanation ? "sparkles.rectangle.stack.fill" : "sparkles")
                                .font(.system(size: 13, weight: .medium))
                        }
                    }
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(self.showExplanation ? .purple : .secondary)
                .help(String(localized: "Explain lyrics with AI"))
                .accessibilityLabel(self.showExplanation ? String(localized: "Hide lyrics explanation") : String(localized: "Explain lyrics with AI"))
                .requiresIntelligence()
                .disabled(self.isExplaining)
            }

            if self.showsPanel, self.playerService.showLyrics {
                Button {
                    withAnimation(AppAnimation.smooth) {
                        self.playerService.showLyrics = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Close"))
                .accessibilityLabel(String(localized: "Close"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Content

    @ViewBuilder
    private var contentView: some View {
        if self.playerService.currentTrack == nil {
            self.noTrackPlayingView
        } else if self.syncedLyricsService.isLoading || self.isLoadingFallback {
            self.loadingView
        } else {
            switch self.syncedLyricsService.currentLyrics {
            case let .synced(synced):
                self.syncedLyricsContentView(synced)
            case let .plain(plain):
                self.plainLyricsContentView(plain)
            case .unavailable:
                self.noLyricsView
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.regular)
                .frame(width: 20, height: 20)
            Text("Loading lyrics...", comment: "Lyrics panel loading state")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var aiExplanationContainer: some View {
        if #available(macOS 26.0, *) {
            if self.isExplaining, let partial = self.partialSummary {
                self.streamingExplanationSection(partial)
            } else if self.showExplanation, let summary = self.lyricsSummary {
                self.explanationSection(summary)
            } else if let error = self.explanationError {
                self.errorSection(error)
            }
        } else if let error = self.explanationError {
            self.errorSection(error)
        }
    }

    private func syncedLyricsContentView(_ synced: SyncedLyrics) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // AI Explanation section (streaming or complete)
            if self.isExplaining || self.showExplanation || self.explanationError != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        self.aiExplanationContainer
                    }
                }
                .frame(maxHeight: 200)
                Divider().opacity(0.3)
            }

            SyncedLyricsDisplayView(
                lyrics: synced,
                currentLineIndex: self.playerService.currentLyricsLineIndex,
                displayTimeMs: self.playerService.currentLyricsDisplayTimeMs,
                style: self.showsPanel ? .sidebar : .fullScreen,
                onSeek: { timeMs in
                    Task { await self.playerService.seek(to: Double(timeMs) / 1000.0) }
                }
            )
            .background(Color.clear)
        }
    }

    private func plainLyricsContentView(_ lyrics: Lyrics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // AI Explanation section (streaming or complete)
                if self.isExplaining || self.showExplanation || self.explanationError != nil {
                    self.aiExplanationContainer
                    Divider()
                        .padding(.vertical, 12)
                }

                // Lyrics text. Without the panel (Now Playing / FullScreen), use large, bold, leading typography matching Apple TV.
                Text(lyrics.text)
                    .font(.system(size: self.showsPanel ? 15 : 28, weight: self.showsPanel ? .medium : .bold))
                    .lineSpacing(self.showsPanel ? 8 : 16)
                    .foregroundStyle(self.showsPanel ? Color.primary : Color.white.opacity(0.85))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, self.showsPanel ? 16 : 32)
                    .padding(.vertical, self.showsPanel ? 20 : 40)

                // Source attribution
                if let source = lyrics.source {
                    Divider()
                        .padding(.horizontal, self.showsPanel ? 16 : 32)

                    Text(source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, self.showsPanel ? 16 : 32)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    @available(macOS 26.0, *)
    private func explanationSection(_ summary: LyricsSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Mood
            HStack(spacing: 8) {
                Image(systemName: "heart.circle.fill")
                    .foregroundStyle(.pink)
                Text(summary.mood.capitalized)
                    .font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            // Themes
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(summary.themes, id: \.self) { theme in
                        Text(theme)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.purple.opacity(0.2))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16)
            }

            // Explanation
            Text(summary.explanation)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        .background(.purple.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// Shows partial content as it streams in from the AI.
    @available(macOS 26.0, *)
    private func streamingExplanationSection(_ partial: LyricsSummary.PartiallyGenerated) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Mood (shows when available)
            HStack(spacing: 8) {
                Image(systemName: "heart.circle.fill")
                    .foregroundStyle(.pink)
                if let mood = partial.mood {
                    Text(mood.capitalized)
                        .font(.subheadline.weight(.medium))
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.6)
                        .frame(width: 10, height: 10)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            // Themes (shows as they arrive)
            if let themes = partial.themes, !themes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(themes, id: \.self) { theme in
                            Text(theme)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.purple.opacity(0.2))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            // Explanation (shows progressively)
            if let explanation = partial.explanation {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.6)
                        .frame(width: 10, height: 10)
                    Text(String(localized: "Analyzing..."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .background(.purple.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// Shows error state for failed AI explanation.
    private func errorSection(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            if #available(macOS 26.0, *) {
                Button(String(localized: "Retry")) {
                    self.explanationError = nil
                    Task {
                        await self.explainLyrics()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(.orange.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var noLyricsView: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)

            Text(String(localized: "No Lyrics Available"))
                .font(.headline)
                .foregroundStyle(.secondary)

            Text("There aren't any lyrics available for this song.", comment: "Lyrics unavailable message")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noTrackPlayingView: some View {
        VStack(spacing: 12) {
            Image(systemName: "play.circle")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)

            Text(String(localized: "No Song Playing"))
                .font(.headline)
                .foregroundStyle(.secondary)

            Text("Play a song to view its lyrics here.", comment: "No song playing lyrics message")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Data Loading

    @MainActor
    private func loadLyrics(for videoId: String) async {
        self.lastLoadedVideoId = videoId
        self.isLoadingFallback = false

        guard let track = playerService.currentTrack else { return }

        // Don't search if it's not the current track anymore
        guard track.videoId == videoId else { return }

        let info = LyricsSearchInfo(
            title: track.title,
            artist: track.artistsDisplay,
            album: track.album?.title,
            duration: track.duration,
            videoId: track.videoId
        )

        if SettingsManager.shared.syncedLyricsEnabled {
            await self.syncedLyricsService.fetchLyrics(for: info)
        } else {
            self.syncedLyricsService.currentLyrics = .unavailable
            self.syncedLyricsService.activeProvider = nil
        }

        guard self.lastLoadedVideoId == videoId else { return }
        guard self.playerService.currentTrack?.videoId == videoId else { return }

        // As a fallback to provide plain lyrics
        if case .unavailable = self.syncedLyricsService.currentLyrics {
            self.isLoadingFallback = true
            defer {
                if self.lastLoadedVideoId == videoId {
                    self.isLoadingFallback = false
                }
            }

            do {
                let fetchedLyrics = try await client.getLyrics(videoId: videoId)
                if self.lastLoadedVideoId == videoId,
                   self.playerService.currentTrack?.videoId == videoId
                {
                    self.syncedLyricsService.fallbackToPlainLyrics(fetchedLyrics, videoId: videoId)
                }
            } catch {
                DiagnosticsLogger.api.error("Failed to load plain lyrics fallback: \(error.localizedDescription)")
            }
        }
    }

    @available(macOS 26.0, *)
    private func explainLyrics() async {
        guard self.syncedLyricsService.currentLyrics.isAvailable,
              let track = playerService.currentTrack
        else { return }

        self.isExplaining = true
        self.explanationError = nil
        self.partialSummary = nil
        self.logger.info("Explaining lyrics for: \(track.title)")

        let promptVersion = FoundationModelsPromptVersion.current
        let instructions = FoundationModelsPromptLibrary.lyricsExplanationInstructions(
            version: promptVersion
        )
        self.logger.debug("Using Foundation Models lyrics prompt version \(promptVersion.logDescription)")

        guard let session = FoundationModelsService.shared.createAnalysisSession(instructions: instructions) else {
            self.logger.warning("Apple Intelligence not available for lyrics explanation")
            self.explanationError = "Apple Intelligence is not available"
            self.isExplaining = false
            return
        }

        var textToExplain: String
        switch self.syncedLyricsService.currentLyrics {
        case let .synced(synced):
            textToExplain = synced.lines.map(\.text).joined(separator: "\n")
        case let .plain(plain):
            textToExplain = plain.text
        case .unavailable:
            return
        }

        textToExplain = await FoundationModelsService.shared.fittedPromptContent(
            context: "lyrics explanation",
            instructions: instructions,
            content: textToExplain,
            generationSchema: LyricsSummary.generationSchema
        ) { fittedLyrics in
            FoundationModelsPromptLibrary.lyricsExplanationPrompt(
                trackTitle: track.title,
                artistsDisplay: track.artistsDisplay,
                lyrics: fittedLyrics,
                version: promptVersion
            )
        }

        let prompt = FoundationModelsPromptLibrary.lyricsExplanationPrompt(
            trackTitle: track.title,
            artistsDisplay: track.artistsDisplay,
            lyrics: textToExplain,
            version: promptVersion
        )

        do {
            // Use streaming for progressive UI updates
            let stream = session.streamResponse(
                to: prompt,
                generating: LyricsSummary.self
            )

            for try await snapshot in stream {
                // Extract partial content from snapshot for streaming UI updates
                self.partialSummary = snapshot.content
            }

            // Stream complete - convert final partial to complete summary
            if let final = self.partialSummary,
               let mood = final.mood,
               let themes = final.themes,
               let explanation = final.explanation
            {
                self.lyricsSummary = LyricsSummary(
                    themes: themes,
                    mood: mood,
                    explanation: explanation
                )
                self.showExplanation = true
                self.logger.info("Generated lyrics explanation: mood=\(mood), themes=\(themes.joined(separator: ", "))")
            }
        } catch {
            if let message = AIErrorHandler.handleAndMessage(error, context: "lyrics explanation") {
                self.explanationError = message
            }
        }

        self.partialSummary = nil
        self.isExplaining = false
    }
}
