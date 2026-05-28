import Foundation

/// Tokenizes a slash-command input string into a flat list of tokens.
///
/// The parser is intentionally registry-unaware: it splits the input into
/// tokens (respecting quotes), strips an optional leading `/`, and returns.
/// The engine (`QuickCommandEngine.execute(_:context:)`) then matches the
/// longest known command-path prefix and treats the remaining tokens as args.
public enum CommandParser {

    /// Tokenize an input line. Throws `CommandParserError.empty` if the
    /// trimmed input contains no tokens.
    public static func tokenize(_ input: String) throws -> [String] {
        var s = input.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("/") { s.removeFirst() }

        var tokens: [String] = []
        var current = ""
        var inQuote = false
        for ch in s {
            switch ch {
            case "\"":
                inQuote.toggle()
            case " " where !inQuote:
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            default:
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        if inQuote { throw CommandParserError.unclosedQuote }
        if tokens.isEmpty { throw CommandParserError.empty }
        return tokens
    }
}

public enum CommandParserError: Error, Equatable, Sendable {
    case empty
    case unclosedQuote
}
