import Foundation

/// The one rule for turning file bytes into text, shared by the editor and review blobs so a
/// buffer and a blob of the same bytes are identical.
public enum LeoTextDecoding {
    /// Decodes as UTF-8, replacing invalid bytes with U+FFFD. Unlike `String(data:encoding:)`,
    /// this keeps a leading BOM. `isValidUTF8` is false when any byte was replaced, so the
    /// text no longer encodes back to `data`.
    public static func decode(_ data: Data) -> (text: String, isValidUTF8: Bool) {
        // swiftlint:disable:next optional_data_string_conversion
        let text = String(decoding: data, as: UTF8.self)
        return (text, Data(text.utf8) == data)
    }
}
