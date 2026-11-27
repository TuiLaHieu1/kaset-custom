import Foundation

// MARK: - LRCLibModel

struct LRCLibModel: Decodable {
    let id: Int
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let duration: TimeInterval?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?
}

// MARK: - LRCLibProvider

final class LRCLibProvider: LyricsProvider {
    let name = "LRCLib"
    /// LRCLIB search endpoint.
    private static let searchEndpoint = "https://lrclib.net/api/search"
    /// Timeout for a LRCLIB search request (seconds).
    private static let requestTimeoutSeconds: TimeInterval = 60

    private let logger = DiagnosticsLogger.network

    func search(info: LyricsSearchInfo) async -> LyricResult {
        guard var components = URLComponents(string: Self.searchEndpoint) else { return .unavailable }

        let items = [
            URLQueryItem(name: "track_name", value: info.title),
            URLQueryItem(name: "artist_name", value: info.artist),
        ]

        components.queryItems = items

        guard let url = components.url else { return .unavailable }

        var request = URLRequest(url: url)
        request.setValue("Kaset/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = Self.requestTimeoutSeconds

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                let status = (response as? HTTPURLResponse)?.statusCode
                self.logger.warning("LRCLIB search returned unexpected response (status: \(status.map(String.init) ?? "none"))")
                return .unavailable
            }

            let results: [LRCLibModel]
            do {
                results = try JSONDecoder().decode([LRCLibModel].self, from: data)
            } catch {
                self.logger.error("Failed to decode LRCLIB search response: \(error.localizedDescription)")
                return .unavailable
            }

            // Filter out purely empty entries instrumentals
            let validParams = results.filter {
                ($0.syncedLyrics != nil || $0.plainLyrics != nil) &&
                    ($0.instrumental == false || $0.instrumental == nil)
            }

            guard let firstMatch = validParams.first else { return .unavailable }

            // Find closest duration
            var bestMatch = firstMatch
            if let targetDuration = info.duration {
                bestMatch = validParams.min(by: { a, b in
                    let diffA = abs((a.duration ?? 0) - targetDuration)
                    let diffB = abs((b.duration ?? 0) - targetDuration)
                    return diffA < diffB
                }) ?? firstMatch
            }

            if let synced = bestMatch.syncedLyrics, let parsed = LRCParser.parse(synced) {
                let withSource = SyncedLyrics(lines: parsed.lines, source: self.name)
                return .synced(withSource)
            } else if let plain = bestMatch.plainLyrics {
                return .plain(Lyrics(text: plain, source: "Source: \(self.name)"))
            }

            return .unavailable
        } catch {
            if !(error is CancellationError), (error as? URLError)?.code != .cancelled {
                self.logger.warning("LRCLIB search request failed: \(error.localizedDescription)")
            }
            return .unavailable
        }
    }
}
