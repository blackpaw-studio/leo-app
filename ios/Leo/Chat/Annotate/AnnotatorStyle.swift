import LeoKit
import UIKit

/// The annotation editor's look: dark controls on black, in light mode too, as
/// in the image viewer it opens from.
enum AnnotatorStyle {
    /// Every control's height, and the smallest touch target.
    static let controlSide: CGFloat = 44
    static let control = UIColor(white: 0.17, alpha: 1)
    static let border = UIColor(white: 1, alpha: 0.16)
    /// From this width each bar fits on one row.
    static let wideLayoutWidth: CGFloat = 600

    @MainActor static func pinControlSize(_ view: UIView) {
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: controlSide), view.heightAnchor.constraint(equalToConstant: controlSide)
        ])
    }
}

extension ImageAnnotationColor {
    var name: String {
        switch self {
        case .red: String(localized: "Red")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .black: String(localized: "Black")
        case .white: String(localized: "White")
        }
    }
}

extension ImageAnnotationTool {
    var name: String {
        switch self {
        case .select: String(localized: "Select")
        case .pen: String(localized: "Pen")
        case .arrow: String(localized: "Arrow")
        case .box: String(localized: "Box")
        case .text: String(localized: "Text")
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pen: "pencil"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .text: "textformat"
        }
    }
}
