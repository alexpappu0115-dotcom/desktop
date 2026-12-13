import Foundation

public enum MouseButton: String, Equatable, Hashable, Sendable {
    case left, right, middle
}

/// Keys that have no printable character.
public enum SpecialKey: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case escape, tab, returnKey, backspace, forwardDelete
    case arrowUp, arrowDown, arrowLeft, arrowRight
    case home, end, pageUp, pageDown

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .escape: return "Esc"
        case .tab: return "Tab"
        case .returnKey: return "Return"
        case .backspace: return "Backspace"
        case .forwardDelete: return "Del"
        case .arrowUp: return "↑"
        case .arrowDown: return "↓"
        case .arrowLeft: return "←"
        case .arrowRight: return "→"
        case .home: return "Home"
        case .end: return "End"
        case .pageUp: return "PgUp"
        case .pageDown: return "PgDn"
        }
    }
}

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    /// Modifiers in toolbar order with their labels.
    public static let toolbarOrder: [(modifier: KeyModifiers, label: String)] = [
        (.control, "Ctrl"), (.option, "Alt"), (.shift, "Shift"), (.command, "Cmd")
    ]
}

public enum KeyCode: Equatable, Hashable, Sendable {
    case character(String)
    case special(SpecialKey)
}

public struct KeyEvent: Equatable, Hashable, Sendable {
    public var code: KeyCode
    public var isDown: Bool
    public var modifiers: KeyModifiers

    public init(code: KeyCode, isDown: Bool, modifiers: KeyModifiers = []) {
        self.code = code
        self.isDown = isDown
        self.modifiers = modifiers
    }
}

/// An input event sent to the host. Mouse coordinates are host pixels in
/// the virtual-desktop space shared by all monitors.
public enum InputEvent: Equatable, Hashable, Sendable {
    case mouseMove(x: Int, y: Int)
    case mouseDown(button: MouseButton, x: Int, y: Int)
    case mouseUp(button: MouseButton, x: Int, y: Int)
    /// Wheel notches. Positive y scrolls up, positive x scrolls right.
    case scroll(deltaX: Int, deltaY: Int)
    case key(KeyEvent)
    /// Text typed without modifiers, sent as a unit.
    case text(String)
}
