import Foundation

/// Every ordinary outcome the contract describes, as a case rather than a string.
/// `docs/rest-api.md`'s failure table is written for a client that is *not* a
/// dependency of the server, so none of these are exceptional: the app renders
/// them (invariant 5).
enum ClientError: Error, Equatable, CustomStringConvertible {
    /// Nothing answered — the Mac is asleep, off the tailnet, or the app is closed.
    case unreachable(String)
    /// The base URL the user typed is not a URL this client can build requests from.
    case badBaseURL(String)
    /// 401 — a wrong or rotated credential. Carries `WWW-Authenticate: Bearer`.
    case unauthorized
    /// 400 — the request this client composed is malformed. A bug here, not a state.
    case badRequest(String?)
    /// 404 — an unknown book, an unknown path, a format the book does not hold,
    /// a file that is gone. Uniformly reason-free, so the client cannot map what
    /// the Mac holds.
    case notFound
    /// 416 — a Range the file cannot satisfy (slice 2's resumption).
    case rangeNotSatisfiable
    /// 413 `content too large` — an upload's body past what the route will carry.
    ///
    /// **Not retryable, and that is the whole reason the case exists.** The same
    /// bytes cannot fit on the next attempt either, so a retry sends the entire
    /// file again to hear the same refusal. Before this case existed the status
    /// fell to `mapStatus`'s `default`, which is `unreachable` — so a server that
    /// had answered correctly and deliberately was reported to the reader as *the
    /// Mac is not answering*, and the request was then retried on a file that can
    /// never fit. Two repos' vocabularies have to move together (`musaeum`'s
    /// slice 2 added the status; this is the client's half), and no case in either
    /// suite could see the gap until the client existed.
    case tooLarge
    /// 503 `busy` — too many byte transfers in flight. **Retryable.**
    case busy(retryAfter: TimeInterval?)
    /// 503 `library offline` — the share is not mounted, so there are no bytes.
    case libraryOffline(retryAfter: TimeInterval?)
    /// 500 — a handler failed; the server keeps serving.
    case server
    /// The server speaks a contract version this app does not.
    case unsupportedAPIVersion(Int)
    /// The payload did not match the contract.
    case decoding(ContractError)
    /// The Mac looked at this PDF and cannot lay it out (`422` on `format=reflow`).
    /// A settled answer, not a transient one: asking again hears the same refusal.
    case cannotReflow(String)
    /// 503 `ai unavailable` — the Mac has no model to relay to. Carries the Mac's own sentence.
    /// **Not retryable:** only the owner at the Mac can fix it, so a retry hears the same refusal.
    case aiUnavailable(String)

    var description: String {
        switch self {
        case let .unreachable(detail): "the Mac is not answering — \(detail)"
        case let .badBaseURL(text): "“\(text)” is not a URL this app can use"
        case .unauthorized: "the Mac refused the token — check it against the one in Musaeum's Settings"
        case let .badRequest(detail): detail.map { "the request was refused: \($0)" } ?? "the request was refused"
        case .notFound: "the Mac does not have that"
        case .rangeNotSatisfiable: "the download could not resume — the file changed"
        case .tooLarge: "the Mac refused the upload — content too large for it to take"
        case .busy: "the Mac is busy transferring; retrying"
        case .libraryOffline: "the library share is not mounted on the Mac"
        case .server: "the Mac hit an error serving that"
        case let .unsupportedAPIVersion(v): "the Mac speaks contract version \(v); this app speaks \(supportedAPIVersion)"
        case let .decoding(err): err.description
        case let .cannotReflow(reason): "the Mac could not make a readable copy of this PDF — \(reason)"
        case let .aiUnavailable(reason): "the Mac cannot answer questions — \(reason)"
        }
    }

    /// Whether the same request is worth sending again unchanged.
    var isRetryable: Bool {
        switch self {
        case .busy, .libraryOffline, .unreachable: true
        case .badBaseURL, .unauthorized, .badRequest, .notFound, .rangeNotSatisfiable, .tooLarge,
             .server, .unsupportedAPIVersion, .decoding, .cannotReflow, .aiUnavailable: false
        }
    }

    var isCredentialProblem: Bool { self == .unauthorized }
}

/// The HTTP client for one configured server. It composes requests, maps statuses
/// to `ClientError`, and decodes strictly (invariant 4). It holds no state and
/// nothing about a view.
struct MusaeumClient: Sendable {
    let base: URL
    let token: String
    let session: URLSession

    init(base: URL, token: String, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.session = session
    }

    // MARK: Request composition — pure, so a test decides it (AC5)

    static func request(
        base: URL,
        token: String,
        path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: Data? = nil
    ) -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components?.url ?? base)
        request.httpMethod = method
        // The one place the credential appears (invariant 10).
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func request(
        path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: Data? = nil
    ) -> URLRequest {
        Self.request(base: base, token: token, path: path, query: query, method: method, body: body)
    }

    /// The one write's body: `{ "percent": 0.42, "at": "…" }`.
    ///
    /// `at` is **absent**, not `null`, when it is not sent — the contract draws
    /// exactly that distinction ("send it for a report that was queued; omit it for
    /// a live read, when the server's clock is the truth"), so the encoder writes
    /// the key only when there is a value. The fraction is clamped: the contract
    /// refuses `60` rather than reading it as `0.6`.
    static func readingBody(percent: Double, at: Date?) throws -> Data {
        try JSONEncoder().encode(ReadingRequestBody(
            percent: percent.clampedToUnit(),
            at: at.map(ISO8601.string)
        ))
    }

    // MARK: Routes

    /// How long the connect check waits. **A tailnet that is down does not refuse,
    /// it is silent**, so on the session's default 60 s the library sat on a
    /// spinner for a minute before saying anything — with the downloaded shelf,
    /// which needs no Mac, out of reach. The health payload is a few hundred bytes
    /// over the tailnet; a Mac that cannot send it in this long is not answering.
    static let healthTimeout: TimeInterval = 5

    /// The connect check. Refuses a contract version this app does not speak —
    /// half-decoding a payload whose version moved is how a client lies.
    func health() async throws -> Health {
        var check = request(path: "api/health")
        check.timeoutInterval = Self.healthTimeout
        let health: Health = try await sendJSON(check)
        guard health.apiVersion == supportedAPIVersion else {
            throw ClientError.unsupportedAPIVersion(health.apiVersion)
        }
        return health
    }

    /// One page of the library, or of a search when `q` is present. The defaults
    /// are the contract's own (`limit` 100, `offset` 0, `sort` title).
    ///
    /// `filters` arrives **already composed** — by `LibraryFilters`, which owns
    /// the rule that an axis with nothing in it is not a parameter at all. The
    /// client appends items it did not build: what a filter *is* belongs to the
    /// file that knows the contract's vocabulary, and a second place that chose
    /// parameter names is a second place a typo can become a 400.
    func library(
        limit: Int = 100,
        offset: Int = 0,
        sort: String? = nil,
        direction: String? = nil,
        query: String? = nil,
        shelf: String? = nil,
        filters: [URLQueryItem] = []
    ) async throws -> LibraryPage {
        var items: [URLQueryItem] = []
        if let sort { items.append(URLQueryItem(name: "sort", value: sort)) }
        if let direction { items.append(URLQueryItem(name: "dir", value: direction)) }
        if let query, !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
        if let shelf, !shelf.isEmpty { items.append(URLQueryItem(name: "shelf", value: shelf)) }
        items.append(contentsOf: filters)
        items.append(URLQueryItem(name: "limit", value: String(limit)))
        items.append(URLQueryItem(name: "offset", value: String(offset)))
        return try await sendJSON(request(path: "api/library", query: items))
    }

    /// The facet counts, scoped when a shelf is open — the Mac's own rule
    /// (`?shelf=` on both library routes), so a shelf's filter counts are the
    /// shelf's, not the library's.
    func facets(shelf: String? = nil) async throws -> Facets {
        var items: [URLQueryItem] = []
        if let shelf, !shelf.isEmpty { items.append(URLQueryItem(name: "shelf", value: shelf)) }
        return try await sendJSON(request(path: "api/library/facets", query: items))
    }

    // MARK: Shelves

    /// `GET /api/shelves` — every shelf the Mac holds, in the contract's own
    /// order, with the books the library holds on each.
    ///
    /// The route is also this client's **capability probe** (D10): a Mac without
    /// the shelf slice answers `404`, and the app's own answer to that is the
    /// caller's business, not this method's.
    func shelves() async throws -> [Shelf] {
        let payload: Shelves = try await sendJSON(request(path: "api/shelves"))
        return payload.shelves
    }

    /// The membership pair's request, composed where a case can read it: the
    /// method the act decides, the two ids in the path, and **no body** — the
    /// contract's writes send none.
    static func membershipRequest(
        base: URL,
        token: String,
        shelfId: String,
        bookId: String,
        adding: Bool
    ) -> URLRequest {
        request(
            base: base,
            token: token,
            path: "api/shelves/\(shelfId)/books/\(bookId)",
            method: adding ? "PUT" : "DELETE"
        )
    }

    /// `PUT /api/shelves/{id}/books/{bookId}` — idempotent on the Mac's own
    /// rules (an existing member keeps its `added_at`), which is what makes a
    /// retry after a failure safe.
    func addToShelf(shelfId: String, bookId: String) async throws -> ContractBook {
        let result: MembershipResult = try await sendJSON(
            Self.membershipRequest(base: base, token: token, shelfId: shelfId, bookId: bookId, adding: true)
        )
        return result.book
    }

    /// `DELETE` on the same path — removing a book that is not on the shelf is a
    /// `200`, so a retry is safe here too.
    func removeFromShelf(shelfId: String, bookId: String) async throws -> ContractBook {
        let result: MembershipResult = try await sendJSON(
            Self.membershipRequest(base: base, token: token, shelfId: shelfId, bookId: bookId, adding: false)
        )
        return result.book
    }

    /// **A book's place in a reading queue**, as the contract takes it: one member,
    /// `{"to":"top"}` or `{"to":"bottom"}`, and no third place — the wire carries no
    /// `before`/`after` anchor, and the phone's two rows are the ends.
    ///
    /// Composed where a case can read it, like the membership pair: the method, the
    /// two ids in the path and the body are each part of what the route decides.
    static func moveRequest(
        base: URL,
        token: String,
        shelfId: String,
        bookId: String,
        to edge: ShelfMoveEdge
    ) throws -> URLRequest {
        request(
            base: base,
            token: token,
            path: "api/shelves/\(shelfId)/books/\(bookId)/position",
            method: "PUT",
            body: try moveBody(to: edge)
        )
    }

    /// The place route's body — **exactly one member**, and a test reads the key
    /// set back rather than trusting this line.
    static func moveBody(to edge: ShelfMoveEdge) throws -> Data {
        try JSONEncoder().encode(MoveRequestBody(to: edge.rawValue))
    }

    /// `PUT /api/shelves/{id}/books/{bookId}/position` — the answer is the book as
    /// it stands **after** the write (`{ "book": … }`, the membership routes' own
    /// shape), so a move and its confirmation are one round trip. The Mac's move is
    /// idempotent (a book already at that end keeps the order it has), which is what
    /// makes a retry safe.
    ///
    /// A `404` from this call is the client's **capability reading**: the contract
    /// says a Mac without the route answers it, and the caller's answer to that is
    /// the Move menu's absence, not a sentence about a missing book.
    func moveInShelf(shelfId: String, bookId: String, to edge: ShelfMoveEdge) async throws -> ContractBook {
        let result: MembershipResult = try await sendJSON(
            Self.moveRequest(base: base, token: token, shelfId: shelfId, bookId: bookId, to: edge)
        )
        return result.book
    }

    func book(id: String) async throws -> ContractBook {
        try await sendJSON(request(path: "api/books/\(id)"))
    }

    /// The book's payload **as the server sent it**. A download keeps these exact
    /// bytes rather than a re-encoded struct, so reading a downloaded book goes
    /// through the same strict decoder as a live response.
    func bookData(id: String) async throws -> Data {
        try await sendBytes(request(path: "api/books/\(id)"))
    }

    /// The cover's bytes. `version` is the book's `cover.version`: the route
    /// ignores the parameter, and it is what stops a replaced cover being
    /// answered from a cache.
    func coverRequest(id: String, size: String = "full", version: String? = nil) -> URLRequest {
        var items = [URLQueryItem(name: "size", value: size)]
        if let version { items.append(URLQueryItem(name: "v", value: version)) }
        return request(path: "api/books/\(id)/cover", query: items)
    }

    func cover(id: String, size: String = "full", version: String? = nil) async throws -> Data {
        try await sendBytes(coverRequest(id: id, size: size, version: version))
    }

    /// The book's bytes, by id and **format** — never by path, which the wire
    /// deliberately does not carry (invariant 2).
    func fileRequest(id: String, format: String) -> URLRequest {
        request(path: "api/books/\(id)/file", query: [URLQueryItem(name: "format", value: format)])
    }

    /// Downloads a book to a temporary file the caller owns, and reports the bytes.
    ///
    /// **Resumable** (decided 2026-12-10). The bytes go into `partials` as they
    /// arrive, and the next attempt — this call's own retry, or a later call given
    /// the same store — asks only for the rest, with `Range: bytes=<have>-`. A `206`
    /// is trusted only when its `Content-Range` starts at the bytes held and names
    /// the total the first response gave (`PartialDownloads` says why the total is
    /// all there is to check). A `416`, or a range that does not match, throws the
    /// partial away and starts from zero once more; a second refusal is the error.
    /// Cancelling keeps the partial for the next call.
    ///
    /// Three attempts, as before. A transfer that drops after bytes arrived is
    /// retried; one that fails before any arrived is retried only when the status
    /// says to (`isRetryable`), as before — a Mac that is off is not asked three
    /// times over a connection timeout each.
    func download(
        id: String,
        format: String,
        partials: PartialDownloads = .temporary()
    ) async throws -> (file: URL, bytes: Int) {
        var attempt = 0
        var restarted = false
        while true {
            try Task.checkCancellation()
            let kept = partials.existing(id: id, format: format)
            var request = fileRequest(id: id, format: format)
            if let kept, kept.have > 0 {
                request.setValue("bytes=\(kept.have)-", forHTTPHeaderField: "Range")
            }
            let outcome = await FileStream.run(session: session, request: request) { response in
                try Self.openPartial(response, kept: kept, partials: partials, id: id, format: format)
            }
            if Task.isCancelled { throw CancellationError() }

            var failure: ClientError
            // Whether to ask again: what the status says, or — for a transport error,
            // which `isRetryable` would always call worth it — only when bytes came
            var retry: Bool? = nil
            let status = outcome.response?.statusCode
            if outcome.error is RangeMismatch || (outcome.error == nil && status == 416) {
                partials.discard(id: id, format: format)
                if restarted { throw ClientError.rangeNotSatisfiable }
                restarted = true
                continue
            } else if let error = outcome.error as? ClientError {
                failure = error
            } else if let error = outcome.error as? URLError {
                failure = .unreachable(error.localizedDescription)
                retry = outcome.written > 0
            } else if let error = outcome.error {
                // Not the network's: a file that could not be written, which asking again will not fix
                throw error
            } else if let http = outcome.response, status == 200 || status == 206 {
                let bytesURL = partials.bytesURL(id: id, format: format)
                let size = (try? FileManager.default.attributesOfItem(atPath: bytesURL.path)[.size] as? Int) ?? 0
                let expected = status == 206 ? kept?.total : Int(http.expectedContentLength)
                if let expected, expected >= 0, size != expected {
                    // The connection closed cleanly, short of the end: a drop like any other
                    failure = .unreachable("the transfer ended at \(size) of \(expected) bytes")
                    retry = true
                } else {
                    return (try partials.finish(id: id, format: format), size)
                }
            } else if let http = outcome.response {
                failure = .server
                do {
                    try Self.mapStatus(http, body: outcome.body)
                } catch let error as ClientError {
                    failure = error
                }
            } else {
                failure = .unreachable("no HTTP response")
                retry = false
            }
            if retry ?? failure.isRetryable, attempt < 2 {
                attempt += 1
                try await Task.sleep(for: .seconds(retryDelay(failure) ?? 1))
                continue
            }
            throw failure
        }
    }

    /// A resumed range that cannot be trusted onto the partial: start over.
    private struct RangeMismatch: Error {}

    /// Where a response's body goes: a fresh partial for a `200`, the end of the
    /// kept one for a `206` whose range fits it, memory for anything else.
    private static func openPartial(
        _ response: HTTPURLResponse,
        kept: PartialDownload?,
        partials: PartialDownloads,
        id: String,
        format: String
    ) throws -> FileHandle? {
        switch response.statusCode {
        case 200:
            let url = try partials.begin(id: id, format: format, total: Int(response.expectedContentLength))
            return try FileHandle(forWritingTo: url)
        case 206:
            guard
                let kept,
                let range = ContentRange(response.value(forHTTPHeaderField: "Content-Range")),
                range.start == kept.have, range.total == kept.total
            else { throw RangeMismatch() }
            let handle = try FileHandle(forWritingTo: kept.url)
            try handle.seekToEnd()
            return handle
        default:
            return nil
        }
    }

    /// `GET /api/books/{id}/file?format=reflow`, polled to its end.
    ///
    /// Not `download`: that treats any 2xx as the file, and a reflow `202` is
    /// "still running" with a JSON progress body. Here 200 is the book, 202 reports
    /// progress and asks again after `Retry-After` (clamped to 1…10 s, default 2),
    /// 422 is the Mac's settled refusal, and every other status keeps its ordinary
    /// meaning through `mapStatus`. `deadline` counts the pauses *requested*, not
    /// wall time, so a test with an instant `pause` ends a stuck pass at once.
    func downloadReflow(
        id: String,
        deadline: Duration = .seconds(25 * 60),
        pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onProgress: @MainActor @Sendable (ReflowProgress) -> Void
    ) async throws -> (file: URL, bytes: Int) {
        var waited: Duration = .zero
        var busyRetries = 0
        while true {
            try Task.checkCancellation()
            let temporary: URL
            let http: HTTPURLResponse
            do {
                let (file, response) = try await session.download(for: fileRequest(id: id, format: "reflow"))
                guard let r = response as? HTTPURLResponse else {
                    try? FileManager.default.removeItem(at: file)
                    throw ClientError.unreachable("no HTTP response")
                }
                temporary = file
                http = r
            } catch let error as ClientError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw ClientError.unreachable(error.localizedDescription)
            }

            switch http.statusCode {
            case 200:
                let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? Int) ?? nil
                return (temporary, size ?? 0)
            case 202:
                let body = try? Data(contentsOf: temporary)
                try? FileManager.default.removeItem(at: temporary)
                let state = body.flatMap { try? JSONDecoder().decode(ReflowProgress.self, from: $0) }
                    ?? ReflowProgress(phase: "start", completed: 0, total: 0)
                await onProgress(state)
                busyRetries = 0
                try await wait(Self.reflowDelay(http), waited: &waited, deadline: deadline, pause: pause)
            case 422:
                let body = try? Data(contentsOf: temporary)
                try? FileManager.default.removeItem(at: temporary)
                let reason = body.flatMap { try? JSONDecoder().decode(CannotReflowPayload.self, from: $0) }?.reason
                throw ClientError.cannotReflow(reason ?? "the Mac gave no reason")
            default:
                let body = try? Data(contentsOf: temporary)
                try? FileManager.default.removeItem(at: temporary)
                var failure: ClientError = .server
                do {
                    try Self.mapStatus(http, body: body)
                    failure = .unreachable("unexpected status \(http.statusCode)")
                } catch let error as ClientError {
                    failure = error
                }
                guard failure.isRetryable, busyRetries < 2 else { throw failure }
                busyRetries += 1
                try await wait(retryDelay(failure) ?? 1, waited: &waited, deadline: deadline, pause: pause)
            }
        }
    }

    /// The next poll's delay: the Mac's `Retry-After`, held to 1…10 s, 2 s when absent.
    private static func reflowDelay(_ http: HTTPURLResponse) -> TimeInterval {
        min(max(retryAfter(http) ?? 2, 1), 10)
    }

    private func wait(
        _ seconds: TimeInterval,
        waited: inout Duration,
        deadline: Duration,
        pause: @Sendable (Duration) async throws -> Void
    ) async throws {
        let delay = Duration.seconds(seconds)
        try await pause(delay)
        waited += delay
        if waited >= deadline {
            throw ClientError.unreachable("the Mac did not finish preparing this book in time")
        }
    }

    // MARK: The one write

    /// `PUT /api/books/{id}/reading` — the report that makes a position travel.
    ///
    /// `at` is the phone's own clock, and it belongs on the wire **only for a
    /// report that was queued**: the contract says so, and the Mac's D6 compares it
    /// against the row's `reading_updated_at`. A live read passes `nil` so the
    /// server's clock is the truth — which is what stops a phone whose clock is
    /// behind from having its own report refused as stale.
    ///
    /// The reply is `200` whether or not the report was applied: `applied: false`
    /// is the stale refusal, and it is an answer rather than a failure.
    func reportReading(id: String, percent: Double, at: Date? = nil) async throws -> ReadingResult {
        let request = request(
            path: "api/books/\(id)/reading",
            method: "PUT",
            body: try Self.readingBody(percent: percent, at: at)
        )
        return try await sendJSON(request)
    }

    // MARK: The second write — a book the phone sends

    /// `POST /api/books?format=&filename=` — the book's **bytes as the body**,
    /// which is the shape the contract asks for ("not JSON, and not
    /// `multipart/form-data`"): the client already holds the file, and the body is
    /// the file.
    ///
    /// **The body is a file the session reads (`upload(for:fromFile:)`), never
    /// `httpBody`.** A `Data` body is an in-memory upload: it reads correctly, and
    /// it dies on the phone with the library's own worst case — the Mac's census
    /// measured a 528 MiB EPUB — while a simulator run on a seed book shows
    /// nothing. R1 measured the two against each other.
    ///
    /// `Content-Type` is deliberately **absent**. The contract says it is not read
    /// ("the bytes are the body, and `Content-Type` is not read"), and the answer
    /// to "what is this?" is already the `format` parameter, which the route
    /// trusts, plus the `filename` it names the row by.
    func uploadBook(file: URL, format: String, filename: String) async throws -> ImportResult {
        let request = Self.uploadRequest(base: base, token: token, format: format, filename: filename)
        do {
            let (data, response) = try await session.upload(for: request, fromFile: file)
            try Self.check(response, body: data)
            do {
                return try JSONDecoder().decode(ImportResult.self, from: data)
            } catch let error as ContractError {
                throw ClientError.decoding(error)
            } catch let error as DecodingError {
                throw ClientError.decoding(Self.contractError(from: error))
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ClientError {
            throw error
        } catch {
            throw ClientError.unreachable((error as NSError).localizedDescription)
        }
    }

    /// The upload's request, composed where a case can read it: the two parameters
    /// the contract requires, the bearer header, and **nothing else** — no body
    /// (the bytes travel as the session's file), no `Content-Type`, and no
    /// invented header. `filename` is the wire's parameter name and is the name
    /// the Mac titles the row by when the import finds no metadata of its own, so
    /// it travels exactly as the file is named on the phone.
    static func uploadRequest(base: URL, token: String, format: String, filename: String) -> URLRequest {
        request(
            base: base,
            token: token,
            path: "api/books",
            query: [
                URLQueryItem(name: "format", value: format),
                URLQueryItem(name: "filename", value: filename),
            ],
            method: "POST"
        )
    }

    // MARK: Ask

    /// How long a stream may be silent before `URLSession` gives up on it. The Mac writes a
    /// `: ping` comment every 15 s while a model thinks, so three of them missed is a dead
    /// connection, not a slow model.
    static let askIdleTimeout: TimeInterval = 45

    /// The ask route's request, composed where a case can read it.
    static func askRequest(base: URL, token: String, request: AskRequest) throws -> URLRequest {
        var urlRequest = Self.request(
            base: base, token: token, path: "api/ai/ask", method: "POST", body: try request.body())
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        urlRequest.timeoutInterval = askIdleTimeout
        return urlRequest
    }

    /// `POST /api/ai/ask`, as a stream of events.
    ///
    /// **The stream finishes only after a terminal event.** A `done` or an `error` event is the
    /// Mac saying it is finished; bytes that simply stop are the Mac quitting, the tailnet
    /// dropping or the app being backgrounded, and report as `unreachable`. Cancelling the task
    /// that consumes the stream closes the connection, which the Mac reads as the reader leaving.
    /// A consumer-side cancel ends the stream cleanly (no thrown error), so a caller that cancelled
    /// must not treat that end as a completed answer. Reading stops at the first terminal event;
    /// whatever follows it on the wire is never read.
    ///
    /// The bytes are framed one **line** at a time rather than through `AsyncBytes.lines`, which
    /// drops blank lines — and a blank line is what ends an event.
    func ask(_ request: AskRequest) -> AsyncThrowingStream<AskEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try Self.askRequest(base: base, token: token, request: request)
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else {
                        throw ClientError.unreachable("no HTTP response")
                    }
                    if !(200..<300).contains(http.statusCode) {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count >= 4096 { break }
                        }
                        try Self.mapStatus(http, body: body)
                        throw ClientError.server
                    }

                    var parser = SSEParser()
                    var line = Data()
                    var terminal = false
                    // The first terminal event is the end: stop reading there rather than at EOF, so a
                    // Mac that holds the connection open after `done` does not turn a finished answer
                    // into a 45 s wait and an `unreachable`, and nothing after it is yielded or decoded.
                    reading: for try await byte in bytes {
                        line.append(byte)
                        guard byte == 0x0A else { continue }
                        let text = String(decoding: line, as: UTF8.self)
                        line.removeAll(keepingCapacity: true)
                        for frame in parser.push(text) {
                            guard let event = try AskEvent.decode(name: frame.event, data: Data(frame.data.utf8))
                            else { continue }
                            continuation.yield(event)
                            switch event {
                            case .done, .error: terminal = true
                            default: break
                            }
                            if terminal { break reading }
                        }
                    }
                    guard terminal else {
                        throw ClientError.unreachable("the answer stopped arriving before the Mac finished it")
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let error as URLError where error.code == .cancelled {
                    // A cancelled URLSession task throws this, not CancellationError.
                    continuation.finish(throwing: CancellationError())
                } catch let error as ClientError {
                    continuation.finish(throwing: error)
                } catch let error as ContractError {
                    continuation.finish(throwing: ClientError.decoding(error))
                } catch let error as DecodingError {
                    continuation.finish(throwing: ClientError.decoding(Self.contractError(from: error)))
                } catch {
                    continuation.finish(throwing: ClientError.unreachable((error as NSError).localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Plumbing

    private func sendJSON<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await perform(request)
        try Self.check(response, body: data)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch let error as ContractError {
            throw ClientError.decoding(error)
        } catch let error as DecodingError {
            throw ClientError.decoding(Self.contractError(from: error))
        }
    }

    private func sendBytes(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await perform(request)
        try Self.check(response, body: data)
        return data
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ClientError.unreachable((error as NSError).localizedDescription)
        }
    }

    static func check(_ response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ClientError.unreachable("no HTTP response") }
        try mapStatus(http, body: body)
    }

    static func mapStatus(_ http: HTTPURLResponse, body: Data?) throws {
        guard !(200..<300).contains(http.statusCode) else { return }
        let payload = body.flatMap { try? JSONDecoder().decode(APIErrorPayload.self, from: $0) }
        switch http.statusCode {
        case 400: throw ClientError.badRequest(payload?.error)
        case 401: throw ClientError.unauthorized
        case 404: throw ClientError.notFound
        case 413: throw ClientError.tooLarge
        case 416: throw ClientError.rangeNotSatisfiable
        case 500: throw ClientError.server
        case 503:
            let retry = retryAfter(http)
            if payload?.error == "ai unavailable" {
                let reason = body.flatMap { try? JSONDecoder().decode(AIUnavailablePayload.self, from: $0) }?.reason
                throw ClientError.aiUnavailable(reason ?? "no model is set on the Mac")
            }
            if payload?.error == "library offline" { throw ClientError.libraryOffline(retryAfter: retry) }
            throw ClientError.busy(retryAfter: retry)
        default:
            throw ClientError.unreachable("unexpected status \(http.statusCode)")
        }
    }

    static func retryAfter(_ http: HTTPURLResponse) -> TimeInterval? {
        // `TimeInterval("nan")` and `("inf")` parse, `Duration.seconds(.nan)` traps, and a
        // negative value would lower a caller's running total: none of them is a delay.
        http.value(forHTTPHeaderField: "Retry-After")
            .flatMap(TimeInterval.init)
            .flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    private func retryDelay(_ error: ClientError) -> TimeInterval? {
        switch error {
        case let .busy(retryAfter), let .libraryOffline(retryAfter): retryAfter
        default: nil
        }
    }

    /// A `DecodingError` from a payload that never reached our `StrictObject`
    /// (a wrong type at the root, a truncated body) said in the contract's terms.
    static func contractError(from error: DecodingError) -> ContractError {
        switch error {
        case let .keyNotFound(key, context):
            .missingField(key.stringValue, at: context.codingPath.map(\.stringValue).joined(separator: "."))
        case let .typeMismatch(_, context), let .valueNotFound(_, context):
            .malformedField(
                context.codingPath.last?.stringValue ?? "payload",
                at: context.codingPath.map(\.stringValue).joined(separator: "."),
                value: context.debugDescription
            )
        case let .dataCorrupted(context):
            .malformedField("payload", at: context.codingPath.map(\.stringValue).joined(separator: "."), value: context.debugDescription)
        @unknown default:
            .malformedField("payload", at: "", value: String(describing: error))
        }
    }
}

/// The body of the one write, spelled by hand so that **absence is real
/// absence**: synthesized `Codable` would leave this to `encodeIfPresent`'s own
/// behaviour, and the contract's distinction between "no `at`" (a live read) and
/// "`at` present" (a queued report) is the whole of D6's client half.
private struct ReadingRequestBody: Encodable {
    let percent: Double
    let at: String?

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: AnyCodingKey.self)
        try container.encode(percent, forKey: AnyCodingKey("percent"))
        try container.encodeIfPresent(at, forKey: AnyCodingKey("at"))
    }
}

/// The place route's body: one member and no more — `{"to":"top"}`.
private struct MoveRequestBody: Encodable {
    let to: String
}
