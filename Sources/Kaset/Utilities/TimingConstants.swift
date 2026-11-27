import Foundation

/// Named delays shared by more than one call site. Each value carries its unit via `Duration`.
enum TimingConstants {
    /// Debounce before coalesced writes to on-disk persistence files (100 ms).
    static let persistenceSaveDebounce: Duration = .milliseconds(100)

    /// Delay that lets AppKit/SwiftUI windows settle after a window or navigation change (100 ms).
    static let windowSettleDelay: Duration = .milliseconds(100)

    /// Interval between readiness polls, and the WebKit initialization grace period (100 ms).
    static let readinessPollInterval: Duration = .milliseconds(100)

    /// Wait for lagging server-side metadata before refreshing library state (500 ms).
    static let metadataRefreshDelay: Duration = .milliseconds(500)
}
