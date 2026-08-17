import XCTest
@testable import ZebraCore

final class YouTubeMetadataTests: XCTestCase {

    func testVideoIdFromEveryUrlShapeTheStaticPayloadSends() {
        XCTAssertEqual(YouTubeVideoID.extract(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeVideoID.extract(from: "https://youtu.be/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(YouTubeVideoID.extract(from: "https://www.youtube.com/embed/dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        XCTAssertEqual(
            YouTubeVideoID.extract(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=30s"),
            "dQw4w9WgXcQ"
        )
    }

    func testAnUnparseableUrlYieldsNoIdAndNoThumbnail() {
        XCTAssertNil(YouTubeVideoID.extract(from: ""))
        XCTAssertNil(YouTubeVideoID.thumbnailURL(for: "https://www.youtube.com/watch"))
    }

    func testThumbnailIsDerivedWithoutARequest() {
        XCTAssertEqual(
            YouTubeVideoID.thumbnailURL(for: "https://youtu.be/abc12345678"),
            "https://img.youtube.com/vi/abc12345678/hqdefault.jpg"
        )
    }

    func testOEmbedDecodesItsSnakeCaseFields() throws {
        let json = Data("""
        {"title":"Official Trailer","author_name":"A24","thumbnail_url":"https://i.ytimg.com/x.jpg"}
        """.utf8)
        let metadata = try JSONDecoder().decode(YouTubeMetadata.self, from: json)
        XCTAssertEqual(metadata.title, "Official Trailer")
        XCTAssertEqual(metadata.authorName, "A24")
        XCTAssertEqual(metadata.thumbnailUrl, "https://i.ytimg.com/x.jpg")
    }

    func testAMissingFieldIsNilRatherThanAThrow() throws {
        let metadata = try JSONDecoder().decode(YouTubeMetadata.self, from: Data("{}".utf8))
        XCTAssertNil(metadata.title)
        XCTAssertNil(metadata.authorName)
    }
}
