import Foundation

/// How the client reaches a host after rendezvous.
public enum ConnectionRoute: Equatable, Sendable {
    /// Hole punch succeeded; talk to the host directly.
    case direct(host: String, port: Int)
    /// Go through the relay server, pairing on a UUID issued by the ID server.
    case relay(host: String, port: Int, uuid: String)
}

public enum RendezvousError: Error, Equatable, Sendable {
    case peerOffline
    case peerNotFound
    case serverKeyMismatch
    case notImplemented(String)
}

/// Talks to the ID (rendezvous) server to find a host and a route to it.
public protocol RendezvousClient: Sendable {
    /// Register this client with the ID server (keep-alive).
    func registerSelf() async throws
    /// Ask the ID server for a route to a host.
    func requestRoute(to peerID: String) async throws -> ConnectionRoute
}

/// Placeholder until the rendezvous protocol is implemented. It does no
/// network I/O and always answers with a relay route built from the config.
///
/// TODO: rendezvous protocol (protobuf messages, length-prefixed over TCP,
/// plain datagrams over UDP), against config.idServerAddress:
/// - RegisterPeer / RegisterPk keep-alives over UDP.
/// - PunchHoleRequest { id, nat_type, licence_key = config.serverPublicKey,
///   conn_type } over TCP; handle PunchHoleResponse (peer address, failure:
///   offline / ID not found) and RelayResponse.
/// - UDP hole punching to the peer's address with a short timeout.
/// - Fallback: RequestRelay { id, uuid, relay_server } and connect to
///   config.relayAddress with the same UUID.
/// - Verify the server's signed responses with config.serverPublicKeyData.
public struct StubRendezvousClient: RendezvousClient {
    public let config: ServerConfig

    public init(config: ServerConfig) {
        self.config = config
    }

    public func registerSelf() async throws {
        // TODO: RegisterPeer keep-alive.
    }

    public func requestRoute(to peerID: String) async throws -> ConnectionRoute {
        guard PeerID.isValid(peerID) else { throw RendezvousError.peerNotFound }
        return .relay(host: config.relayHost, port: config.relayPort, uuid: UUID().uuidString)
    }
}
