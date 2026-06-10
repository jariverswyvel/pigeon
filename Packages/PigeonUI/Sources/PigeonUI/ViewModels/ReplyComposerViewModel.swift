import Foundation
import Observation
import PigeonCore

public struct ReplyPrefill: Sendable {
    public let to: [String]
    public let cc: [String]
    public let subject: String
    public let inReplyToMessageId: String
    public let references: [String]
    public let gmailThreadId: String

    public init(
        to: [String],
        cc: [String],
        subject: String,
        inReplyToMessageId: String,
        references: [String],
        gmailThreadId: String
    ) {
        self.to = to
        self.cc = cc
        self.subject = subject
        self.inReplyToMessageId = inReplyToMessageId
        self.references = references
        self.gmailThreadId = gmailThreadId
    }
}

@MainActor
@Observable
public final class ReplyComposerViewModel {
    public struct Draft: Sendable {
        public let to: [String]
        public let cc: [String]
        public let subject: String
        public let body: String
        public let inReplyToMessageId: String
        public let references: [String]
        public let gmailThreadId: String
    }

    public var to: String
    public var cc: String
    public var subject: String
    public var body: String = ""
    public private(set) var isSending: Bool = false
    public private(set) var error: UserFacingError?
    public private(set) var didSendSuccessfully: Bool = false

    private let prefill: ReplyPrefill
    private let sendImpl: @Sendable (Draft) async throws -> Void

    public init(
        prefill: ReplyPrefill,
        send: @escaping @Sendable (Draft) async throws -> Void
    ) {
        self.prefill = prefill
        self.to = prefill.to.joined(separator: ", ")
        self.cc = prefill.cc.joined(separator: ", ")
        self.subject = prefill.subject
        self.sendImpl = send
    }

    public func send() async {
        isSending = true
        error = nil
        let draft = Draft(
            to: parseAddresses(to),
            cc: parseAddresses(cc),
            subject: subject,
            body: body,
            inReplyToMessageId: prefill.inReplyToMessageId,
            references: prefill.references,
            gmailThreadId: prefill.gmailThreadId
        )
        do {
            try await sendImpl(draft)
            didSendSuccessfully = true
        } catch let err as any PigeonError {
            self.error = err.userFacing
        } catch {
            self.error = UserFacingError(
                title: "Send failed",
                message: "\(error)",
                recoveryAction: .retry
            )
        }
        isSending = false
    }

    private func parseAddresses(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
