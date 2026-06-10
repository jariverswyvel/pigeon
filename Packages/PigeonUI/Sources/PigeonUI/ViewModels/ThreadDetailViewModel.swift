import Foundation
import Observation
import PigeonCore

@MainActor
@Observable
public final class ThreadDetailViewModel {
    public private(set) var messages: [Message] = []
    public private(set) var attachmentsByMessageId: [MessageID: [Attachment]] = [:]
    public private(set) var error: UserFacingError?

    private let messagesRepo: any MessageRepository
    private let attachmentsRepo: any AttachmentRepository
    private let markAsRead: @Sendable (ThreadID) async -> Void

    public init(
        messages: any MessageRepository,
        attachments: any AttachmentRepository,
        markAsRead: @escaping @Sendable (ThreadID) async -> Void
    ) {
        self.messagesRepo = messages
        self.attachmentsRepo = attachments
        self.markAsRead = markAsRead
    }

    public func load(threadId: ThreadID) async throws {
        do {
            let msgs = try await messagesRepo.list(threadId: threadId)
            var byId: [MessageID: [Attachment]] = [:]
            for msg in msgs {
                byId[msg.id] = try await attachmentsRepo.list(messageId: msg.id)
            }
            self.messages = msgs
            self.attachmentsByMessageId = byId
        } catch let err as any PigeonError {
            self.error = err.userFacing
            throw err
        }
    }

    /// Call from `.onAppear`. Fire-and-forget — UI doesn't wait.
    public func markAsReadOnAppear(threadId: ThreadID) async {
        await markAsRead(threadId)
    }

    public func clear() {
        messages = []
        attachmentsByMessageId = [:]
    }
}
