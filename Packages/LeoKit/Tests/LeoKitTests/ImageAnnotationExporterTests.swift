import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import LeoKit

struct ImageAnnotationExporterTests {
    private func export(
        _ source: URL, named name: String = "shot.png", marks: [ImageMark] = [], in folder: AnnotationFixtures,
        maximumBytes: Int = LeoChatUpload.maximumBytes
    ) async throws -> ImageAnnotationExport {
        let size = try #require(ImageAnnotationSource.pixelSize(source))
        let annotation = marks.reduce(ImageAnnotation(pixelSize: size)) { $0.adding($1) }
        return try await ImageAnnotationExporter.export(
            ImageAnnotationAttachment(source: ImageAnnotationSource(url: source, filename: name), annotation: annotation),
            into: folder.url.appending(path: "out-\(UUID().uuidString)"),
            maximumBytes: maximumBytes
        )
    }

    private func type(of url: URL) -> UTType? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) }
    }

    @Test(arguments: 1...8)
    func exportsUprightForEveryOrientation(orientation: Int) async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image(
            "in.jpg", type: .jpeg, width: 400, height: 200,
            properties: [kCGImagePropertyOrientation: orientation]
        )
        let corner = ImageMark(color: .black, shape: .pen([CGPoint(x: 0, y: 0.04), CGPoint(x: 0.3, y: 0.04)]))
        let plain = try await export(source, in: fixtures)
        let marked = try await export(source, marks: [corner], in: fixtures)

        let upright = orientation <= 4 ? CGSize(width: 400, height: 200) : CGSize(width: 200, height: 400)
        #expect(ImageAnnotationSource.pixelSize(source) == upright)
        #expect(marked.attachment.annotation.pixelSize == upright)
        let output = try AnnotationPixels(plain.url)
        #expect(CGSize(width: output.width, height: output.height) == upright)
        // ImageIO's own orientation handling is the reference.
        let reference = try AnnotationPixels(applyingOrientationOf: source)
        for x in [0.25, 0.75] {
            for y in [0.25, 0.75] {
                #expect(output.color(x, y).isClose(to: reference.color(x, y)), "quadrant \(x), \(y)")
            }
        }
        let pixels = try AnnotationPixels(marked.url)
        #expect(!pixels.color(0.1, 0.04).isClose(to: output.color(0.1, 0.04)))
        #expect(pixels.color(0.1, 0.96).isClose(to: output.color(0.1, 0.96)))
    }

    @Test func dropsLocationAndOrientationAndLeavesTheOriginalAlone() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image("in.jpg", type: .jpeg, properties: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.7, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Camera Co"],
        ])
        let before = try Data(contentsOf: source)
        #expect(try AnnotationPixels.properties(source)[kCGImagePropertyGPSDictionary] != nil)

        let result = try await export(source, in: fixtures)

        let properties = try AnnotationPixels.properties(result.url)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyOrientation] == nil)
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFMake] == nil)
        #expect(try Data(contentsOf: source) == before)
    }

    @Test(arguments: [(UTType.png, "png", "image/png"), (.jpeg, "jpg", "image/jpeg"), (.heic, "jpg", "image/jpeg")])
    func pngStaysPNGAndEverythingElseBecomesJPEG(type: UTType, ext: String, mime: String) async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image("in", type: type)
        let result = try await export(source, named: "photo.bin", in: fixtures)
        #expect(result.filename == "photo-annotated.\(ext)")
        #expect(result.url.lastPathComponent == "annotated.\(ext)")
        #expect(result.mime == mime)
        #expect(self.type(of: result.url) == (ext == "png" ? .png : .jpeg))
    }

    @Test func theAttachmentKeepsItsOwnCopyOfTheSource() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image("in.png", type: .png)
        let first = try await export(source, in: fixtures)
        #expect(first.attachment.source.url.lastPathComponent == "source")
        #expect(first.attachment.source.filename == "shot.png")
        try FileManager.default.removeItem(at: source)

        // Re-editing exports from the copy, even back into the same folder.
        let again = try await ImageAnnotationExporter.export(first.attachment, into: first.url.deletingLastPathComponent())
        #expect(again.attachment == first.attachment)
        #expect(FileManager.default.fileExists(atPath: again.url.path))
    }

    @Test func aPNGOverTheLimitBecomesAJPEGOnWhite() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.noise("in.png", side: 64, clearCorner: true)
        let full = try await export(source, in: fixtures)
        let bytes = try Data(contentsOf: full.url).count
        #expect(full.mime == "image/png")

        let smaller = try await export(source, in: fixtures, maximumBytes: bytes - 1)

        #expect(smaller.mime == "image/jpeg")
        #expect(smaller.filename == "shot-annotated.jpg")
        #expect(try AnnotationPixels(smaller.url).color(0.1, 0.1).isClose(to: .white))
        let folder = smaller.url.deletingLastPathComponent()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["annotated.jpg", "source"])
    }

    @Test func throwsWhenEvenTheJPEGIsTooLarge() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image("in.png", type: .png)
        await #expect {
            try await export(source, in: fixtures, maximumBytes: 10)
        } throws: { error in
            guard case .tooLarge(_, let limit) = error as? LeoChatUpload.Failure else { return false }
            return limit == 10
        }
    }

    @Test func keepsAWideColorSpaceAndDrawsRedOnGray() async throws {
        let fixtures = try AnnotationFixtures()
        let wide = try fixtures.image("p3.png", type: .png, space: try #require(CGColorSpace(name: CGColorSpace.displayP3)))
        let kept = try await export(wide, in: fixtures)
        #expect(try AnnotationPixels.properties(kept.url)[kCGImagePropertyProfileName] as? String == "Display P3")

        let gray = try fixtures.gray("gray.png")
        let line = ImageMark(color: .red, shape: .pen([CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)]))
        let marked = try await export(gray, marks: [line], in: fixtures)
        let color = try AnnotationPixels(marked.url).color(0.5, 0.5)
        #expect(color.red > color.green + 0.3)
    }

    @Test func failsForAnUnreadableSource() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.file("broken.png", Data("not an image".utf8))
        let attachment = ImageAnnotationAttachment(
            source: ImageAnnotationSource(url: source, filename: "broken.png"),
            annotation: ImageAnnotation(pixelSize: CGSize(width: 1, height: 1))
        )
        await #expect(throws: ImageAnnotationExporter.Failure.unreadable) {
            try await ImageAnnotationExporter.export(attachment, into: fixtures.url.appending(path: "out"))
        }
    }

    @Test(arguments: [
        ("shot.png", true, "shot-annotated.png"),
        ("my.shot.v2.jpeg", false, "my.shot.v2-annotated.jpg"),
        ("screenshot", false, "screenshot-annotated.jpg"),
        ("../../etc/passwd", false, "passwd-annotated.jpg"),
        ("C:\\shots\\a.heic", false, "a-annotated.jpg"),
        ("line\nbreak.png", true, "linebreak-annotated.png"),
        ("..", true, "image-annotated.png"),
        ("", false, "image-annotated.jpg"),
    ])
    func namesTheExportAfterTheOriginal(original: String, isPNG: Bool, expected: String) {
        #expect(ImageAnnotationExporter.filename(original: original, isPNG: isPNG) == expected)
    }

    // MARK: Source

    @Test func stillImagesAreAnnotatable() throws {
        let fixtures = try AnnotationFixtures()
        for (name, type) in [("a.png", UTType.png), ("a.jpg", .jpeg), ("a.heic", .heic), ("a.gif", .gif), ("a.tiff", .tiff)] {
            #expect(ImageAnnotationSource.isAnnotatable(try fixtures.image(name, type: type)), "\(name)")
        }
        #expect(ImageAnnotationSource.isAnnotatable(try fixtures.file("a.webp", AnnotationFixtures.stillWebP)))
    }

    @Test func animatedImagesAreNotAnnotatable() throws {
        let fixtures = try AnnotationFixtures()
        for (name, type) in [("a.gif", UTType.gif), ("a.png", .png), ("a.heics", UTType("public.heics")!)] {
            let url = try fixtures.image(name, type: type, frames: 2)
            #expect(!ImageAnnotationSource.isAnnotatable(url), "\(name)")
        }
        #expect(!ImageAnnotationSource.isAnnotatable(try fixtures.file("a.webp", AnnotationFixtures.animatedWebP)))
    }

    @Test func otherKindsAreNotAnnotatable() throws {
        let fixtures = try AnnotationFixtures()
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4"/></svg>"#
        #expect(!ImageAnnotationSource.isAnnotatable(try fixtures.file("a.svg", Data(svg.utf8))))
        #expect(!ImageAnnotationSource.isAnnotatable(try fixtures.pdf("a.pdf")))
        #expect(!ImageAnnotationSource.isAnnotatable(try fixtures.file("a.png", Data("nope".utf8))))
        #expect(!ImageAnnotationSource.isAnnotatable(fixtures.url.appending(path: "missing.png")))
    }

    @Test func imagesOverThePixelLimitAreNotAnnotatable() throws {
        let fixtures = try AnnotationFixtures()
        let url = try fixtures.image("a.png", type: .png, width: 40, height: 20)
        #expect(ImageAnnotationSource.isAnnotatable(url, maximumPixels: 800))
        #expect(!ImageAnnotationSource.isAnnotatable(url, maximumPixels: 799))
        #expect(ImageAnnotationSource.maximumPixels == 100_000_000)
    }

    @Test func theDisplayImageIsUprightAndNoLargerThanAsked() async throws {
        let fixtures = try AnnotationFixtures()
        let source = try fixtures.image(
            "a.jpg", type: .jpeg, width: 40, height: 20, properties: [kCGImagePropertyOrientation: 6]
        )
        let full = try #require(await ImageAnnotationSource.displayImage(source))
        let small = try #require(await ImageAnnotationSource.displayImage(source, maxSide: 10))
        #expect(CGSize(width: full.width, height: full.height) == CGSize(width: 20, height: 40))
        #expect(CGSize(width: small.width, height: small.height) == CGSize(width: 5, height: 10))
    }
}
