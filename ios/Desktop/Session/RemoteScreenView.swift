import SwiftUI
import UIKit
import DesktopKit

/// Draws the remote monitors and turns touches into gestures.
///
/// Rendering is a placeholder per display until video decoding lands; the
/// layout, zoom, pan and coordinate mapping are real.
struct RemoteScreenView: View {
    let layout: DisplayLayout
    let mode: DisplayMode
    let onGesture: (TouchGesture, CoordinateMapper) -> Void

    @State private var zoom: Double = 1
    @State private var pan: RemotePoint = .zero
    @State private var pinchStartZoom: Double = 1

    var body: some View {
        GeometryReader { geometry in
            let mapper = makeMapper(size: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                ForEach(mapper.visibleDisplays) { display in
                    let rect = mapper.viewRect(forRemoteRect: display.frame)
                    DisplayPlaceholder(display: display)
                        .frame(width: max(rect.width, 0), height: max(rect.height, 0))
                        .position(x: rect.midX, y: rect.midY)
                }
                TouchCaptureView { action in
                    handle(action, size: geometry.size)
                }
            }
            .clipped()
        }
        .onChange(of: mode) { _ in
            zoom = 1
            pan = .zero
        }
        .accessibilityLabel("Remote screen")
    }

    private func makeMapper(size: CGSize) -> CoordinateMapper {
        CoordinateMapper(layout: layout, mode: mode,
                         viewport: Viewport(size: RemoteSize(size), zoom: zoom, pan: pan))
    }

    private func handle(_ action: TouchAction, size: CGSize) {
        var mapper = makeMapper(size: size)
        switch action {
        case .gesture(let gesture):
            onGesture(gesture, mapper)
        case .pan(let dx, let dy):
            mapper.pan(byX: dx, y: dy)
            store(mapper)
        case .pinchBegan:
            pinchStartZoom = zoom
        case .pinchChanged(let scale, let anchor):
            mapper.setZoom(pinchStartZoom * scale, anchor: anchor)
            store(mapper)
        case .resetZoom:
            mapper.resetView()
            store(mapper)
        }
    }

    private func store(_ mapper: CoordinateMapper) {
        zoom = mapper.viewport.zoom
        pan = mapper.viewport.pan
    }
}

struct DisplayPlaceholder: View {
    let display: DisplayInfo

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(white: 0.16))
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.accentColor.opacity(0.8), lineWidth: 1)
            VStack(spacing: 4) {
                Image(systemName: "display")
                Text(display.title)
                Text(display.resolutionText).font(.caption2)
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.8))
            .minimumScaleFactor(0.3)
            .padding(4)
        }
    }
}

/// Raw touch actions from the UIKit recognizers.
enum TouchAction {
    /// Remote input (tap, right click, drag, scroll).
    case gesture(TouchGesture)
    /// One-finger pan: scroll the local canvas.
    case pan(dx: Double, dy: Double)
    case pinchBegan
    case pinchChanged(scale: Double, anchor: RemotePoint)
    /// Double tap with two fingers: back to fit.
    case resetZoom
}

/// Transparent view hosting the gesture recognizers:
/// tap = left click, two-finger tap = right click, long press + move = drag,
/// two-finger pan = scroll, one-finger pan = move the view, pinch = zoom.
struct TouchCaptureView: UIViewRepresentable {
    let onAction: (TouchAction) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onAction: onAction) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let c = context.coordinator

        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let twoFingerTap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.twoFingerTap(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        let twoFingerDoubleTap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.twoFingerDoubleTap(_:)))
        twoFingerDoubleTap.numberOfTouchesRequired = 2
        twoFingerDoubleTap.numberOfTapsRequired = 2
        twoFingerTap.require(toFail: twoFingerDoubleTap)

        let longPress = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.longPress(_:)))
        longPress.minimumPressDuration = 0.35

        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1

        let scroll = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.scroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2

        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))

        pan.require(toFail: longPress)
        for recognizer in [tap, twoFingerTap, twoFingerDoubleTap, longPress, pan, scroll, pinch] as [UIGestureRecognizer] {
            recognizer.delegate = c
            view.addGestureRecognizer(recognizer)
        }
        c.simultaneous = [scroll, pinch]
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onAction = onAction
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onAction: (TouchAction) -> Void
        var simultaneous: [UIGestureRecognizer] = []

        init(onAction: @escaping (TouchAction) -> Void) {
            self.onAction = onAction
        }

        private func point(_ recognizer: UIGestureRecognizer) -> RemotePoint {
            RemotePoint(recognizer.location(in: recognizer.view))
        }

        @objc func tap(_ r: UITapGestureRecognizer) {
            onAction(.gesture(.tap(point(r))))
        }

        @objc func twoFingerTap(_ r: UITapGestureRecognizer) {
            onAction(.gesture(.twoFingerTap(point(r))))
        }

        @objc func twoFingerDoubleTap(_ r: UITapGestureRecognizer) {
            onAction(.resetZoom)
        }

        @objc func longPress(_ r: UILongPressGestureRecognizer) {
            switch r.state {
            case .began: onAction(.gesture(.dragBegan(point(r))))
            case .changed: onAction(.gesture(.dragChanged(point(r))))
            case .ended, .cancelled: onAction(.gesture(.dragEnded(point(r))))
            default: break
            }
        }

        @objc func pan(_ r: UIPanGestureRecognizer) {
            let t = r.translation(in: r.view)
            r.setTranslation(.zero, in: r.view)
            onAction(.pan(dx: Double(t.x), dy: Double(t.y)))
        }

        @objc func scroll(_ r: UIPanGestureRecognizer) {
            switch r.state {
            case .changed:
                let t = r.translation(in: r.view)
                r.setTranslation(.zero, in: r.view)
                onAction(.gesture(.scroll(translationX: Double(t.x), translationY: Double(t.y))))
            case .ended, .cancelled, .failed:
                onAction(.gesture(.scrollEnded))
            default:
                break
            }
        }

        @objc func pinch(_ r: UIPinchGestureRecognizer) {
            switch r.state {
            case .began: onAction(.pinchBegan)
            case .changed: onAction(.pinchChanged(scale: Double(r.scale), anchor: point(r)))
            default: break
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            simultaneous.contains(g) && simultaneous.contains(other)
        }
    }
}
