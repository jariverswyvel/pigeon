# Pigeon

A native macOS mail client. Currently MVP: read + reply for Gmail, multi-account.

## Status

This repository is in active development per the implementation plans under
`docs/superpowers/plans/`. The spec lives at
`docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md`.

## Requirements

- macOS 15 Sequoia or later
- Xcode 16 or later
- A Google Cloud Console project with an OAuth 2.0 Client ID of type "Desktop app"

## First-time setup

1. Clone this repository.
2. Create a Google Cloud project at <https://console.cloud.google.com/>.
3. Enable the Gmail API.
4. Create an OAuth 2.0 Client ID, application type "Desktop app".
5. Copy the example config and fill in your client ID:

   ```bash
   cp Pigeon/OAuthClient.xcconfig.example Pigeon/OAuthClient.xcconfig
   # Edit Pigeon/OAuthClient.xcconfig and set OAUTH_CLIENT_ID
   ```

   The real `Pigeon/OAuthClient.xcconfig` is `.gitignore`d; never commit your client ID.
6. Open `Pigeon/Pigeon.xcodeproj` in Xcode and Run (⌘R).

## Running tests

Each package has its own test suite:

```bash
swift test --package-path Packages/PigeonCore
swift test --package-path Packages/PigeonStorage
swift test --package-path Packages/PigeonAuth
swift test --package-path Packages/PigeonGmail
swift test --package-path Packages/PigeonSync
swift test --package-path Packages/PigeonUI
```

App-level integration tests:

```bash
xcodebuild test -project Pigeon/Pigeon.xcodeproj -scheme Pigeon
```

## Architecture

See `docs/superpowers/specs/2026-06-09-pigeon-mvp-design.md` for the full design.

In brief: the Xcode app target is a thin shell that depends on six Swift packages:

- `PigeonCore` — types, errors, repository protocols
- `PigeonStorage` — GRDB-based repository implementations
- `PigeonAuth` — OAuth + Keychain
- `PigeonGmail` — Gmail REST + History API client, MIME builder
- `PigeonSync` — sync engine
- `PigeonUI` — SwiftUI views and view models

## License

Currently unlicensed. All rights reserved.
