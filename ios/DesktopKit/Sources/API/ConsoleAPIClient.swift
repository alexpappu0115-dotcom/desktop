import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LoginSession: Equatable, Sendable {
    public var username: String
    public var accessToken: String

    public init(username: String, accessToken: String) {
        self.username = username
        self.accessToken = accessToken
    }
}

public enum ConsoleAPIError: Error, Equatable, Sendable {
    case notImplemented(String)
    case notAuthenticated
    /// Cloudflare Access stopped the request (redirect to its login, or 403).
    case accessRequired
    case httpStatus(Int)
    case decoding(String)
    case invalidResponse
}

/// The web console API. Protocol so views and tests can use a mock.
public protocol ConsoleAPI: Sendable {
    func login(username: String, password: String) async throws -> LoginSession
    func fetchPeers() async throws -> [Peer]
}

/// Supplies headers that get a request through Cloudflare Access.
///
/// TODO: implement one of:
/// - Service token: send CF-Access-Client-Id and CF-Access-Client-Secret.
///   The values are secrets. They must be loaded at runtime (for example
///   from the Keychain after a one-time setup) and never committed.
/// - Interactive login: open the Access login page in an
///   ASWebAuthenticationSession and keep the CF_Authorization cookie.
public protocol AccessCredentialProvider: Sendable {
    func accessHeaders() async throws -> [String: String]
}

/// No Access credentials. Requests reach Access and are refused.
public struct NoAccessCredentials: AccessCredentialProvider {
    public init() {}
    public func accessHeaders() async throws -> [String: String] { [:] }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ConsoleAPIError.invalidResponse }
        return (data, http)
    }
}

public enum ConsoleEndpoint {
    /// Address-book style peer list. Confirm against the console before shipping.
    public static let peers = "api/peers"
    public static let login = "api/login"
}

public actor ConsoleAPIClient: ConsoleAPI {
    public let baseURL: URL
    private let transport: HTTPTransport
    private let access: AccessCredentialProvider
    private var session: LoginSession?

    public init(baseURL: URL,
                transport: HTTPTransport = URLSessionTransport(),
                access: AccessCredentialProvider = NoAccessCredentials()) {
        self.baseURL = baseURL
        self.transport = transport
        self.access = access
    }

    public func setSession(_ session: LoginSession?) {
        self.session = session
    }

    /// TODO: POST ConsoleEndpoint.login with username, password and a device
    /// UUID; store the returned access token in the Keychain, never on disk.
    public func login(username: String, password: String) async throws -> LoginSession {
        throw ConsoleAPIError.notImplemented("Console sign-in")
    }

    public func fetchPeers() async throws -> [Peer] {
        let request = try await makeRequest(path: ConsoleEndpoint.peers)
        let (data, response) = try await transport.send(request)
        try validate(response)
        do {
            return try JSONDecoder().decode(PeerListResponse.self, from: data).peers
        } catch {
            throw ConsoleAPIError.decoding(String(describing: error))
        }
    }

    func makeRequest(path: String, method: String = "GET") async throws -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in try await access.accessHeaders() {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func validate(_ response: HTTPURLResponse) throws {
        if let host = response.url?.host, host != baseURL.host {
            throw ConsoleAPIError.accessRequired
        }
        switch response.statusCode {
        case 200..<300: return
        case 401: throw ConsoleAPIError.notAuthenticated
        case 302, 303, 403: throw ConsoleAPIError.accessRequired
        default: throw ConsoleAPIError.httpStatus(response.statusCode)
        }
    }
}

/// In-memory console for previews and tests.
public final class MockConsoleAPI: ConsoleAPI, @unchecked Sendable {
    public var peers: [Peer]
    public var error: Error?
    public private(set) var fetchCount = 0

    public init(peers: [Peer] = MockConsoleAPI.samplePeers, error: Error? = nil) {
        self.peers = peers
        self.error = error
    }

    public func login(username: String, password: String) async throws -> LoginSession {
        if let error { throw error }
        return LoginSession(username: username, accessToken: "mock")
    }

    public func fetchPeers() async throws -> [Peer] {
        fetchCount += 1
        if let error { throw error }
        return peers
    }

    public static let samplePeers: [Peer] = [
        Peer(id: "123456789", alias: "Office PC", hostname: "office-pc", platform: .windows, online: true),
        Peer(id: "987654321", hostname: "studio-mac", platform: .macOS, online: false),
        Peer(id: "555000111", alias: "Build box", hostname: "build-01", platform: .linux, online: true)
    ]
}
