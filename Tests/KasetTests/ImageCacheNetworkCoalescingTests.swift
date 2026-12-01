import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
struct ImageCacheNetworkCoalescingTests {
    @Test("Same URL at different target sizes shares one cold download")
    func sameURLDifferentSizesShareOneColdDownload() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try Self.makePNGData()
        let url = try #require(URL(string: "https://example.com/artwork.png"))
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            if requestCount.increment() == 1 {
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard let requestURL = request.url,
                  let response = HTTPURLResponse(
                      url: requestURL,
                      statusCode: 200,
                      httpVersion: nil,
                      headerFields: ["Content-Type": "image/png"]
                  ) else { throw URLError(.badServerResponse) }
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let cache = ImageCache(
            diskCacheURL: directory,
            startsEvictionTask: false,
            monitorsMemoryPressure: false,
            session: session
        )

        async let small = cache.image(for: url, targetSize: CGSize(width: 40, height: 40))
        async let large = cache.image(for: url, targetSize: CGSize(width: 320, height: 180))
        let images = await [small, large]

        #expect(images.allSatisfy { $0 != nil })
        #expect(requestCount.count == 1)
    }

    @Test("Canceling an offscreen card keeps a shared visible download alive")
    func canceledWaiterDoesNotCancelVisibleCard() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try Self.makePNGData()
        let url = try #require(URL(string: "https://example.com/shared.png"))
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            requestCount.increment()
            Thread.sleep(forTimeInterval: 0.15)
            guard let requestURL = request.url,
                  let response = HTTPURLResponse(
                      url: requestURL, statusCode: 200, httpVersion: nil, headerFields: nil
                  ) else { throw URLError(.badServerResponse) }
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let cache = ImageCache(
            diskCacheURL: directory,
            startsEvictionTask: false,
            monitorsMemoryPressure: false,
            session: session
        )
        let size = CGSize(width: 40, height: 40)
        let offscreen = Task { await cache.image(for: url, targetSize: size) }
        let visible = Task { await cache.image(for: url, targetSize: size) }
        try await Task.sleep(for: .milliseconds(30))
        offscreen.cancel()

        let visibleImage = await visible.value
        #expect(visibleImage != nil)
        #expect(requestCount.count == 1)
    }

    @Test("A surviving image size persists shared download after first size cancels")
    func crossSizeCancellationStillPersistsDiskData() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try Self.makePNGData()
        let url = try #require(URL(string: "https://example.com/cross-size.png"))
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            requestCount.increment()
            Thread.sleep(forTimeInterval: 0.15)
            guard let requestURL = request.url,
                  let response = HTTPURLResponse(
                      url: requestURL, statusCode: 200, httpVersion: nil, headerFields: nil
                  ) else { throw URLError(.badServerResponse) }
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let cache = ImageCache(
            diskCacheURL: directory,
            startsEvictionTask: false,
            monitorsMemoryPressure: false,
            session: session
        )
        let offscreen = Task { await cache.image(for: url, targetSize: CGSize(width: 40, height: 40)) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while await cache.rawDataWaiterCountForTesting(url: url) < 1, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(await cache.rawDataWaiterCountForTesting(url: url) == 1)
        let visible = Task { await cache.image(for: url, targetSize: CGSize(width: 320, height: 180)) }
        while await cache.rawDataWaiterCountForTesting(url: url) < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(await cache.rawDataWaiterCountForTesting(url: url) == 2)
        offscreen.cancel()

        #expect(await visible.value != nil)
        #expect(requestCount.count == 1)
        let diskPath = await cache.diskCachePathForTesting(url: url)
        #expect((try? Data(contentsOf: diskPath)) == imageData)
    }

    @Test("Failed raw download clears in-flight entry and retries later")
    func failedRawDownloadClearsInFlightAndRetries() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try Self.makePNGData()
        let url = try #require(URL(string: "https://example.com/retry.png"))
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            let statusCode = requestCount.increment() == 1 ? 500 : 200
            guard let requestURL = request.url,
                  let response = HTTPURLResponse(
                      url: requestURL,
                      statusCode: statusCode,
                      httpVersion: nil,
                      headerFields: ["Content-Type": "image/png"]
                  ) else { throw URLError(.badServerResponse) }
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let cache = ImageCache(
            diskCacheURL: directory,
            startsEvictionTask: false,
            monitorsMemoryPressure: false,
            session: session
        )

        let first = await cache.image(for: url, targetSize: CGSize(width: 40, height: 40))
        let second = await cache.image(for: url, targetSize: CGSize(width: 40, height: 40))

        #expect(first == nil)
        #expect(second != nil)
        #expect(requestCount.count == 2)
    }

    @Test("Warm disk data decodes multiple target sizes without network")
    func warmDiskDataDecodesMultipleTargetSizesWithoutNetwork() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try Self.makePNGData()
        let url = try #require(URL(string: "https://example.com/warm.png"))
        let session = MockURLProtocol.makeMockSession()
        let requestCount = LockedCounter()
        MockURLProtocol.setRequestHandler(for: session) { request in
            requestCount.increment()
            guard let requestURL = request.url,
                  let response = HTTPURLResponse(
                      url: requestURL, statusCode: 200, httpVersion: nil, headerFields: nil
                  ) else { throw URLError(.badServerResponse) }
            return (response, imageData)
        }
        defer { MockURLProtocol.reset(session: session) }

        let cache = ImageCache(
            diskCacheURL: directory,
            startsEvictionTask: false,
            monitorsMemoryPressure: false,
            session: session
        )
        await cache.saveToDiskForTesting(url: url, data: imageData)

        let small = await cache.image(for: url, targetSize: CGSize(width: 40, height: 40))
        let large = await cache.image(for: url, targetSize: CGSize(width: 320, height: 180))

        #expect(small != nil)
        #expect(large != nil)
        #expect(requestCount.isEmpty)
    }

    private static func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImageCacheNetworkCoalescingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func makePNGData() throws -> Data {
        let size = NSSize(width: 32, height: 32)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }
}
