import XCTest
@testable import PigeonGmail

final class PayloadParserTests: XCTestCase {
    private func payload(json: String) -> GmailMessageDTO.Payload {
        let data = Data(json.utf8)
        return try! JSONDecoder().decode(GmailMessageDTO.Payload.self, from: data)
    }

    private func parsed(json: String) -> ParsedMessage {
        try! PayloadParser.parse(payload(json: json))
    }

    func test_parse_extractsCommonHeaders() {
        let p = parsed(json: """
        {
          "mimeType": "text/plain",
          "headers": [
            {"name": "From", "value": "Sender <s@example.com>"},
            {"name": "To", "value": "me@gmail.com, other@gmail.com"},
            {"name": "Cc", "value": "cc1@gmail.com"},
            {"name": "Subject", "value": "Hi there"}
          ],
          "body": {"size": 0}
        }
        """)
        XCTAssertEqual(p.fromAddress, "s@example.com")
        XCTAssertEqual(p.fromName, "Sender")
        XCTAssertEqual(p.toAddresses, ["me@gmail.com", "other@gmail.com"])
        XCTAssertEqual(p.ccAddresses, ["cc1@gmail.com"])
        XCTAssertEqual(p.subject, "Hi there")
    }

    func test_parse_handlesFromWithoutDisplayName() {
        let p = parsed(json: """
        {
          "headers": [{"name": "From", "value": "plain@gmail.com"}],
          "body": {"size": 0}
        }
        """)
        XCTAssertEqual(p.fromAddress, "plain@gmail.com")
        XCTAssertNil(p.fromName)
    }

    func test_parse_decodesPlainTextBody() {
        // "Hello world" base64url-encoded = "SGVsbG8gd29ybGQ"
        let p = parsed(json: """
        {
          "mimeType": "text/plain",
          "headers": [],
          "body": {"size": 11, "data": "SGVsbG8gd29ybGQ"}
        }
        """)
        XCTAssertEqual(p.bodyText, "Hello world")
        XCTAssertNil(p.bodyHtml)
    }

    func test_parse_decodesHtmlBody() {
        // "<p>Hi</p>" base64url-encoded = "PHA-SGk8L3A-"
        let p = parsed(json: """
        {
          "mimeType": "text/html",
          "headers": [],
          "body": {"size": 9, "data": "PHA-SGk8L3A-"}
        }
        """)
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
        XCTAssertNil(p.bodyText)
    }

    func test_parse_handlesMultipartAlternative() {
        // text/plain "Hi" = "SGk", text/html "<p>Hi</p>" = "PHA-SGk8L3A-"
        let p = parsed(json: """
        {
          "mimeType": "multipart/alternative",
          "headers": [],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "text/plain",
              "headers": [],
              "body": {"size": 2, "data": "SGk"}
            },
            {
              "mimeType": "text/html",
              "headers": [],
              "body": {"size": 9, "data": "PHA-SGk8L3A-"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
    }

    func test_parse_extractsAttachments() {
        let p = parsed(json: """
        {
          "mimeType": "multipart/mixed",
          "headers": [],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "text/plain",
              "headers": [],
              "body": {"size": 2, "data": "SGk"}
            },
            {
              "mimeType": "application/pdf",
              "filename": "report.pdf",
              "headers": [
                {"name": "Content-Disposition", "value": "attachment; filename=\\"report.pdf\\""}
              ],
              "body": {"size": 12345, "attachmentId": "att-id-xxx"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.attachments.count, 1)
        let att = p.attachments[0]
        XCTAssertEqual(att.filename, "report.pdf")
        XCTAssertEqual(att.mimeType, "application/pdf")
        XCTAssertEqual(att.gmailAttachmentId, "att-id-xxx")
        XCTAssertEqual(att.sizeBytes, 12345)
    }

    func test_parse_handlesNestedMultipart() {
        // multipart/mixed containing multipart/alternative + attachment.
        let p = parsed(json: """
        {
          "mimeType": "multipart/mixed",
          "headers": [
            {"name": "Subject", "value": "Mixed"}
          ],
          "body": {"size": 0},
          "parts": [
            {
              "mimeType": "multipart/alternative",
              "headers": [],
              "body": {"size": 0},
              "parts": [
                {"mimeType": "text/plain", "headers": [], "body": {"size": 2, "data": "SGk"}},
                {"mimeType": "text/html", "headers": [], "body": {"size": 9, "data": "PHA-SGk8L3A-"}}
              ]
            },
            {
              "mimeType": "application/pdf",
              "filename": "a.pdf",
              "headers": [],
              "body": {"size": 100, "attachmentId": "att1"}
            }
          ]
        }
        """)
        XCTAssertEqual(p.subject, "Mixed")
        XCTAssertEqual(p.bodyText, "Hi")
        XCTAssertEqual(p.bodyHtml, "<p>Hi</p>")
        XCTAssertEqual(p.attachments.count, 1)
    }

    func test_parse_emptyPayloadHasNoData() {
        let p = parsed(json: """
        {
          "headers": [],
          "body": {"size": 0}
        }
        """)
        XCTAssertNil(p.bodyText)
        XCTAssertNil(p.bodyHtml)
        XCTAssertEqual(p.attachments, [])
        XCTAssertNil(p.subject)
    }
}
