import Foundation

/// A typed identifier wrapping a raw string. Distinct types prevent passing
/// the wrong kind of ID to a function — e.g. you cannot accidentally pass an
/// `AccountID` where a `MessageID` is expected.
public protocol TypedID: RawRepresentable, Hashable, Codable, Sendable
    where RawValue == String {
    init(_ rawValue: String)
}

public extension TypedID {
    init(_ rawValue: String) {
        self.init(rawValue: rawValue)!
    }
}

public struct AccountID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct MessageID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct ThreadID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct LabelID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}

public struct AttachmentID: TypedID {
    public let rawValue: String
    public init?(rawValue: String) { self.rawValue = rawValue }
}
