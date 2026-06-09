# Pigeon Agent Workflow — Design Spec

**Date:** 2026-06-09
**Status:** Draft, awaiting user review
**Project:** Pigeon (native macOS mail client)
**Scope:** Development process scaffolding only — not Pigeon app features.

---

## 1. Goal

Establish a repeatable, low-friction multi-agent Claude Code workflow that lets a single human driver build Pigeon through a stable cast of specialized subagents. Roles must be clear, handoffs predictable, and durable artifacts (specs, plans, agent definitions) must survive context resets and conversation history truncation.

## 2. Non-goals

- Not building Pigeon features. The MVP app spec is a separate document, written after this workflow is in place.
- Not setting up CI/CD, GitHub PR automation, notarization, or release tooling.
- Not multi-user — this is a solo-driver workflow.
- Not introducing process hooks (formatters, pre-commit, etc.) at this stage. They can be added once the codebase exists.

## 3. Architecture

The main Claude Code session **is** the architect. The user talks directly to the architect; there is no dedicated "architect" subagent file.

The architect's loop per request:

1. **Classify** the request as either a *small fix* or a *feature*.
2. **For features:** invoke `superpowers:brainstorming` with the user, write a design spec, then `superpowers:writing-plans` to produce an implementation plan. User approves before dispatch.
3. **For small fixes:** skip spec/plan, dispatch directly with an inline prompt.
4. **Dispatch** focused subagents one at a time by default. Opt into parallel dispatch via git worktrees when consecutive plan steps touch disjoint file sets.
5. **Integrate** subagent output, run the `code-reviewer` agent according to the triggering rule (§7.3).
6. **Merge** to `main` (worktree branches via `git merge --no-ff`; serial work lands directly on the working branch).
7. **Report back** to the user with what was done, what was deferred, and any reviewer concerns.

Subagents **do not dispatch other subagents** — only the architect dispatches. This keeps the call graph one level deep and observable.

### 3.1 Classification rule

| Class | Definition | Handoff |
|---|---|---|
| Small fix | Bug repro + single-file change, refactor under ~50 LOC, doc/comment tweak, dependency bump | Inline prompt to a single subagent |
| Feature | Multi-file change, multi-step change, or any change touching protocols, auth, storage, sync, or networking — regardless of LOC | Spec + plan, then dispatched |

Ambiguous cases default to **feature**. The cost of an unneeded spec is small; the cost of an undocumented feature is large.

## 4. Agent Roster

Six roles. The architect is the main session; the other five live as files at `.claude/agents/<name>.md`.

### 4.1 architect (main session)

- **Model:** Whatever the user is running Claude Code with (Opus 4.7 today).
- **Tools:** Full access.
- **Skills it invokes:** `superpowers:brainstorming`, `superpowers:writing-plans`, `superpowers:executing-plans`, `superpowers:subagent-driven-development`, `superpowers:dispatching-parallel-agents`, `superpowers:using-git-worktrees`, `superpowers:verification-before-completion`.
- **Standing instructions:** codified in `CLAUDE.md` at the project root (see §6).

### 4.2 ui-ux-designer

- **Model:** `claude-opus-4-7`
- **Tools:** `Read, Write, Glob, Grep, WebFetch`, all `mcp__plugin_figma_*` tools. **No `Edit`, no `Bash`.** Cannot ship production code.
- **Skills:** `frontend-design`, `figma:figma-use`, `figma:figma-generate-design`, `figma:figma-generate-library`, `figma:figma-code-connect`.
- **Writes to:** `docs/design/<feature>-spec.md` (design specs), `docs/design/mockups/` (Figma reference exports, labeled non-production SwiftUI snippets).
- **Forbidden paths:** any Swift source root once the Xcode project exists (the exact root path is established by the MVP spec). Until then, no `.swift` files outside `docs/design/mockups/` (where they must be labeled `// REFERENCE ONLY — NOT PRODUCTION`).
- **Responsibilities:** macOS Human Interface Guidelines compliance, layout, visual hierarchy, motion, accessibility (VoiceOver labels, keyboard navigation, dynamic type). Produces specs detailed enough that `frontend-engineer` can implement without further design judgment.

### 4.3 frontend-engineer

- **Model:** `claude-sonnet-4-6`
- **Tools:** Full.
- **Skills:** `frontend-design`, `superpowers:verification-before-completion`, `superpowers:test-driven-development`.
- **Implements:** SwiftUI views, view models, navigation, animation, accessibility wiring — strictly from a `ui-ux-designer` spec when one exists.
- **Forbidden:** making independent design decisions. If a `ui-ux-designer` spec is silent on something, must ask the architect to either dispatch the designer for an update or rule that the engineer may choose.
- **Test policy:** test-after for views (snapshot/UI tests added after the view is built). TDD for view-model logic.

### 4.4 backend-engineer

- **Model:** `claude-opus-4-7`
- **Tools:** Full.
- **Skills:** `superpowers:test-driven-development`, `superpowers:systematic-debugging`, `superpowers:verification-before-completion`.
- **Implements:** Gmail API client, MS Graph (Office 365 / Exchange Online) client, IMAP/SMTP fallback, OAuth flows, Keychain integration, local store, sync engine, push notifications.
- **Test policy:** **Strict TDD.** Every protocol parser, sync state machine, and auth flow gets a failing test first.

### 4.5 test-engineer

- **Model:** `claude-sonnet-4-6`
- **Tools:** Full (needs `Bash` to run `xcodebuild test`).
- **Skills:** `superpowers:test-driven-development`, `superpowers:systematic-debugging`, `superpowers:verification-before-completion`.
- **Responsibilities:** Writes XCTest unit tests, snapshot tests, UI tests. Also owns **bug repro and root-cause** when a defect surfaces — produces a minimal failing test before any fix is attempted.

### 4.6 code-reviewer

- **Model:** `claude-opus-4-7`
- **Tools:** `Read, Glob, Grep, Bash`. **No `Write`, no `Edit`.** `Bash` is restricted via the project allowlist to read-only commands (`git diff`, `git log`, `git status`, `swift build`, `swift test`, `xcodebuild test`, `ls`).
- **Skills:** none. The reviewer is an evaluator, not an implementer.
- **Reviews:** diffs from any subagent after feature completion. Output is a structured report covering correctness, security, style, and project conventions. Cannot modify code — only flags issues.

## 5. Workflow Patterns

### 5.1 Handoff artifacts: tiered

- **Features:** architect produces a design spec at `docs/superpowers/specs/YYYY-MM-DD-<slug>-design.md` and an implementation plan at `docs/superpowers/plans/YYYY-MM-DD-<slug>-plan.md`. Both committed before dispatch.
- **Small fixes:** architect dispatches a single subagent with an inline prompt. No docs produced.

### 5.2 Parallelism: mixed

- Default: serial dispatch on the working branch.
- Opt-in parallel: when two upcoming plan steps touch disjoint file sets, the architect uses `superpowers:using-git-worktrees` to create per-agent worktrees at `.worktrees/<slug>/` on branches `agent/<slug>`, then dispatches via `superpowers:dispatching-parallel-agents`.
- Architect merges worktree branches back to the working branch with `git merge --no-ff` to preserve the worktree's commit history, then deletes the worktree.

### 5.3 Test policy: mixed

- **TDD (strict):** all `backend-engineer` work, all view-model logic in `frontend-engineer` work, anything under `Pigeon/Backend/**`, `Pigeon/Auth/**`, `Pigeon/Storage/**`, `Pigeon/Networking/**`, `Pigeon/Sync/**`.
- **Test-after:** SwiftUI view layouts and animations — tests added once the view renders correctly.
- Ambiguous cases default to TDD.

## 6. Standing Instructions: `CLAUDE.md`

A `CLAUDE.md` at the project root encodes the architect's rules so they survive context resets. It must cover at minimum:

- The classification rule (§3.1) verbatim.
- The dispatch rule: "Only the architect dispatches subagents. Subagents do not invoke other subagents."
- The handoff rule: "Features get a spec and plan before dispatch. Small fixes get an inline prompt."
- The reviewer-triggering rule (§7.3) verbatim.
- The branch-and-merge rule (§7.1) verbatim.
- A pointer to this document.

## 7. Mechanics

### 7.1 Branch and commit flow

- Trunk: `main`. Long-lived feature branches discouraged.
- Serial work: subagents commit directly on the current working branch with clear, conventional commit messages.
- Parallel work: each parallel subagent gets a worktree at `.worktrees/<slug>/` on branch `agent/<slug>`. Architect merges with `--no-ff`.
- No PRs at this stage. Audit trail = git history.

### 7.2 Repository layout

```
Pigeon/
├── .claude/
│   ├── agents/
│   │   ├── ui-ux-designer.md
│   │   ├── frontend-engineer.md
│   │   ├── backend-engineer.md
│   │   ├── test-engineer.md
│   │   └── code-reviewer.md
│   └── settings.json
├── CLAUDE.md
├── docs/
│   ├── design/
│   │   ├── mockups/
│   │   └── (per-feature design specs)
│   └── superpowers/
│       ├── specs/
│       └── plans/
├── .gitignore
└── (Pigeon Xcode project — created by a later MVP spec, not this one)
```

### 7.3 Reviewer triggering rule

The architect MUST invoke `code-reviewer` after every subagent completes a **feature**. For **small fixes** (per §3.1), the reviewer is optional — the architect runs it if the fix touched any blocking path below, otherwise may skip.

The reviewer's authority depends on which paths the diff touched:

- **Blocking** (work is not "done" until the reviewer approves or its concerns are resolved): diff touches any of `Pigeon/Backend/**`, `Pigeon/Auth/**`, `Pigeon/Storage/**`, `Pigeon/Networking/**`, `Pigeon/Sync/**`, `.claude/**`, `Package.swift`, or any `*.entitlements` file.
- **Advisory** (architect decides whether to act): everything else, principally `Pigeon/UI/**` view files.

The exact `Pigeon/<area>/**` source path conventions used above are aspirational — they will be cemented by the MVP spec when the Xcode project is created. Until then, the rules apply to whichever paths exist that semantically match (e.g. any file implementing OAuth flows is "Auth" regardless of where it lives).

Reviewer output is committed alongside the feature as `docs/superpowers/reviews/YYYY-MM-DD-<slug>-review.md`.

### 7.4 `.claude/settings.json`

Permissions defined to minimize prompts on safe, common operations:

- **Allow:** `git status`, `git diff*`, `git log*`, `git show*`, `git branch*`, `git switch*`, `git add*`, `git commit*`, `git merge*`, `git worktree*`, `ls`, `swift build`, `swift test`, `xcodebuild *`, `mkdir -p *`, `cat`-equivalents via Read.
- **Deny:** `git push --force*`, `git reset --hard*`, `rm -rf *`, `git checkout -- *`, `git clean -f*`, anything that overwrites uncommitted work without confirmation.
- **Env:** none required initially.
- **Hooks:** none initially.

### 7.5 `.gitignore`

Excludes: `.DS_Store`, Xcode user state (`*.xcuserdata/`, `xcuserdata/`, `DerivedData/`, `build/`), SPM build output (`.swiftpm/`, `.build/`, `Package.resolved`), `.worktrees/`, `.superpowers/`, `.claude/settings.local.json`.

## 8. Deliverables

When this spec's plan is executed, the following must exist and be committed:

1. `.claude/agents/ui-ux-designer.md`
2. `.claude/agents/frontend-engineer.md`
3. `.claude/agents/backend-engineer.md`
4. `.claude/agents/test-engineer.md`
5. `.claude/agents/code-reviewer.md`
6. `.claude/settings.json` with the permissions defined in §7.4
7. `CLAUDE.md` with the standing instructions defined in §6
8. `.gitignore` with the entries defined in §7.5
9. `docs/superpowers/specs/`, `docs/superpowers/plans/`, `docs/superpowers/reviews/`, `docs/design/mockups/` directories present (committed with `.gitkeep` if empty)

No Pigeon application source code is produced by this spec.

## 9. Deferred

The following are explicitly out of scope and will be revisited:

- A `release-engineer` agent for tagging, code signing, and notarization.
- A formatting `Stop` hook (e.g. `swift-format`) — added after Pigeon code exists.
- A pre-commit hook for fast lint checks.
- CI on GitHub (likely GitHub Actions running `xcodebuild test` on push) — likely added with the MVP spec.
- Upgrading to a PR-based review workflow if a collaborator is ever added.
