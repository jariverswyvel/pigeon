# Review — Pigeon MVP Plan A (Scaffolding + PigeonCore) — 2026-06-09

**Diff range:** `a87ce69..HEAD` (commits `c5aa295` → `1751b36`, 20 commits)
**Files reviewed:** Pigeon/Pigeon.xcodeproj/project.pbxproj; Pigeon/Pigeon/PigeonApp.swift; Pigeon/Pigeon.xcconfig; Pigeon/OAuthClient.xcconfig.example; six `Packages/Pigeon*/Package.swift`; five `Packages/PigeonCore/Sources/PigeonCore/*.swift`; five `Packages/PigeonCore/Tests/PigeonCoreTests/*.swift`; four placeholder sources + four placeholder tests across PigeonStorage/Auth/Gmail/Sync/UI; `README.md`; `CLAUDE.md`; `.gitignore`.
**Verdict:** APPROVE-WITH-NOTES

Plan A delivers a coherent, well-structured scaffold. All 17 deliverable files exist (under the adapted layout that keeps `Pigeon.xcodeproj` and the xcconfigs in `Pigeon/`). The six SPM packages share consistent structure (swift-tools 6.0, `.macOS(.v15)`, `swiftLanguageModes: [.v6]`, single library product, `PigeonCore` as the dependency root). PigeonCore's types, errors, and repository protocols match the plan exactly — repositories return `AsyncStream<...>` (not the abandoned `LiveQuery` design), all types are `Codable, Hashable, Sendable`, and aggregate models also conform to `Identifiable`. The Xcode project references every package via `../Packages/PigeonXxx` (canonical at repo root; no Xcode-copied duplicates) and the app target has all six packages in its `Frameworks` build phase. Storage/Auth/Gmail/Sync/UI are correctly placeholder-only — no real Plan B–F work leaked in.

One genuinely blocking issue is hiding in the Xcode target build settings: the target-level `MACOSX_DEPLOYMENT_TARGET` and `SWIFT_VERSION` are hard-coded to values that contradict — and override — the xcconfig. Details below.

## Findings

### [BLOCKING] Target-level build settings shadow `Pigeon.xcconfig` for deployment target and Swift version (confidence: 95)

**File:** `Pigeon/Pigeon.xcodeproj/project.pbxproj:277-366` (both Debug and Release configurations of the Pigeon target)

`Pigeon/Pigeon.xcconfig` correctly declares:

```
MACOSX_DEPLOYMENT_TARGET = 15.0
SWIFT_VERSION = 6.0
SWIFT_STRICT_CONCURRENCY = complete
```

But the Pigeon target's Debug and Release `buildSettings` dictionaries both explicitly set:

```
MACOSX_DEPLOYMENT_TARGET = 26.2;
SWIFT_VERSION = 5.0;
IPHONEOS_DEPLOYMENT_TARGET = 26.5;
XROS_DEPLOYMENT_TARGET = 26.5;
SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx xros xrsimulator";
TARGETED_DEVICE_FAMILY = "1,2,7";
SDKROOT = auto;
SWIFT_APPROACHABLE_CONCURRENCY = YES;
SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor;
```

In Xcode's build-settings precedence, **target-level explicit settings beat the xcconfig base**. So in practice the app builds with macOS 26.2 deployment target, Swift 5 language mode, and Xcode 26's "approachable concurrency / MainActor isolation" mode — none of which is what spec §3 prescribes (macOS 15, Swift 6 strict concurrency) and none of which matches the xcconfig the plan asked us to wire in. The `SWIFT_STRICT_CONCURRENCY = complete` from the xcconfig is harmless under Swift 5 mode and is effectively ignored.

The packages themselves are still Swift 6 (`swiftLanguageModes: [.v6]` in each `Package.swift`), so when the app imports them it gets Swift 6 modules — but the app target's own sources (`PigeonApp.swift` now, view-models added in Plan F later) will compile under Swift 5 with approachable concurrency. By Plan F this will silently bite when view-models need actor-isolation rules that differ between modes.

The plan accepted the user's GUI-driven layout adaptation but does not appear to have re-checked that the xcconfig actually takes effect. The 0e857df patch wires the package references but does not touch these target build settings.

**Recommendation:** Clear the conflicting target-level settings so the xcconfig wins. Minimum:

1. Delete `MACOSX_DEPLOYMENT_TARGET`, `SWIFT_VERSION`, `IPHONEOS_DEPLOYMENT_TARGET`, `XROS_DEPLOYMENT_TARGET`, `SUPPORTED_PLATFORMS`, `TARGETED_DEVICE_FAMILY`, `SDKROOT` from both target configurations in `project.pbxproj`. The xcconfig + Swift Package macOS-only platform will provide the right defaults.
2. Decide whether `SWIFT_APPROACHABLE_CONCURRENCY` and `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` are intentional. They are Xcode 26 Swift 6.2 features that interact with — but do not replace — `SWIFT_STRICT_CONCURRENCY`. If they are intentional, add them to `Pigeon.xcconfig` with a comment so they survive future GUI edits and are visible alongside the strict-concurrency setting. If not, remove them.
3. After the fix, run `xcodebuild -project Pigeon/Pigeon.xcodeproj -scheme Pigeon -showBuildSettings | grep -E "(MACOSX_DEPLOYMENT_TARGET|SWIFT_VERSION|SWIFT_STRICT_CONCURRENCY)"` and confirm the values match the xcconfig.

This can be fixed as part of the next plan's Task 0 or as a small post-A cleanup commit; it should not block Plan B starting, but it must be resolved before any Plan F UI work that relies on actor-isolation semantics.

---

### [BLOCKING] `CLAUDE.md` blocking-path conventions still use pre-scaffold layout (confidence: 80)

**File:** `CLAUDE.md:37`

The reviewer-triggering rule lists blocking paths as `Pigeon/Backend/**`, `Pigeon/Auth/**`, `Pigeon/Storage/**`, `Pigeon/Networking/**`, `Pigeon/Sync/**`. None of these directories will ever exist — the actual scaffold puts the code in `Packages/PigeonAuth/**`, `Packages/PigeonStorage/**`, `Packages/PigeonGmail/**`, `Packages/PigeonSync/**`. CLAUDE.md acknowledges this in the next sentence ("aspirational until the Xcode project exists"), but Plan A has now established the real layout, so the rule should be updated. Leaving it stale risks the architect mis-classifying Plan B–F work as advisory when it touches blocking domains.

**Recommendation:** Update CLAUDE.md's blocking path list to:
- `Packages/PigeonAuth/**`
- `Packages/PigeonStorage/**`
- `Packages/PigeonGmail/**`
- `Packages/PigeonSync/**`
- `Pigeon/Pigeon/**` (app target sources where DI wiring + URL routing live)
- `.claude/**`, `**/Package.swift`, `**/*.entitlements`, `**/*.xcconfig`

Remove the "aspirational" disclaimer paragraph since the layout is now real.

---

### [ADVISORY] `Pigeon/Pigeon.xcconfig` lacks several settings spec §3 / spec §12 imply (confidence: 75)

**File:** `Pigeon/Pigeon.xcconfig:1-13`

The current xcconfig covers deployment target, Swift version, strict concurrency, warnings-as-errors, and hardened runtime. Two things spec §3 calls for that are missing here:

1. **`SUPPORTED_PLATFORMS = macosx`** (or equivalent) and **`SDKROOT = macosx`** — the app is macOS-only per non-goals §2, but the project as committed lists iOS and xrOS as supported platforms (see previous BLOCKING finding). Setting these in the xcconfig makes the platform scope visible alongside the deployment target.
2. **Custom URL scheme registration for `com.verswyvel.pigeon:`** — spec §6 / §9 require this for the OAuth callback. Not Plan A's responsibility (it's Plan C territory), but worth being explicit that this xcconfig will need to grow `INFOPLIST_KEY_CFBundleURLTypes` / a custom Info.plist entry by Plan C. Flag it as a TODO comment now to avoid surprise later.

**Recommendation:** Add `SUPPORTED_PLATFORMS = macosx` and `SDKROOT = macosx` to `Pigeon/Pigeon.xcconfig` (after fixing the BLOCKING finding above, so the xcconfig actually applies). Optionally add a `// TODO(Plan C): register CFBundleURLSchemes for OAuth callback` comment.

---

### [ADVISORY] `TypedID.init(_:)` force-unwraps a never-failing initializer (confidence: 75)

**File:** `Packages/PigeonCore/Sources/PigeonCore/IDs.swift:11-15`

```swift
public extension TypedID {
    init(_ rawValue: String) {
        self.init(rawValue: rawValue)!
    }
}
```

Every concrete `TypedID` conformer (`AccountID`, `MessageID`, etc.) has an `init?(rawValue:)` that always returns non-nil (`{ self.rawValue = rawValue }`), so the `!` is safe in practice. But this couples a public convenience initializer to an implementation detail — if someone later adds a `TypedID` whose `init?(rawValue:)` validates (e.g. rejects empty strings), the unlabeled `init(_:)` will silently start trapping. The pattern is also slightly odd because `RawRepresentable.init?(rawValue:)` is supposed to be the validating entry point.

**Recommendation:** Either (a) make every concrete struct's `init?(rawValue:)` truly non-failable by defining `init(rawValue:)` (no `?`) directly, dropping the convenience extension; or (b) keep the convenience initializer but document in `IDs.swift` that conformers' `init?(rawValue:)` must never return nil. Option (a) is cleaner. This is non-urgent; the current code works for Plan A.

---

### [ADVISORY] `_PigeonStorageTests` etc. are leading-underscore class names — XCTest will run them, but the name suggests "skip" (confidence: 70)

**File:** `Packages/PigeonStorage/Tests/PigeonStorageTests/_PigeonStorageTests.swift:4` and parallel files in PigeonAuth/PigeonGmail/PigeonSync/PigeonUI test targets.

XCTest discovers these classes fine — verified by the plan's Step 5 in Tasks 11–15 expecting "1 test passes". But Swift convention reserves leading underscores for internal/private/SPI names. A reader skimming the test list will plausibly assume these are intentionally hidden. More importantly: in Plans B–F when real test classes (`KeychainStoreTests`, `SyncManagerTests`, etc.) are added, the leftover `_PigeonStorageTests.swift` placeholder will look out of place and the engineer may keep growing it instead of replacing it.

**Recommendation:** When Plans B–F start adding real tests, **delete** the `_PigeonXxxTests.swift` placeholder before adding the first real test file (similar to how Plan A Task 10 removed `PigeonCore.swift` placeholder). The plan B–F authors should call this out explicitly. The placeholder source files (`_PigeonStorage.swift` etc.) should follow the same pattern.

---

## Coverage summary

**Plan deliverables (17 files):** All present at the adapted paths:

- `Pigeon/Pigeon.xcodeproj/project.pbxproj` ✓
- `Pigeon/Pigeon/PigeonApp.swift` ✓ (matches Task 17 exactly, imports `PigeonUI`)
- `Pigeon/Pigeon.xcconfig` ✓ (content matches plan Task 2)
- `Pigeon/OAuthClient.xcconfig.example` ✓
- All six `Packages/Pigeon*/Package.swift` ✓
- `Packages/PigeonCore/Sources/PigeonCore/{IDs,Account,Mail,Errors,Repositories}.swift` ✓
- `Packages/PigeonUI/Sources/PigeonUI/PigeonRootView.swift` ✓
- `README.md` ✓ (paths correctly updated to reflect adapted layout)

**Spec §4 layout (allowing adaptation):**
- `Pigeon.xcodeproj` lives at `Pigeon/Pigeon.xcodeproj` instead of repo root, and xcconfigs are at `Pigeon/*.xcconfig` instead of `Configuration/*.xcconfig`. Documented as a deliberate user choice (commit `9fabc45`) and is internally consistent (gitignore, README, and pbxproj all reference the new paths).
- `Packages/` directory contains all six packages at the canonical repo root, exactly as spec §4 prescribes. Xcode references them via `../Packages/PigeonXxx` (relative to the `.xcodeproj` location) — confirmed in `project.pbxproj:391-414`. No accidental Xcode-copied duplicates.
- `Tests/` for cross-package integration tests not yet created — correctly deferred (spec §4 mentions it, but plan A's file list does not).

**Spec §5 data model (types only):** All seven types (`Account`, `Label`, `Thread`, `Message`, `Attachment`, `SyncState`, plus `Provider` and `Label.LabelType` enums) defined with `Codable, Hashable, Sendable, Identifiable` where appropriate. Field names match the SQL schema in spec §5 (e.g. `accountId` ↔ `account_id`). Booleans are Swift `Bool` (mapping to SQLite `INTEGER` is Plan B's concern). `Provider.gmail.rawValue == "gmail"` matches the schema's `provider TEXT NOT NULL` requirement. ✓

**Spec §10 errors:** `UserFacingError` with `title`/`message`/`recoveryAction`, plus `PigeonError` protocol with `userFacing: UserFacingError` projection. Matches spec §10 exactly. The per-package error enums (`StorageError`, `AuthError`, `GmailError`, `SyncError`) are correctly deferred to Plans B–E. ✓

**Module dependency rules (spec §4 sub-bullets):**
- PigeonCore: no dependencies ✓
- PigeonStorage: PigeonCore + GRDB ✓
- PigeonAuth: PigeonCore + KeychainAccess ✓
- PigeonGmail: PigeonCore only ✓
- PigeonSync: PigeonCore + Storage + Auth + Gmail ✓
- PigeonUI: PigeonCore + Sync ✓
- App target: depends on all six via SPM product dependencies ✓ (verified in `project.pbxproj:86-93`)

**Repository protocols use `AsyncStream<...>`:** Confirmed in `Repositories.swift:13, 22, 31, 39` — `observe()` methods all return `AsyncStream<[T]>` directly, with a top-of-file comment explaining why (Swift 6 strict-concurrency-safe alternative to AsyncSequence existentials). ✓

**Swift 6 readiness across packages:** All six `Package.swift` files use `// swift-tools-version: 6.0` and `swiftLanguageModes: [.v6]`. ✓ (At the package level. The app target itself is Swift 5 in practice — see BLOCKING finding above.)

**Things correctly deferred to Plans B–F:**
- Storage/Auth/Gmail/Sync/UI all contain only their placeholder `_PigeonXxx.swift` (or `PigeonRootView.swift` for UI) — no premature implementations.
- Per-package error enums deferred.
- GRDB schema, ValueObservation, migrations deferred to Plan B.
- OAuth flow, Keychain wrapper, custom URL scheme registration deferred to Plan C.
- Gmail REST client, MIME builder, fixtures deferred to Plan D.
- SyncManager, polling loop deferred to Plan E.
- Three-column SwiftUI, view models, notifications deferred to Plan F.

## Praise

- **AsyncStream-over-LiveQuery comment block** (`Repositories.swift:3-9`) is excellent — explains the design choice in-line so future plans don't try to re-introduce a custom protocol.
- **PigeonCore type uniformity** — every aggregate gets the same `Codable, Hashable, Sendable, Identifiable` conformance set, and every enum gets `String, Codable, Hashable, Sendable`. Easy to extend without one-off bikeshedding.
- **Layout reconciliation in commit `9fabc45`** — turning a user-driven GUI deviation into a clean, internally consistent state (xcconfigs, gitignore, README, pbxproj all aligned) is the right way to handle plan-vs-reality drift. The README's setup instructions correctly reference the new paths.
- **Placeholder naming pattern (`_PigeonXxxPlaceholder.willBeImplementedInPlanX`)** — each placeholder names which plan fills it in. Cheap, clear, and self-documenting for future executors.
- **`#include?` (not `#include`) for the OAuth xcconfig** is the right Xcode syntax for an optional include that gracefully handles a missing real `OAuthClient.xcconfig`.
