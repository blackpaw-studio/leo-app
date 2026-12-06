import Foundation

extension String {
    /// Decodes UTF-8 bytes, replacing invalid sequences with U+FFFD. Never fails.
    /// Git paths and process output are not guaranteed to be valid UTF-8, so callers rely on this lossy behaviour.
    init(lossyUTF8 bytes: some Collection<UInt8>) {
        self.init(decoding: bytes, as: UTF8.self)
    }
}
