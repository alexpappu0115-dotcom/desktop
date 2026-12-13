import SwiftUI
import UIKit

/// Invisible first responder that brings up the software keyboard and
/// forwards typed text and backspace.
struct KeyCaptureView: UIViewRepresentable {
    @Binding var isActive: Bool
    let onText: (String) -> Void
    let onBackspace: () -> Void

    func makeUIView(context: Context) -> KeyInputView {
        let view = KeyInputView()
        view.onText = onText
        view.onBackspace = onBackspace
        return view
    }

    func updateUIView(_ view: KeyInputView, context: Context) {
        view.onText = onText
        view.onBackspace = onBackspace
        let wantsFocus = isActive
        DispatchQueue.main.async {
            if wantsFocus && !view.isFirstResponder {
                view.becomeFirstResponder()
            } else if !wantsFocus && view.isFirstResponder {
                view.resignFirstResponder()
            }
        }
    }
}

final class KeyInputView: UIView, UIKeyInput {
    var onText: (String) -> Void = { _ in }
    var onBackspace: () -> Void = {}

    // UITextInputTraits
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardType: UIKeyboardType = .asciiCapable

    override var canBecomeFirstResponder: Bool { true }

    var hasText: Bool { true }

    func insertText(_ text: String) {
        onText(text)
    }

    func deleteBackward() {
        onBackspace()
    }
}
