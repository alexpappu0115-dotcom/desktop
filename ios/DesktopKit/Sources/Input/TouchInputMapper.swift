import Foundation

/// A recognised touch gesture, in view points.
public enum TouchGesture: Equatable, Sendable {
    /// One-finger tap: left click.
    case tap(RemotePoint)
    /// Two-finger tap: right click.
    case twoFingerTap(RemotePoint)
    /// Long press then move: left-button drag.
    case dragBegan(RemotePoint)
    case dragChanged(RemotePoint)
    case dragEnded(RemotePoint)
    /// Two-finger pan: incremental translation since the last update.
    case scroll(translationX: Double, translationY: Double)
    case scrollEnded
}

/// Turns touch gestures into mouse events. Pinch-zoom and one-finger panning
/// are local view operations and are handled by CoordinateMapper instead.
public struct TouchInputMapper: Equatable, Sendable {
    /// View points of finger travel per wheel notch.
    public var scrollStep: Double
    /// When true, content follows the finger (finger down scrolls up).
    public var naturalScrolling: Bool

    private var remainderX: Double = 0
    private var remainderY: Double = 0

    public init(scrollStep: Double = 24, naturalScrolling: Bool = true) {
        self.scrollStep = scrollStep
        self.naturalScrolling = naturalScrolling
    }

    public mutating func events(for gesture: TouchGesture, using mapper: CoordinateMapper) -> [InputEvent] {
        switch gesture {
        case .tap(let point):
            return click(.left, at: mapper.remotePoint(forViewPoint: point))
        case .twoFingerTap(let point):
            return click(.right, at: mapper.remotePoint(forViewPoint: point))
        case .dragBegan(let point):
            guard let p = Self.pixel(mapper.clampedRemotePoint(forViewPoint: point)) else { return [] }
            return [.mouseMove(x: p.x, y: p.y), .mouseDown(button: .left, x: p.x, y: p.y)]
        case .dragChanged(let point):
            guard let p = Self.pixel(mapper.clampedRemotePoint(forViewPoint: point)) else { return [] }
            return [.mouseMove(x: p.x, y: p.y)]
        case .dragEnded(let point):
            guard let p = Self.pixel(mapper.clampedRemotePoint(forViewPoint: point)) else { return [] }
            return [.mouseMove(x: p.x, y: p.y), .mouseUp(button: .left, x: p.x, y: p.y)]
        case .scroll(let dx, let dy):
            guard scrollStep > 0 else { return [] }
            remainderX += dx
            remainderY += dy
            let stepsX = Int(remainderX / scrollStep)
            let stepsY = Int(remainderY / scrollStep)
            remainderX -= Double(stepsX) * scrollStep
            remainderY -= Double(stepsY) * scrollStep
            guard stepsX != 0 || stepsY != 0 else { return [] }
            let sign = naturalScrolling ? 1 : -1
            return [.scroll(deltaX: stepsX * sign, deltaY: stepsY * sign)]
        case .scrollEnded:
            remainderX = 0
            remainderY = 0
            return []
        }
    }

    private func click(_ button: MouseButton, at point: RemotePoint?) -> [InputEvent] {
        guard let p = Self.pixel(point) else { return [] }
        return [.mouseMove(x: p.x, y: p.y),
                .mouseDown(button: button, x: p.x, y: p.y),
                .mouseUp(button: button, x: p.x, y: p.y)]
    }

    static func pixel(_ point: RemotePoint?) -> (x: Int, y: Int)? {
        guard let point, point.x.isFinite, point.y.isFinite else { return nil }
        return (Int(point.x.rounded(.down)), Int(point.y.rounded(.down)))
    }
}
