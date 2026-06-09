# Review — pigeon-agent-workflow — 2026-06-09

**Diff range:** `92e13a8..43d7442` (spec + plan + nine scaffolding commits)
**Files reviewed:** 11 (`CLAUDE.md`, `.gitignore`, `.claude/settings.json`, 5 agent files, 3 `.gitkeep` placeholders)
**Verdict:** APPROVE-WITH-NOTES

This is a holistic review of the workflow-scaffolding implementation. Each task was reviewed individually during execution; this pass evaluates coverage, coherence, role-boundary tiling, safety, and process completeness against the design spec at `docs/superpowers/specs/2026-06-09-pigeon-agent-workflow-design.md`.

## Summary

The scaffolding is solid and internally coherent. Every deliverable in spec §8 exists in the repo with content that materially honors the spec. Role boundaries tile cleanly with no observable overlaps and only the gaps the spec itself defers (release engineering, CI, hooks). `CLAUDE.md` gives the architect everything needed to drive the workflow without re-reading the spec on every turn. Safety constraints on `code-reviewer` and `ui-ux-designer` are enforced through the frontmatter `tools:` declarations, which the harness honors.

One notable spec deviation (designer's Figma tooling) and a handful of advisory observations are listed below.

## Findings

### [BLOCKING] ui-ux-designer is missing the Figma MCP tooling required by spec §4.2 (confidence: 95)

**File:** `.claude/agents/ui-ux-designer.md:4`

The spec §4.2 mandates: *"Tools: `Read, Write, Glob, Grep, WebFetch`, all `mcp__plugin_figma_*` tools."* and *"Skills: `frontend-design`, `figma:figma-use`, `figma:figma-generate-design`, `figma:figma-generate-library`, `figma:figma-code-connect`."*

The agent's frontmatter `tools:` line is `Read, Write, Glob, Grep, WebFetch` — every Figma MCP tool is omitted. The body of the agent file likewise never mentions Figma, the Figma MCP server, or any of the named figma skills. The plan itself (Task 4) propagated this omission, so this is not a deviation introduced during execution — it was baked into the plan and shipped.

Why it matters: a Pigeon-flavored design workflow without Figma is workable on paper (the designer can produce Markdown specs), but the spec's stated intent was to enable Figma round-trips (mockup generation, code-connect mapping, library extension). Without the MCP tools allowlisted in frontmatter, the designer cannot invoke them even if dispatched with a Figma URL. This silently degrades a documented capability.

**Recommendation:** Either (a) amend `ui-ux-designer.md` frontmatter to add `mcp__plugin_figma_figma__*` tools and add a body section explaining when to use Figma vs Markdown-only specs, or (b) explicitly update the spec to drop the Figma tooling and document why. Option (a) is the closer match to the spec's intent. Flagging as BLOCKING because the architect must consciously choose which way to reconcile spec and implementation before this scaffolding is considered "done" relative to spec §8.

---

### [ADVISORY] Agent bodies do not name the skills the spec said they should invoke (confidence: 80)

**File:** `.claude/agents/ui-ux-designer.md` (all), `.claude/agents/frontend-engineer.md` (partial)

Spec §4 lists per-agent skills (`frontend-design` for designer + frontend, `superpowers:systematic-debugging` for backend and test, etc.). The agent bodies mention some skills inline (`superpowers:test-driven-development`, `superpowers:verification-before-completion`, `superpowers:systematic-debugging`) but not others (`frontend-design` is never named in either the designer or frontend-engineer file).

Skills are not declared in agent frontmatter — they are global. So this is not a functional regression. But naming the expected skills in the agent body acts as a hint to the subagent at dispatch time. Worth a small touch-up pass.

**Recommendation:** Add one-line "Skills you should use" sections to each agent body listing the spec-named skills, mirroring the patterns already used in `backend-engineer.md` and `test-engineer.md`.

---

### [ADVISORY] `.claude/settings.json` allows `git checkout:*` while denying only `git checkout -- :*` — narrow denylist (confidence: 75)

**File:** `.claude/settings.json:10,34`

The allow list contains `Bash(git checkout:*)` and the deny list contains `Bash(git checkout -- :*)`. Claude Code's permission matcher gives deny precedence, so the destructive `git checkout -- <path>` is correctly blocked. However, `git checkout <branch>` is broadly allowed, which can clobber an uncommitted working tree if files conflict. This matches the spec's permissiveness intent but is slightly broader than spec §7.4 listed (the spec listed `git switch*` for branch changes, not `git checkout*`).

Additionally, the deny pattern `Bash(git checkout -- :*)` includes a literal space before the `:` (matches `git checkout -- <anything>`). Worth a manual smoke test that `git checkout -- README.md` actually triggers the deny rule in this harness; pattern-matching idioms vary.

**Recommendation:** Either trim `git checkout:*` from allow (keeping `git switch:*`, which the spec explicitly named) or add a comment in a meta-doc noting the deliberate broadening. Manual smoke-test the deny pattern once with a sacrificial file to confirm precedence works as expected.

---

### [ADVISORY] No agent owns updating `CLAUDE.md` or the spec when workflow rules change (confidence: 75)

**File:** `CLAUDE.md` (whole file) — pointer to the spec at line 63

The workflow has a clean dispatch loop for feature work but no documented protocol for evolving the workflow itself. If the user later says "from now on, run the reviewer on every commit, not just features," it is unclear whether the architect should:

- Edit `CLAUDE.md` directly,
- Open a new spec under `docs/superpowers/specs/`,
- Or treat it as a small fix to a doc.

The spec §3 says the architect handles all dispatch, but `CLAUDE.md` itself doesn't say who maintains `CLAUDE.md`. By default, the architect would, but it's worth one explicit sentence.

**Recommendation:** Add a one-line note to `CLAUDE.md` (e.g., under "Pointer"): "Changes to this file or to the design spec are made by the architect after explicit user direction; treat them as features (spec + plan)."

---

### [ADVISORY] `frontend-engineer` forbids touching `Package.swift` but the project doesn't have one yet (confidence: 70)

**File:** `.claude/agents/frontend-engineer.md:40`

The frontmatter and body assume an SPM-style layout (`Package.swift`) when the spec §7.2 and the plan both note the project is Xcode-based and `Package.swift` may not exist (the Xcode project is "created by a later MVP spec"). The forbidden-paths list mentions `Package.swift` and the test policy references `swift test`, which works for SPM packages but not for an `.xcodeproj`. This is consistent with the spec (which also conflates the two), so it's not strictly a deviation — but it will cause friction the first time the MVP spec instantiates the project as an Xcode app rather than an SPM package.

**Recommendation:** No change today. Note this for the MVP spec author: decide SPM vs Xcode project format and update the agent files accordingly in one pass.

---

### [ADVISORY] Reviewer's Bash allowlist relies on inherited project settings, not the agent file (confidence: 70)

**File:** `.claude/agents/code-reviewer.md:4`

Spec §4.6 says: *"`Bash` is restricted via the project allowlist to read-only commands."* The agent file declares `tools: Read, Glob, Grep, Bash` and depends on `.claude/settings.json` to constrain what Bash commands resolve. The current `settings.json` allows `git add:*`, `git commit:*`, `git merge:*`, `git push:*`, etc. — which are NOT read-only.

The harness applies settings globally, not per-agent. So when the architect dispatches `code-reviewer`, the reviewer technically inherits write-capable git commands via Bash, despite the spec saying it should not. There is no Write/Edit tool, so it cannot author files, but it could in principle `git commit` or `git push`. Risk is low because the agent body explicitly forbids modifications and the reviewer is invoked with a read-only prompt, but the safety claim in the spec is stronger than what the settings actually enforce.

**Recommendation:** Acknowledge this as a structural limitation of subagents sharing one `settings.json`. Either (a) accept and document the risk (the agent's body prompt is the safety boundary), or (b) defer a future improvement where per-agent permission scoping is possible. Not blocking; the prompt-level guard is sufficient for a solo workflow.

---

## Coverage check vs spec §8

| # | Deliverable | Status |
|---|---|---|
| 1 | `.claude/agents/ui-ux-designer.md` | Present, content matches §4.2 except Figma tooling (see BLOCKING finding) |
| 2 | `.claude/agents/frontend-engineer.md` | Present, content matches §4.3 |
| 3 | `.claude/agents/backend-engineer.md` | Present, content matches §4.4 |
| 4 | `.claude/agents/test-engineer.md` | Present, content matches §4.5 |
| 5 | `.claude/agents/code-reviewer.md` | Present, content matches §4.6 (see advisory on Bash scoping) |
| 6 | `.claude/settings.json` | Present, allow/deny aligned with §7.4 (with two advisory notes) |
| 7 | `CLAUDE.md` | Present, covers all §6 required items |
| 8 | `.gitignore` | Present, matches §7.5 |
| 9 | All directories with `.gitkeep`s | `docs/design/mockups/.gitkeep` and `docs/superpowers/reviews/.gitkeep` present; `specs/` and `plans/` populated rather than gitkept (acceptable) |

## Coherence check

- Role boundaries tile cleanly. `ui-ux-designer` writes specs to `docs/design/`, `frontend-engineer` reads from `docs/design/` and writes to `Pigeon/UI/**`, `backend-engineer` writes to backend paths and is forbidden from `Pigeon/UI/**` and `docs/design/**`, `test-engineer` writes tests under `Tests/`, `code-reviewer` writes only to `docs/superpowers/reviews/`. No overlap.
- Cross-references are consistent: `ui-ux-designer` names `frontend-engineer` as its downstream consumer; `frontend-engineer` instructs to read the `ui-ux-designer` spec first; both backend and frontend correctly defer to each other on out-of-scope work.
- Designer's "no production code" rule is enforced structurally: frontmatter has no `Edit` or `Bash`, so the agent literally cannot run a compiler or modify existing Swift files. Good.
- Reviewer's "read-only" rule is enforced for file modifications (no `Write`/`Edit`), but `Bash` is broadly allowlisted at project scope — see advisory #6.

## Process-loop check

The full feature loop is captured end-to-end:

1. User request → architect classifies (CLAUDE.md §classification).
2. Architect runs brainstorming → writes spec to `docs/superpowers/specs/`.
3. Architect runs writing-plans → writes plan to `docs/superpowers/plans/`.
4. User approves; architect dispatches subagent(s) per plan task.
5. Subagent commits on working branch (or its worktree branch).
6. Architect runs `code-reviewer` per §7.3 trigger; review is committed to `docs/superpowers/reviews/`.
7. Worktree branches merge with `--no-ff`; serial work lands directly.
8. Architect reports to user.

All artifacts have a home and a naming convention. Loop is complete.

## Things the spec missed (not findings; for the user to consider later)

- No documented protocol for what happens when a subagent's commit history is messy and needs squashing before merge. The architect can do it ad-hoc, but a one-liner in §7.1 would help.
- No documented expiration / archival for old specs and plans. After 50+ features, `docs/superpowers/specs/` will be cluttered. Defer.
- The `release-engineer` agent is correctly deferred (spec §9), but the spec doesn't say who signs/notarizes ad-hoc dev builds in the interim. Probably out of scope until the MVP exists; flagging here for visibility.

## Praise

- `CLAUDE.md` is genuinely tight. It reproduces every rule from spec §6 verbatim and adds nothing that would drift from the spec. The architect can drive the workflow from this file alone.
- The five agent files have a consistent structure (role, boundaries, process, forbidden) that will scale well when a sixth agent (release engineer) is added.
- The `backend-engineer` file is especially strong on the security non-negotiables (Keychain-only tokens, PKCE-required OAuth, never-log list). It reads like production security guidance, not boilerplate.
- The choice to use model aliases (`opus`, `sonnet`) per the plan's note is the right call for a config-only repo with no pinning needs.
- `.claude/settings.json` is appropriately permissive for the common safe path and strict on the genuinely destructive ones. The mid-task addition of `git branch -D` to deny (commit `02514bd`) shows the right reflexes.

---

**Final verdict:** APPROVE-WITH-NOTES. One blocking item (designer Figma tooling deviation from spec §4.2) and five advisory items. The blocking item should be resolved before the next feature dispatches — either by amending the agent file or by patching the spec.

**Blocking findings:** 1
**Advisory findings:** 5
