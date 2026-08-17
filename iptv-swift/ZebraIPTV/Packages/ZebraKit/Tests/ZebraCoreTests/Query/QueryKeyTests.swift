import XCTest
@testable import ZebraCore

/// `QueryKey` (T1.7a §5.1–§5.3): prefix matching, hashing, and the sugar.
final class QueryKeyTests: XCTestCase {

    // MARK: - 1. hasPrefix is order-sensitive and component-wise

    func testHasPrefixIsOrderSensitiveAndComponentWise() {
        XCTAssertTrue(QueryKey(["favorites", "page=1"]).hasPrefix(QueryKey(["favorites"])))
        XCTAssertFalse(
            QueryKey(["live-categories", "favorites"]).hasPrefix(QueryKey(["favorites"])),
            "a matching component in a later position is not a prefix"
        )

        // A component is never matched partially.
        XCTAssertFalse(QueryKey(["favorites", "page=1"]).hasPrefix(QueryKey(["fav"])))
        // A longer prefix than the key cannot match.
        XCTAssertFalse(QueryKey(["favorites"]).hasPrefix(QueryKey(["favorites", "page=1"])))
        // Reflexive, and the empty prefix matches everything (the whole-cache sweep).
        XCTAssertTrue(QueryKey(["favorites"]).hasPrefix(QueryKey(["favorites"])))
        XCTAssertTrue(QueryKey(["favorites"]).hasPrefix(QueryKey([])))
    }

    // MARK: - 2. Equality and hashing

    func testEqualityAndHashing() {
        XCTAssertEqual(QueryKey(["content-versions", "movie", "1"]), QueryKey(["content-versions", "movie", "1"]))

        var set: Set<QueryKey> = []
        set.insert(QueryKey(["a", "b"]))
        set.insert(QueryKey(["a", "b"]))
        XCTAssertEqual(set.count, 1, "equal keys must collide in a Set")

        // Component boundaries are part of the identity — no joining.
        XCTAssertNotEqual(QueryKey(["a", "b"]), QueryKey(["ab"]))
        set.insert(QueryKey(["ab"]))
        XCTAssertEqual(set.count, 2)

        // KI-7 by construction: an id can only ever be a String, so `1` and `"1"` cannot diverge.
        XCTAssertEqual(
            QueryKey(["content-versions", "movie", String(1)]),
            QueryKey(["content-versions", "movie", "1"])
        )
    }

    // MARK: - 3. Sugar

    func testArrayLiteralVariadicAndAppending() {
        let literal: QueryKey = ["favorites", "page=1"]
        XCTAssertEqual(literal.components, ["favorites", "page=1"])
        XCTAssertEqual(QueryKey("favorites", "page=1"), literal)
        XCTAssertEqual(QueryKey(["favorites"]).appending("page=1"), literal)
        XCTAssertEqual(QueryKey(["favorites"]).appending(["page=1", "perPage=100"]).components,
                       ["favorites", "page=1", "perPage=100"])
        XCTAssertEqual(literal.description, "favorites/page=1")

        // The well-known namespaces carry the web client's exact first components.
        XCTAssertEqual(QueryKeys.feedCollectionItems.components, ["feed-collection-items"])
        XCTAssertEqual(QueryKeys.seriesSeasonsVersions.appending("42").components,
                       ["series-seasons-versions", "42"])
    }
}
