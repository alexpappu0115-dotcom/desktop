import Foundation

/// Helpers for remote IDs typed by the user ("123 456 789" and "123456789" are the same ID).
public enum PeerID {
    public static func normalize(_ raw: String) -> String {
        raw.filter { !$0.isWhitespace && $0 != "-" }
    }

    public static func isValid(_ raw: String) -> Bool {
        let id = normalize(raw)
        guard (6...32).contains(id.count) else { return false }
        return id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }
}
