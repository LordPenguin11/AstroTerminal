import Foundation

/// Metadata for a single tab. The PTY session itself lives in `TabManager`'s
/// internal storage and is accessed by `id`.
public struct TabSession: Sendable, Identifiable, Equatable {
    public let id: UUID
    public var title: String
    public var workingDirectory: URL?

    public init(id: UUID = UUID(), title: String = "", workingDirectory: URL? = nil) {
        self.id = id
        self.title = title
        self.workingDirectory = workingDirectory
    }
}
