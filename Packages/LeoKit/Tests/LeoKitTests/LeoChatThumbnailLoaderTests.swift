import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import LeoKit

struct LeoChatThumbnailLoaderTests {
    /// Counts decodes so a test can see whether the loader went back to disk.
    final class DecodeCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [CGFloat] = []
        var scales: [CGFloat] { lock.withLock { calls } }
        func record(_ scale: CGFloat) { lock.withLock { calls.append(scale) } }
    }

    private func loader(counting counter: DecodeCounter) -> LeoChatThumbnailLoader {
        LeoChatThumbnailLoader { url, scale in
            counter.record(scale)
            return LeoChatThumbnailLoader.decodeThumbnail(url: url, scale: scale)
        }
    }

    private func writePNG(width: Int, height: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("b470-\(UUID().uuidString).png")
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    // The B-470 report: every row appearance re-decoded the full-resolution file.
    @Test func aRepeatLoadOfTheSameImageDoesNotDecodeAgain() async throws {
        let url = try writePNG(width: 600, height: 300)
        defer { try? FileManager.default.removeItem(at: url) }
        let counter = DecodeCounter()
        let loader = loader(counting: counter)

        let first = await loader.thumbnail(for: url, scale: 2)
        let second = await loader.thumbnail(for: url, scale: 2)

        #expect(first != nil)
        #expect(second?.image === first?.image)
        #expect(counter.scales.count == 1)
    }

    @Test func aDifferentDisplayScaleIsADifferentCacheEntry() async throws {
        let url = try writePNG(width: 600, height: 300)
        defer { try? FileManager.default.removeItem(at: url) }
        let counter = DecodeCounter()
        let loader = loader(counting: counter)

        _ = await loader.thumbnail(for: url, scale: 1)
        _ = await loader.thumbnail(for: url, scale: 2)

        #expect(counter.scales == [1, 2])
    }

    // A cell not yet in a window reports a display scale of 0; that must not become its own blurry 1x entry.
    @Test func anUnknownDisplayScaleIsTreatedAsTheSharedDefault() async throws {
        let url = try writePNG(width: 600, height: 300)
        defer { try? FileManager.default.removeItem(at: url) }
        let counter = DecodeCounter()
        let loader = loader(counting: counter)

        _ = await loader.thumbnail(for: url, scale: 0)

        #expect(counter.scales.allSatisfy { $0 > 0 })
        #expect(loader.cached(for: url, scale: counter.scales.first ?? 0) != nil)
        #expect(loader.cached(for: url, scale: 0) != nil)
    }

    @Test func aLargeImageIsDecodedNearDisplaySizeButKeepsItsOwnPixelSize() async throws {
        let url = try writePNG(width: 2000, height: 1000)
        defer { try? FileManager.default.removeItem(at: url) }

        let thumbnail = try #require(await LeoChatThumbnailLoader().thumbnail(for: url, scale: 2))

        // Drawn 260 x 130 pt: at 2x it needs 520 px across, nowhere near the file's 2000.
        #expect(thumbnail.image.width >= 520 && thumbnail.image.width < 2000)
        #expect(thumbnail.pixelSize == CGSize(width: 2000, height: 1000))
    }

    @Test func aSmallImageIsNeverUpscaled() async throws {
        let url = try writePNG(width: 80, height: 60)
        defer { try? FileManager.default.removeItem(at: url) }

        let thumbnail = try #require(await LeoChatThumbnailLoader().thumbnail(for: url, scale: 3))

        #expect(thumbnail.image.width == 80)
    }

    @Test func aMissingFileLoadsNothing() async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("b470-missing-\(UUID().uuidString).png")
        #expect(await LeoChatThumbnailLoader().thumbnail(for: url, scale: 2) == nil)
    }
}
