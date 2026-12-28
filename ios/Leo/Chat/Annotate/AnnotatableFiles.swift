import Foundation
import LeoKit

/// Which downloaded images can be annotated. Each answer opens the file, and
/// the rows and pages that ask are redrawn often, so it is kept per file.
@MainActor
final class AnnotatableFiles {
    static let shared = AnnotatableFiles()

    private var known: [URL: Bool] = [:]

    func contains(_ url: URL) -> Bool {
        if let answer = known[url] { return answer }
        let answer = ImageAnnotationSource.isAnnotatable(url)
        known[url] = answer
        return answer
    }
}
