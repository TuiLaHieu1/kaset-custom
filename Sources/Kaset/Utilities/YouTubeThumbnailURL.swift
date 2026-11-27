import Foundation

/// Builds YouTube's public video thumbnail URLs (`i.ytimg.com`).
enum YouTubeThumbnailURL {
    /// Host that serves YouTube video thumbnails.
    static let host = "i.ytimg.com"

    /// Returns `https://i.ytimg.com/vi/<videoId>/<name>.jpg`.
    /// - Parameters:
    ///   - videoId: The YouTube video ID.
    ///   - name: Thumbnail file name without extension (for example `hqdefault`, `mqdefault`, `1`).
    static func string(videoId: String, name: String) -> String {
        "https://\(self.host)/vi/\(videoId)/\(name).jpg"
    }

    /// Returns the thumbnail URL for the given video ID and file name, or `nil` if it is malformed.
    static func url(videoId: String, name: String) -> URL? {
        URL(string: self.string(videoId: videoId, name: name))
    }
}
