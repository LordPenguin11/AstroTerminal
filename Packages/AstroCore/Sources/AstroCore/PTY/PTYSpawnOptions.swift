import Foundation

/// Inputs for spawning a `PTYSessionService` instance.
///
/// Pure data — no behavior, no test coverage required at this layer. Behavior
/// gets tested when the concrete `LocalPTYSession` consumes these in Task 05b.
public struct PTYSpawnOptions: Sendable {
    public let command: String
    public let arguments: [String]
    public let workingDirectory: URL?
    public let environment: [String: String]
    public let initialColumns: UInt16
    public let initialRows: UInt16

    public init(
        command: String,
        arguments: [String] = [],
        workingDirectory: URL? = nil,
        environment: [String: String] = [:],
        initialColumns: UInt16 = 80,
        initialRows: UInt16 = 24
    ) {
        self.command = command
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.initialColumns = initialColumns
        self.initialRows = initialRows
    }
}
