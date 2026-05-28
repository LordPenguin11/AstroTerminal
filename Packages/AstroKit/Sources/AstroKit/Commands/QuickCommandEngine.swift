import Foundation

/// Parses slash-command input, executes the matching handler, and fuzzy-searches
/// for the `⌘K` palette. Single source of truth for app actions across the
/// palette and (future) keybindings.
///
/// PTY input is **not** dispatched through this engine — `/` typed into the
/// terminal is shell/vim input. See [development.md §6.1](../../../../../docs/development.md#61-surfaces-and-the--safety-rule).
@MainActor
public final class QuickCommandEngine {

    private var descriptors: [SlashCommandDescriptor] = []
    private var registeredIds: Set<String> = []

    public init() {}

    /// Register a command descriptor. Idempotent on `descriptor.id`:
    /// registering the same id a second time is a no-op.
    public func register(descriptor: SlashCommandDescriptor) {
        guard !registeredIds.contains(descriptor.id) else { return }
        descriptors.append(descriptor)
        registeredIds.insert(descriptor.id)
    }

    /// Snapshot all commands currently in `registry` into this engine.
    /// Idempotent: commands whose `id` is already registered are skipped,
    /// so calling `consume` more than once with the same registry is safe.
    public func consume(_ registry: FeatureRegistry) {
        for descriptor in registry.commands {
            register(descriptor: descriptor)
        }
    }

    /// Parse `input`, find the longest registered command-path prefix in the
    /// token list, then call its handler with `(context, args)` where `args`
    /// is the slice of tokens after the matched path.
    public func execute(_ input: String, context: CommandContext) async throws -> CommandResult {
        let tokens = try CommandParser.tokenize(input)
        guard let (descriptor, matchedLength) = lookup(in: tokens) else {
            return .failure("Unknown command: \(tokens.joined(separator: " "))")
        }
        let args = Array(tokens.dropFirst(matchedLength))
        // Only `CommandExecutionError` is caught and converted to `.failure`.
        // Any other thrown value (programming errors, unexpected nil traps, etc.)
        // propagates so callers and crash reporters see it unmodified.
        do {
            return try await descriptor.handler(context, args)
        } catch let error as CommandExecutionError {
            return .failure(error.failureDescription)
        }
        // Other errors propagate.
    }

    /// Returns the descriptor whose `path` (or any alias) is the longest prefix
    /// of `tokens`, together with the matched prefix length, or `nil` if nothing matches.
    ///
    /// Each entry in `descriptor.aliases` is treated as a single-token alternate path.
    /// Longest-prefix wins across both `path` and alias candidates.
    private func lookup(in tokens: [String]) -> (SlashCommandDescriptor, matchedLength: Int)? {
        var bestMatch: SlashCommandDescriptor?
        var bestLength = 0

        for d in descriptors {
            // Candidate paths: primary path plus each alias coerced to a single-token path.
            let candidates: [[String]] = [d.path] + d.aliases.map { [$0] }
            for candidate in candidates
                where candidate.count <= tokens.count
                && Array(tokens.prefix(candidate.count)) == candidate
                && candidate.count > bestLength {
                bestMatch = d
                bestLength = candidate.count
            }
        }

        return bestMatch.map { ($0, bestLength) }
    }

    /// Fuzzy-search registered commands. Ranks: exact-prefix match > subsequence match > summary match.
    /// Higher scores come first; ties broken by shorter id (so `cfg` ranks above `cfg-tool` for query `cfg`).
    public func search(query: String, limit: Int) -> [CommandMatch] {
        let q = query.lowercased()
        var matches: [CommandMatch] = []
        for d in descriptors {
            let id = d.id.lowercased()
            let summary = d.summary.lowercased()
            if let score = scoreCandidate(id: id, summary: summary, query: q) {
                matches.append(CommandMatch(descriptor: d, score: score))
            }
        }
        matches.sort { ($0.score, -$0.descriptor.id.count) > ($1.score, -$1.descriptor.id.count) }
        return Array(matches.prefix(limit))
    }

    private func scoreCandidate(id: String, summary: String, query: String) -> Int? {
        if id.hasPrefix(query) { return 100 }
        if isSubsequence(query, of: id) { return 50 }
        if summary.contains(query) { return 25 }
        return nil
    }

    private func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var i = needle.startIndex
        for c in haystack where i < needle.endIndex && c == needle[i] {
            i = needle.index(after: i)
        }
        return i == needle.endIndex
    }
}

public struct CommandMatch: Sendable {
    public let descriptor: SlashCommandDescriptor
    public let score: Int
}
