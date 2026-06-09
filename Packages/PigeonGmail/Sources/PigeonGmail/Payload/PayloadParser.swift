import Foundation

/// Pure data extracted from a Gmail message payload tree. Not a domain type —
/// `MessagesGetEndpoint` maps this into `PigeonCore.Message` plus attachments.
struct ParsedMessage: Equatable, Sendable {
    var subject: String?
    var fromAddress: String?
    var fromName: String?
    var toAddresses: [String]
    var ccAddresses: [String]
    var bodyText: String?
    var bodyHtml: String?
    var attachments: [ParsedAttachment]
}

struct ParsedAttachment: Equatable, Sendable {
    var filename: String?
    var mimeType: String?
    var sizeBytes: Int?
    var gmailAttachmentId: String
}

enum PayloadParser {
    static func parse(_ payload: GmailMessageDTO.Payload) throws -> ParsedMessage {
        var result = ParsedMessage(
            subject: nil,
            fromAddress: nil,
            fromName: nil,
            toAddresses: [],
            ccAddresses: [],
            bodyText: nil,
            bodyHtml: nil,
            attachments: []
        )

        // Headers always come from the top-level payload. Nested multipart
        // parts don't typically carry RFC 5322 headers we care about.
        applyHeaders(payload.headers ?? [], to: &result)

        // Walk the tree depth-first; first match wins for body text/html.
        walk(payload, into: &result)

        return result
    }

    private static func walk(_ part: GmailMessageDTO.Payload, into result: inout ParsedMessage) {
        let mimeType = part.mimeType ?? ""
        let isAttachment = (part.filename?.isEmpty == false)
            || (part.body?.attachmentId != nil)

        if isAttachment, let attId = part.body?.attachmentId {
            result.attachments.append(ParsedAttachment(
                filename: part.filename,
                mimeType: mimeType.isEmpty ? nil : mimeType,
                sizeBytes: part.body?.size,
                gmailAttachmentId: attId
            ))
        } else if mimeType == "text/plain", result.bodyText == nil, let data = part.body?.data {
            result.bodyText = decode(data)
        } else if mimeType == "text/html", result.bodyHtml == nil, let data = part.body?.data {
            result.bodyHtml = decode(data)
        }

        for sub in part.parts ?? [] {
            walk(sub, into: &result)
        }
    }

    private static func applyHeaders(_ headers: [GmailMessageDTO.Payload.Header], to result: inout ParsedMessage) {
        for header in headers {
            switch header.name.lowercased() {
            case "subject":
                result.subject = header.value
            case "from":
                let (addr, name) = parseAddress(header.value)
                result.fromAddress = addr
                result.fromName = name
            case "to":
                result.toAddresses = parseAddressList(header.value)
            case "cc":
                result.ccAddresses = parseAddressList(header.value)
            default:
                break
            }
        }
    }

    /// Parse a single address. Handles forms:
    /// - "user@example.com"            → (user@example.com, nil)
    /// - "Display <user@example.com>"  → (user@example.com, "Display")
    /// - "\"Quoted\" <user@example.com>" → (user@example.com, "Quoted")
    private static func parseAddress(_ raw: String) -> (address: String?, name: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let openIdx = trimmed.firstIndex(of: "<"),
              let closeIdx = trimmed.firstIndex(of: ">"),
              openIdx < closeIdx else {
            return (trimmed.isEmpty ? nil : trimmed, nil)
        }
        let address = String(trimmed[trimmed.index(after: openIdx)..<closeIdx])
        var name = String(trimmed[..<openIdx]).trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("\"") && name.hasSuffix("\"") && name.count >= 2 {
            name = String(name.dropFirst().dropLast())
        }
        return (address, name.isEmpty ? nil : name)
    }

    /// Parse a comma-separated address list. Returns just the addresses
    /// (display names dropped — the UI only needs addresses for to/cc).
    private static func parseAddressList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { String($0) }
            .compactMap { parseAddress($0).address }
    }

    /// Decode base64url-encoded body data into a UTF-8 string.
    /// Gmail uses base64url WITHOUT padding; we must add padding back.
    private static func decode(_ encoded: String) -> String? {
        var s = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 {
            s.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: s) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
