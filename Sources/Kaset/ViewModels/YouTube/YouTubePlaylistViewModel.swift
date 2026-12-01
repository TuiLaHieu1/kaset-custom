import Foundation
import Observation

/// View model for a YouTube playlist page.
@MainActor
@Observable
final class YouTubePlaylistViewModel {
    /// Current loading state.
    private(set) var loadingState: LoadingState = .idle

    /// Loaded playlist detail.
    private(set) var detail: YouTubePlaylistDetail?

    let playlistId: String
    /// Invalidates stale in-flight loads when a newer one starts
    /// (SwiftUI restarts .task during launch/layout churn; latest wins).
    private var loadGeneration = 0

    let client: any YouTubeClientProtocol
    private let logger = DiagnosticsLogger.api
    private var loadTask: Task<Void, Never>?

    init(playlistId: String, client: any YouTubeClientProtocol) {
        self.playlistId = playlistId
        self.client = client
    }

    func load() async {
        if case .loaded = self.loadingState { return }
        if let existingTask = self.loadTask {
            await existingTask.value
            return
        }

        self.loadGeneration += 1
        let generation = self.loadGeneration
        self.loadingState = .loading

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if generation == self.loadGeneration {
                    self.loadTask = nil
                }
            }
            do {
                let detail = try await self.client.getPlaylist(playlistId: self.playlistId)
                guard generation == self.loadGeneration else { return }
                self.detail = detail
                self.loadingState = .loaded
            } catch is CancellationError {
                guard generation == self.loadGeneration else { return }
                self.loadingState = .idle
            } catch {
                guard generation == self.loadGeneration else { return }
                self.logger.error("Failed to load YouTube playlist: \(error.localizedDescription)")
                self.loadingState = .error(LoadingError(from: error))
            }
        }
        self.loadTask = task
        await task.value
    }
}
