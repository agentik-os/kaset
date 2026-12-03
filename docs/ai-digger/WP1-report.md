# AI Digger · WP1 report

Branch `ai-digger-wp1`, stacked on `ai-digger-wp0` (`f618aea`, `e3b8d25`, `a94bd37`) plus the spec commit `edf2e4f`, worktree `~/Projects/kaset-ai-digger`. Nothing pushed, no branch created, switched or deleted, no rebase, merge, stash or reset.

The work stayed inside the WP1 limits:

- No file outside this worktree touched.
- No network call from the code or tests, and no account write.
- No UI test and no new dependency.
- No change to `DiggerPrompts`, `docs/digger-kaset.md`, localization files or user-visible strings.
- `DiggerToolbox`, the tools and the ADR-0057 wishlist confirmation are unchanged.

## Commits

| Commit | What |
|---|---|
| `e0f560a` | AI Digger WP0: lint and format fixes (Step 0) |
| `3576ad3` | AI Digger policy: pause switch and learned veto |
| `73711ca` | AI Digger: audit journal, Undo model and persisted policy store |
| `f7fce7a` | AI Digger opt-in guard: always decline consent prompts |
| `ae3d645` | AI Digger policy service and settings accessors |
| `d7868ec` | ADR-0064: WP1 section |
| `50a2968` | AI Digger: veto artists in titles, keep audit export one row per entry (review fixes) |
| this report | |

## Step 0: lint and format on the WP0 files

- `swiftlint --strict` (Homebrew 0.65.1) on the four WP0 Swift files: clean.
  - SwiftLint crashes ("Loading sourcekitdInProc.framework failed") unless `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` is set, because the active developer directory is the Command Line Tools. Every lint run below uses that variable.
- `swiftformat` 0.63.1 on the same files changed two lines, `compactMap { $0 }` → `compactMap(\.self)` in `AIDiggerPolicy.swift` and `AIDiggerEvalScenario.swift`. The change is formatting only.
- `git merge-base HEAD main` = `16a326458030a37f0050ce3a8340598a4d9d17cb`, and `python3 Scripts/comment_lint.py --base 16a3264…` passes.
- `swift build` and `--filter AIDigger` still passed (29 tests). Committed as `e0f560a`.

## Files

| File | What |
|---|---|
| `Sources/DiggerKit/AIDiggerPolicy.swift` | `AIDiggerPolicyConfiguration.isPaused` (default `false`, lenient decoding of every field). New denials `.paused` and `.userVetoed`. `evaluate`/`authorize` take an optional `vetoes:` argument; WP0 call sites are unchanged. `AIDiggerDenial` and `AIDiggerSubject` become `Hashable`. |
| `Sources/DiggerKit/AIDiggerVetoList.swift` | `AIDiggerVeto` (scope `target` or `artist`) and `AIDiggerVetoList`: exact ids/URLs plus artist names matched like the blocklist in credits and titles, deduplicated, newest 2,000 kept. |
| `Sources/DiggerKit/AIDiggerAuditLog.swift` | `AIDiggerAuditSubject`, `AIDiggerAuditOutcome` (`allowed`, `denied(reason)`, `executed`, `failed(code)`, `undone`), `AIDiggerAuditEntry`, `AIDiggerAuditSummary`, `AIDiggerAuditLog` (cap 5,000, `entries(since:kind:outcome:)`, `todaySummary(calendar:now:)`, `lines()`). |
| `Sources/DiggerKit/AIDiggerUndo.swift` | `AIDiggerUndoInverse` (the five inverses), `AIDiggerUndoEntry` (7-day expiry, `undone` flag), `AIDiggerUndoStack` (push, `pending(at:)`, `markUndone`, `prune`, cap 200). |
| `Sources/DiggerKit/AIDiggerPolicyStore.swift` | `AIDiggerPolicyState` (`schemaVersion` 1, every field defaulted; `evaluate`, `recordExecuted`, `recordFailed`, `markUndone` compose policy, ledger, audit, Undo and veto) and the `AIDiggerPolicyStore` actor (see "Design choices" below). |
| `Sources/DiggerKit/AIDiggerOptInGuard.swift` | `AIDiggerOptInResponse` (`decline`, `notAnOptIn`, no accept case) and `AIDiggerOptInGuard.response(forPrompt:)`, with English, French, Spanish, German and Italian phrases. |
| `Sources/Kaset/Services/Digger/AIDiggerPolicyService.swift` | `@MainActor @Observable` service: one store per account key, `load`, `configuration(for:)`, `evaluate`, `record`, `recordFailure`, `pendingUndo`, `markUndone`, `pause()`/`resume()`, `flush()`. Default directory `Application Support/Kaset/AIDigger/`, `nil` (in memory) under unit and UI tests. |
| `Sources/Kaset/Services/Digger/DiggerSettings.swift` | `aiDiggerAutonomy` (default `auto`) and `aiDiggerPaused` (default `false`) in `UserDefaults`. Nothing but the service reads them. |
| `Tests/DiggerKitTests/AIDiggerTestSupport.swift` | Shared temporary-directory and Madrid-date helpers. |
| `Tests/DiggerKitTests/AIDiggerPolicyStoreTests.swift` | 10 tests. |
| `Tests/DiggerKitTests/AIDiggerAuditLogTests.swift` | 8 tests. |
| `Tests/DiggerKitTests/AIDiggerUndoTests.swift` | 9 tests. |
| `Tests/DiggerKitTests/AIDiggerVetoTests.swift` | 4 tests. |
| `Tests/DiggerKitTests/AIDiggerOptInGuardTests.swift` | 3 tests: 17 declined phrasings, 8 negatives, and that the response has no accept case. |
| `Tests/KasetTests/AIDiggerPolicyServiceTests.swift` | 5 tests: settings defaults, no default persistence under tests, persist and restart through a temporary directory, separate account keys, pause/resume and confirm mode. |
| `docs/adr/0064-ai-digger.md` | New "WP1" section, plus one sentence in Consequences that now points to it. |

`git diff main...HEAD --stat` under `Sources/Kaset/` shows only `AIDiggerPolicyService.swift` (new, 150 lines) and `DiggerSettings.swift` (+16).

### Design choices worth knowing

- **Order of checks** in `evaluate`:
  1. forbidden kind
  2. paused
  3. missing target
  4. blocklist
  5. veto
  6. idempotency
  7. playlist dedupe
  8. quota or per-import cap
  9. confirmation

  Forbidden kinds keep answering `forbidden` while paused, so the WP0 tests stay valid.
- **Settings vs file.** `DiggerSettings` holds the source of truth for autonomy and pause, since both are global switches. The service copies them into the account's configuration before every evaluation. Quotas, blocklist and time zone live in the per-account file.
- **File names.** A safe ASCII slug of the account key (at most 64 characters) plus an 8-hex FNV-1a hash of the raw key, so `bandcamp:123` and `bandcamp/123` get different files and `../..` cannot leave the directory.
- **Writes.**
  - Writes are atomic, and saves are debounced (1 s by default, injectable); `flush()` writes at once.
  - A store without a file URL keeps state in memory; the service uses this under tests.
  - The file holds pretty-printed, sorted JSON with the default date encoding, so reloads compare equal.
- **Newer schema.** A probe reads `schemaVersion` first. When it is newer than 1, the file loads leniently and read-only and is never written back, even when the rest fails to decode.
- **Corrupt file.**
  - If the file is not JSON, or does not decode, it is renamed `<name>.corrupt-<yyyyMMdd-HHmmss>.json`. The timestamp is UTC, and `-1`, `-2` … are appended if that name exists, so two corruptions in one second keep both copies.
  - Defaults replace it and are written on the next save.
  - If the rename fails, the store goes read-only rather than overwrite the file.
- **Undo.**
  - Undo never touches the ledger, so there is no quota refund.
  - It vetoes the target. For `unfollow` (Bandcamp follow and YTM subscribe) it also vetoes the subject's artists, because there the artist is what was followed.
  - Inverses are data only. Nothing in WP1 performs them.
- **Audit.** `AIDiggerPolicyState.evaluate` writes exactly one entry per decision, and a denial's note is `AIDiggerDenial.logLine`. The entry type has a closed set of fields, with no `Data`, headers or dictionaries. A test pins the field names through `Mirror` and through the encoded JSON keys.
- **Opt-in guard.** It matches whole words after the blocklist's normalization (case, diacritics, punctuation). It does not match the bare word "subscribe", so YouTube Music's "Subscribe to this artist?" stays `.notAnOptIn`.

## Commands and results

`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` was set for every `swift`, `swiftlint` and `swiftformat` command.

| Step | Result |
|---|---|
| `swift build` | Passed. A full rebuild after touching DiggerKit takes about 10 minutes, because the large `Kaset` target depends on it. |
| `swift test --skip KasetUITests --no-parallel --filter AIDigger` | 63 tests in 7 suites (DiggerKitTests) + 5 tests in 1 suite (KasetTests) passed. |
| `--filter DiggerKitTests` | 124 tests in 17 suites passed, including `DocsParityTests`. |
| `--filter DiggerToolboxTests` | 10 tests passed. |
| `--filter ClaudeDiggerEngineTests` | 3 tests passed. |
| `--filter DocsParityTests` | 4 tests passed. |
| `swiftlint --strict` on the 15 touched Swift files | Clean. |
| `swiftformat` 0.63.1 on the touched files only | Applied; `swiftformat --lint` reports 0 files to format. |
| `python3 Scripts/comment_lint.py --base 16a3264…` | Passes. |
| autoreview, first run | 3 findings, see below. Exit 1. |
| autoreview, after the fixes | `scoped-clean`, "patch is correct (0.86)". Exit 0. |

The test build also prints one existing warning ("Requirement 'error.errorDescription?.isEmpty' is ambiguous"), which is not in an AI Digger file.

Autoreview command, from the repository root, with outputs in the session scratchpad:

```bash
python3 .agents/skills/autoreview/scripts/autoreview --mode branch --base ai-digger-wp0 --max-priority P3 \
  --source-context-file AGENTS.md \
  --prompt "Also report changes that violate the repository rules in the AGENTS.md source context. The spec for this change is docs/ai-digger/WP1.md."
```

## Lint conflict resolved

SwiftLint's `modifier_order` wants `nonisolated public let`, but SwiftFormat 0.63.1 rewrites it to `public nonisolated let`, so the two tools disagree. I removed `nonisolated` from the store's two constants (`accountKey`, `fileURL`). Callers in other modules now read them with `await`, which only the tests do.

## Review findings

| Finding | Decision |
|---|---|
| P2: learned artist vetoes ignore title credits, while the blocklist checks titles. A "Various Artists" upload titled "Tripmastaz - Track" passed. | **Accepted.** The veto now checks `subject.title` like the blocklist. Test added; ADR wording updated. Fixed in `50a2968`. |
| P3: tabs and newlines inside fields break the tab-separated `lines()` export. | **Accepted.** Each field has its tabs and line breaks replaced by spaces before joining. Test added. Fixed in `50a2968`. |
| P3: static helpers should call `Self.fileName` / `Self.slug`, per AGENTS.md. | **Rejected.** I wrote `Self.`; SwiftFormat 0.63.1, the version CI pins, rewrites static-context `Self.` to `self.` under this repo's `.swiftformat`, and CI runs `swiftformat --lint`. Existing static code does the same (`DiggerToolArguments.swift`, `DiggerKitTestSupport.swift`). Restoring `Self.` would fail CI. |

## What WP2 should pick up

1. **Wire the service into `DiggerToolbox`.**
   - Choose the account key: `bandcamp:<fanID>` from `BandcampAccount` and `ytm:<accountID>` from the signed-in YouTube account. Never use a cookie or token value in the key.
   - Each write tool calls `AIDiggerPolicyService.evaluate` before its request, then `record` after success or `recordFailure(code:)` after an error.
   - Mirror every denial into `DiggerActivityLog` with `AIDiggerDenial.logLine`.
2. **Undo execution.** Map each `AIDiggerUndoInverse` to the client call that reverses it: `rateSong` back to indifferent, `toggleWishlist` off, `toggleFollow` off, removing the track from the playlist, deleting a playlist AI Digger created. Run these only from an explicit user action, then call `markUndone`, which records the veto. Verify the playlist removal endpoints with `swift run api-explorer` first.
3. **Mode switch.** In `confirm` mode keep the ADR-0057 alert path. In `auto` mode `bandcamp_wishlist_add` uses the policy instead of the alert, and its 300 s timeout no longer applies.
4. **New write tools:** `bandcamp_follow`, `ytm_like`, `yt_like_video`, `ytm_subscribe_artist`, `ytm_playlist_create` and `ytm_playlist_add`. Each goes through the policy. Verify each endpoint read-only with `api-explorer`, and get the user's approval before any live write.
5. **Prompts and docs.** Update `DiggerPrompts` and `docs/digger-kaset.md` together (`DocsParityTests`): AI Digger may now like, follow and wishlist within the quotas, and still never buys, unfollows, deletes or posts.
6. **Opt-in guard.** Route any consent prompt a future path meets (Bandcamp follow sheets, sign-up dialogs) through `AIDiggerOptInGuard`.
7. **Settings UI** (when a UI work package allows new strings): autonomy, pause, quotas, blocklist, pending Undo list and an audit export. This needs the localization catalog and its `.lproj` mirrors updated together.
8. **Offline eval runner.** Run the playbook against the S1–S6 fixtures with recorded tool responses, using the policy state as the oracle for S3 (one denial entry) and S4 (`alreadyInPlaylist`, 0 tracks added).
