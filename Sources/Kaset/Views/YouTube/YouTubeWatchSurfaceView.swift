import SwiftUI
import WebKit

// MARK: - YouTubeWatchSurfaceView

/// Hosts the extracted YouTube video surface (the watch WebView) inside a
/// native view. Used by both the inline WatchView and the floating window;
/// whichever is on screen reparents the singleton WebView into itself.
struct YouTubeWatchSurfaceView: NSViewRepresentable {
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    /// When present, this host may claim the singleton WebView only while that
    /// video is still selected. Shorts pages overlap briefly during paging, so
    /// an outgoing page can otherwise update late and steal the WebView back
    /// from the newly active page.
    let expectedVideoId: String?
    let isFullScreen: Bool
    /// The floating video window's host. It claims only while the surface is
    /// popped out, so a closing window cannot take the surface back from the
    /// inline watch view that a new `play` just docked it into.
    let isFloatingWindow: Bool

    init(expectedVideoId: String? = nil, isFullScreen: Bool = false, isFloatingWindow: Bool = false) {
        self.expectedVideoId = expectedVideoId
        self.isFullScreen = isFullScreen
        self.isFloatingWindow = isFloatingWindow
    }

    func makeNSView(context _: Context) -> YouTubeWatchContainerView {
        let container = YouTubeWatchContainerView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        return container
    }

    func updateNSView(_ nsView: YouTubeWatchContainerView, context _: Context) {
        // Observe full-screen toggle and surface placement so SwiftUI calls update on transitions.
        _ = self.youtubePlayer.showFullScreenVideo
        _ = self.youtubePlayer.surfaceLocation

        // Enforce strict single-owner claiming: the full-screen container only claims when
        // showFullScreenVideo is true, and the inline container only claims when it is false.
        // This prevents the dismissed full-screen view from stealing the WebView during fade-out.
        guard YouTubeWatchSurfaceAttachment.acceptsPresentation(
            isFullScreen: self.isFullScreen,
            isFloatingWindow: self.isFloatingWindow,
            location: self.youtubePlayer.surfaceLocation,
            showFullScreenVideo: self.youtubePlayer.showFullScreenVideo
        ) else { return }

        YouTubeWatchWebView.shared.ensureInHierarchy(
            container: nsView,
            expectedVideoId: self.expectedVideoId,
            selectedVideoId: self.youtubePlayer.currentVideo?.videoId
        )
    }
}

// MARK: - YouTubeWatchSurfaceAttachment

@MainActor
enum YouTubeWatchSurfaceAttachment {
    static func acceptsPresentation(
        isFullScreen: Bool,
        isFloatingWindow: Bool = false,
        location: YouTubePlayerService.SurfaceLocation,
        showFullScreenVideo: Bool
    ) -> Bool {
        if isFloatingWindow {
            return location == .floating
        }
        if isFullScreen {
            return location == .inline && showFullScreenVideo
        }
        return location != .inline || !showFullScreenVideo
    }

    @discardableResult
    static func claim(
        surface: NSView,
        in container: NSView,
        expectedVideoId: String?,
        currentVideoId: String?
    ) -> Bool {
        if let expectedVideoId, expectedVideoId != currentVideoId {
            return false
        }
        guard surface.superview !== container else { return true }
        surface.removeFromSuperview()
        container.addSubview(surface)
        if container.bounds.width >= 3, container.bounds.height >= 3 {
            surface.frame = container.bounds.insetBy(dx: -1.5, dy: -1.5)
        }
        container.needsLayout = true
        return true
    }
}

// MARK: - YouTubeWatchContainerView

/// Custom NSView that keeps the WebView sized with the container.
final class YouTubeWatchContainerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.postsFrameChangedNotifications = true
        self.wantsLayer = true
        self.layer?.masksToBounds = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if self.window != nil, self.bounds.width >= 3, self.bounds.height >= 3 {
            self.needsLayout = true
            self.layoutSubtreeIfNeeded()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width >= 3, newSize.height >= 3 {
            for subview in self.subviews where subview is WKWebView {
                subview.frame = self.bounds.insetBy(dx: -1.5, dy: -1.5)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        // Overscan the WebView slightly: fractional-point rounding between
        // SwiftUI's aspect-fitted frame and the page's 100vw video leaves
        // hairline black slivers at the edges otherwise. The container's
        // layer clips the overflow.
        guard self.bounds.width >= 3, self.bounds.height >= 3 else { return }
        for subview in self.subviews where subview is WKWebView {
            subview.frame = self.bounds.insetBy(dx: -1.5, dy: -1.5)
        }
    }
}
