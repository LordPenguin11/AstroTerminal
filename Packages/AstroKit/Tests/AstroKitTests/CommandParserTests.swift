import XCTest
@testable import AstroKit

final class CommandParserTests: XCTestCase {

    // RED 1 — Tokenize a basic command into its words; strip leading "/".
    func test_tokenize_strips_leading_slash_and_returns_tokens() throws {
        let tokens = try CommandParser.tokenize("/config theme dark")
        XCTAssertEqual(tokens, ["config", "theme", "dark"])
    }

    // RED 2 — Leading "/" is optional; same input without the slash gives the same tokens.
    func test_tokenize_treats_leading_slash_as_optional() throws {
        let withSlash = try CommandParser.tokenize("/config theme dark")
        let withoutSlash = try CommandParser.tokenize("config theme dark")
        XCTAssertEqual(withSlash, withoutSlash)
    }

    // RED 3 — Double-quoted strings are returned as a single token, with internal spaces preserved.
    func test_tokenize_treats_double_quoted_string_as_one_token() throws {
        let tokens = try CommandParser.tokenize("/config set theme \"Catppuccin Mocha\"")
        XCTAssertEqual(tokens, ["config", "set", "theme", "Catppuccin Mocha"])
    }

    // RED 4 — Empty input (whitespace, lone "/", or "") throws CommandParserError.empty.
    func test_tokenize_throws_empty_for_blank_input() {
        XCTAssertThrowsError(try CommandParser.tokenize("")) { error in
            XCTAssertEqual(error as? CommandParserError, .empty)
        }
        XCTAssertThrowsError(try CommandParser.tokenize("   ")) { error in
            XCTAssertEqual(error as? CommandParserError, .empty)
        }
        XCTAssertThrowsError(try CommandParser.tokenize("/")) { error in
            XCTAssertEqual(error as? CommandParserError, .empty)
        }
    }

    // RED 5 — Multiple consecutive spaces between tokens collapse to one separator.
    func test_tokenize_collapses_runs_of_whitespace() throws {
        let tokens = try CommandParser.tokenize("/tab   new")
        XCTAssertEqual(tokens, ["tab", "new"])
    }

    // RED 6 — Unclosed double-quote throws CommandParserError.unclosedQuote.
    func test_tokenize_throws_unclosed_quote() {
        XCTAssertThrowsError(try CommandParser.tokenize("/config set \"my theme")) { error in
            XCTAssertEqual(error as? CommandParserError, .unclosedQuote)
        }
    }

    // RED 7 — A properly closed quote is accepted and the content returned as one token.
    func test_tokenize_accepts_closed_quote() throws {
        let tokens = try CommandParser.tokenize("/config set \"my theme\"")
        XCTAssertEqual(tokens, ["config", "set", "my theme"])
    }
}
