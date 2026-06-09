import Foundation
import GRDB

/// v1 schema: all seven MVP tables and their indexes.
/// Booleans are stored as INTEGER (SQLite has no boolean type).
enum MigrationV1 {
    static let identifier = "v1_initial_schema"

    static func migrate(_ db: GRDB.Database) throws {
        try db.execute(sql: """
            CREATE TABLE accounts (
              id                TEXT PRIMARY KEY,
              email             TEXT NOT NULL UNIQUE,
              display_name      TEXT,
              provider          TEXT NOT NULL,
              history_id        TEXT,
              last_full_sync_at INTEGER,
              created_at        INTEGER NOT NULL
            )
            """)

        try db.execute(sql: """
            CREATE TABLE labels (
              id              TEXT PRIMARY KEY,
              account_id      TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              gmail_label_id  TEXT NOT NULL,
              name            TEXT NOT NULL,
              type            TEXT NOT NULL,
              UNIQUE (account_id, gmail_label_id)
            )
            """)

        try db.execute(sql: """
            CREATE TABLE threads (
              id                TEXT PRIMARY KEY,
              account_id        TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              gmail_thread_id   TEXT NOT NULL,
              subject           TEXT,
              snippet           TEXT,
              last_message_at   INTEGER NOT NULL,
              message_count     INTEGER NOT NULL,
              is_unread         INTEGER NOT NULL DEFAULT 0,
              UNIQUE (account_id, gmail_thread_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_threads_account_last_msg
              ON threads(account_id, last_message_at DESC)
            """)

        try db.execute(sql: """
            CREATE TABLE messages (
              id                  TEXT PRIMARY KEY,
              account_id          TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              thread_id           TEXT NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
              gmail_message_id    TEXT NOT NULL,
              from_address        TEXT,
              from_name           TEXT,
              to_addresses        TEXT,
              cc_addresses        TEXT,
              subject             TEXT,
              snippet             TEXT,
              body_text           TEXT,
              body_html           TEXT,
              received_at         INTEGER NOT NULL,
              is_read             INTEGER NOT NULL DEFAULT 0,
              is_starred          INTEGER NOT NULL DEFAULT 0,
              raw_size            INTEGER,
              UNIQUE (account_id, gmail_message_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_messages_thread
              ON messages(thread_id, received_at)
            """)

        try db.execute(sql: """
            CREATE TABLE message_labels (
              message_id  TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
              label_id    TEXT NOT NULL REFERENCES labels(id) ON DELETE CASCADE,
              PRIMARY KEY (message_id, label_id)
            )
            """)
        try db.execute(sql: """
            CREATE INDEX idx_message_labels_label
              ON message_labels(label_id)
            """)

        try db.execute(sql: """
            CREATE TABLE attachments (
              id                    TEXT PRIMARY KEY,
              message_id            TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
              gmail_attachment_id   TEXT NOT NULL,
              filename              TEXT,
              mime_type             TEXT,
              size_bytes            INTEGER,
              local_path            TEXT
            )
            """)

        try db.execute(sql: """
            CREATE TABLE sync_state (
              account_id         TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
              last_history_id    TEXT,
              last_sync_at       INTEGER,
              last_sync_status   TEXT,
              last_sync_error    TEXT
            )
            """)
    }
}
