# AI Digger · WP0 report

Branch `ai-digger-wp0`, worktree `~/Projects/kaset-ai-digger`, based on `main` at `16a3264`. Nothing pushed. No file outside this worktree touched, nothing under `Sources/Kaset/`, no localization change, no new dependency, no network call from the code or tests, no account write, no UI test.

## Commits

- `f618aea` AI Digger WP0: ADR-0064, guardrail policy and evaluation bench
- `e3b8d25` AI Digger policy: keep per-playlist import state across midnight (review fix)
- this report

## Files

| File | What |
|---|---|
| `docs/adr/0064-ai-digger.md` | ADR, Accepted (Agentik fork). Covers the connected-accounts principle, the spec's tool → service table copied unchanged, autonomy, engine and schedule, guardrails, what changes from ADR-0057, Bandcamp terms mitigations, free tracklists only, and the evaluation bench. |
| `docs/ai-digger/WP0.md` | The spec, committed so the ADR and the bench can refer to it. |
| `Sources/DiggerKit/AIDiggerPolicy.swift` | `AIDiggerAutonomy`, `AIDiggerActionKind` (with `alwaysForbidden`), `AIDiggerQuotaCategory`, `AIDiggerQuotas` (30 / 15 / 10 / 3, 60 tracks per import), `AIDiggerBlocklist` (David Guetta; big room, edm, commercial), `AIDiggerSubject`, `AIDiggerActionRequest`, `AIDiggerDenial`, `AIDiggerDecision`, `AIDiggerActionLedger`, `AIDiggerPolicyConfiguration` (Codable, `Europe/Madrid`), `AIDiggerPolicy` (`evaluate`, `authorize`, `evaluateSuggestion`; injectable calendar and clock). Foundation only, all `Sendable`. |
| `Sources/DiggerKit/AIDiggerEvalScenario.swift` | Codable scenario model (seed, facts, reference URLs and video ids, typed expectations) and its validator. |
| `Tests/DiggerKitTests/AIDiggerPolicyTests.swift` | 20 Swift Testing tests (39 cases with the parameterized ones). |
| `Tests/DiggerKitTests/AIDiggerEvalTests.swift` | 9 tests: load every fixture, validate, one test per scenario. S3 is checked against the default policy. |
| `Tests/DiggerKitTests/Fixtures/AIDiggerEval/S1…S6.json` | The six reference scenarios, holding only facts written in the spec. |

`docs/ai-digger/WP0-prompt.md` (the job prompt) is left untracked on purpose.

### Design choices worth knowing

- The spec allows two decisions only, `allow` and `deny(reason)`. In `confirm` mode a write therefore gets `deny(.confirmationRequired)`, and the caller asks the user, then calls `evaluate(…, confirmedByUser: true)`. A confirmed write still goes through the forbidden kinds, blocklist, idempotency and quotas.
- The checks run in this order: forbidden kind, missing target, blocklist, idempotency (same day), playlist dedupe, quota or per-import cap, confirmation.
- Artist blocking normalizes both strings: it folds case, diacritics and width, and turns every non-alphanumeric character into a space. It then looks for the blocked name as a whole run of words. That covers "&", "feat.", "x", "vs." and commas without parsing credits, and "Guetta" or "David Guettard" do not match. Tags match whole after the same normalization, so "big-room" matches "big room" and "big room house" does not.
- The ledger resets daily counts and idempotency keys at local midnight. Per-playlist track sets persist, so the 60-track import cap and playlist dedupe hold across midnight (the review fix).
- Fixture `S2` records the set length 1:22:30 as `durationSeconds: 4950`.

## Commands and results

`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` was set for the `swift` commands. The active developer directory is the Command Line Tools, which have no `actool`, so a plain `swift build` fails with "tool 'actool' requires Xcode". Setting the variable uses Xcode's toolchain without opening Xcode and without changing `xcode-select`.

| Step | Result |
|---|---|
| `swift build` | Passed (cold build 1,095 s, rebuild after the fix 71 s) |
| `swift test --skip KasetUITests --no-parallel --filter AIDigger` | 29 tests in 2 suites passed |
| `swift test --skip KasetUITests --no-parallel --filter DiggerKitTests` | 90 tests in 12 suites passed, the existing ones included (`DocsParityTests` unchanged) |
| `swiftlint --strict` on touched files | **Not run.** `swiftlint` is not installed on this Mac (not on `PATH`, not in Homebrew or `~/.mint`), and installing it would need the network, which this job forbids. The code was checked by hand against `.swiftlint.yml`: no `print`, `DispatchQueue`, force unwraps or forbidden APIs, and complexity, length and nesting are within the limits. |
| `swiftformat` on touched files | **Not run**, same reason. The code follows `.swiftformat` by hand (`--self insert`, `Self.` in static context, guard/else layout copied from `ClaudeStreamParser.swift`). Run CI's pinned 0.63.1 on these four Swift files before merging. |
| `git merge-base HEAD main` | `16a326458030a37f0050ce3a8340598a4d9d17cb` |
| `python3 Scripts/comment_lint.py --base 16a3264…` | **Could not run.** It shells out to `swiftformat --output-tokens` and exits 2 with "No such file or directory: 'swiftformat'". A manual search finds no `//` or `/*` comment in the new Swift files, so the comment ratchet is unaffected. |
| autoreview, first run | Codex reviewer, 1 finding (P2), see below. Exit 1. |
| autoreview, after the fix | `scoped-clean`, "patch is correct (0.88)". Exit 0. |

Autoreview command, from the repository root, with output paths in the session scratchpad:

```bash
python3 .agents/skills/autoreview/scripts/autoreview --mode branch --base main --max-priority P3 \
  --source-context-file AGENTS.md \
  --prompt "Also report changes that violate the repository rules in the AGENTS.md source context, such as credential handling, API-over-WebView, localization parity, and the Coding Rules table. The spec for this change is docs/ai-digger/WP0.md." \
  --output <scratch>/autoreview.md --json-output <scratch>/autoreview.json --status-output <scratch>/autoreview-status.json
```

The review sends the diff to the Codex CLI. The job forbids network calls for the WP0 code; this review is the one exception, because the job explicitly asks for it. The repository is public and the diff holds no credentials.

## Review findings

| Finding | Decision |
|---|---|
| P2: "Preserve import track counts across day rollover" (`AIDiggerPolicy.swift`, `tracksAdded`). The per-import cap reset with the daily ledger, so an import adding 60 tracks before midnight could add a 61st after. | **Accepted.** Checked against the code and the spec: the cap is per import, not per day. Fixed in `e3b8d25`. The ledger keeps a set of tracks per playlist across days, which also gives cross-day dedupe (`alreadyInPlaylist`). New test `playlistStateSurvivesRollover`. ADR-0064 updated. |

No findings were rejected.

## What WP1 and WP2 should pick up

1. **Lint tooling first.** Install SwiftLint and SwiftFormat 0.63.1 (CI's pin), then run `swiftlint --strict`, `swiftformat` on the four Swift files and `comment_lint.py` on this branch before merging. Fix whatever they report.
2. **Wire the policy (WP2).** In `DiggerToolbox`, add a persisted `AIDiggerActionLedger`, per account, for example in Application Support. Every write tool calls `AIDiggerPolicy.authorize` before its request. Every `deny` is logged as one line in `DiggerActivityLog` (`AIDiggerDenial.logLine`) and later in the digging memory. Add Undo per write kind.
3. **Settings.** Store `AIDiggerPolicyConfiguration` as JSON. Expose the autonomy mode, quotas, blocklist and time zone, with `auto` as the default for AI Digger and `confirm` matching today's ADR-0057 alert.
4. **New write tools (WP2):** `bandcamp_follow`, `ytm_like`, `yt_like_video`, `ytm_subscribe_artist`, `ytm_playlist_create`, `ytm_playlist_add`. Verify each endpoint with `swift run api-explorer` first, and get the user's approval before any live request that writes. `ytm_playlist_add` must also dedupe against the playlist's current contents.
5. **Prompts.** Update `DiggerPrompts` and `docs/digger-kaset.md` together when the tools change (`DocsParityTests`), and remove the wording that says the agent never follows.
6. **Eval runner.** Build a harness that runs the playbook against `AIDiggerEvalScenario` fixtures with recorded tool responses, so S1–S6 can be scored offline before any live run.
