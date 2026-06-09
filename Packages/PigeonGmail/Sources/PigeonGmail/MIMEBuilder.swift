import Foundation

/// Builds RFC 5322 messages for `users.messages.send`. Plain text only in MVP.
public enum MIMEBuilder {
    /// Build a reply message. Caller is responsible for any subject `Re:`
    /// prefixing (we just emit what's given).
    public static func buildReply(
        from: String,
        to: [String],
        cc: [String],
        subject: String,
        inReplyToMessageId: String,
        references: [String],
        body: String
    ) throws -> String {
        var lines: [String] = [
            "From: \(from)",
            "To: \(to.joined(separator: ", "))"
        ]
        if !cc.isEmpty {
            lines.append("Cc: \(cc.joined(separator: ", "))")
        }
        lines.append("Subject: \(subject)")
        lines.append("In-Reply-To: \(inReplyToMessageId)")
        lines.append("References: \(references.joined(separator: " "))")
        lines.append("Content-Type: text/plain; charset=utf-8")
        lines.append("Content-Transfer-Encoding: 7bit")
        let header = lines.joined(separator: "\r\n")
        return header + "\r\n\r\n" + body
    }

    /// Encode a UTF-8 string as base64url without padding.
    /// Gmail's `users.messages.send` expects the raw message in this form.
    public static func encodeBase64URL(_ input: String) -> String {
        let data = Data(input.utf8)
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
