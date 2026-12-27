import XCTest

@testable import Musaeum

/// **Tapping an author shows every book that person wrote** — the Mac's own
/// `filterByAuthor`, over the contract's `coAuthor`. The rules and the model's half
/// are decided here; the tap itself is a frame.
///
/// `nonisolated` on the stub helpers for `LibraryPagingTests`' recorded reason.
@MainActor
final class AuthorFilterTests: XCTestCase {
    private let base = URL(string: "http://127.0.0.1:8788")!

    private nonisolated func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: AuthorFilterTests.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private nonisolated func stub(total: Int = 2) throws {
        let health = try fixture("health")
        let shelves = try fixture("shelves")
        let golden = try JSONSerialization.jsonObject(with: fixture("library")) as! [String: Any]
        let book = (golden["books"] as! [[String: Any]])[0]
        let pages = try (0..<total).map { offset -> Data in
            var page = golden
            var one = book
            one["id"] = "b\(offset)"
            page["books"] = [one]
            page["total"] = total
            page["offset"] = offset
            return try JSONSerialization.data(withJSONObject: page)
        }
        StubURLProtocol.configure { request in
            guard let url = request.url else { return StubURLProtocol.Response(status: 500) }
            if url.path.hasSuffix("/api/health") { return StubURLProtocol.Response(body: health) }
            if url.path.hasSuffix("/api/shelves") { return StubURLProtocol.Response(body: shelves) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = items.first { $0.name == "offset" }?.value.flatMap(Int.init) ?? 0
            return StubURLProtocol.Response(body: pages[offset])
        }
    }

    private func makeModel(sort: LibrarySort = .default) -> LibraryModel {
        LibraryModel(
            client: MusaeumClient(base: base, token: "t", session: StubURLProtocol.session()),
            sort: sort,
            pipeline: CoverPipeline(session: StubURLProtocol.session())
        )
    }

    private func libraryQueries() -> [[URLQueryItem]] {
        StubURLProtocol.requests.compactMap(\.url)
            .filter { $0.path.hasSuffix("/api/library") }
            .map { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems ?? [] }
    }

    // MARK: The payload

    func testAuthorNamesDecodeAndAnOlderMacReadsAsNone() throws {
        let data = try fixture("book")
        XCTAssertEqual(try JSONDecoder().decode(ContractBook.self, from: data).authorNames, ["James S. A. Corey"])

        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object["authorNames"] = nil
        let older = try JSONDecoder().decode(ContractBook.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(older.authorNames, [], "no names means nothing to tap: that Mac would ignore the filter")
        XCTAssertEqual(older.author, "James S. A. Corey")
    }

    // MARK: The filter

    func testANameTravelsWholeAsOneParameter() {
        let filters = LibraryFilters(coAuthor: "William Strixrud, PhD")
        XCTAssertEqual(filters.queryItems, [URLQueryItem(name: "coAuthor", value: "William Strixrud, PhD")])
        XCTAssertEqual(filters.selectedCount, 1)
    }

    func testTheBarNamesTheAuthor() {
        var filters = LibraryFilters(coAuthor: "Terry Pratchett")
        XCTAssertEqual(filters.barLabel, "Author: Terry Pratchett")
        filters.toggle(LibraryFilters.Format.epub)
        XCTAssertEqual(filters.barLabel, "Author: Terry Pratchett + 1 more filter")
        filters.toggle(ReadingStatus.unread)
        XCTAssertEqual(filters.barLabel, "Author: Terry Pratchett + 2 more filters")
        filters.coAuthor = nil
        XCTAssertEqual(filters.barLabel, "2 filters on")
        filters.toggle(ReadingStatus.unread)
        XCTAssertEqual(filters.barLabel, "1 filter on")
    }

    func testTheProbeEncodingRoundTrips() {
        let filters = LibraryFilters(coAuthor: "Pratchett, Terry")
        XCTAssertEqual(filters.probeEncoding, "coauthor=Pratchett, Terry")
        let parsed = LibraryFilters.probe(filters.probeEncoding)
        XCTAssertEqual(parsed.filters, filters)
        XCTAssertEqual(parsed.ignored, [])
    }

    // MARK: The model

    func testShowingAnAuthorReplacesEveryOtherNarrowingAndRestoresTheSort() async throws {
        try stub()
        let shelf = try XCTUnwrap(JSONDecoder().decode(Shelves.self, from: fixture("shelves")).shelves.first)
        let mine = LibrarySort(field: .author, direction: .desc)
        let model = makeModel(sort: mine)
        await model.openShelf(shelf)
        await model.search("dune")
        await model.toggle(ReadingStatus.reading)

        await model.showAuthor("Terry Pratchett")

        XCTAssertNil(model.query.shelf)
        XCTAssertNil(model.query.term)
        XCTAssertEqual(model.query.sort, mine)
        XCTAssertEqual(model.filters, LibraryFilters(coAuthor: "Terry Pratchett"))
        let last = try XCTUnwrap(libraryQueries().last)
        XCTAssertEqual(last.first { $0.name == "coAuthor" }?.value, "Terry Pratchett")
        XCTAssertFalse(last.contains { ["q", "shelf", "readStatus"].contains($0.name) })
    }

    func testTheAuthorRidesOnEveryPageUntilCleared() async throws {
        try stub()
        let model = makeModel()
        await model.showAuthor("Terry Pratchett")
        await model.loadNextPageIfNeeded(current: try XCTUnwrap(model.books.last))
        XCTAssertEqual(model.books.map(\.id), ["b0", "b1"])
        XCTAssertEqual(libraryQueries().map { $0.first { $0.name == "coAuthor" }?.value }, ["Terry Pratchett", "Terry Pratchett"])

        await model.clearFilters()
        XCTAssertFalse(try XCTUnwrap(libraryQueries().last).contains { $0.name == "coAuthor" })
    }

    func testTheAuthorAlreadyShownAsksForNothing() async throws {
        try stub()
        let model = makeModel()
        await model.showAuthor("Terry Pratchett")
        let before = StubURLProtocol.requests.count
        await model.showAuthor("Terry Pratchett")
        XCTAssertEqual(StubURLProtocol.requests.count, before)
    }
}
