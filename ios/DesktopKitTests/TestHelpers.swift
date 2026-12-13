import Foundation
import XCTest
@testable import DesktopKit

func assertPoint(_ point: RemotePoint?, _ x: Double, _ y: Double,
                 accuracy: Double = 0.0001, file: StaticString = #filePath, line: UInt = #line) {
    guard let point else {
        XCTFail("Expected (\(x), \(y)), got nil", file: file, line: line)
        return
    }
    XCTAssertEqual(point.x, x, accuracy: accuracy, "x", file: file, line: line)
    XCTAssertEqual(point.y, y, accuracy: accuracy, "y", file: file, line: line)
}

func assertRect(_ rect: RemoteRect?, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                file: StaticString = #filePath, line: UInt = #line) {
    guard let rect else {
        XCTFail("Expected rect, got nil", file: file, line: line)
        return
    }
    XCTAssertEqual(rect, RemoteRect(x: x, y: y, width: w, height: h), file: file, line: line)
}

enum Layouts {
    /// Two 1920x1080 monitors side by side, the left one at negative x.
    static let sideBySide = DisplayLayout(displays: [
        DisplayInfo(id: 0, name: "Right", x: 0, y: 0, width: 1920, height: 1080),
        DisplayInfo(id: 1, name: "Left", x: -1920, y: 0, width: 1920, height: 1080)
    ])

    /// 2560x1440 main plus a 1920x1080 monitor to the left, 180 px lower.
    static let offsetLeft = DisplayLayout(displays: [
        DisplayInfo(id: 0, name: "Main", x: 0, y: 0, width: 2560, height: 1440),
        DisplayInfo(id: 1, name: "Left", x: -1920, y: 180, width: 1920, height: 1080)
    ])

    /// 1920x1080 laptop with a 2560x1440 monitor stacked above it.
    static let stacked = DisplayLayout(displays: [
        DisplayInfo(id: 0, name: "Laptop", x: 0, y: 0, width: 1920, height: 1080),
        DisplayInfo(id: 1, name: "Above", x: 0, y: -1440, width: 2560, height: 1440)
    ])

    /// Portrait left, main centre, landscape right.
    static let three = DisplayLayout(displays: [
        DisplayInfo(id: 0, name: "Main", x: 0, y: 0, width: 2560, height: 1440),
        DisplayInfo(id: 1, name: "Right", x: 2560, y: 180, width: 1920, height: 1080),
        DisplayInfo(id: 2, name: "Portrait", x: -1080, y: -420, width: 1080, height: 1920)
    ])

    static let single = DisplayLayout(displays: [
        DisplayInfo(id: 0, name: "Only", x: 0, y: 0, width: 1000, height: 500)
    ])
}

func mapper(_ layout: DisplayLayout, _ mode: DisplayMode, _ width: Double, _ height: Double) -> CoordinateMapper {
    CoordinateMapper(layout: layout, mode: mode, viewport: Viewport(size: RemoteSize(width: width, height: height)))
}
