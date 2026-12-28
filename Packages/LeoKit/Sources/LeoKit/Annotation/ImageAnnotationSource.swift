import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image being annotated: the file, and the original's name.
public struct ImageAnnotationSource: Equatable, Sendable {
    public static let maximumPixels = 100_000_000
    public let url: URL
    public let filename: String

    public init(url: URL, filename: String) {
        self.url = url
        self.filename = filename
    }

    /// A still raster image within the pixel limit. Reads the header only.
    public static func isAnnotatable(_ url: URL) -> Bool {
        isAnnotatable(url, maximumPixels: maximumPixels)
    }

    static func isAnnotatable(_ url: URL, maximumPixels: Int) -> Bool {
        guard let file = ImageAnnotationFile(url) else { return false }
        let animatable: [UTType] = [.gif, .png, .webP, UTType("public.heics")].compactMap { $0 }
        if CGImageSourceGetCount(file.source) > 1, animatable.contains(where: { file.type.conforms(to: $0) }) {
            return false
        }
        return file.isWithin(maximumPixels)
    }

    /// The size with the orientation applied.
    public static func pixelSize(_ url: URL) -> CGSize? {
        ImageAnnotationFile(url)?.uprightSize
    }

    /// The image upright, decoded off the calling actor. It is never upscaled,
    /// holds at most about `maxSide`² pixels, so a tall screenshot keeps a
    /// readable width, and its longer side is at most 4 × `maxSide`. nil over
    /// `maximumPixels`.
    public static func displayImage(_ url: URL, maxSide: Int = 4096) async -> CGImage? {
        await displayImage(url, maxSide: maxSide, maximumPixels: maximumPixels)
    }

    static func displayImage(_ url: URL, maxSide: Int, maximumPixels: Int) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let file = ImageAnnotationFile(url), file.isWithin(maximumPixels) else { return nil }
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: file.displaySide(maxSide: maxSide),
            ] as CFDictionary
            return CGImageSourceCreateThumbnailAtIndex(file.source, file.index, options)
        }.value
    }
}

/// What a re-edit needs: the source, and marks that are still editable.
public struct ImageAnnotationAttachment: Equatable, Sendable {
    public let source: ImageAnnotationSource
    public let annotation: ImageAnnotation

    public init(source: ImageAnnotationSource, annotation: ImageAnnotation) {
        self.source = source
        self.annotation = annotation
    }
}

/// A raster image file's header.
struct ImageAnnotationFile {
    let source: CGImageSource
    let index: Int
    let type: UTType
    let storedWidth: Int
    let storedHeight: Int
    let orientation: CGImagePropertyOrientation

    var uprightSize: CGSize {
        switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: CGSize(width: storedHeight, height: storedWidth)
        case .up, .upMirrored, .down, .downMirrored: CGSize(width: storedWidth, height: storedHeight)
        }
    }

    /// Divides, so a crafted header can't overflow the product.
    func isWithin(_ maximumPixels: Int) -> Bool {
        storedWidth <= maximumPixels / storedHeight
    }

    /// The longer side to decode at for display.
    func displaySide(maxSide: Int) -> Int {
        let longer = Double(max(storedWidth, storedHeight))
        let area = Double(storedWidth) * Double(storedHeight)
        let scale = min(1, Double(maxSide) / area.squareRoot(), 4 * Double(maxSide) / longer)
        return max(Int(longer * scale), 1)
    }

    init?(_ url: URL) {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String),
              // ImageIO also reads vector formats, which have no pixels to mark.
              type.conforms(to: .image), !type.conforms(to: .svg), !type.conforms(to: .pdf) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        self.source = source
        self.index = index
        self.type = type
        storedWidth = width
        storedHeight = height
        orientation = (properties[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init) ?? .up
    }
}
