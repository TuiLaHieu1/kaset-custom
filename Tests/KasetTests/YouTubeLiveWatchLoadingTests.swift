import Foundation
import Testing
import WebKit
@testable import Kaset

/// Live watch pages keep streaming without reaching `didFinish`, so loading
/// must finish from the observer's ready update and a loading timeout must not
/// orphan a validated live document.
@Suite("YouTube live watch loading", .serialized, .tags(.service))
@MainActor
struct YouTubeLiveWatchLoadingTests {
    private static let videoID = "jfKfPfyJRdk"

    @Test("Ready live media for the current video finishes loading")
    func readyLiveMediaFinishesLoading() {
        let controller = MockYouTubeWatchPlaybackController()
        let sut = YouTubePlayerService(playbackController: controller)
        sut.play(video: MockYouTubeClient.makeVideo(videoId: Self.videoID, isLive: true))
        #expect(sut.isPlaybackLoading)

        // Live media reports a non-finite duration as 0; the bridge may also
        // omit the live flag, so feed liveness must be kept.
        sut.updatePlaybackState(.init(
            isPlaying: true,
            progress: 60,
            duration: 0,
            hasReadyMedia: true,
            videoId: Self.videoID,
            boundVideoId: Self.videoID,
            isLive: false
        ))

        #expect(!sut.isPlaybackLoading)
        #expect(sut.currentMediaIsLive)
        #expect(sut.currentVideo?.isLive == true)
        #expect(controller.reloadedVideoIds.isEmpty)
    }

    @Test("Observer script is installed at document start")
    func observerInstalledAtDocumentStart() throws {
        let contentController = WKUserContentController()
        YouTubeWatchWebView.shared.installUserScripts(
            on: contentController,
            targetVolume: 1,
            documentGeneration: 1,
            videoId: Self.videoID
        )
        let observer = try #require(contentController.userScripts.first {
            $0.source == YouTubeWatchWebView.observerScript
        })
        #expect(observer.injectionTime == .atDocumentStart)
        // The script defers its attach until the DOM exists.
        let script = YouTubeWatchWebView.observerScript
        #expect(script.contains("document.readyState === 'loading'"))
        #expect(script.contains("DOMContentLoaded"))
        #expect(script.contains("MutationObserver"))
    }

    @Test("Only committed navigations that were not validated are torn down")
    func cancelsOnlyUnvalidatedCommittedNavigations() {
        let current: UInt64 = 3
        var navigation = WebPlaybackTrackedNavigation(generation: current)
        #expect(!WebPlaybackDocumentGeneration.cancelsCommittedNavigation(navigation, currentGeneration: current))

        navigation.didCommit = true
        #expect(WebPlaybackDocumentGeneration.cancelsCommittedNavigation(navigation, currentGeneration: current))

        navigation.didActivatePlaybackOrigin = true
        #expect(!WebPlaybackDocumentGeneration.cancelsCommittedNavigation(navigation, currentGeneration: current))

        var older = WebPlaybackTrackedNavigation(generation: current - 1)
        older.didCommit = true
        #expect(!WebPlaybackDocumentGeneration.cancelsCommittedNavigation(older, currentGeneration: current))
    }

    @Test("Loading timeout stops a validated committed document instead of cancelling it")
    func timeoutStopsValidatedDocument() {
        var validated = WebPlaybackTrackedNavigation(generation: 1)
        validated.didCommit = true
        validated.didActivatePlaybackOrigin = true

        #expect(WebPlaybackDocumentGeneration.pendingLoadCancellationOutcome(
            didCancelDocumentNavigation: false,
            navigations: [validated],
            currentGeneration: 1,
            stopsValidatedDocument: true
        ) == .stoppedValidatedDocument)

        // A validated document from an older generation is not current.
        #expect(WebPlaybackDocumentGeneration.pendingLoadCancellationOutcome(
            didCancelDocumentNavigation: false,
            navigations: [validated],
            currentGeneration: 2,
            stopsValidatedDocument: true
        ) == .nothingToCancel)

        // Any torn-down navigation reports a cancellation.
        #expect(WebPlaybackDocumentGeneration.pendingLoadCancellationOutcome(
            didCancelDocumentNavigation: true,
            navigations: [validated],
            currentGeneration: 1,
            stopsValidatedDocument: true
        ) == .cancelled)
    }

    @Test("Pause leaves a validated document alone; nothing tracked means nothing to cancel")
    func pauseKeepsValidatedDocument() {
        var validated = WebPlaybackTrackedNavigation(generation: 1)
        validated.didCommit = true
        validated.didActivatePlaybackOrigin = true

        #expect(WebPlaybackDocumentGeneration.pendingLoadCancellationOutcome(
            didCancelDocumentNavigation: false,
            navigations: [validated],
            currentGeneration: 1,
            stopsValidatedDocument: false
        ) == .nothingToCancel)
        #expect(WebPlaybackDocumentGeneration.pendingLoadCancellationOutcome(
            didCancelDocumentNavigation: false,
            navigations: [WebPlaybackTrackedNavigation](),
            currentGeneration: 1,
            stopsValidatedDocument: true
        ) == .nothingToCancel)
    }

    @Test("The load after a timeout-stopped document uses a real navigation")
    func loadAfterStoppedDocumentSkipsLocationReplacement() throws {
        let liveURL = try #require(YouTubeWatchWebView.watchURL(videoId: Self.videoID, documentGeneration: 1))
        #expect(!WebPlaybackDocumentGeneration.usesInPageLocationReplacement(
            currentURL: liveURL,
            host: YouTubeClient.host,
            hasTimeoutStoppedDocument: true
        ))
        #expect(WebPlaybackDocumentGeneration.usesInPageLocationReplacement(
            currentURL: liveURL,
            host: YouTubeClient.host,
            hasTimeoutStoppedDocument: false
        ))
    }
}
