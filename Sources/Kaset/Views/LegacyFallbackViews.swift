import SwiftUI

// Unified compatibility forwarding wrappers for macOS 15.4+ and legacy UI tests.
//
// `PlaylistDetailView` and `LyricsView` now compile and run directly on macOS 15.4+
// with adaptive `CompatGlass` materials while isolating `@available(macOS 26.0, *)`
// Apple Intelligence state internally. These thin wrappers preserve existing test
// and call-site signatures without duplicating view logic.

// MARK: - SimplePlaylistDetailView

/// Compatibility wrapper forwarding to the unified `PlaylistDetailView`.
struct SimplePlaylistDetailView: View {
    let playlist: Playlist
    @State var viewModel: PlaylistDetailViewModel

    init(playlist: Playlist, viewModel: PlaylistDetailViewModel) {
        self.playlist = playlist
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PlaylistDetailView(playlist: self.playlist, viewModel: self.viewModel)
    }
}

// MARK: - SimpleLyricsView

/// Compatibility wrapper forwarding to the unified `LyricsView`.
struct SimpleLyricsView: View {
    let client: any YTMusicClientProtocol
    var showsHeader = true
    var preferredWidth: CGFloat? = 280
    var showsPanel = true

    var body: some View {
        LyricsView(
            client: self.client,
            showsHeader: self.showsHeader,
            preferredWidth: self.preferredWidth,
            showsPanel: self.showsPanel
        )
        .accessibilityIdentifier(AccessibilityID.Lyrics.fallbackPanel)
    }
}
