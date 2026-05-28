import AstroCore

// Retroactive CommandExecutionError conformances for AstroCore error types.
//
// AstroCore must NOT import AstroKit (dependency direction: AstroCore ← AstroKit).
// These extensions live here so the conformances are declared in the module that
// owns the protocol (AstroKit), satisfying Swift's retroactive-conformance rules
// and keeping the dependency direction intact.

extension TabManagerError: CommandExecutionError {
    public var failureDescription: String {
        switch self {
        case .unknownTab(let id):
            return "No tab with id \(id.uuidString.prefix(8))"
        }
    }
}

extension ConfigServiceError: CommandExecutionError {
    public var failureDescription: String {
        switch self {
        case .unknownKeyPath(let key):
            return "Unknown config key '\(key)'. Run /config list to see all keys."
        case .invalidValue(let key, let value):
            return "Invalid value '\(value)' for key '\(key)'."
        }
    }
}
