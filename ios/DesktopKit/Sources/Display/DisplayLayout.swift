import Foundation

/// One monitor on the remote host, as the host reports it in its peer info
/// (x, y, width, height, name, online, cursor_embedded). Coordinates are in
/// the host's virtual-desktop pixel space and may be negative.
public struct DisplayInfo: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: Int
    public var name: String
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    /// Host-side scale factor (for example 2.0 on a Retina panel). Informational.
    public var scale: Double
    public var online: Bool
    public var cursorEmbedded: Bool

    public init(id: Int, name: String = "", x: Int, y: Int, width: Int, height: Int,
                scale: Double = 1, online: Bool = true, cursorEmbedded: Bool = false) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.scale = scale
        self.online = online
        self.cursorEmbedded = cursorEmbedded
    }

    enum CodingKeys: String, CodingKey {
        case id, name, x, y, width, height, scale, online
        case cursorEmbedded = "cursor_embedded"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        x = try c.decode(Int.self, forKey: .x)
        y = try c.decode(Int.self, forKey: .y)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 1
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? true
        cursorEmbedded = try c.decodeIfPresent(Bool.self, forKey: .cursorEmbedded) ?? false
    }

    /// Frame in host coordinates.
    public var frame: RemoteRect {
        RemoteRect(x: Double(x), y: Double(y), width: Double(width), height: Double(height))
    }

    /// Name to show in pickers.
    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Screen \(id + 1)" : trimmed
    }

    public var resolutionText: String { "\(width) × \(height)" }
}

/// The arrangement of the host's monitors.
///
/// Only online displays with a positive size take part (unless
/// includeOffline is set). Host order is preserved.
public struct DisplayLayout: Equatable, Sendable {
    public let displays: [DisplayInfo]

    public init(displays: [DisplayInfo], includeOffline: Bool = false) {
        self.displays = displays.filter { (includeOffline || $0.online) && $0.width > 0 && $0.height > 0 }
    }

    public static let empty = DisplayLayout(displays: [])

    public var isEmpty: Bool { displays.isEmpty }
    public var isMultiMonitor: Bool { displays.count > 1 }

    /// Smallest rectangle containing every display, in host coordinates.
    public var boundingBox: RemoteRect {
        guard let first = displays.first else { return .zero }
        return displays.dropFirst().reduce(first.frame) { $0.union($1.frame) }
    }

    /// Display frames shifted so the bounding box starts at (0, 0).
    public var normalizedFrames: [Int: RemoteRect] {
        let origin = boundingBox.origin
        return Dictionary(displays.map { ($0.id, $0.frame.offsetBy(dx: -origin.x, dy: -origin.y)) },
                          uniquingKeysWith: { first, _ in first })
    }

    public func normalizedFrame(for id: Int) -> RemoteRect? { normalizedFrames[id] }

    public func display(id: Int) -> DisplayInfo? { displays.first { $0.id == id } }

    public func display(containing point: RemotePoint) -> DisplayInfo? {
        displays.first { $0.frame.contains(point) }
    }

    public func nearestDisplay(to point: RemotePoint) -> DisplayInfo? {
        displays.min { $0.frame.distanceSquared(to: point) < $1.frame.distanceSquared(to: point) }
    }

    /// Displays ordered left to right, then top to bottom, for pickers.
    public var orderedDisplays: [DisplayInfo] {
        displays.sorted { ($0.x, $0.y, $0.id) < ($1.x, $1.y, $1.id) }
    }

    /// The display at the host origin, or the first display.
    public var primaryDisplayID: Int? {
        display(containing: .zero)?.id ?? displays.first?.id
    }
}
