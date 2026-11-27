import AppKit
import Testing
import WebKit
@testable import Kaset

// MARK: - YouTubeWatchSurfaceOwnershipTests

@MainActor
struct YouTubeWatchSurfaceOwnershipTests {
    @Test("A dismissed fullscreen host cannot claim a floating surface", arguments: [false, true])
    func fullscreenHostCannotClaimFloatingSurface(showFullScreenVideo: Bool) {
        #expect(!YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: true,
            location: .floating,
            showFullScreenVideo: showFullScreenVideo
        ))
    }

    @Test("Fullscreen and inline hosts only claim their active inline presentation")
    func inlinePresentationOwnership() {
        #expect(YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: true, location: .inline, showFullScreenVideo: true
        ))
        #expect(!YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: true, location: .inline, showFullScreenVideo: false
        ))
        #expect(YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: false, location: .inline, showFullScreenVideo: false
        ))
        #expect(!YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: false, location: .inline, showFullScreenVideo: true
        ))
    }

    @Test(
        "A closing floating window cannot reclaim a surface docked inline",
        arguments: [YouTubePlayerService.SurfaceLocation.inline, .none],
        [false, true]
    )
    func floatingHostRejectsNonFloatingLocation(
        location: YouTubePlayerService.SurfaceLocation,
        showFullScreenVideo: Bool
    ) {
        #expect(!YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: false,
            isFloatingWindow: true,
            location: location,
            showFullScreenVideo: showFullScreenVideo
        ))
    }

    @Test("The floating window host claims while popped out", arguments: [false, true])
    func floatingHostClaimsFloatingLocation(showFullScreenVideo: Bool) {
        #expect(YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: false,
            isFloatingWindow: true,
            location: .floating,
            showFullScreenVideo: showFullScreenVideo
        ))
    }

    @Test("A late outgoing Shorts host cannot reclaim the selected surface")
    func lateOutgoingShortsHostCannotReclaimSelectedSurface() {
        let surface = NSView()
        let firstContainer = NSView()
        let secondContainer = NSView()

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: "short-a"
        ))
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: secondContainer,
            expectedVideoId: "short-b",
            currentVideoId: "short-b"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: "short-b"
        ))
        #expect(!YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: firstContainer,
            expectedVideoId: "short-a",
            currentVideoId: nil
        ))

        #expect(surface.superview === secondContainer)
        #expect(!firstContainer.subviews.contains { $0 === surface })
    }

    @Test("Unscoped watch and floating hosts retain existing handoff behavior")
    func unscopedHostsCanClaimSurface() {
        let surface = NSView()
        let watchContainer = NSView()
        let floatingContainer = NSView()

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: watchContainer,
            expectedVideoId: nil,
            currentVideoId: nil
        ))
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface,
            in: floatingContainer,
            expectedVideoId: nil,
            currentVideoId: "current-video"
        ))
        #expect(surface.superview === floatingContainer)
    }

    @Test("A scoped attach with no selected video leaves the WebView unattached")
    func unselectedAttachDoesNotClaimContainer() {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        let instance = YouTubeWatchWebView.makeTestInstance(webView: webView)
        let staleContainer = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))

        instance.ensureInHierarchy(container: staleContainer, expectedVideoId: "video-a", selectedVideoId: nil)

        #expect(webView.superview !== staleContainer)
    }

    @Test(
        "Reparenting sizes the surface to the new container bounds",
        arguments: [
            NSSize(width: 320, height: 180),
            NSSize(width: 480, height: 270),
            NSSize(width: 1920, height: 1080),
        ]
    )
    func claimSizesSurfaceToNewContainer(size: NSSize) {
        let surface = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        let oldContainer = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        oldContainer.addSubview(surface)
        let newContainer = NSView(frame: NSRect(origin: .zero, size: size))

        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface, in: newContainer, expectedVideoId: "video-a", currentVideoId: "video-a"
        ))
        #expect(surface.superview === newContainer)
        #expect(surface.frame == newContainer.bounds.insetBy(dx: -1.5, dy: -1.5))
    }

    @Test("Claim into the current container leaves the surface in place")
    func claimAlreadyAttachedIsNoOp() {
        let surface = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        container.addSubview(surface)
        #expect(YouTubeWatchSurfaceAttachment.claim(
            surface: surface, in: container, expectedVideoId: "v", currentVideoId: "v"
        ))
        #expect(surface.superview === container)
        #expect(container.subviews.count == 1)
    }
}
