import CoreGraphics
import Foundation
import ImageIO

/// Decodes chat image attachments at display size, off the main thread.
/// Shared by the Mac and iOS chats (B-470).
public final class LeoChatThumbnailLoader: @unchecked Sendable {
    /// A decoded image plus the upright pixel size of the file it came from.
    public struct Thumbnail: @unchecked Sendable {
        public let image: CGImage
        /// The file's own pixel size, for layout; `image` is smaller.
        public let pixelSize: CGSize
    }

    public typealias Decode = @Sendable (_ url: URL, _ scale: CGFloat) -> Thumbnail?

    /// NSCache stores objects, so a thumbnail rides in a box.
    private final class Entry {
        let thumbnail: Thumbnail
        init(_ thumbnail: Thumbnail) { self.thumbnail = thumbnail }
    }

    /// Cached thumbnails are bounded by decoded bytes, not count: a few tall
    /// ones weigh more than many small ones.
    public static let defaultByteLimit = 64 * 1024 * 1024

    /// The app-wide cache the chat views draw from; tests build their own.
    public static let shared = LeoChatThumbnailLoader()

    private let decode: Decode
    private let cache = NSCache<NSString, Entry>()

    public init(byteLimit: Int = defaultByteLimit, decode: @escaping Decode = LeoChatThumbnailLoader.decodeThumbnail) {
        self.decode = decode
        cache.totalCostLimit = byteLimit
    }

    /// The scale assumed when a view can't say (a cell not yet in a window reports 0).
    public static let fallbackScale: CGFloat = 2

    /// `scale` if it is a real display scale, else `fallbackScale`, so an unknown one never decodes at 1x under its own cache key.
    public static func sanitized(scale: CGFloat) -> CGFloat {
        scale.isFinite && scale > 0 ? scale : fallbackScale
    }

    /// The thumbnail if it was already decoded, so a row can draw it on its first frame.
    public func cached(for url: URL, scale: CGFloat) -> Thumbnail? {
        cache.object(forKey: Self.key(url, Self.sanitized(scale: scale)))?.thumbnail
    }

    /// The thumbnail for `url`, decoded off the calling thread on a cache miss.
    public func thumbnail(for url: URL, scale: CGFloat) async -> Thumbnail? {
        let scale = Self.sanitized(scale: scale)
        if let hit = cached(for: url, scale: scale) { return hit }
        let decode = decode
        guard let thumbnail = await Task.detached(priority: .utility, operation: { decode(url, scale) }).value else { return nil }
        let image = thumbnail.image
        cache.setObject(Entry(thumbnail), forKey: Self.key(url, scale), cost: image.bytesPerRow * image.height)
        return thumbnail
    }

    private static func key(_ url: URL, _ scale: CGFloat) -> NSString {
        "\(url.path)@\(scale)" as NSString
    }

    /// Reads the image at `url` at the pixel size `LeoChatImageLayout` draws it, never the full file.
    public static func decodeThumbnail(url: URL, scale: CGFloat) -> Thumbnail? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let pixelSize = LeoChatImageLayout.pixelSize(of: source)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: LeoChatImageLayout.thumbnailMaxPixel(for: pixelSize, scale: scale),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            .map { Thumbnail(image: $0, pixelSize: pixelSize) }
    }
}
