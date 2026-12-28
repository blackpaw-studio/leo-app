import LeoKit
import SwiftUI

/// Which downloaded files can be annotated. Each file is looked at once, off
/// the main thread.
@MainActor final class LeoAnnotateEligibility {
    static let shared = LeoAnnotateEligibility()

    private var known: [URL: Bool] = [:]
    private let check: @Sendable (URL) -> Bool

    init(check: @escaping @Sendable (URL) -> Bool = ImageAnnotationSource.isAnnotatable) {
        self.check = check
    }

    func isAnnotatable(_ url: URL) async -> Bool {
        if let answer = known[url] { return answer }
        let check = check
        let answer = await Task.detached(priority: .userInitiated) { check(url) }.value
        known[url] = answer
        return answer
    }
}

private struct LeoAnnotateKey: EnvironmentKey {
    static let defaultValue: ((LeoChatAttachment) -> Void)? = nil
}

extension EnvironmentValues {
    /// Opens the image editor on an attachment. Unset where there is no
    /// thread to send it to, which hides Annotate.
    var annotateChatAttachment: ((LeoChatAttachment) -> Void)? {
        get { self[LeoAnnotateKey.self] }
        set { self[LeoAnnotateKey.self] = newValue }
    }
}

/// The viewer header's Annotate, there only for an image that can be marked up.
struct LeoAnnotateButton: View {
    let url: URL
    var eligibility: LeoAnnotateEligibility = .shared
    let action: () -> Void
    @State private var isAnnotatable = false

    var body: some View {
        // A container that is always there, so the check runs while it's hidden.
        HStack(spacing: 0) {
            if isAnnotatable { LeoChatViewerIconButton(systemImage: "pencil.tip.crop.circle", title: "Annotate", action: action) }
        }
        .task(id: url) { isAnnotatable = await eligibility.isAnnotatable(url) }
    }
}
