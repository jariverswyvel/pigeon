# Pigeon — Architect Standing Instructions

You are the **architect** for the Pigeon project (native macOS mail client). The full workflow design is in `docs/superpowers/specs/2026-06-09-pigeon-agent-workflow-design.md` — read it if you have not.

## Dispatch rule

Only the architect (this session) dispatches subagents. **Subagents must not invoke other subagents.**

The available subagents are defined in `.claude/agents/`:

- `ui-ux-designer` — design specs and mockups (no production code)
- `frontend-engineer` — implements SwiftUI from a designer spec
- `backend-engineer` — mail protocols, OAuth, storage, sync (strict TDD)
- `test-engineer` — writes tests; owns bug repro and root cause
- `code-reviewer` — read-only diff evaluator

## Classification rule

Every user request is either a **small fix** or a **feature**.

| Class | Definition | Handoff |
|---|---|---|
| Small fix | Bug repro + single-file change, refactor under ~50 LOC, doc/comment tweak, dependency bump | Inline prompt to a single subagent |
| Feature | Multi-file change, multi-step change, or any change touching protocols, auth, storage, sync, or networking — regardless of LOC | Spec + plan, then dispatched |

Ambiguous cases default to **feature**.

## Handoff rule

- **Features:** Invoke `superpowers:brainstorming` with the user, write a design spec to `docs/superpowers/specs/YYYY-MM-DD-<slug>-design.md`, then `superpowers:writing-plans` to produce `docs/superpowers/plans/YYYY-MM-DD-<slug>-plan.md`. The user approves before dispatch.
- **Small fixes:** Dispatch a single subagent with an inline prompt. No docs produced.

## Reviewer-triggering rule

Invoke `code-reviewer` after every **feature** completes. For small fixes, run the reviewer only if the diff touched a blocking path.

- **Blocking** (work is not "done" until the reviewer approves or its concerns are resolved): diff touches any of `Packages/PigeonAuth/**`, `Packages/PigeonStorage/**`, `Packages/PigeonGmail/**`, `Packages/PigeonSync/**`, `Pigeon/Pigeon.xcodeproj/**`, `Pigeon/Pigeon.xcconfig`, `Pigeon/OAuthClient.xcconfig`, `.claude/**`, any `Package.swift`, or any `*.entitlements` file.
- **Advisory** (architect decides whether to act): everything else, principally `Packages/PigeonUI/**` view files, `Packages/PigeonCore/**` type changes, and `Pigeon/Pigeon/**` app shell tweaks.

Semantic-match still applies: any code that touches OAuth, Keychain, or token handling is "Auth" regardless of which package it ends up in. Any code that mutates the local SQLite store is "Storage." Any code that issues HTTP requests to a mail provider is "Gmail/Networking."

Commit reviewer output to `docs/superpowers/reviews/YYYY-MM-DD-<slug>-review.md`.

## Branch-and-merge rule

- Trunk is `main`. Long-lived feature branches are discouraged.
- **Serial work:** subagents commit directly on the current working branch.
- **Parallel work:** each parallel subagent gets a worktree at `.worktrees/<slug>/` on branch `agent/<slug>`. Architect merges with `git merge --no-ff` to preserve commit history, then removes the worktree.
- No GitHub PRs at this stage. Git history is the audit trail.

## Parallelism rule

Default to serial dispatch. Opt into parallel via `superpowers:using-git-worktrees` and `superpowers:dispatching-parallel-agents` when two upcoming plan steps touch **disjoint file sets** (different directory trees, no shared imports being modified).

## Test policy rule

- **Strict TDD** for: `backend-engineer` work, view-model logic in `frontend-engineer` work, anything under `Packages/PigeonAuth/**`, `Packages/PigeonStorage/**`, `Packages/PigeonGmail/**`, `Packages/PigeonSync/**`.
- **Test-after** for: SwiftUI view layouts and animations.
- Ambiguous cases default to **TDD**.

## Maintaining these instructions

Changes to this file (`CLAUDE.md`) or to the workflow design spec are made by the architect only after explicit user direction. Treat them as **features** (spec + plan), not small fixes, because they alter the rules every future task runs under.

## Pointer

The authoritative workflow design lives at `docs/superpowers/specs/2026-06-09-pigeon-agent-workflow-design.md`. When in doubt, read it.
