import Foundation

/// A point in either remote-desktop pixels or local view points, depending on context.
public struct RemotePoint: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = RemotePoint(x: 0, y: 0)
}

public struct RemoteSize: Equatable, Hashable, Codable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public static let zero = RemoteSize(width: 0, height: 0)
}

/// An axis-aligned rectangle. Platform-neutral so layout logic is testable anywhere.
public struct RemoteRect: Equatable, Hashable, Codable, Sendable {
    public var origin: RemotePoint
    public var size: RemoteSize

    public init(origin: RemotePoint, size: RemoteSize) {
        self.origin = origin
        self.size = size
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(origin: RemotePoint(x: x, y: y), size: RemoteSize(width: width, height: height))
    }

    public static let zero = RemoteRect(x: 0, y: 0, width: 0, height: 0)

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }
    public var width: Double { size.width }
    public var height: Double { size.height }
    public var isEmpty: Bool { size.width <= 0 || size.height <= 0 }

    /// Half-open containment: the right and bottom edges belong to the neighbour.
    public func contains(_ point: RemotePoint) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
    }

    public func union(_ other: RemoteRect) -> RemoteRect {
        if isEmpty { return other }
        if other.isEmpty { return self }
        let x0 = Swift.min(minX, other.minX)
        let y0 = Swift.min(minY, other.minY)
        let x1 = Swift.max(maxX, other.maxX)
        let y1 = Swift.max(maxY, other.maxY)
        return RemoteRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    public func offsetBy(dx: Double, dy: Double) -> RemoteRect {
        RemoteRect(x: minX + dx, y: minY + dy, width: width, height: height)
    }

    /// The point inside this rectangle closest to "point".
    public func clamped(_ point: RemotePoint) -> RemotePoint {
        let lastX = Swift.max(minX, maxX - 1)
        let lastY = Swift.max(minY, maxY - 1)
        return RemotePoint(x: Swift.min(Swift.max(point.x, minX), lastX),
                           y: Swift.min(Swift.max(point.y, minY), lastY))
    }

    /// Squared distance from "point" to this rectangle (0 when inside).
    public func distanceSquared(to point: RemotePoint) -> Double {
        let dx = Swift.max(minX - point.x, 0, point.x - maxX)
        let dy = Swift.max(minY - point.y, 0, point.y - maxY)
        return dx * dx + dy * dy
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

public extension RemotePoint {
    init(_ point: CGPoint) { self.init(x: Double(point.x), y: Double(point.y)) }
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

public extension RemoteSize {
    init(_ size: CGSize) { self.init(width: Double(size.width), height: Double(size.height)) }
    var cgSize: CGSize { CGSize(width: width, height: height) }
}

public extension RemoteRect {
    init(_ rect: CGRect) { self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height)) }
    var cgRect: CGRect { CGRect(x: minX, y: minY, width: width, height: height) }
}
#endif
