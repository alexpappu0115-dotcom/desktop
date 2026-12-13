import Foundation

/// How the session view presents the host's monitors.
public enum DisplayMode: Equatable, Hashable, Sendable {
    /// Every monitor in one canvas arranged like the host.
    case allScreens
    /// One monitor at a time.
    case single(displayID: Int)

    public var kind: DisplayModeKind {
        switch self {
        case .allScreens: return .allScreens
        case .single: return .singleScreen
        }
    }
}

public enum DisplayModeKind: String, CaseIterable, Identifiable, Sendable {
    case allScreens
    case singleScreen

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allScreens: return "All screens"
        case .singleScreen: return "Single screen"
        }
    }
}

/// Local zoom and scroll state of the session canvas, in view points.
public struct Viewport: Equatable, Sendable {
    public static let minimumZoom: Double = 1
    public static let maximumZoom: Double = 8

    public var size: RemoteSize
    /// User zoom on top of aspect-fit. 1 means the content fits the view.
    public var zoom: Double
    /// Scroll offset of the zoomed content, in view points.
    public var pan: RemotePoint

    public init(size: RemoteSize, zoom: Double = 1, pan: RemotePoint = .zero) {
        self.size = size
        self.zoom = zoom
        self.pan = pan
    }
}

/// Maps between local view points and host coordinates for a layout,
/// display mode and viewport.
///
/// The content (all monitors, or one) is aspect-fitted into the view,
/// centred when smaller than the view, multiplied by the user zoom and
/// scrolled by the pan offset.
public struct CoordinateMapper: Equatable, Sendable {
    public let layout: DisplayLayout
    public let mode: DisplayMode
    public private(set) var viewport: Viewport

    public init(layout: DisplayLayout, mode: DisplayMode, viewport: Viewport) {
        self.layout = layout
        self.mode = mode
        self.viewport = viewport
        self.viewport.zoom = Self.clampZoom(viewport.zoom)
        clampPan()
    }

    /// The single display being shown, when the mode is single and the display exists.
    public var focusedDisplay: DisplayInfo? {
        if case .single(let id) = mode { return layout.display(id: id) }
        return nil
    }

    /// Displays drawn in the current mode.
    public var visibleDisplays: [DisplayInfo] {
        if let display = focusedDisplay { return [display] }
        return layout.displays
    }

    /// Host-space rectangle that is fitted into the view.
    public var contentRect: RemoteRect {
        focusedDisplay?.frame ?? layout.boundingBox
    }

    /// View points per host pixel at zoom 1.
    public var fitScale: Double {
        let content = contentRect
        guard content.width > 0, content.height > 0,
              viewport.size.width > 0, viewport.size.height > 0 else { return 0 }
        return Swift.min(viewport.size.width / content.width, viewport.size.height / content.height)
    }

    /// View points per host pixel, including zoom.
    public var scale: Double { fitScale * viewport.zoom }

    public var renderedSize: RemoteSize {
        RemoteSize(width: contentRect.width * scale, height: contentRect.height * scale)
    }

    private var centeringInset: RemotePoint {
        let rendered = renderedSize
        return RemotePoint(x: Swift.max(0, (viewport.size.width - rendered.width) / 2),
                           y: Swift.max(0, (viewport.size.height - rendered.height) / 2))
    }

    /// Top-left of the content in view coordinates.
    public var contentOrigin: RemotePoint {
        let inset = centeringInset
        return RemotePoint(x: inset.x - viewport.pan.x, y: inset.y - viewport.pan.y)
    }

    public var maximumPan: RemotePoint {
        let rendered = renderedSize
        return RemotePoint(x: Swift.max(0, rendered.width - viewport.size.width),
                           y: Swift.max(0, rendered.height - viewport.size.height))
    }

    // MARK: View -> host

    /// Host point under a view point, without any bounds check.
    public func unclampedRemotePoint(forViewPoint point: RemotePoint) -> RemotePoint? {
        let s = scale
        guard s > 0 else { return nil }
        let content = contentRect
        let origin = contentOrigin
        return RemotePoint(x: content.minX + (point.x - origin.x) / s,
                           y: content.minY + (point.y - origin.y) / s)
    }

    /// Host point under a view point, or nil when the point is outside every
    /// visible display (letterbox bars, or gaps between monitors).
    public func remotePoint(forViewPoint point: RemotePoint) -> RemotePoint? {
        guard let remote = unclampedRemotePoint(forViewPoint: point) else { return nil }
        guard visibleDisplays.contains(where: { $0.frame.contains(remote) }) else { return nil }
        return remote
    }

    /// Host point under a view point, pulled onto the nearest visible display.
    /// Used while dragging so the pointer never leaves the desktop.
    public func clampedRemotePoint(forViewPoint point: RemotePoint) -> RemotePoint? {
        guard let remote = unclampedRemotePoint(forViewPoint: point) else { return nil }
        let nearest = visibleDisplays.min {
            $0.frame.distanceSquared(to: remote) < $1.frame.distanceSquared(to: remote)
        }
        guard let display = nearest else { return nil }
        return display.frame.clamped(remote)
    }

    /// The display under a view point.
    public func display(atViewPoint point: RemotePoint) -> DisplayInfo? {
        guard let remote = remotePoint(forViewPoint: point) else { return nil }
        return visibleDisplays.first { $0.frame.contains(remote) }
    }

    // MARK: Host -> view

    public func viewPoint(forRemotePoint point: RemotePoint) -> RemotePoint {
        let content = contentRect
        let origin = contentOrigin
        let s = scale
        return RemotePoint(x: origin.x + (point.x - content.minX) * s,
                           y: origin.y + (point.y - content.minY) * s)
    }

    public func viewRect(forRemoteRect rect: RemoteRect) -> RemoteRect {
        let topLeft = viewPoint(forRemotePoint: rect.origin)
        let s = scale
        return RemoteRect(x: topLeft.x, y: topLeft.y, width: rect.width * s, height: rect.height * s)
    }

    // MARK: Zoom and pan

    /// Sets the zoom, keeping the content under "anchor" (a view point) in place.
    public mutating func setZoom(_ zoom: Double, anchor: RemotePoint) {
        let oldScale = scale
        let origin = contentOrigin
        viewport.zoom = Self.clampZoom(zoom)
        guard oldScale > 0 else {
            clampPan()
            return
        }
        let contentX = (anchor.x - origin.x) / oldScale
        let contentY = (anchor.y - origin.y) / oldScale
        let inset = centeringInset
        let newScale = scale
        viewport.pan = RemotePoint(x: inset.x + contentX * newScale - anchor.x,
                                   y: inset.y + contentY * newScale - anchor.y)
        clampPan()
    }

    /// Scrolls the canvas by a finger translation (content follows the finger).
    public mutating func pan(byX dx: Double, y dy: Double) {
        viewport.pan = RemotePoint(x: viewport.pan.x - dx, y: viewport.pan.y - dy)
        clampPan()
    }

    public mutating func setViewSize(_ size: RemoteSize) {
        viewport.size = size
        clampPan()
    }

    public mutating func resetView() {
        viewport.zoom = 1
        viewport.pan = .zero
    }

    private mutating func clampPan() {
        let limit = maximumPan
        viewport.pan = RemotePoint(x: Swift.min(Swift.max(0, viewport.pan.x), limit.x),
                                   y: Swift.min(Swift.max(0, viewport.pan.y), limit.y))
    }

    private static func clampZoom(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return Viewport.minimumZoom }
        return Swift.min(Swift.max(zoom, Viewport.minimumZoom), Viewport.maximumZoom)
    }
}
