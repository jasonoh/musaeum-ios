import XCTest

@testable import Musaeum

/// Resumable downloads (decided 2026-12-10): a dropped transfer keeps its bytes,
/// the next attempt asks for the rest with `Range`, and a `206` is stitched on only
/// when its `Content-Range` fits what is held — the start and the total.
final class ResumableDownloadTests: XCTestCase {
    private let base = URL(string: "http://100.64.0.1:8788")!
    /// The Mac's book route always names its type. Without one the session holds a
    /// response back to sniff its first 512 bytes, so a drop before then delivers
    /// nothing at all — a stub artefact, not the wire's behaviour.
    private static let epubType = "application/epub+zip"
    private let book = Data((0..<10).map { UInt8($0 + 0x41) }) // "ABCDEFGHIJ"
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        directories = []
        super.tearDown()
    }

    private func partials() -> PartialDownloads {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("resume-\(UUID().uuidString)", isDirectory: true)
        directories.append(directory)
        return PartialDownloads(directory: directory)
    }

    private func client(_ handler: @escaping (URLRequest) -> StubURLProtocol.Response) -> MusaeumClient {
        StubURLProtocol.configure(handler)
        return MusaeumClient(base: base, token: "test-token", session: StubURLProtocol.session())
    }

    private func range(_ request: URLRequest) -> String? { request.value(forHTTPHeaderField: "Range") }

    private func whole(_ body: Data) -> StubURLProtocol.Response {
        .init(status: 200, headers: ["Content-Length": "\(body.count)"], body: body)
    }

    private func tail(from start: Int, of body: Data, total: Int? = nil) -> StubURLProtocol.Response {
        let total = total ?? body.count
        return .init(
            status: 206,
            headers: ["Content-Range": "bytes \(start)-\(body.count - 1)/\(total)", "Content-Length": "\(body.count - start)"],
            body: body.subdata(in: start..<body.count)
        )
    }

    /// A partial already on disk, as an earlier call would have left it.
    private func seed(_ store: PartialDownloads, have: Int, total: Int) throws {
        let url = try store.begin(id: "abc", format: "epub", total: total)
        try book.prefix(have).write(to: url)
    }

    // MARK: The client

    func testADroppedTransferKeepsItsBytesAndTheRetryAsksOnlyForTheRest() async throws {
        let store = partials()
        let client = client { [book] request in
            if request.value(forHTTPHeaderField: "Range") == nil {
                return .init(status: 200, headers: ["Content-Length": "10", "Content-Type": Self.epubType], chunks: [book.prefix(4)], dropsAfterBody: true)
            }
            return .init(status: 206, headers: ["Content-Range": "bytes 4-9/10", "Content-Type": Self.epubType], body: book.suffix(6))
        }
        let (file, bytes) = try await client.download(id: "abc", format: "epub", partials: store)
        XCTAssertEqual(StubURLProtocol.requests.map(range), [nil, "bytes=4-"])
        XCTAssertEqual(try Data(contentsOf: file), book)
        XCTAssertEqual(bytes, 10)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), [],
                       "a finished book leaves neither half of its partial")
    }

    /// After a refused range the fresh download drops twice and still finishes:
    /// the refusal is a restart, not one of the three tries. Were the range taken on
    /// trust, the stitched file's wrong size would be caught only as a drop — and that
    /// drop would spend the try the last leg needs.
    private func restartThatDropsTwice(_ body: Data, refused: StubURLProtocol.Response) -> MusaeumClient {
        let type = Self.epubType
        let total = body.count
        return client { request in
            switch request.value(forHTTPHeaderField: "Range") {
            case "bytes=4-":
                return refused
            case nil:
                return .init(status: 200, headers: ["Content-Length": "\(total)", "Content-Type": type],
                             chunks: [body.prefix(5)], dropsAfterBody: true)
            case "bytes=5-":
                return .init(status: 206, headers: ["Content-Range": "bytes 5-\(total - 1)/\(total)", "Content-Type": type],
                             chunks: [body.subdata(in: 5..<7)], dropsAfterBody: true)
            default:
                return .init(status: 206, headers: ["Content-Range": "bytes 7-\(total - 1)/\(total)", "Content-Type": type],
                             body: body.subdata(in: 7..<total))
            }
        }
    }

    func testARangeWithAnotherTotalStartsOverWithoutSpendingATry() async throws {
        let store = partials()
        try seed(store, have: 4, total: 10)
        let grown = book + Data([0x4B, 0x4C])
        var refused = tail(from: 4, of: grown)
        refused.headers["Content-Type"] = Self.epubType
        let client = restartThatDropsTwice(grown, refused: refused)
        let (file, _) = try await client.download(id: "abc", format: "epub", partials: store)
        XCTAssertEqual(StubURLProtocol.requests.map(range), ["bytes=4-", nil, "bytes=5-", "bytes=7-"])
        XCTAssertEqual(try Data(contentsOf: file), grown)
    }

    func testARangeStartingElsewhereStartsOverWithoutSpendingATry() async throws {
        let store = partials()
        try seed(store, have: 4, total: 10)
        var refused = tail(from: 0, of: book)
        refused.headers["Content-Type"] = Self.epubType
        let client = restartThatDropsTwice(book, refused: refused)
        let (file, _) = try await client.download(id: "abc", format: "epub", partials: store)
        XCTAssertEqual(StubURLProtocol.requests.map(range), ["bytes=4-", nil, "bytes=5-", "bytes=7-"])
        XCTAssertEqual(try Data(contentsOf: file), book)
    }

    func testA416StartsOverOnceAndASecondIsTheError() async throws {
        let store = partials()
        try seed(store, have: 4, total: 10)
        let client = client { _ in .init(status: 416, headers: ["Content-Range": "bytes */3"]) }
        do {
            _ = try await client.download(id: "abc", format: "epub", partials: store)
            XCTFail("a second 416 should be the error")
        } catch let error as ClientError {
            XCTAssertEqual(error, .rangeNotSatisfiable)
        }
        XCTAssertEqual(StubURLProtocol.requests.map(range), ["bytes=4-", nil])
        XCTAssertNil(store.existing(id: "abc", format: "epub"))
    }

    func testACleanCloseShortOfTheLengthIsADrop() async throws {
        let store = partials()
        let client = client { [self] request in
            range(request) == nil
                ? .init(status: 200, headers: ["Content-Length": "10", "Content-Type": Self.epubType], body: book.prefix(6))
                : tail(from: 6, of: book)
        }
        let (file, _) = try await client.download(id: "abc", format: "epub", partials: store)
        XCTAssertEqual(StubURLProtocol.requests.map(range), [nil, "bytes=6-"])
        XCTAssertEqual(try Data(contentsOf: file), book)
    }

    func testThreeDropsGiveUpAndKeepEveryByte() async throws {
        let store = partials()
        let client = client { [book] request in
            switch request.value(forHTTPHeaderField: "Range") {
            case nil:
                return .init(status: 200, headers: ["Content-Length": "10", "Content-Type": Self.epubType], chunks: [book.prefix(3)], dropsAfterBody: true)
            case "bytes=3-":
                return .init(status: 206, headers: ["Content-Range": "bytes 3-9/10", "Content-Type": Self.epubType], chunks: [book.subdata(in: 3..<6)], dropsAfterBody: true)
            default:
                return .init(status: 206, headers: ["Content-Range": "bytes 6-9/10", "Content-Type": Self.epubType], chunks: [book.subdata(in: 6..<8)], dropsAfterBody: true)
            }
        }
        do {
            _ = try await client.download(id: "abc", format: "epub", partials: store)
            XCTFail("three drops should give up")
        } catch let error as ClientError {
            guard case .unreachable = error else { return XCTFail("expected unreachable, got \(error)") }
        }
        XCTAssertEqual(StubURLProtocol.requests.map(range), [nil, "bytes=3-", "bytes=6-"])
        let kept = try XCTUnwrap(store.existing(id: "abc", format: "epub"))
        XCTAssertEqual(kept.have, 8)
        XCTAssertEqual(kept.total, 10)
        XCTAssertEqual(try Data(contentsOf: kept.url), book.prefix(8))
    }

    func testAMacThatCannotBeReachedIsAskedOnce() async throws {
        let client = client { _ in .init(failsToConnect: true) }
        do {
            _ = try await client.download(id: "abc", format: "epub", partials: partials())
            XCTFail("no connection should fail")
        } catch is ClientError {}
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    // MARK: The screen

    @MainActor
    func testTheDetailScreenSaysWhatItKept() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "book", withExtension: "json"))
        let payload = try Data(contentsOf: url)
        let contract = try JSONDecoder().decode(ContractBook.self, from: payload)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("resume-detail-\(UUID().uuidString)")
        directories.append(root)
        let downloads = DownloadStore(root: root)
        StubURLProtocol.configure { [book] request in
            guard request.url?.path.hasSuffix("/file") == true else { return .init(status: 200, body: payload) }
            if request.value(forHTTPHeaderField: "Range") == nil {
                return .init(status: 200, headers: ["Content-Length": "10", "Content-Type": Self.epubType], chunks: [book.prefix(4)], dropsAfterBody: true)
            }
            return .init(status: 206, headers: ["Content-Range": "bytes 4-9/10", "Content-Type": Self.epubType], dropsAfterBody: true)
        }
        let client = MusaeumClient(base: base, token: "test-token", session: StubURLProtocol.session())
        let model = BookDetailModel(client: client, downloads: downloads)
        await model.download(contract)
        guard case let .failed(message) = model.transfer else { return XCTFail("expected a failure, got \(model.transfer)") }
        XCTAssertTrue(message.hasSuffix(" — 4 bytes of 10 bytes kept; Download picks up from there"), message)
        XCTAssertFalse(downloads.isDownloaded(contract.id))
    }

    // MARK: The store

    func testAPartialUntouchedForAWeekIsNotResumed() throws {
        let store = partials()
        try seed(store, have: 4, total: 10)
        XCTAssertNotNil(store.existing(id: "abc", format: "epub", now: Date().addingTimeInterval(6 * 24 * 3600)))
        XCTAssertNil(store.existing(id: "abc", format: "epub", now: Date().addingTimeInterval(8 * 24 * 3600)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.bytesURL(id: "abc", format: "epub").path))
    }

    func testTheLaunchSweepTakesStaleAndHalfPairsAndLeavesTheRest() throws {
        let store = partials()
        let manager = FileManager.default
        _ = try store.begin(id: "fresh", format: "epub", total: 10)
        let old = try store.begin(id: "old", format: "epub", total: 10)
        try manager.setAttributes([.modificationDate: Date().addingTimeInterval(-8 * 24 * 3600)], ofItemAtPath: old.path)
        let orphan = try store.begin(id: "orphan", format: "epub", total: 10)
        try manager.removeItem(at: orphan.deletingPathExtension().appendingPathExtension("total"))
        store.sweep()
        let left = try manager.contentsOfDirectory(atPath: store.directory.path).sorted()
        XCTAssertEqual(left, ["fresh.epub.part", "fresh.epub.total"])
    }

    func testContentRangeReadsOnlyTheShapeA206Carries() {
        XCTAssertEqual(ContentRange("bytes 4-9/10"), ContentRange("bytes 4-9/10"))
        XCTAssertEqual(ContentRange("bytes 4-9/10")?.start, 4)
        XCTAssertEqual(ContentRange("bytes 4-9/10")?.total, 10)
        XCTAssertNil(ContentRange("bytes */10"))
        XCTAssertNil(ContentRange("bytes 9-4/10"))
        XCTAssertNil(ContentRange("bytes 4-10/10"))
        XCTAssertNil(ContentRange(nil))
    }

    func testTheFailureSaysWhatWasKept() {
        let kept = PartialDownload(url: URL(fileURLWithPath: "/x"), have: 312_000_000, total: 528_000_000)
        XCTAssertEqual(DownloadProgressText.kept(kept), " — 312 MB of 528 MB kept; Download picks up from there")
    }
}
