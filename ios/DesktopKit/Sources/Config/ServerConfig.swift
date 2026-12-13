import Foundation

/// Connection settings for the self-hosted desktop servers.
///
/// Everything in this type is public information. Passwords, tokens, Access
/// service credentials and signing material must never be added here or
/// anywhere else in the repository.
public struct ServerConfig: Equatable, Hashable, Codable, Sendable {
    /// Host of the ID (rendezvous) server.
    public var idServerHost: String
    /// Port of the ID (rendezvous) server.
    public var idServerPort: Int
    /// Host of the relay server, used when a direct connection is not possible.
    public var relayHost: String
    /// Port of the relay server.
    public var relayPort: Int
    /// Base URL of the web console API. It sits behind Cloudflare Access.
    public var consoleAPIBaseURL: URL
    /// Base64-encoded Ed25519 public key of the ID server, used to verify the
    /// server during the rendezvous handshake. This is a public key.
    public var serverPublicKey: String

    public init(
        idServerHost: String,
        idServerPort: Int,
        relayHost: String,
        relayPort: Int,
        consoleAPIBaseURL: URL,
        serverPublicKey: String
    ) {
        self.idServerHost = idServerHost
        self.idServerPort = idServerPort
        self.relayHost = relayHost
        self.relayPort = relayPort
        self.consoleAPIBaseURL = consoleAPIBaseURL
        self.serverPublicKey = serverPublicKey
    }

    /// The production servers.
    public static let production = ServerConfig(
        idServerHost: "159.89.36.32",
        idServerPort: 52155,
        relayHost: "159.89.36.32",
        relayPort: 50485,
        consoleAPIBaseURL: URL(string: "https://desktopc.alexfromfl.com")!,
        serverPublicKey: "PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E="
    )

    /// "host:port" of the ID server.
    public var idServerAddress: String { "\(idServerHost):\(idServerPort)" }

    /// "host:port" of the relay server.
    public var relayAddress: String { "\(relayHost):\(relayPort)" }

    /// The decoded public key, or nil when it is not 32 bytes of valid base64.
    public var serverPublicKeyData: Data? {
        guard let data = Data(base64Encoded: serverPublicKey), data.count == 32 else { return nil }
        return data
    }

    /// Human-readable problems with this configuration. Empty when valid.
    public var validationErrors: [String] {
        var errors: [String] = []
        let validPorts = 1...65535
        if idServerHost.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("ID server host is empty.") }
        if !validPorts.contains(idServerPort) { errors.append("ID server port is out of range.") }
        if relayHost.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("Relay host is empty.") }
        if !validPorts.contains(relayPort) { errors.append("Relay port is out of range.") }
        if consoleAPIBaseURL.scheme?.lowercased() != "https" { errors.append("Console URL must use HTTPS.") }
        if serverPublicKeyData == nil { errors.append("Server public key is not a valid 32-byte key.") }
        return errors
    }

    public var isValid: Bool { validationErrors.isEmpty }
}
