import XCTest
@testable import DesktopKit

final class ServerConfigTests: XCTestCase {
    func testProductionValues() {
        let config = ServerConfig.production
        XCTAssertEqual(config.idServerAddress, "159.89.36.32:52155")
        XCTAssertEqual(config.relayAddress, "159.89.36.32:50485")
        XCTAssertEqual(config.consoleAPIBaseURL.host, "desktopc.alexfromfl.com")
        XCTAssertEqual(config.serverPublicKey, "PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E=")
        XCTAssertEqual(config.serverPublicKeyData?.count, 32)
        XCTAssertTrue(config.isValid, config.validationErrors.joined(separator: " "))
    }

    func testInvalidValuesAreReported() {
        var config = ServerConfig.production
        config.serverPublicKey = "not-a-key"
        config.idServerPort = 0
        config.consoleAPIBaseURL = URL(string: "http://example.com")!
        XCTAssertFalse(config.isValid)
        XCTAssertEqual(config.validationErrors.count, 3)
        XCTAssertNil(config.serverPublicKeyData)
    }

    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(ServerConfig.production)
        let decoded = try JSONDecoder().decode(ServerConfig.self, from: data)
        XCTAssertEqual(decoded, .production)
    }
}
