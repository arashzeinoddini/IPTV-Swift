import XCTest
@testable import ZebraCore

/// Envelope + pagination decoding (spec T1.2 §6, bullets 3, 4, 9).
final class EnvelopeTests: XCTestCase {
    // MARK: - 3. Missing `results`

    func testMissingResultsDecodesToNilWithoutThrowing() throws {
        let body = Data(#"{"status":200,"success":false,"message":"nope"}"#.utf8)

        let response = try JSONDecoder().decode(APIResponse<CurrentUserData>.self, from: body)

        XCTAssertEqual(response.status, 200)
        XCTAssertFalse(response.success)
        XCTAssertEqual(response.message, "nope")
        XCTAssertNil(response.results)
    }

    // MARK: - 4. `message` as an array, `status` absent

    func testMessageArrayIsJoinedAndMissingStatusIsNil() throws {
        let data = try ModelFixture.data("message_array", area: "Common")

        let response = try JSONDecoder().decode(APIStatusResponse.self, from: data)

        XCTAssertNil(response.status)
        XCTAssertTrue(response.success)
        XCTAssertEqual(response.message, "Trial started, Enjoy")
    }

    func testMessageArrayIsJoinedForEveryEnvelopeVariant() throws {
        let data = try ModelFixture.data("message_array", area: "Common")

        let dataEnvelope = try JSONDecoder().decode(APIResponse<[String]>.self, from: data)
        XCTAssertEqual(dataEnvelope.message, "Trial started, Enjoy")
        XCTAssertNil(dataEnvelope.status)
        XCTAssertNil(dataEnvelope.results)

        let rawEnvelope = try JSONDecoder().decode(APIRawResultsResponse<[String]>.self, from: data)
        XCTAssertEqual(rawEnvelope.message, "Trial started, Enjoy")
        XCTAssertNil(rawEnvelope.status)
        XCTAssertNil(rawEnvelope.results)
    }

    // MARK: - 9. Pagination is a sibling of `data`

    func testPaginatedEnvelopeDecodesDataAndPagination() throws {
        let data = try ModelFixture.data("paginated_envelope", area: "Common")

        let response = try JSONDecoder().decode(APIResponse<[String]>.self, from: data)

        XCTAssertTrue(response.success)
        XCTAssertEqual(response.results?.data, ["a", "b", "c"])
        XCTAssertEqual(response.results?.pagination?.page, 2)
        XCTAssertEqual(response.results?.pagination?.total, 7)
        XCTAssertEqual(response.results?.pagination?.totalItems, 63)
        XCTAssertEqual(response.results?.pagination?.perPage, 10)
        XCTAssertEqual(response.results?.pagination?.hasNext, true)
        XCTAssertEqual(
            response.results?.pagination,
            Pagination(page: 2, perPage: 10, totalItems: 63, total: 7, hasNext: true)
        )
    }
}

// MARK: - Shared fixture loader

/// Loads JSON fixtures from `Tests/ZebraCoreTests/Fixtures/<Area>/<name>.json`.
///
/// The candidate list tolerates SwiftPM flattening the resource hierarchy in the built test bundle.
enum ModelFixture {
    static func data(_ name: String, area: String) throws -> Data {
        let candidates = [
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/\(area)"),
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: area),
            Bundle.module.url(forResource: name, withExtension: "json")
        ]
        let url = try XCTUnwrap(
            candidates.compactMap { $0 }.first,
            "fixture \(area)/\(name).json not found in the test bundle"
        )
        return try Data(contentsOf: url)
    }
}
