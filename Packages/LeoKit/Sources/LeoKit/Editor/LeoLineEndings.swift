import Foundation

/// A document's line-ending style, for the status bar.
public enum LeoLineEndings {
    public enum Style: Equatable, Sendable {
        case lf, crlf, mixed

        public var label: String {
            switch self {
            case .lf: "LF"
            case .crlf: "CRLF"
            case .mixed: "Mixed"
            }
        }
    }

    /// Counts LF and CRLF terminators over the UTF-8 bytes (a lone CR is not a line break
    /// here, as in `LeoLineIndex`). Text with no terminator is LF.
    public static func detect(_ text: String) -> Style {
        var lf = 0, crlf = 0
        var previous: UInt8 = 0
        for byte in text.utf8 {
            if byte == 0x0A {
                if previous == 0x0D { crlf += 1 } else { lf += 1 }
            }
            previous = byte
        }
        switch (lf, crlf) {
        case (_, 0): return .lf
        case (0, _): return .crlf
        default: return .mixed
        }
    }
}
