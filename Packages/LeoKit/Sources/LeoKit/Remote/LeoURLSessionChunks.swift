import Foundation

/// Opens a URLSession request and hands the body over as the `Data` chunks
/// the network delivered, through a per-task delegate. `URLSession.bytes`
/// costs one async hop per byte, and `AsyncBytes.lines` drops the blank
/// lines SSE uses to end an event, so neither suits a long-lived event
/// stream. A redirect policy, when given, decides redirects as it would on
/// `bytes(for:delegate:)`.
enum LeoURLSessionChunks {
    /// Returns once the response headers arrive; the body then streams.
    /// Cancelling the caller, or ending the stream early, cancels the task.
    static func open(
        _ request: URLRequest, session: URLSession, redirects: SameOriginRedirects? = nil
    ) async throws -> (URLResponse, AsyncThrowingStream<Data, any Error>) {
        let (body, bodyContinuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let delegate = ChunkDelegate(body: bodyContinuation, redirects: redirects)
        let task = session.dataTask(with: request)
        task.delegate = delegate
        bodyContinuation.onTermination = { _ in task.cancel() }
        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (headers: CheckedContinuation<URLResponse, any Error>) in
                delegate.onHeaders(headers)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        return (response, body)
    }
}

private final class ChunkDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let body: AsyncThrowingStream<Data, any Error>.Continuation
    private let redirects: SameOriginRedirects?
    private let lock = NSLock()
    private var headers: CheckedContinuation<URLResponse, any Error>?

    init(body: AsyncThrowingStream<Data, any Error>.Continuation, redirects: SameOriginRedirects?) {
        self.body = body
        self.redirects = redirects
    }

    func onHeaders(_ continuation: CheckedContinuation<URLResponse, any Error>) {
        lock.withLock { headers = continuation }
    }

    private func takeHeaders() -> CheckedContinuation<URLResponse, any Error>? {
        lock.withLock {
            defer { headers = nil }
            return headers
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        takeHeaders()?.resume(returning: response)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        body.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            takeHeaders()?.resume(throwing: error)
            body.finish(throwing: error)
        } else {
            body.finish()
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let redirects else { return completionHandler(request) }
        redirects.urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request, completionHandler: completionHandler)
    }
}
