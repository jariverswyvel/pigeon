import XCTest
@testable import PigeonGmail

final class MIMEBuilderTests: XCTestCase {
    func test_buildReply_includesRequiredHeaders() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["sender@example.com"],
            cc: [],
            subject: "Re: Hello",
            inReplyToMessageId: "<original-1@gmail.com>",
            references: ["<original-1@gmail.com>"],
            body: "Hi back"
        )

        XCTAssertTrue(mime.contains("From: me@gmail.com\r\n"))
        XCTAssertTrue(mime.contains("To: sender@example.com\r\n"))
        XCTAssertTrue(mime.contains("Subject: Re: Hello\r\n"))
        XCTAssertTrue(mime.contains("In-Reply-To: <original-1@gmail.com>\r\n"))
        XCTAssertTrue(mime.contains("References: <original-1@gmail.com>\r\n"))
        XCTAssertTrue(mime.contains("Content-Type: text/plain; charset=utf-8\r\n"))
        XCTAssertTrue(mime.contains("Content-Transfer-Encoding: 7bit\r\n"))
        XCTAssertTrue(mime.hasSuffix("\r\n\r\nHi back"))
    }

    func test_buildReply_joinsToAddressesWithComma() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com", "b@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: ""
        )
        XCTAssertTrue(mime.contains("To: a@x.com, b@x.com\r\n"))
    }

    func test_buildReply_includesCcWhenProvided() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: ["c@x.com", "d@x.com"],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: "body"
        )
        XCTAssertTrue(mime.contains("Cc: c@x.com, d@x.com\r\n"))
    }

    func test_buildReply_omitsCcHeaderWhenEmpty() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m@x>",
            references: ["<m@x>"],
            body: "body"
        )
        XCTAssertFalse(mime.contains("Cc:"))
    }

    func test_buildReply_joinsMultipleReferencesWithSpaces() throws {
        let mime = try MIMEBuilder.buildReply(
            from: "me@gmail.com",
            to: ["a@x.com"],
            cc: [],
            subject: "Hi",
            inReplyToMessageId: "<m2@x>",
            references: ["<m1@x>", "<m2@x>"],
            body: "body"
        )
        XCTAssertTrue(mime.contains("References: <m1@x> <m2@x>\r\n"))
    }

    func test_encodeBase64URL_returnsValidBase64Url() throws {
        let mime = "From: a\r\n\r\nbody"
        let encoded = MIMEBuilder.encodeBase64URL(mime)
        XCTAssertFalse(encoded.contains("="))
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.isEmpty)
    }
}
