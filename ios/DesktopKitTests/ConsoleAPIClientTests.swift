import XCTest
@testable import DesktopKit

final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    var status = 200
    var body = Data()
    var responseURL: URL?
    private(set) var lastRequest: URLRequest?

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastRequest = request
        let url = responseURL ?? request.url!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (body, response)
    }
}

struct FixedHeaders: AccessCredentialProvider {
    let headers: [String: String]
    func accessHeaders() async throws -> [String: String] { headers }
}

final class ConsoleAPIClientTests: XCTestCase {
    let base = URL(string: "https://console.example.test")!

    func testDecodesWrappedPeerList() async throws {
        let transport = MockHTTPTransport()
        transport.body = Data("""
        {"data":[
          {"id":"123456789","alias":"Office","hostname":"office-pc","platform":"Windows","online":true},
          {"id":"222333444","hostname":"mac-mini","platform":"Mac OS"}
        ],"total":2}
        """.utf8)
        let client = ConsoleAPIClient(baseURL: base, transport: transport)
        let peers = try await client.fetchPeers()
        XCTAssertEqual(peers.count, 2)
        XCTAssertEqual(peers[0], Peer(id: "123456789", alias: "Office", hostname: "office-pc", platform: .windows, online: true))
        XCTAssertEqual(peers[1].platform, .macOS)
        XCTAssertFalse(peers[1].online)
        XCTAssertEqual(peers[1].displayName, "mac-mini")
    }

    func testDecodesBareArray() async throws {
        let transport = MockHTTPTransport()
        transport.body = Data(#"[{"id":"555666777","platform":"Linux","online":true}]"#.utf8)
        let client = ConsoleAPIClient(baseURL: base, transport: transport)
        let peers = try await client.fetchPeers()
        XCTAssertEqual(peers.map(\.id), ["555666777"])
        XCTAssertEqual(peers.first?.platform, .linux)
        XCTAssertEqual(peers.first?.displayName, "555666777")
    }

    func testRequestCarriesAccessHeadersAndToken() async throws {
        let transport = MockHTTPTransport()
        transport.body = Data("[]".utf8)
        let client = ConsoleAPIClient(baseURL: base, transport: transport,
                                      access: FixedHeaders(headers: ["X-Test-Access": "placeholder"]))
        await client.setSession(LoginSession(username: "user", accessToken: "test-token"))
        _ = try await client.fetchPeers()
        let request = try XCTUnwrap(transport.lastRequest)
        XCTAssertEqual(request.url?.path, "/api/peers")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Test-Access"), "placeholder")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
    }

    func testStatusErrors() async throws {
        let cases: [(Int, ConsoleAPIError)] = [
            (401, .notAuthenticated), (403, .accessRequired), (500, .httpStatus(500))
        ]
        for (status, expected) in cases {
            let transport = MockHTTPTransport()
            transport.status = status
            let client = ConsoleAPIClient(baseURL: base, transport: transport)
            do {
                _ = try await client.fetchPeers()
                XCTFail("Expected \(expected) for \(status)")
            } catch let error as ConsoleAPIError {
                XCTAssertEqual(error, expected)
            }
        }
    }

    func testRedirectToAccessLoginIsDetected() async throws {
        let transport = MockHTTPTransport()
        transport.body = Data("<html>login</html>".utf8)
        transport.responseURL = URL(string: "https://team.access.example.test/login")
        let client = ConsoleAPIClient(baseURL: base, transport: transport)
        do {
            _ = try await client.fetchPeers()
            XCTFail("Expected accessRequired")
        } catch let error as ConsoleAPIError {
            XCTAssertEqual(error, .accessRequired)
        }
    }

    func testUnreadableBodyIsDecodingError() async throws {
        let transport = MockHTTPTransport()
        transport.body = Data("{\"unexpected\":true}".utf8)
        let client = ConsoleAPIClient(baseURL: base, transport: transport)
        do {
            _ = try await client.fetchPeers()
            XCTFail("Expected decoding error")
        } catch ConsoleAPIError.decoding {
            // expected
        }
    }

    func testLoginIsStubbed() async throws {
        let client = ConsoleAPIClient(baseURL: base, transport: MockHTTPTransport())
        do {
            _ = try await client.login(username: "a", password: "b")
            XCTFail("Expected notImplemented")
        } catch ConsoleAPIError.notImplemented {
            // expected
        }
    }
}

@MainActor
final class MachineListViewModelTests: XCTestCase {
    func testRefreshSortsOnlineFirst() async {
        let viewModel = MachineListViewModel(api: MockConsoleAPI())
        await viewModel.refresh()
        XCTAssertEqual(viewModel.filteredPeers.map(\.displayName), ["Build box", "Office PC", "studio-mac"])
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(viewModel.hasLoaded)
    }

    func testSearchMatchesNameHostAndSpacedID() async {
        let viewModel = MachineListViewModel(api: MockConsoleAPI())
        await viewModel.refresh()
        viewModel.query = "studio"
        XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["987654321"])
        viewModel.query = "123 456"
        XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["123456789"])
        viewModel.query = "build-01"
        XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["555000111"])
    }

    func testErrorIsShown() async {
        let viewModel = MachineListViewModel(api: MockConsoleAPI(error: ConsoleAPIError.accessRequired))
        await viewModel.refresh()
        XCTAssertTrue(viewModel.peers.isEmpty)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testRefreshIfNeededLoadsOnce() async {
        let api = MockConsoleAPI()
        let viewModel = MachineListViewModel(api: api)
        await viewModel.refreshIfNeeded()
        await viewModel.refreshIfNeeded()
        XCTAssertEqual(api.fetchCount, 1)
    }
}
