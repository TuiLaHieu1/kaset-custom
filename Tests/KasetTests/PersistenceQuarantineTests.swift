import Foundation
import Testing
@testable import Kaset

@Suite("PersistenceQuarantine")
struct PersistenceQuarantineTests {
    private struct SampleError: Error {}

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistenceQuarantineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Moves the file aside with a corrupt-timestamp suffix")
    func movesFileAside() throws {
        let dir = try self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("queue.json")
        try Data("not json".utf8).write(to: file)

        let moved = PersistenceQuarantine.quarantineCorruptFile(
            at: file, reason: SampleError(), now: Date(timeIntervalSince1970: 42)
        )

        #expect(moved?.lastPathComponent == "queue.json.corrupt-42")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(moved.map { FileManager.default.fileExists(atPath: $0.path) } == true)
    }

    @Test("Returns nil when the file does not exist")
    func missingFileReturnsNil() throws {
        let dir = try self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let moved = PersistenceQuarantine.quarantineCorruptFile(
            at: dir.appendingPathComponent("missing.json"), reason: SampleError()
        )

        #expect(moved == nil)
    }

    @Test("ExtensionsManager keeps an undecodable list instead of overwriting it")
    @MainActor
    func extensionsManagerQuarantines() throws {
        let dir = try self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("extensions.json")
        try Data("{broken".utf8).write(to: file)

        let manager = ExtensionsManager(persistenceURL: file)

        #expect(manager.extensions.isEmpty)
        let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(siblings.contains { $0.hasPrefix("extensions.json.corrupt-") })
    }
}
