import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A marked-up file ready to upload.
public struct ImageAnnotationExport: Equatable, Sendable {
    public let url: URL
    public let filename: String
    public let mime: String
    /// Points at the export folder's own copy of the source.
    public let attachment: ImageAnnotationAttachment

    public init(url: URL, filename: String, mime: String, attachment: ImageAnnotationAttachment) {
        self.url = url
        self.filename = filename
        self.mime = mime
        self.attachment = attachment
    }
}

/// Flattens the marks into a new full-size file. Only the pixels and color
/// profile are written, never the source's metadata.
public enum ImageAnnotationExporter {
    public enum Failure: Error, Equatable, Sendable {
        case unreadable
        case writeFailed
    }

    private static let jpegQuality = 0.9
    /// The daemon cuts stored names to this, which would drop the suffix.
    private static let maximumNameBytes = 128

    /// Writes `source` and `annotated.<ext>` into `folder`, off the calling
    /// actor. A PNG over `maximumBytes` is written as a JPEG instead. A failed
    /// export leaves an earlier `annotated.<ext>` as it was.
    public static func export(
        _ attachment: ImageAnnotationAttachment, into folder: URL,
        maximumBytes: Int = LeoChatUpload.maximumBytes
    ) async throws -> ImageAnnotationExport {
        try await export(
            attachment, into: folder, maximumBytes: maximumBytes,
            maximumPixels: ImageAnnotationSource.maximumPixels
        )
    }

    static func export(
        _ attachment: ImageAnnotationAttachment, into folder: URL, maximumBytes: Int, maximumPixels: Int
    ) async throws -> ImageAnnotationExport {
        try await Task.detached(priority: .userInitiated) {
            try write(attachment, into: folder, maximumBytes: maximumBytes, maximumPixels: maximumPixels)
        }.value
    }

    /// `<original name>-annotated.<ext>`, from the last path component only,
    /// with the name cut so the whole fits in 128 UTF-8 bytes.
    public static func filename(original: String, isPNG: Bool) -> String {
        let last = original.split { $0 == "/" || $0 == "\\" }.last.map(String.init) ?? ""
        // Not `CharacterSet.controlCharacters`, which also takes the joiners
        // that hold an emoji together.
        let printable = String(String.UnicodeScalarView(last.unicodeScalars.filter {
            $0.properties.generalCategory != .control
        }))
        let suffix = "-annotated.\(isPNG ? "png" : "jpg")"
        var stem = Substring((printable as NSString).deletingPathExtension)
        while stem.utf8.count > maximumNameBytes - suffix.utf8.count {
            stem = stem.dropLast()
        }
        return (stem.allSatisfy { $0 == "." } ? "image" : String(stem)) + suffix
    }

    private static func write(
        _ attachment: ImageAnnotationAttachment, into folder: URL, maximumBytes: Int, maximumPixels: Int
    ) throws -> ImageAnnotationExport {
        guard ImageAnnotationSource.isAnnotatable(attachment.source.url, maximumPixels: maximumPixels) else {
            throw Failure.unreadable
        }
        let copy = try copySource(attachment.source.url, into: folder)
        guard let file = ImageAnnotationFile(copy) else { throw Failure.unreadable }
        let marks = attachment.annotation.marks

        // Encode beside the target, so a failure can't damage an earlier export.
        let temporary = folder.appending(path: "annotating-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        var isPNG = file.type.conforms(to: .png)
        if isPNG {
            isPNG = try encode(file, marks: marks, as: .png, to: temporary) <= maximumBytes
        }
        if !isPNG {
            let bytes = try encode(file, marks: marks, as: .jpeg, to: temporary)
            guard bytes <= maximumBytes else {
                throw LeoChatUpload.Failure.tooLarge(bytes: bytes, limit: maximumBytes)
            }
        }

        let url = folder.appending(path: "annotated.\(isPNG ? "png" : "jpg")")
        // `rename` replaces an existing file in one step.
        guard rename(temporary.path, url.path) == 0 else { throw Failure.writeFailed }
        protect(url)
        try? FileManager.default.removeItem(at: folder.appending(path: "annotated.\(isPNG ? "jpg" : "png")"))
        return ImageAnnotationExport(
            url: url,
            filename: filename(original: attachment.source.filename, isPNG: isPNG),
            mime: isPNG ? "image/png" : "image/jpeg",
            attachment: ImageAnnotationAttachment(
                source: ImageAnnotationSource(url: copy, filename: attachment.source.filename),
                annotation: attachment.annotation
            )
        )
    }

    private static func copySource(_ source: URL, into folder: URL) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "source")
        let original = source.resolvingSymlinksInPath()
        // A re-edit may export back into the folder the source is already in.
        guard original.path != copy.resolvingSymlinksInPath().path else { return copy }
        try? files.removeItem(at: copy)
        try files.copyItem(at: original, to: copy)
        protect(copy)
        return copy
    }

    private static func protect(_ url: URL) {
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path
        )
    }

    /// Returns the size of the file written. The pool frees the full-size
    /// bitmap before a second attempt makes another.
    private static func encode(
        _ file: ImageAnnotationFile, marks: [ImageMark], as type: UTType, to url: URL
    ) throws -> Int {
        try autoreleasepool {
            let isJPEG = type == .jpeg
            let image = try flatten(file, marks: marks, onWhite: isJPEG)
            guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL, type.identifier as CFString, 1, nil
            ) else { throw Failure.writeFailed }
            let options = isJPEG ? [kCGImageDestinationLossyCompressionQuality: jpegQuality] : [:]
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
            // Not `URL.resourceValues`, which caches: the same file may be
            // written twice.
            guard CGImageDestinationFinalize(destination),
                  let bytes = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int else {
                throw Failure.writeFailed
            }
            return bytes
        }
    }

    /// The upright image with the marks drawn in, in one full-size bitmap.
    private static func flatten(_ file: ImageAnnotationFile, marks: [ImageMark], onWhite: Bool) throws -> CGImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(file.source, file.index, options) else {
            throw Failure.unreadable
        }
        let size = file.uprightSize
        let opaque = onWhite || [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        func context(_ space: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil, width: Int(size.width), height: Int(size.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue
            )
        }
        let own = image.colorSpace.flatMap { isStandardRGB($0) ? $0 : nil }
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = own.flatMap(context) ?? context(sRGB) else { throw Failure.writeFailed }

        if onWhite {
            canvas.setFillColor(CGColor(gray: 1, alpha: 1))
            canvas.fill(CGRect(origin: .zero, size: size))
        }
        canvas.saveGState()
        canvas.concatenate(uprightTransform(file.orientation, size: size))
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        canvas.restoreGState()
        canvas.translateBy(x: 0, y: size.height)
        canvas.scaleBy(x: 1, y: -1)
        ImageAnnotationRenderer.draw(marks, pixelSize: size, in: canvas)

        guard let flattened = canvas.makeImage() else { throw Failure.writeFailed }
        return flattened
    }

    /// Gray, CMYK, indexed and HDR sources are converted to sRGB.
    private static func isStandardRGB(_ space: CGColorSpace) -> Bool {
        space.model == .rgb && space.supportsOutput
            && !CGColorSpaceUsesITUR_2100TF(space) && !CGColorSpaceUsesExtendedRange(space)
    }

    /// Maps the stored image onto an upright, y-up canvas of `size`.
    private static func uprightTransform(_ orientation: CGImagePropertyOrientation, size: CGSize) -> CGAffineTransform {
        let width = size.width, height = size.height
        return switch orientation {
        case .up: .identity
        case .upMirrored: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0)
        case .down: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
        case .downMirrored: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
        case .leftMirrored: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: width, ty: height)
        case .right: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: height)
        case .rightMirrored: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case .left: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: width, ty: 0)
        }
    }
}

extension ImageAnnotationExporter.Failure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "This image can't be read.")
        case .writeFailed: String(localized: "The marked-up image couldn't be saved.")
        }
    }
}
