import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small generated images in a temporary folder that goes away with the value.
final class AnnotationFixtures {
    enum Failure: Error { case cannotCreate }

    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "annotation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func file(_ name: String, _ data: Data) throws -> URL {
        let file = url.appending(path: name)
        try data.write(to: file)
        return file
    }

    /// Quadrants of red, green, blue and yellow, so orientation shows.
    func image(
        _ name: String, type: UTType, width: Int = 32, height: Int = 24, frames: Int = 1,
        space: CGColorSpace? = nil, properties: [CFString: Any] = [:]
    ) throws -> URL {
        let images = try (0..<frames).map { frame in
            try Self.draw(width: width, height: height, space: space) { context in
                let colors: [(CGFloat, CGFloat, CGFloat)] = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 0)]
                for index in colors.indices {
                    let (red, green, blue) = colors[(index + frame) % colors.count]
                    context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
                    context.fill(CGRect(
                        x: index % 2 * width / 2, y: index / 2 * height / 2, width: width / 2, height: height / 2
                    ))
                }
            }
        }
        return try write(images, to: name, type: type, properties: properties)
    }

    /// Color noise, which PNG can't compress, with a transparent top-left.
    func noise(_ name: String, side: Int, clearCorner: Bool) throws -> URL {
        var seed: UInt64 = 7
        let image = try Self.draw(width: side, height: side, space: nil) { context in
            for x in 0..<side {
                for y in 0..<side where !(clearCorner && x < side / 4 && y >= side * 3 / 4) {
                    seed = seed &* 6_364_136_223_846_793_005 &+ 1
                    context.setFillColor(
                        red: CGFloat(seed >> 40 & 0xff) / 255, green: CGFloat(seed >> 48 & 0xff) / 255,
                        blue: CGFloat(seed >> 56) / 255, alpha: 1
                    )
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return try write([image], to: name, type: .png)
    }

    func gray(_ name: String) throws -> URL {
        guard let context = CGContext(
            data: nil, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { throw Failure.cannotCreate }
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
        guard let image = context.makeImage() else { throw Failure.cannotCreate }
        return try write([image], to: name, type: .png)
    }

    func pdf(_ name: String) throws -> URL {
        let file = url.appending(path: name)
        var box = CGRect(x: 0, y: 0, width: 20, height: 20)
        guard let context = CGContext(file as CFURL, mediaBox: &box, nil) else { throw Failure.cannotCreate }
        context.beginPDFPage(nil)
        context.fill(box)
        context.endPDFPage()
        context.closePDF()
        return file
    }

    private static func draw(
        width: Int, height: Int, space: CGColorSpace?, _ body: (CGContext) -> Void
    ) throws -> CGImage {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failure.cannotCreate }
        body(context)
        guard let image = context.makeImage() else { throw Failure.cannotCreate }
        return image
    }

    private func write(
        _ images: [CGImage], to name: String, type: UTType, properties: [CFString: Any] = [:]
    ) throws -> URL {
        let file = url.appending(path: name)
        guard let destination = CGImageDestinationCreateWithURL(
            file as CFURL, type.identifier as CFString, images.count, nil
        ) else { throw Failure.cannotCreate }
        // Without a delay the frames aren't written as an animation.
        let frame: [CFString: Any] = images.count > 1 ? [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1],
            kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.1],
        ] : [:]
        for image in images {
            CGImageDestinationAddImage(destination, image, properties.merging(frame) { first, _ in first } as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotCreate }
        return file
    }

    static let animatedWebP = Data(base64Encoded:
        "UklGRoQAAABXRUJQVlA4WAoAAAACAAAAAQAAAQAAQU5JTQYAAAD/////AABBTk1GKAAAAAAAAAAAAAEAAAEAAGQAAAJWUDhMDwAAAC8BQ"
        + "AAABxD9j/4HIqL/AQBBTk1GKAAAAAAAAAAAAAEAAAEAAGQAAABWUDhMDwAAAC8BQAAABxDR//4HIqL/AQA=")!
    static let stillWebP = Data(base64Encoded:
        "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoCAAIAAgA0JaACdLoB+AADsAD+8MQL/yC5YXXI1/8gP+QH/ID/+PIAAAA=")!
}

/// An image file's pixels as sRGB, sampled by fraction from the top-left.
struct AnnotationPixels {
    struct Color {
        let red: Double, green: Double, blue: Double
        static let white = Color(red: 1, green: 1, blue: 1)

        /// Loose enough for JPEG noise.
        func isClose(to other: Color) -> Bool {
            abs(red - other.red) < 0.15 && abs(green - other.green) < 0.15 && abs(blue - other.blue) < 0.15
        }
    }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw AnnotationFixtures.Failure.cannotCreate }
        try self.init(image)
    }

    init(applyingOrientationOf url: URL) throws {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw AnnotationFixtures.Failure.cannotCreate
        }
        try self.init(image)
    }

    private init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw AnnotationFixtures.Failure.cannotCreate }
        self.bytes = bytes
    }

    func color(_ x: Double, _ y: Double) -> Color {
        let column = min(Int(x * Double(width)), width - 1), row = min(Int(y * Double(height)), height - 1)
        let start = (row * width + column) * 4
        return Color(
            red: Double(bytes[start]) / 255, green: Double(bytes[start + 1]) / 255, blue: Double(bytes[start + 2]) / 255
        )
    }

    static func properties(_ url: URL) throws -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw AnnotationFixtures.Failure.cannotCreate
        }
        return properties
    }
}
