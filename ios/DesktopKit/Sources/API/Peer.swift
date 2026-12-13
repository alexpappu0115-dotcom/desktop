import Foundation

public enum PeerPlatform: String, Codable, CaseIterable, Sendable {
    case windows, macOS, linux, android, iOS, unknown

    public init(rawPlatform: String?) {
        switch rawPlatform?.lowercased().trimmingCharacters(in: .whitespaces) {
        case "windows": self = .windows
        case "mac os", "macos", "mac", "darwin", "osx": self = .macOS
        case "linux": self = .linux
        case "android": self = .android
        case "ios", "ipados": self = .iOS
        default: self = .unknown
        }
    }

    public var title: String {
        switch self {
        case .windows: return "Windows"
        case .macOS: return "macOS"
        case .linux: return "Linux"
        case .android: return "Android"
        case .iOS: return "iOS"
        case .unknown: return "Unknown"
        }
    }

    /// SF Symbol for lists.
    public var symbolName: String {
        switch self {
        case .windows: return "pc"
        case .macOS: return "desktopcomputer"
        case .linux: return "server.rack"
        case .android, .iOS: return "iphone"
        case .unknown: return "display"
        }
    }
}

/// A machine in the console's address book.
public struct Peer: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public var alias: String?
    public var hostname: String?
    public var username: String?
    public var platform: PeerPlatform
    public var online: Bool

    public init(id: String, alias: String? = nil, hostname: String? = nil, username: String? = nil,
                platform: PeerPlatform = .unknown, online: Bool = false) {
        self.id = id
        self.alias = alias
        self.hostname = hostname
        self.username = username
        self.platform = platform
        self.online = online
    }

    enum CodingKeys: String, CodingKey {
        case id, alias, hostname, username, platform, online
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        alias = try c.decodeIfPresent(String.self, forKey: .alias)
        hostname = try c.decodeIfPresent(String.self, forKey: .hostname)
        username = try c.decodeIfPresent(String.self, forKey: .username)
        platform = PeerPlatform(rawPlatform: try c.decodeIfPresent(String.self, forKey: .platform))
        online = (try? c.decodeIfPresent(Bool.self, forKey: .online)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(alias, forKey: .alias)
        try c.encodeIfPresent(hostname, forKey: .hostname)
        try c.encodeIfPresent(username, forKey: .username)
        try c.encode(platform.rawValue, forKey: .platform)
        try c.encode(online, forKey: .online)
    }

    /// Alias, then hostname, then ID.
    public var displayName: String {
        for candidate in [alias, hostname] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return id
    }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        if id.contains(PeerID.normalize(q)) { return true }
        return [alias, hostname, username].compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

/// Accepts {"data": [...], "total": n} or a bare array.
public struct PeerListResponse: Decodable, Sendable {
    public let peers: [Peer]
    public let total: Int?

    enum CodingKeys: String, CodingKey { case data, total }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let array = try? single.decode([Peer].self) {
            peers = array
            total = array.count
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        peers = try c.decode([Peer].self, forKey: .data)
        total = try c.decodeIfPresent(Int.self, forKey: .total)
    }
}
