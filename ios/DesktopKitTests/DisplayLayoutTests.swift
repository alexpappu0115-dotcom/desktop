import XCTest
@testable import DesktopKit

final class DisplayLayoutTests: XCTestCase {
    func testTwoMonitorsWithNegativeOffset() {
        let layout = Layouts.offsetLeft
        assertRect(layout.boundingBox, -1920, 0, 4480, 1440)
        assertRect(layout.normalizedFrame(for: 0), 1920, 0, 2560, 1440)
        assertRect(layout.normalizedFrame(for: 1), 0, 180, 1920, 1080)
        XCTAssertEqual(layout.display(containing: RemotePoint(x: -1, y: 500))?.id, 1)
        XCTAssertEqual(layout.display(containing: RemotePoint(x: 0, y: 500))?.id, 0)
        XCTAssertNil(layout.display(containing: RemotePoint(x: -1, y: 100)), "gap above the lower left monitor")
        XCTAssertEqual(layout.primaryDisplayID, 0)
        XCTAssertEqual(layout.orderedDisplays.map(\.id), [1, 0])
        XCTAssertTrue(layout.isMultiMonitor)
    }

    func testVerticalStacking() {
        let layout = Layouts.stacked
        assertRect(layout.boundingBox, 0, -1440, 2560, 2520)
        assertRect(layout.normalizedFrame(for: 0), 0, 1440, 1920, 1080)
        assertRect(layout.normalizedFrame(for: 1), 0, 0, 2560, 1440)
        XCTAssertEqual(layout.display(containing: RemotePoint(x: 100, y: -1))?.id, 1)
        XCTAssertEqual(layout.display(containing: RemotePoint(x: 100, y: 0))?.id, 0)
    }

    func testThreeMonitors() {
        let layout = Layouts.three
        assertRect(layout.boundingBox, -1080, -420, 5560, 1920)
        assertRect(layout.normalizedFrame(for: 2), 0, 0, 1080, 1920)
        assertRect(layout.normalizedFrame(for: 0), 1080, 420, 2560, 1440)
        assertRect(layout.normalizedFrame(for: 1), 3640, 600, 1920, 1080)
        XCTAssertEqual(layout.orderedDisplays.map(\.id), [2, 0, 1])
        XCTAssertEqual(layout.nearestDisplay(to: RemotePoint(x: 5000, y: 0))?.id, 1)
    }

    func testOfflineAndEmptyDisplaysAreExcluded() {
        let displays = [
            DisplayInfo(id: 0, x: 0, y: 0, width: 1920, height: 1080),
            DisplayInfo(id: 1, x: 1920, y: 0, width: 1920, height: 1080, online: false),
            DisplayInfo(id: 2, x: -100, y: 0, width: 0, height: 1080)
        ]
        let layout = DisplayLayout(displays: displays)
        XCTAssertEqual(layout.displays.map(\.id), [0])
        assertRect(layout.boundingBox, 0, 0, 1920, 1080)
        XCTAssertFalse(layout.isMultiMonitor)

        let withOffline = DisplayLayout(displays: displays, includeOffline: true)
        XCTAssertEqual(withOffline.displays.map(\.id), [0, 1])
        assertRect(withOffline.boundingBox, 0, 0, 3840, 1080)
    }

    func testEmptyLayout() {
        let layout = DisplayLayout.empty
        XCTAssertEqual(layout.boundingBox, .zero)
        XCTAssertNil(layout.primaryDisplayID)
        XCTAssertTrue(layout.normalizedFrames.isEmpty)
    }

    func testDisplayInfoDecoding() throws {
        let json = #"{"id":1,"name":"DELL","x":-1920,"y":-200,"width":1920,"height":1080,"online":true,"cursor_embedded":true}"#
        let display = try JSONDecoder().decode(DisplayInfo.self, from: Data(json.utf8))
        XCTAssertEqual(display.x, -1920)
        XCTAssertEqual(display.y, -200)
        XCTAssertTrue(display.cursorEmbedded)
        XCTAssertEqual(display.scale, 1)
        XCTAssertEqual(display.title, "DELL")
        XCTAssertEqual(DisplayInfo(id: 2, x: 0, y: 0, width: 1, height: 1).title, "Screen 3")
    }
}
