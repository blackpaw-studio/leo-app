import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

@testable import Ghostty
@testable import LeoKit

/// Small generated images and annotations for the annotation suites.
enum AnnotationFixture {
    struct WriteFailed: Error {}

    /// A one-color image file.
    static func image(
        _ name: String, in folder: URL, width: Int = 200, height: Int = 100, type: UTType = .png
    ) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw WriteFailed() }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw WriteFailed()
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw WriteFailed() }
        return url
    }

    static let boxShape = ImageMark.Shape.box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))

    static func box() -> ImageMark { ImageMark(id: UUID(), color: .red, shape: boxShape) }

    /// `url` with one box drawn on it, or as many as asked.
    static func attachment(_ url: URL, filename: String? = nil, boxes: Int = 1) -> ImageAnnotationAttachment {
        let blank = ImageAnnotation(pixelSize: ImageAnnotationSource.pixelSize(url) ?? .zero)
        return ImageAnnotationAttachment(
            source: ImageAnnotationSource(url: url, filename: filename ?? url.lastPathComponent),
            annotation: (0..<boxes).reduce(blank) { annotation, _ in annotation.adding(box()) }
        )
    }
}
