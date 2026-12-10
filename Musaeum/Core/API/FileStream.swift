import Foundation

/// One GET whose body is written to a file as it arrives, so a transfer that
/// drops keeps every byte it got. `URLSession.download(for:)` cannot do this: a
/// failed download leaves the caller nothing but resume data, and resume data
/// needs a validator (`ETag`, `Last-Modified`) the Mac's book-file route does not
/// send.
///
/// `open` sees the response before any of its body and answers the file to write
/// into, or nil to keep the body in memory instead (an error status's small JSON
/// body, read by `mapStatus`). A throw from `open` cancels the request, and that
/// error is the outcome's error.
final class FileStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    struct Outcome {
        var response: HTTPURLResponse?
        /// The body of a response `open` did not take a file for.
        var body = Data()
        /// The bytes this request wrote to the file.
        var written = 0
        var error: Error?
    }

    private let open: @Sendable (HTTPURLResponse) throws -> FileHandle?
    // All state below is touched only from the session's delegate queue, which is
    // serial, and from `run` before the task starts; the lock makes that explicit.
    private let lock = NSLock()
    private var handle: FileHandle?
    private var outcome = Outcome()
    private var continuation: CheckedContinuation<Outcome, Never>?

    private init(open: @escaping @Sendable (HTTPURLResponse) throws -> FileHandle?) {
        self.open = open
    }

    static func run(
        session: URLSession,
        request: URLRequest,
        open: @escaping @Sendable (HTTPURLResponse) throws -> FileHandle?
    ) async -> Outcome {
        let stream = FileStream(open: open)
        let task = session.dataTask(with: request)
        task.delegate = stream
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                stream.lock.withLock { stream.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            lock.withLock { outcome.error = ClientError.unreachable("no HTTP response") }
            completionHandler(.cancel)
            return
        }
        do {
            let handle = try open(http)
            lock.withLock {
                outcome.response = http
                self.handle = handle
            }
            completionHandler(.allow)
        } catch {
            lock.withLock {
                outcome.response = http
                outcome.error = error
            }
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else {
            outcome.body.append(data)
            return
        }
        do {
            try handle.write(contentsOf: data)
            outcome.written += data.count
        } catch {
            // A full disk: stop asking for bytes there is nowhere to put
            if outcome.error == nil { outcome.error = error }
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        try? handle?.close()
        handle = nil
        // A reason of our own (from `open`, or a write) outranks the cancellation it caused
        if outcome.error == nil { outcome.error = error }
        let result = outcome
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: result)
    }
}

/// `Content-Range: bytes <start>-<end>/<total>`, the only shape a `206` from the
/// Mac carries. Anything else — `*` for the total, another unit — is nil.
struct ContentRange: Equatable {
    let start: Int
    let end: Int
    let total: Int

    init?(_ header: String?) {
        guard let header, header.hasPrefix("bytes ") else { return nil }
        let parts = header.dropFirst("bytes ".count).split(separator: "/")
        guard parts.count == 2, let total = Int(parts[1]) else { return nil }
        let bounds = parts[0].split(separator: "-")
        guard bounds.count == 2, let start = Int(bounds[0]), let end = Int(bounds[1]),
              start <= end, end < total
        else { return nil }
        self.start = start
        self.end = end
        self.total = total
    }
}
