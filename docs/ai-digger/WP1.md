# AI Digger · WP1 — Guardrails made real: lint, persistence, audit log, Undo, opt-in guard

Status: in progress · branch `ai-digger-wp1`, stacked on `ai-digger-wp0` (f618aea, e3b8d25, a94bd37) · worktree `~/Projects/kaset-ai-digger`
Plan: "AI Digger dans Kaset – audit et plan", WP1. Read first: `docs/ai-digger/WP0.md`, `docs/ai-digger/WP0-report.md` (section "What WP1 and WP2 should pick up"), `docs/adr/0064-ai-digger.md`, `AGENTS.md`.

## Branch decision

WP1 continues on a new branch `ai-digger-wp1` created from `ai-digger-wp0` (already created and checked out in this worktree; do not create, switch or delete branches). WP0 stays reviewable on its own and WP1 can be rebased independently. Commit on `ai-digger-wp1` only. Never push, rebase, merge, stash or reset.

## Reconciling the plan with the WP0 report

The plan's WP1 ("DiggerPolicy: autonomy levels, blocklist, quotas per run, newsletter refusal, audit log") was partly delivered in WP0 as the pure `AIDiggerPolicy` (modes, quotas, blocklist, idempotency, forbidden kinds). The WP0 report assigns the remaining work as follows:

- Lint tooling and fixes: WP1, first.
- Persisted ledger, configuration, settings storage, Undo, audit log: WP1.
- Wiring the policy into `DiggerToolbox` write tools, the new write tools, prompts and docs, the offline eval runner: WP2 (not in WP1).

So WP1 = lint pass + persistence + audit journal + Undo model + learned veto + opt-in guard + pause switch. It changes no tool behaviour and adds no UI.

## Rules

- Work only inside `~/Projects/kaset-ai-digger`. Never touch `~/Projects/kaset-upstream-ref`, `.claude/worktrees/*`, other `kaset-*` worktrees, or the AGK sessions `kaset`, `mbc`, `vidops`, `claude-x-134048`.
- No write to a live account (no like, follow, wishlist, playlist, subscription request), no network call from code or tests, no UI tests, no new dependency, no credentials anywhere.
- No change to `DiggerPrompts` or `docs/digger-kaset.md` (DocsParityTests), no localization change, no new user-visible strings.
- The existing app behaviour (ADR-0057 wishlist confirmation, tool set) stays exactly as it is.
- Follow AGENTS.md: Swift 6, no source comments, no force unwraps, `@MainActor` on `@Observable` classes, Swift Testing, `.task` rather than `.onAppear { Task {} }`, `Self.` in static context, `self.` in instance context.
- Set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for every `swift` command.

## Step 0 — Lint tooling and fixes (do this first)

SwiftLint (current Homebrew, as CI does) and SwiftFormat 0.63.1 (CI pin) are already installed on this Mac: `swiftlint --version`, `swiftformat --version` (must print 0.63.1). Do not install anything else. On the branch:

1. `swiftlint --strict` on the WP0 Swift files, then fix what it reports.
2. `swiftformat` on the WP0 Swift files only (never on the whole repo), then check the diff is formatting only.
3. `git merge-base HEAD main`, then `python3 Scripts/comment_lint.py --base <that sha>`.
4. `swift build` and `swift test --skip KasetUITests --no-parallel --filter AIDigger` still pass.
5. Commit the fixes as one commit "AI Digger WP0: lint and format fixes". If nothing changes, say so in the report.

## Deliverables

### 1. Persisted policy state (`Sources/DiggerKit/AIDiggerPolicyStore.swift`, Foundation only)

- `AIDiggerPolicyState` (Codable, `Sendable`, `schemaVersion` = 1): `configuration: AIDiggerPolicyConfiguration`, `ledger: AIDiggerActionLedger`, `vetoes`, `audit`, `undo`. Every field decodes with a default; an unknown newer `schemaVersion` loads read-only and is never written back.
- `AIDiggerPolicyStore` (actor): injectable file URL, atomic writes, debounced saves (injectable delay, `flush()`), a corrupt file is renamed `<name>.corrupt-<yyyyMMdd-HHmmss>.json` and replaced by defaults, never deleted. One state per account key (a string such as `bandcamp:<fanID>` or `ytm:<accountID>`); the key is part of the file name after a safe slug.
- Existing `AIDiggerPolicyConfiguration` gains `isPaused: Bool` (default `false`). Decoding old JSON without it must still work (test it). `AIDiggerPolicy.evaluate` returns `deny(.paused)` for every write while paused, in both modes; reads are unaffected.

### 2. Audit journal (`Sources/DiggerKit/AIDiggerAuditLog.swift`)

- `AIDiggerAuditEntry` (Codable): id, timestamp, `kind: AIDiggerActionKind`, subject summary (artist, title, URL or id, as given), outcome (`allowed`, `denied(reason)`, `executed`, `failed(code)`, `undone`), origin (engine or trigger string), optional note. No cookies, tokens or request bodies, ever.
- `AIDiggerAuditLog` (value type): append, cap at 5,000 entries (oldest dropped), `entries(since:kind:outcome:)`, `todaySummary(calendar:now:)` (counts per kind and outcome, used later by the French digest), and `lines()` for export. Each denial from `AIDiggerPolicy` maps to one entry through `AIDiggerDenial.logLine`.

### 3. Undo model (`Sources/DiggerKit/AIDiggerUndo.swift`)

- `AIDiggerUndoEntry`: the executed action (kind, target id/URL, timestamp), the inverse to perform (`unlikeTrack`, `removeFromWishlist`, `unfollow`, `removeTrackFromPlaylist`, `removeAgentCreatedPlaylist`), expiry (default 7 days), `undone` flag.
- `AIDiggerUndoStack`: push, `pending()`, `markUndone(id)`, prune expired, cap 200 entries. Inverses are executable only on an explicit user request. They are not agent actions: `AIDiggerPolicy` still denies unlike, unfollow, delete and remove for the agent in both modes (keep the WP0 tests green).
- Undo does not refund quota (prevents like/unlike loops). Instead an undone action adds its target to the veto list.

### 4. Learned veto (`AIDiggerVetoList` in `AIDiggerPolicyStore.swift` or its own file)

- Targets the user reverted (and, later, passed on) are never acted on again by the agent: `AIDiggerPolicy.evaluate` returns `deny(.userVetoed)` for a vetoed target, any kind, any day. Subjects are keyed by the same normalized identity as the blocklist and by exact id/URL. Capped at 2,000 entries.

### 5. Opt-in guard (`Sources/DiggerKit/AIDiggerOptInGuard.swift`)

- Pure function `AIDiggerOptInGuard.response(forPrompt:)` returning `.decline` for any email, newsletter, marketing or "keep me updated" consent question (English, French, Spanish, German, Italian keywords, case and diacritics insensitive), and `.notAnOptIn` otherwise. It never returns an accept. It exists so any future code path that meets such a prompt can only decline. Tests cover at least 12 phrasings, and that "Add to wishlist?" or "Follow this artist?" are `.notAnOptIn`.

### 6. App-side service (no UI, no tool wiring)

- `Sources/Kaset/Services/Digger/AIDiggerPolicyService.swift`: `@MainActor @Observable` class that owns one `AIDiggerPolicyStore` per account key, exposes `configuration`, `evaluate`, `record`, `pending undo`, `pause()`/`resume()`, and loads lazily with `.task`-friendly async methods. Default file location `Application Support/Kaset/AIDigger/<slug>.json`; persistence is off under unit and UI tests (tests pass a temporary URL), like the digging memory.
- `DiggerSettings` gains `aiDiggerAutonomy` and `aiDiggerPaused` accessors backed by `UserDefaults`, default `auto` and `false`, with no settings view and no new strings. Nothing calls them yet except the service. `DiggerToolbox` and every tool stay unchanged.

### 7. ADR and docs

- Append a "WP1" section to `docs/adr/0064-ai-digger.md`: persistence layout, audit log fields, Undo semantics (no quota refund, veto), opt-in guard, pause switch, and that wiring belongs to WP2.

## Tests (Swift Testing)

- `Tests/DiggerKitTests/AIDiggerPolicyStoreTests.swift`: round trip; old JSON without `isPaused` decodes; unknown newer schema is read-only; corrupt file quarantined and defaults loaded; debounced write and `flush()`; one file per account key; `isPaused` denies writes in `auto` and `confirm`, allows reads.
- `Tests/DiggerKitTests/AIDiggerAuditLogTests.swift`: cap at 5,000, filters, `todaySummary` in `Europe/Madrid` across midnight, denial maps to one entry, no field can hold a request body (type-level).
- `Tests/DiggerKitTests/AIDiggerUndoTests.swift`: push, expiry prune, cap 200, `markUndone`, undo adds a veto, undo does not refund quota, the agent still cannot unlike or unfollow.
- `Tests/DiggerKitTests/AIDiggerVetoTests.swift`: vetoed id and normalized artist denied on any day, unrelated target allowed, cap 2,000.
- `Tests/DiggerKitTests/AIDiggerOptInGuardTests.swift`: the 12+ phrasings and the negatives.
- `Tests/KasetTests/AIDiggerPolicyServiceTests.swift`: service loads, evaluates, records and persists through a temporary file; two account keys stay separate; pause and resume; `DiggerSettings` defaults. No network, no real container path.
- All WP0 tests and the existing `DiggerKitTests`, `DiggerToolboxTests`, `ClaudeDiggerEngineTests` and `DocsParityTests` still pass.

## Acceptance criteria

1. `swiftlint --strict` is clean on every touched Swift file; `swiftformat` 0.63.1 leaves no diff on them; `comment_lint.py --base <merge-base>` passes.
2. `swift build` passes; `swift test --skip KasetUITests --no-parallel --filter AIDigger` passes; `--filter DiggerKitTests` passes; `--filter DiggerToolboxTests`, `--filter ClaudeDiggerEngineTests` pass.
3. A paused policy denies every write; a vetoed target is denied; an undone action cannot be repeated by the agent; the opt-in guard never accepts.
4. State survives a restart (store reload test) and a corrupt file never loses the backup copy.
5. `git diff main...HEAD --stat` shows no change under `Sources/Kaset/` other than the new `AIDiggerPolicyService.swift` and the small `DiggerSettings` accessors, no localization file, no `DiggerPrompts` or `docs/digger-kaset.md` change.
6. ADR-0064 has the WP1 section and matches this spec.

## Finish

1. Commit in logical commits on `ai-digger-wp1`. Do not push.
2. Run autoreview from the repository root: `python3 .agents/skills/autoreview/scripts/autoreview --mode branch --base ai-digger-wp0 --max-priority P3 --source-context-file AGENTS.md --prompt "Also report changes that violate the repository rules in the AGENTS.md source context. The spec for this change is docs/ai-digger/WP1.md."` Fix valid findings, rerun once.
3. Write `docs/ai-digger/WP1-report.md` in the style of `WP0-report.md`: commits, files, commands and results, findings accepted or rejected, what WP2 should pick up. Commit it.
4. Print a short final summary and stop idle. Do not start WP2.
