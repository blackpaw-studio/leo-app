import Foundation
import Testing

@testable import LeoKit

struct LeoHTTPChunkedDecodingTests {
    private func response(chunked body: String) -> Data {
        Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n\(body)".utf8)
    }

    @Test func decodesWellFormedChunks() throws {
        let parsed = try LeoHTTPResponse.parse(response(chunked: "5;ext=1\r\nhello\r\n0\r\n\r\n"))
        #expect(parsed.body == Data("hello".utf8))
    }

    @Test(arguments: ["", ";", ";ext=1", "zz", "-5", " "])
    func throwsInsteadOfTrappingOnMalformedChunkSizeLine(sizeLine: String) {
        #expect(throws: LeoDaemonError.self) {
            _ = try LeoHTTPResponse.parse(response(chunked: "\(sizeLine)\r\nhello\r\n0\r\n\r\n"))
        }
    }
}
