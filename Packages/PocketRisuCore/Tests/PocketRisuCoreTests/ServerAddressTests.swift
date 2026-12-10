import XCTest
@testable import PocketRisuCore

final class ServerAddressTests: XCTestCase {
    func testAddsSchemeAndDefaultPort() {
        XCTAssertEqual(ServerAddress.normalize("192.168.0.5")?.absoluteString, "http://192.168.0.5:6001")
    }

    func testKeepsHttpsWithoutPort() {
        XCTAssertEqual(ServerAddress.normalize("https://laptop.tail1234.ts.net")?.absoluteString,
                       "https://laptop.tail1234.ts.net")
    }

    func testKeepsExplicitPort() {
        XCTAssertEqual(ServerAddress.normalize("http://laptop:8080/")?.absoluteString, "http://laptop:8080")
    }

    func testTrimsWhitespace() {
        XCTAssertEqual(ServerAddress.normalize("  10.0.0.2  ")?.absoluteString, "http://10.0.0.2:6001")
    }

    func testRejectsEmptyAndGarbage() {
        XCTAssertNil(ServerAddress.normalize(""))
        XCTAssertNil(ServerAddress.normalize("http://"))
    }
}
