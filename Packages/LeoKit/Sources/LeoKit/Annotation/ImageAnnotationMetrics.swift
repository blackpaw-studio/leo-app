import CoreGraphics

/// Mark sizes in upright image pixels, so marks look the same on a small and a
/// large image.
struct ImageAnnotationMetrics {
    let penWidth: CGFloat
    let boxWidth: CGFloat
    let arrowWidth: CGFloat
    let fontSize: CGFloat
    let outlineWidth: CGFloat
    let textWrapWidth: CGFloat

    init(pixelSize: CGSize) {
        // The geometric mean of the sides, capped for very long screenshots.
        let unit = min(
            (pixelSize.width * pixelSize.height).squareRoot(),
            2 * min(pixelSize.width, pixelSize.height)
        )
        penWidth = unit * 0.009
        boxWidth = unit * 0.009
        arrowWidth = unit * 0.010
        fontSize = unit * 0.048
        outlineWidth = fontSize * 0.2
        textWrapWidth = min(pixelSize.width * 0.9, fontSize * 16)
    }
}
