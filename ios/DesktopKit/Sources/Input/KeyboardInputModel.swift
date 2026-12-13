import Foundation

/// Converts on-screen keyboard input into key events.
///
/// Modifiers are sticky: tap Ctrl, then type "c", and the host receives
/// Ctrl+C. Sticky modifiers clear after the next key.
public struct KeyboardInputModel: Equatable, Sendable {
    public private(set) var stickyModifiers: KeyModifiers = []

    public init() {}

    public mutating func toggle(_ modifier: KeyModifiers) {
        if stickyModifiers.contains(modifier) {
            stickyModifiers.remove(modifier)
        } else {
            stickyModifiers.insert(modifier)
        }
    }

    public mutating func clearModifiers() {
        stickyModifiers = []
    }

    /// Events for text inserted by the software keyboard.
    public mutating func events(forTyped text: String) -> [InputEvent] {
        guard !text.isEmpty else { return [] }
        if text == "\n" || text == "\r" {
            return events(for: .returnKey)
        }
        if text == "\t" {
            return events(for: .tab)
        }
        guard !stickyModifiers.isEmpty else {
            return [.text(text)]
        }
        let modifiers = stickyModifiers
        stickyModifiers = []
        return text.flatMap { character -> [InputEvent] in
            let code = KeyCode.character(String(character).lowercased())
            return [.key(KeyEvent(code: code, isDown: true, modifiers: modifiers)),
                    .key(KeyEvent(code: code, isDown: false, modifiers: modifiers))]
        }
    }

    /// Down and up events for a special key, with any sticky modifiers.
    public mutating func events(for key: SpecialKey) -> [InputEvent] {
        let modifiers = stickyModifiers
        stickyModifiers = []
        return [.key(KeyEvent(code: .special(key), isDown: true, modifiers: modifiers)),
                .key(KeyEvent(code: .special(key), isDown: false, modifiers: modifiers))]
    }

    public mutating func backspace() -> [InputEvent] {
        events(for: .backspace)
    }
}
