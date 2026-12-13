import XCTest
@testable import DesktopKit

final class CoordinateMapperTests: XCTestCase {
    // MARK: All screens

    func testAllScreensSideBySide() {
        let m = mapper(Layouts.sideBySide, .allScreens, 960, 270)
        XCTAssertEqual(m.fitScale, 0.25)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 480, y: 135)), 0, 540)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 10, y: 10)), -1880, 40)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 10, y: 10))?.id, 1)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 900, y: 10))?.id, 0)
        assertRect(m.viewRect(forRemoteRect: Layouts.sideBySide.display(id: 0)!.frame), 480, 0, 480, 270)
        assertRect(m.viewRect(forRemoteRect: Layouts.sideBySide.display(id: 1)!.frame), 0, 0, 480, 270)
    }

    func testAllScreensGapBetweenMonitors() {
        let m = mapper(Layouts.offsetLeft, .allScreens, 1120, 360)
        XCTAssertEqual(m.fitScale, 0.25)
        XCTAssertNil(m.remotePoint(forViewPoint: RemotePoint(x: 10, y: 10)), "gap above the left monitor")
        assertPoint(m.clampedRemotePoint(forViewPoint: RemotePoint(x: 10, y: 10)), -1880, 180)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 10, y: 100)), -1880, 400)
    }

    func testAllScreensVerticalStack() {
        let m = mapper(Layouts.stacked, .allScreens, 1280, 1260)
        XCTAssertEqual(m.fitScale, 0.5)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 100, y: 100)), 200, -1240)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 100, y: 100))?.id, 1)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 100, y: 800)), 200, 160)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 100, y: 800))?.id, 0)
        XCTAssertNil(m.remotePoint(forViewPoint: RemotePoint(x: 1200, y: 1000)), "right of the laptop, below the upper monitor")
    }

    func testAllScreensThreeMonitorsLetterboxed() {
        // Bounding box 5560 x 1920; view 1390 x 1000 -> fit 0.25, rendered 1390 x 480, inset y 260.
        let m = mapper(Layouts.three, .allScreens, 1390, 1000)
        XCTAssertEqual(m.fitScale, 0.25)
        XCTAssertNil(m.remotePoint(forViewPoint: RemotePoint(x: 100, y: 100)), "letterbox bar")
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 100, y: 260)), -680, -420)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 100, y: 260))?.id, 2)
        // Main display top-left (0,0) lands at view (270, 365).
        assertPoint(m.viewPoint(forRemotePoint: .zero), 270, 365)
        XCTAssertEqual(m.display(atViewPoint: RemotePoint(x: 1300, y: 420))?.id, 1)
    }

    // MARK: Single screen

    func testSingleScreenNegativeOrigin() {
        let m = mapper(Layouts.sideBySide, .single(displayID: 1), 960, 540)
        XCTAssertEqual(m.fitScale, 0.5)
        XCTAssertEqual(m.visibleDisplays.map(\.id), [1])
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 480, y: 270)), -960, 540)
        assertPoint(m.remotePoint(forViewPoint: .zero), -1920, 0)
    }

    func testSingleScreenLetterbox() {
        let m = mapper(Layouts.sideBySide, .single(displayID: 1), 960, 1000)
        XCTAssertNil(m.remotePoint(forViewPoint: RemotePoint(x: 480, y: 100)))
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 480, y: 230)), -960, 0)
    }

    func testSingleScreenPortraitOfThree() {
        let m = mapper(Layouts.three, .single(displayID: 2), 540, 960)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 270, y: 480)), -540, 540)
    }

    func testSingleScreenUnknownIDFallsBackToAll() {
        let m = mapper(Layouts.sideBySide, .single(displayID: 42), 960, 270)
        XCTAssertEqual(m.contentRect, Layouts.sideBySide.boundingBox)
        XCTAssertEqual(m.visibleDisplays.count, 2)
    }

    // MARK: Zoom and pan

    func testZoomKeepsAnchorFixed() {
        var m = mapper(Layouts.single, .allScreens, 1000, 500)
        m.setZoom(2, anchor: RemotePoint(x: 500, y: 250))
        XCTAssertEqual(m.viewport.zoom, 2)
        assertPoint(m.viewport.pan, 500, 250)
        assertPoint(m.remotePoint(forViewPoint: RemotePoint(x: 500, y: 250)), 500, 250)
        assertPoint(m.remotePoint(forViewPoint: .zero), 250, 125)
    }

    func testZoomIsClamped() {
        var m = mapper(Layouts.single, .allScreens, 1000, 500)
        m.setZoom(100, anchor: .zero)
        XCTAssertEqual(m.viewport.zoom, Viewport.maximumZoom)
        m.setZoom(0.1, anchor: .zero)
        XCTAssertEqual(m.viewport.zoom, Viewport.minimumZoom)
        XCTAssertEqual(m.viewport.pan, .zero)
    }

    func testPanIsClamped() {
        var m = mapper(Layouts.single, .allScreens, 1000, 500)
        m.pan(byX: -100, y: -100)
        XCTAssertEqual(m.viewport.pan, .zero, "nothing to scroll at fit")
        m.setZoom(2, anchor: .zero)
        m.pan(byX: -5000, y: -5000)
        assertPoint(m.viewport.pan, 1000, 500)
        m.pan(byX: 5000, y: 5000)
        assertPoint(m.viewport.pan, 0, 0)
    }

    func testRoundTrip() {
        var m = mapper(Layouts.three, .allScreens, 800, 600)
        m.setZoom(3, anchor: RemotePoint(x: 300, y: 200))
        let view = RemotePoint(x: 123, y: 456)
        let remote = m.unclampedRemotePoint(forViewPoint: view)!
        assertPoint(m.viewPoint(forRemotePoint: remote), 123, 456, accuracy: 0.0001)
    }

    func testEmptyLayoutMapsNothing() {
        let m = mapper(.empty, .allScreens, 800, 600)
        XCTAssertEqual(m.fitScale, 0)
        XCTAssertNil(m.remotePoint(forViewPoint: RemotePoint(x: 1, y: 1)))
        XCTAssertNil(m.clampedRemotePoint(forViewPoint: RemotePoint(x: 1, y: 1)))
    }
}
