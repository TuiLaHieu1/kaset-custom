import Foundation
import Observation
import os

/// View model for `ArtistDiscographyView` — loads the full album list behind
/// an Albums-shelf "See all" on an artist page.
@MainActor
@Observable
final class ArtistDiscographyViewModel {
    private(set) var loadingState: LoadingState = .idle
    private(set) var albums: [Album] = []

    let destination: ArtistSeeAllDestination
    let client: any YTMusicClientProtocol
    private let logger = DiagnosticsLogger.api
    private var loadTask: Task<Void, Never>?

    init(destination: ArtistSeeAllDestination, client: any YTMusicClientProtocol) {
        self.destination = destination
        self.client = client
    }

    func load() async {
        if let existingTask = self.loadTask {
            await existingTask.value
            return
        }
        guard self.loadingState != .loading else { return }
        self.loadingState = .loading
        self.logger.info("Loading artist discography: \(self.destination.endpoint.browseId)")

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.loadTask = nil }
            do {
                let result = try await self.client.getArtistDiscography(
                    browseId: self.destination.endpoint.browseId,
                    params: self.destination.endpoint.params
                )
                self.albums = result
                self.loadingState = .loaded
                self.logger.info("Loaded \(result.count) discography albums")
            } catch is CancellationError {
                self.logger.debug("Discography load cancelled")
                self.loadingState = .idle
            } catch {
                self.logger.error("Failed to load discography: \(error.localizedDescription)")
                self.loadingState = .error(LoadingError(from: error))
            }
        }
        self.loadTask = task
        await task.value
    }
}
