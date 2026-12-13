import XCTest
@testable import DesktopKit

final class TouchInputMapperTests: XCTestCase {
    func testTapIsLeftClickInAllScreens() {
        var input = TouchInputMapper()
        let m = mapper(Layouts.sideBySide, .allScreens, 960, 270)
        XCTAssertEqual(input.events(for: .tap(RemotePoint(x: 480, y: 135)), using: m), [
            .mouseMove(x: 0, y: 540),
            .mouseDown(button: .left, x: 0, y: 540),
            .mouseUp(button: .left, x: 0, y: 540)
        ])
    }

    func testTwoFingerTapIsRightClickOnNegativeMonitor() {
        var input = TouchInputMapper()
        let m = mapper(Layouts.sideBySide, .allScreens, 960, 270)
        XCTAssertEqual(input.events(for: .twoFingerTap(RemotePoint(x: 10, y: 10)), using: m), [
            .mouseMove(x: -1880, y: 40),
            .mouseDown(button: .right, x: -1880, y: 40),
            .mouseUp(button: .right, x: -1880, y: 40)
        ])
    }

    func testTapInGapOrLetterboxSendsNothing() {
        var input = TouchInputMapper()
        let all = mapper(Layouts.offsetLeft, .allScreens, 1120, 360)
        XCTAssertTrue(input.events(for: .tap(RemotePoint(x: 10, y: 10)), using: all).isEmpty)
        let single = mapper(Layouts.sideBySide, .single(displayID: 1), 960, 1000)
        XCTAssertTrue(input.events(for: .tap(RemotePoint(x: 480, y: 100)), using: single).isEmpty)
    }

    func testTapInSingleScreenMode() {
        var input = TouchInputMapper()
        let m = mapper(Layouts.sideBySide, .single(displayID: 1), 960, 540)
        XCTAssertEqual(input.events(for: .tap(RemotePoint(x: 480, y: 270)), using: m).first, .mouseMove(x: -960, y: 540))
        let main = mapper(Layouts.three, .single(displayID: 1), 960, 540)
        // Right monitor origin (2560, 180); view centre -> (2560 + 960, 180 + 540).
        XCTAssertEqual(input.events(for: .tap(RemotePoint(x: 480, y: 270)), using: main).first, .mouseMove(x: 3520, y: 720))
    }

    func testTapWhenZoomed() {
        var input = TouchInputMapper()
        var m = mapper(Layouts.single, .allScreens, 1000, 500)
        m.setZoom(2, anchor: RemotePoint(x: 500, y: 250))
        XCTAssertEqual(input.events(for: .tap(.zero), using: m).first, .mouseMove(x: 250, y: 125))
    }

    func testDragIsClampedToNearestDisplay() {
        var input = TouchInputMapper()
        let m = mapper(Layouts.offsetLeft, .allScreens, 1120, 360)
        XCTAssertEqual(input.events(for: .dragBegan(RemotePoint(x: 10, y: 100)), using: m), [
            .mouseMove(x: -1880, y: 400),
            .mouseDown(button: .left, x: -1880, y: 400)
        ])
        XCTAssertEqual(input.events(for: .dragChanged(RemotePoint(x: 2000, y: 100)), using: m), [
            .mouseMove(x: 2559, y: 400)
        ])
        XCTAssertEqual(input.events(for: .dragEnded(RemotePoint(x: 600, y: 100)), using: m), [
            .mouseMove(x: 480, y: 400),
            .mouseUp(button: .left, x: 480, y: 400)
        ])
    }

    func testScrollAccumulatesIntoNotches() {
        var input = TouchInputMapper(scrollStep: 24, naturalScrolling: true)
        let m = mapper(Layouts.single, .allScreens, 1000, 500)
        XCTAssertTrue(input.events(for: .scroll(translationX: 0, translationY: 10), using: m).isEmpty)
        XCTAssertEqual(input.events(for: .scroll(translationX: 0, translationY: 20), using: m), [.scroll(deltaX: 0, deltaY: 1)])
        XCTAssertEqual(input.events(for: .scroll(translationX: 0, translationY: -30), using: m), [.scroll(deltaX: 0, deltaY: -1)])
        _ = input.events(for: .scrollEnded, using: m)
        XCTAssertTrue(input.events(for: .scroll(translationX: 0, translationY: 23), using: m).isEmpty)
    }

    func testScrollDirectionCanBeInverted() {
        var input = TouchInputMapper(scrollStep: 10, naturalScrolling: false)
        let m = mapper(Layouts.single, .allScreens, 1000, 500)
        XCTAssertEqual(input.events(for: .scroll(translationX: 25, translationY: 30), using: m), [.scroll(deltaX: -2, deltaY: -3)])
    }
}

final class KeyboardInputModelTests: XCTestCase {
    func testPlainTextIsSentAsText() {
        var keyboard = KeyboardInputModel()
        XCTAssertEqual(keyboard.events(forTyped: "hi"), [.text("hi")])
        XCTAssertTrue(keyboard.events(forTyped: "").isEmpty)
    }

    func testStickyModifierAppliesOnceThenClears() {
        var keyboard = KeyboardInputModel()
        keyboard.toggle(.control)
        XCTAssertEqual(keyboard.events(forTyped: "C"), [
            .key(KeyEvent(code: .character("c"), isDown: true, modifiers: .control)),
            .key(KeyEvent(code: .character("c"), isDown: false, modifiers: .control))
        ])
        XCTAssertTrue(keyboard.stickyModifiers.isEmpty)
        XCTAssertEqual(keyboard.events(forTyped: "x"), [.text("x")])
    }

    func testReturnAndBackspace() {
        var keyboard = KeyboardInputModel()
        XCTAssertEqual(keyboard.events(forTyped: "\n"), [
            .key(KeyEvent(code: .special(.returnKey), isDown: true)),
            .key(KeyEvent(code: .special(.returnKey), isDown: false))
        ])
        XCTAssertEqual(keyboard.backspace().first, .key(KeyEvent(code: .special(.backspace), isDown: true)))
    }

    func testSpecialKeyWithCombinedModifiers() {
        var keyboard = KeyboardInputModel()
        keyboard.toggle(.shift)
        keyboard.toggle(.option)
        keyboard.toggle(.command)
        keyboard.toggle(.command)
        let events = keyboard.events(for: .arrowLeft)
        XCTAssertEqual(events, [
            .key(KeyEvent(code: .special(.arrowLeft), isDown: true, modifiers: [.shift, .option])),
            .key(KeyEvent(code: .special(.arrowLeft), isDown: false, modifiers: [.shift, .option]))
        ])
        XCTAssertTrue(keyboard.stickyModifiers.isEmpty)
    }
}
