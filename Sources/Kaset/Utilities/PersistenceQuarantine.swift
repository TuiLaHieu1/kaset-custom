import Foundation

/// Preserves persisted files that can no longer be decoded.
///
/// Managers that reset to an empty list after a decode failure would overwrite the
/// unreadable file on the next save and lose its contents for good. Moving it aside
/// first keeps the data recoverable by hand.
enum PersistenceQuarantine {
    /// Suffix inserted between the original file name and the timestamp.
    static let corruptSuffix = ".corrupt-"

    /// Renames `url` to `<name>.corrupt-<unix timestamp>` in the same directory and logs the failure.
    /// - Parameters:
    ///   - url: The file that failed to decode.
    ///   - reason: The decode error. Only its description is logged, never the file contents.
    /// - Returns: The new location, or `nil` when the file could not be moved.
    @discardableResult
    static func quarantineCorruptFile(
        at url: URL,
        reason: any Error,
        now: Date = Date()
    ) -> URL? {
        let logger = DiagnosticsLogger.app
        let timestamp = Int(now.timeIntervalSince1970)
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent)\(Self.corruptSuffix)\(timestamp)")

        do {
            try FileManager.default.moveItem(at: url, to: destination)
            logger.error(
                "Quarantined undecodable file \(url.lastPathComponent) as \(destination.lastPathComponent): \(reason.localizedDescription)"
            )
            return destination
        } catch {
            logger.error(
                "Failed to quarantine undecodable file \(url.lastPathComponent): \(error.localizedDescription) (decode error: \(reason.localizedDescription))"
            )
            return nil
        }
    }
}
