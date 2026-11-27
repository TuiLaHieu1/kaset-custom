import AppKit

// MARK: - ScrollActivityMonitor

/// Tracks whether any scroll view in the app is live-scrolling.
///
/// While content scrolls under a stationary pointer, AppKit fires hover
/// enter/exit for every cell that passes beneath it. Each one flips `@State`
/// and re-renders a card body mid-scroll. Hover handlers consult
/// ``allowsHover(_:)`` so they ignore hover *enter* during a scroll and still
/// clear hover on exit. SwiftUI `ScrollView` on macOS is backed by
/// `NSScrollView`, so the live-scroll notifications cover both SwiftUI and
/// AppKit scroll paths.
///
/// Deliberately not `@Observable`: a scroll start or end must not invalidate
/// any view body.
@MainActor
final class ScrollActivityMonitor {
    static let shared = ScrollActivityMonitor()

    private(set) var isScrolling = false
    private var liveScrollCount = 0

    private init() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ScrollActivityMonitor.shared.liveScrollStarted()
            }
        }
        center.addObserver(
            forName: NSScrollView.didEndLiveScrollNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ScrollActivityMonitor.shared.liveScrollEnded()
            }
        }
    }

    /// Call once at launch so the observers exist before the first scroll.
    static func start() {
        _ = self.shared
    }

    /// Whether a hover change should be applied now. Exits always apply so a
    /// highlight never sticks; enters are dropped while scrolling.
    func allowsHover(_ hovering: Bool) -> Bool {
        !hovering || !self.isScrolling
    }

    private func liveScrollStarted() {
        self.liveScrollCount += 1
        self.isScrolling = true
    }

    private func liveScrollEnded() {
        self.liveScrollCount = max(0, self.liveScrollCount - 1)
        self.isScrolling = self.liveScrollCount > 0
    }
}
