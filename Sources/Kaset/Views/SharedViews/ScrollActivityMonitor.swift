import AppKit

// MARK: - ScrollActivityMonitor

/// Tracks live scroll activity by scroll view identity.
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
final class ScrollActivityMonitor: NSObject {
    static let shared = ScrollActivityMonitor()

    private var activeScrollViews: [ObjectIdentifier: Date] = [:]
    private let staleInterval: TimeInterval = 3

    private var isScrolling: Bool {
        self.removeStaleScrolls()
        return !self.activeScrollViews.isEmpty
    }

    override private init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(self.liveScrollStarted(_:)), name: NSScrollView.willStartLiveScrollNotification, object: nil)
        center.addObserver(self, selector: #selector(self.liveScrollContinued(_:)), name: NSScrollView.didLiveScrollNotification, object: nil)
        center.addObserver(self, selector: #selector(self.liveScrollEnded(_:)), name: NSScrollView.didEndLiveScrollNotification, object: nil)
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

    @objc private func liveScrollStarted(_ notification: Notification) {
        guard let scrollView = notification.object as? NSScrollView else { return }
        self.activeScrollViews[ObjectIdentifier(scrollView)] = Date()
    }

    @objc private func liveScrollContinued(_ notification: Notification) {
        guard let scrollView = notification.object as? NSScrollView else { return }
        let identifier = ObjectIdentifier(scrollView)
        guard self.activeScrollViews[identifier] != nil else { return }
        self.activeScrollViews[identifier] = Date()
    }

    @objc private func liveScrollEnded(_ notification: Notification) {
        guard let scrollView = notification.object as? NSScrollView else { return }
        self.activeScrollViews.removeValue(forKey: ObjectIdentifier(scrollView))
    }

    private func removeStaleScrolls() {
        let cutoff = Date().addingTimeInterval(-self.staleInterval)
        self.activeScrollViews = self.activeScrollViews.filter { $0.value > cutoff }
    }
}
