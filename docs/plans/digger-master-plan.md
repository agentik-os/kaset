> Authorship: Written by the lead engineer (takeover Claude Code session) on 2026-12-03, about 23:40 CET, from the user's requests and the takeover audits. Plan of record for the Digger takeover. Copied from the untracked `.build/` folder into git on 2026-12-04 (plan item A5). Local paths are shortened to `~`, personal addresses and account ids are removed; otherwise the text is unchanged, so file references such as `.build/...` point at the old location. ADR numbers follow `docs/adr/README.md` (fork registry), which supersedes any number written here.

# Digger master plan: from Kaset fork to "Digger"

Author: lead engineer (takeover session), 2026-12-03, about 23:40 CET.
Repo: `~/Projects/kaset-upstream-ref` (fork `agentik-os/kaset`, upstream `sozercan/kaset`).
Inputs: `.build/takeover-backlog-20261203.md`, the two coverage-gap audits, the control inventory (5 areas, about 475 entries, 409 rows after merging duplicates), the wishlist diagnosis, the control-verification test strategy, `.build/wave2-decisions.md`, `.build/kaset-studio-{prompt,decisions}.md`, the approved design canvas (artifact `<design canvas artifact>`, local copy `<local scratchpad, not in git>/digger-canvas/project/*.dc.html`: boards Main, Solid, Immersive, Appearance, Updates, Sync, Everywhere, Identity, Logos) and the logo workflow output (`.../scratchpad/digger-logos/`: crate-pull, glass-d, spade-stylus, digger-character, groove-radar, sound-strata).

This file replaces section 3 of the backlog as the plan of record. The backlog stays as history.

## 0. Ground truth at the time of writing (git re-checked 23:35)

The backlog snapshot is stale. These facts supersede it:

| Item | Backlog said | Now |
|---|---|---|
| `origin/main` | `6442a7b`, `07ba4d9` unpushed | **`59de58f`**. `07ba4d9` is pushed. A1's push is done. |
| `immersive-player` | `77a6331`, unmerged, split it first (C1) | Rebased to `584d896` + `59de58f` and **committed at 23:19, fast-forwarded into main and now on `origin/main`** (reflog `main@{0}: merge origin/main: Fast-forward`). The commit has **0 test files** (72 files, +1687). It was not split. ADR renumbered to **0067**. Someone also reinstalled `/Applications/Kaset.app` at 23:27 (its `SUFeedURL` is now `agentik-os/kaset/main/agentik-appcast.xml`). Another session is therefore **still writing to main and installing**, while the takeover is running. |
| `version-check` | 0 commits, 55 uncommitted files | Committed as **`5a96576`** (ADR-0062 version check + Discogs wantlist), worktree clean, still unmerged, based on `6442a7b`. |
| `scenes-explorer` | 0 commits | **`bb5e145`** (64 files, ADR-0063, 3 test files), unmerged, based on `6442a7b`. |
| `digger-tools-digging` | `5afaacb` | Unchanged, unmerged, ADR-0064. |
| `ai-digger-wp1` | WP1 fixes uncommitted | **`b711673`**: veto fix `50a2968` and `WP1-report.md` are committed. It also carries **ADR-0064** (`0064-ai-digger.md`). It sits 10 commits ahead of a base that predates wave 2a. |
| ADR numbering on main | 0041-0043 duplicated, 0062-0064 missing | Still duplicated: 0041 ×2, 0042 ×2, 0043 ×2. Main has 0065 and 0067. **0066 is reserved** by wave2-decisions for the AI tab. 0062 = version check, 0063 = scenes, 0064 is claimed twice. The next free number after 0067 is **0068**. |
| Installed app | not checked | `/Applications/Kaset.app` = Debug build, bundle id `com.sertacozercan.Kaset.debug`, version `1.0`, build `1`. Feed URL = fork appcast. No fork release exists, so no update can arrive. |
| CI | not mentioned | **Red.** Fork run 47192024190: `macOS UI Tests (macos-15)` fails `LikedMusicViewUITests` ×3 and `SidebarUITests.testNavigateToLikedMusic`, and macos-26 was cancelled. |
| WP2..WP11 plan | "3-4 days" | Only `WP0.md` and `WP1.md` exist on disk and neither is in git. The full "AI Digger dans Kaset – audit et plan" (WP0..WP11) is not on disk, so WP2..WP11 cannot be scoped from files. |

Consequence: **Phase 0 (one writer) comes before any code.** Without it every later step can be overwritten again, the way C1 just was.

---

## 1. Principles and definition of done

### 1.1 Principles (binding)

1. **One writer.** From Phase 0 on, a single session (the lead) commits to `main`, pushes, and installs into `/Applications`. Other agents work only in worktrees on branches the lead names, and hand back a branch. Kill the app only with `pkill -x Kaset` (later `pkill -x Digger`), never `pkill -f`.
2. **Dependency order.** Stabilise the repo, then build the test baseline, then fix P0 bugs, then merge, then redesign, then release, then sync. No phase starts before its blockers are green.
3. **Nothing is removed.** Every button, menu item, context-menu item, shortcut, sidebar row, settings control and external entry point in the control registry (section 3) keeps its meaning and works after every phase. Controls may move. A move is recorded in the registry (`renamedFrom` / new place). Removing a control needs the user's written OK, quoted in the ADR.
4. **The approved design is kept and built additively.** The Digger canvas ("j'adore", 2026-12-03) is the target: Glass pane 0.52 / blur 28, Solid mode, presets Digger default · Agentik · MonoCode look · Solid, accent Crate red `#ff4433`, Lucide icons at 1.75 stroke, SF Pro 11 to 14 px, no side accent bars, no paper-model illustrations. The current Liquid Glass look stays reachable (memory rule "never remove approved design").
5. **Effect, not presence.** A test that only proves a control exists never closes a P0 or P1 item.
6. **Honest status.** Every status report names the commit, whether it is pushed, whether it is installed, and the registry rows proven. The word "done" is reserved for the definition below.
7. **Upstream stays mergeable.** Keep upstream file names, target names and module names. Put the rename and fork features behind a thin layer (section 2, D1), so the weekly upstream merge stays small.
8. **Privacy and accounts.** Bandcamp, YouTube and Discogs sign-ins and tokens never leave the Mac and are never synced. Live tests use dedicated test accounts, never the owner's.
9. **No Siri, no Apple Intelligence** shown anywhere in the app.
10. **English for all work.** Code, docs, ADRs and reports in English. UI strings in all 17 locales.

### 1.2 Definition of done (per item)

An item is **done** only when every line holds and the evidence is linked in the item's status note:

1. Merged on `main` and **pushed** to `origin/main` (commit hash quoted).
2. **Installed**: the build from that commit (or later) is the one in `/Applications` on the MacBook, and on the second Mac once E3 is done. `CFBundleVersion` matches the commit count.
3. **Clicked through** on the installed build: a `cu` transcript with window PNGs per step (`.build/control-report/<run>/`), or the user's own confirmation.
4. **Registry green**: every row of `Tests/ControlRegistry/controls.json` that the item touches has a passing `asserts: effect` proof from this commit, and `ControlRegistryTests` passes (complete, no orphans, unique shortcuts, localization lint, no expired waiver).
5. **17 locales**: every new or changed string exists in `Localizable.xcstrings` and all 17 `.lproj` mirrors (fr translated, others `needs_review`, not `en.lproj`), and `AppLocalizationTests` plus `LocalizationCatalogParityTests` pass.
6. **Lint and format**: SwiftLint and SwiftFormat clean on the touched files. `swift test --skip KasetUITests --no-parallel` green. UI jobs green on macos-26 and macos-15.
7. **ADR**: a new or updated ADR in `docs/adr/` with a unique number for any behaviour, data or dependency decision. `docs/agentik-fork.md` updated.
8. **No removed feature or button**: the registry diff for the item shows no deleted id without a `renamedFrom` successor or a written user OK.
9. **Approved design kept**: screenshots of the touched surfaces in Glass and Solid, compared against the canvas board; no side accent bars.
10. Docs and `docs/keyboard-shortcuts.md` updated when a shortcut changes.

A whole **phase** is done when all its items are done and the release gate (section 4.3) passes on the installed build.

### 1.3 Sizes

S < half a day, M about 1 day, L 2 to 4 days, XL more than a week. Sizes include tests, strings, ADR and click-through.

---
## 2. Phase-by-phase plan

Each item lists: **Goal**, **From** (the user prompt or audit it comes from), **Files / ADRs**, **Acceptance**, **Tests**, **Depends on**, **Size**. "Registry" means `Tests/ControlRegistry/controls.json` (item T5). Item ids are stable: refer to them in commits (`[B1a]`).

Dependency overview:

```
P0 (one writer) ──> A (repo) ──> T (test baseline) ──> B (P0 bugs) ──> C (merges + AI reconciliation)
                                                     └─> B5 (no Siri, can run with B)
C ──> D0 (identity decision) ──> D1 (rename) ──> D2 (redesign) ──> D3 (appearance) ──> D4 (waveform)
                                                                └─> D5 (menus and icons)
D1 + D2 + E1 ──> E2 (signing, versioning) ──> E3 (first release, second Mac) ──> E4 (sync pipeline)
C3/C4 ──> F1 (AI provider)
E3 ──> G0 (proposal) ──> G1 (sync) ──> G2 (web), G3 (iPhone + iPad)
H items after E3, in the order of section 2.9.
```

### 2.0 Phase 0: one session drives Kaset

#### P0-1 Inventory and stop every other writer (S)
- **Goal:** Know every live session, workflow and worktree that can touch the repo or `/Applications/Kaset.app`, prove each one has stopped, and leave the lead as the only writer.
- **From:** Takeover request 1 ("only one session drives Kaset; wait for the others, verify they really finished"). Today's evidence: `59de58f` pushed and the app reinstalled at 23:19 to 23:27 by a session other than the takeover.
- **Files / ADRs:** none in the repo. Status goes in `.build/session-inventory-20261203.md` (untracked working file, not a report for the user). Sessions to check: the previous main session, peer `x-bf`, `bandcamp-wishlist-signin`, AI Digger session `fb3ae634`, workflows `wf_1bb9fc11-4ba`, `wf_5813a1f4-4d2`, `wf_659a1a9f-aa8`, `wf_18776ffe-9ba` (logos), `wf_30586a25-b74` (takeover audit), and the second Mac's sessions `kaset`, `mbc`, `vidops`, `claude-x-134048` named in `WP1.md`.
- **Acceptance:** For each: last activity time, last commit or install it made, state (running / idle / finished), proof (process list, terminal session list, git reflog). No commit, push or install by anyone but the lead for 2 hours. The weekly LaunchAgent `com.agentik.kaset-sync` is unloaded until E4 (see A6).
- **Tests:** none (process check). Re-run `git reflog -20 main` and `stat /Applications/Kaset.app` at the start of every work block.
- **Depends on:** nothing. Needs the user's OK to stop other sessions (question Q1).
- **Size:** S.

#### P0-2 Relay every unanswered question (S)
- **Goal:** Collect the questions the other sessions left open and put them in front of the user once, merged with section 6.
- **From:** Request 1 ("relay their unanswered questions to the user").
- **Files / ADRs:** section 6 of this plan.
- **Acceptance:** Each relayed question names its source session and turn. Questions already answered by the user (Discogs wantlist, AI may process Bandcamp data) are closed with the quote, not asked again.
- **Tests:** none. **Depends on:** P0-1. **Size:** S.

#### P0-3 Close unused terminal-multiplexer sessions (S)
- **Goal:** Close idle terminal-multiplexer sessions that belong to Kaset work, after checking nobody uses them.
- **From:** Request 1.
- **Files / ADRs:** none. Use `agk` on the right host (a remote shell for the second Mac). Never kill the terminal multiplexer server.
- **Acceptance:** List before and after. Only sessions that are idle, finished and Kaset-related are closed. Titles of kept sessions unchanged.
- **Tests:** none. **Depends on:** P0-1. **Size:** S.

#### P0-4 Single-writer guard (S)
- **Goal:** Make the rule mechanical, not just a promise.
- **From:** Request 1; principle 1.
- **Files / ADRs:** `Scripts/agentik-writer-lock.sh` (new): writes `~/.agentik/kaset-writer.lock` with session id; `Scripts/build-app.sh` install step, `Scripts/agentik-sync-upstream.sh` and `Scripts/agentik-release.sh` refuse to install or push when the lock belongs to another session. Note in `AGENTS.md` and `docs/agentik-fork.md`.
- **Acceptance:** A second session running the install script gets a clear refusal naming the lock owner.
- **Tests:** shell test under `Scripts/verify/tests/writer-lock.bats` (or a plain sh test) for acquire, refuse, stale-lock override after 12 h.
- **Depends on:** P0-1. **Size:** S.

#### P0-5 Finish re-reading every prompt (M)
- **Goal:** Close the audit hole: the previous main session turns 33 to 62, the `x-bf` session's own prompts (it was read only through files), and the the second Mac's `kaset` session session.
- **From:** Request 9 ("re-read every prompt in the other sessions and challenge the work"); coverage audit 2.
- **Files / ADRs:** append findings to section 6 and to the relevant items here (amend in place, mark `[re-read]`).
- **Acceptance:** A table turn → request → item id, covering all 63 user turns of the previous main session plus `x-bf` and the second Mac's `kaset` session. Every request lands in an item or an open question.
- **Tests:** none. **Depends on:** P0-1. **Size:** M.

#### P0-6 Talk to Grok Bot DIGGER and record it (S)
- **Goal:** Ask DIGGER (Grok Bot agent `b659b8b2-…`) the questions the audit needs, and keep the answers.
- **From:** Request 9 ("talk to Grok Bot and the DIGGER agent").
- **Files / ADRs:** `docs/plans/digger-consultations.md` (in git, A5): date, question, answer, decision taken.
- **Acceptance:** At least: (1) where the full WP0..WP11 plan text lives; (2) DIGGER's view on one tool layer vs two (C4); (3) whether Grok Bot can call `kasetctl` today (Automation permission, H4); (4) the default-engine conflict (Grok Bot vs Ollama).
- **Tests:** none. **Depends on:** P0-1. **Size:** S.

#### P0-7 Recover the WP2..WP11 plan text (S)
- **Goal:** Get "AI Digger dans Kaset – audit et plan" into git so WP2..WP11 can be scoped.
- **From:** coverage audit 2 ("only WP0.md and WP1.md exist").
- **Files / ADRs:** `docs/plans/ai-digger/WP0.md`, `WP1.md`, `WP1-report.md`, `plan-WP0-WP11.md`, with authorship ("pasted by the user, author Altreality").
- **Acceptance:** File in git, or a recorded "lost" status and a question to the user (Q19).
- **Tests:** none. **Depends on:** P0-6. **Size:** S.

### 2.1 Phase A: repo cleanup

#### A1 Installed-build truth check (S)
- **Goal:** Answer "is the app on the Mac up to date, and does it auto-update?" with facts, and keep answering it.
- **From:** Request 5.
- **Files / ADRs:** `Scripts/agentik-installed-status.sh` (new): prints installed bundle id, version, build, the commit it was built from (embed `KasetGitCommit` in Info.plist at build time in `Scripts/build-app.sh`), `origin/main` HEAD, and the feed URL.
- **Acceptance:** Today's answer, stated plainly: the installed app is a Debug build `1.0 (1)` from about `59de58f`; it will not auto-update, because no fork release exists. The script flags any feed URL that is not `agentik-os` (upstream appcast must never be used).
- **Tests:** S-tier lint test `InfoPlistFeedTests`: `SUFeedURL`, About link, What's New source all point at `agentik-os`.
- **Depends on:** P0-1. **Size:** S.

#### A2 Retro-review of the merged immersive commit `584d896` (M)
- **Goal:** It went to main untested and unsplit. Review it and add the missing tests as follow-up commits (history is pushed: no rewrite).
- **From:** Backlog challenges 3, 4, 10; C1 of the backlog; git check today.
- **Files / ADRs:** `Sources/Kaset/Views/Immersive/*`, `ImmersivePlayerPresenter.swift`, `Services/UpdaterService.swift`, `Scripts/agentik-release.sh`, `Info.plist` feed and public key, Lucide icon assets, ADR-0067.
- **Acceptance:** Written review in the PR description of the follow-up branch. Tests added for: presenter toggle per source, keyboard map (Esc, Space, ←/→ ±10 s, Q), Up Next row play, updater feed and key wiring, release script dry run. No behaviour removed. Any defect found becomes a B or C item.
- **Tests:** `ImmersivePlayerPresenterTests`, `BandcampImmersiveKeyMapTests`, `UpdaterServiceConfigTests`, `Scripts/verify/tests/agentik-release-dryrun.sh`.
- **Depends on:** T1 (green CI). **Size:** M.

#### A3 ADR renumbering (S)
- **Goal:** One number per ADR.
- **From:** Backlog A3; git check.
- **Files / ADRs:** keep upstream's 0041 `non-destructive-session-loss`, 0042 `ratchet-source-comments`, 0043 `website-progressive-enhancement` (upstream files keep their numbers so upstream merges stay clean). Renumber the fork's `0041-youtube-channel-queue`, `0042-desktop-widget`, `0043-bandcamp-source` with a fork prefix (`F0041-…`, `F0042-…`, `F0043-…`) so they can never collide with upstream again, and update every reference (no stub files at the old paths). Numbers: 0062 version check (branch `version-check`), 0063 events and scenes (`scenes-explorer`), **0064 = DIGGER digging tools + Codex engine** (reserved by wave2-decisions), **AI Digger policy becomes 0068**, 0066 = AI provider tab (reserved), 0067 = immersive (main). Add an "ADR registry" table to `docs/adr/README.md` and a test.
- **Acceptance:** `ls docs/adr` has no duplicate number on main or on any branch after rebase.
- **Tests:** `ADRNumberingTests` (S-tier): unique numbers, every ADR referenced in code comments exists.
- **Depends on:** P0-1. **Size:** S.

#### A4 Replace the fake Discogs fixture (S)
- **Goal:** Remove the invented id 249504 (a Rick Astley record labelled "Villalobos - Heike").
- **From:** Backlog A4, challenge 11 ("never invent IDs").
- **Files / ADRs:** `Tests/KasetTests/VinylFinderTests.swift`; fixture JSON recorded from the live API (scrubbed) or a clearly synthetic id marked `// synthetic, not a real release`.
- **Acceptance:** No real-looking id that points to another record. Fixture source noted.
- **Tests:** existing VinylFinderTests pass. **Depends on:** nothing. **Size:** S.

#### A5 Plans and specs into git (S)
- **Goal:** No plan lives only in untracked `.build/`.
- **From:** Backlog A6, challenge 12.
- **Files / ADRs:** `docs/plans/digger-master-plan.md` (this file, copied once approved), `docs/plans/kaset-studio-prompt.md`, `kaset-studio-decisions.md`, `wave2-decisions.md`, `wave2-specs.json`, `ai-digger/` (P0-7), `digger-consultations.md` (P0-6). Authorship noted.
- **Acceptance:** Files in git, linked from `docs/agentik-fork.md`. **Tests:** none. **Depends on:** P0-1. **Size:** S.

#### A6 Freeze the weekly upstream sync until E4 (S)
- **Goal:** The LaunchAgent builds, installs and pushes on its own. It must not run while the plan is executing.
- **From:** Backlog A1 and challenge on ee8aa35; coverage audit 2 (conflict with Sparkle).
- **Files / ADRs:** `~/Library/LaunchAgents/com.agentik.kaset-sync.plist` (unload, do not delete), `Scripts/agentik-sync-upstream.sh` (add a `--no-push --no-install` default; respect the writer lock P0-4).
- **Acceptance:** `launchctl list | grep kaset-sync` empty. Script dry run works. Upstream merges are done by the lead by hand until E4.
- **Tests:** script dry-run test. **Depends on:** P0-4. **Size:** S.

#### A7 Prune merged worktrees and branches (S)
- **Goal:** Remove noise. Never delete unmerged work.
- **From:** Backlog A5.
- **Files / ADRs:** worktrees `kaset-bandcamp-pass`, `kaset-bandcamp-polish`, `kaset-community`, `kaset-recs`, `kaset-vinyl-crate`, `kaset-vinyl-watch`, `kaset-immersive` (merged now), `.claude/worktrees/wf_5813a1f4-4d2-*`, `wf_659a1a9f-aa8-*`; local branches merged into main. Keep `version-check`, `scenes-explorer`, `digger-tools-digging`, `ai-digger-wp0`, `ai-digger-wp1` until merged.
- **Acceptance:** `git branch --no-merged main` lists only the five kept branches plus remote ones. Each removed worktree had a clean status first (checked and logged).
- **Tests:** none. **Depends on:** P0-1. **Size:** S.

### 2.2 Phase T: test baseline (before any fix or redesign)

#### T1 Make CI green again (S)
- **Goal:** The gate means nothing while it is red.
- **From:** Test strategy §0 (run 47192024190).
- **Files / ADRs:** `Tests/KasetUITests/LikedMusicViewUITests.swift`, `SidebarUITests.swift`, the mock YTM client, `.github/workflows/tests.yml`.
- **Acceptance:** Both macos-26 and macos-15 unit and UI jobs green twice in a row. No retries-until-green, no skipped test without a registry `known-gap`.
- **Tests:** the failing tests themselves. **Depends on:** P0-1. **Size:** S.

#### T2 Separate UI-test bundle (S)
- **Goal:** UI tests never drive the daily app or its signed-in sessions.
- **From:** Test strategy §1.
- **Files / ADRs:** `Scripts/build-app.sh` (`uitest` config, bundle id `com.sertacozercan.Kaset.uitest`, later `….digger.uitest`, installed to `~/Applications/Kaset-UITest.app`), `Tests/KasetUITests/KasetUITestCase.swift` (prefers `$KASET_UITEST_APP`), CI job.
- **Acceptance:** Running the UI suite leaves `/Applications/Kaset.app` and its defaults untouched (checked by a defaults hash before and after).
- **Tests:** CI. **Depends on:** T1. **Size:** S.

#### T3 Call log, state probe, seeds (M)
- **Goal:** Let every test assert an effect.
- **From:** Test strategy §1.
- **Files / ADRs:** `Sources/Kaset/Utilities/UITestConfig.swift` (new env keys `MOCK_CALL_LOG`, `MOCK_DIGGING_SEED`, `MOCK_BANDCAMP_ACCOUNT`, `MOCK_DISCOGS_TOKEN`, `MOCK_APP_SOURCE`, `MOCK_YT_SURFACE=stub`, `MOCK_FM_REFINE`, `MOCK_DIGGER_ENGINE=echo`, `MOCK_EXPORT_DIR`, `MOCK_WHATS_NEW`), mock clients append JSONL; debug-only AppleScript `get ui state` and `get digging state` (sdef entries hidden outside UI-test mode), `kasetctl ui-state`. ADR **0069 "Test oracles: call log and UI state probe"** (0068 goes to the AI Digger policy, A3).
- **Acceptance:** A UI test can read `appSource`, navigation per source, open panels, sheets, toast, player state per source, hidden controls, and the call log. Commands absent from release builds (S-tier test on the sdef in Release).
- **Tests:** `UIStateProbeTests` (unit, JSON shape), `CallLogTests`. **Depends on:** T2. **Size:** M.

#### T4 Bandcamp, Discogs and shop mock seams (M)
- **Goal:** Bandcamp, Discogs and Vinyl shops become testable in UI tests.
- **From:** Test strategy §0, §3.3.
- **Files / ADRs:** `BandcampClientProtocol`, `DiscogsClientProtocol`, `VinylShopClientProtocol` (or a fixture `URLProtocol` session under `MOCK_BANDCAMP_FIXTURES=<dir>`), wiring in `KasetApp.swift` next to `MockUITestYouTubeClient`; `openURL` routed to the call log in UI-test mode; `DiggingFileTransfer` writes to `$MOCK_EXPORT_DIR` instead of NSSavePanel in UI-test mode; mock `BandcampPlayerService` audio sink. Scrubbed fixtures under `Tests/Fixtures/Bandcamp/`.
- **Acceptance:** A UI test can sign in a mock fan, open Discover, play a track, heart it, and see `collect_item_cb` in the call log.
- **Tests:** `BandcampFixtureSessionTests`. **Depends on:** T3. **Size:** M.

#### T5 Control registry and its tests (L)
- **Goal:** One list of every control, with proofs, that blocks any change dropping a control.
- **From:** Request 10 ("test every button and function"), request 11 ("no feature or button deleted"), test strategy §4.
- **Files / ADRs:** `Tests/ControlRegistry/controls.json` seeded from section 3 (409 checklist rows, expanded to one entry per control: about 650 entries), `Tests/KasetTests/ControlRegistryTests.swift` (rules 1 to 6 of the strategy: unique ids, refs resolve, P0/P1 effect proof or waiver, completeness scan of AccessibilityID constants, `.keyboardShortcut(`, CommandMenu items, sdef commands, kasetctl verbs, AppIntents, PlayerBarControl and YouTubePlayerBarControl cases, widget actions; shortcut uniqueness with `duplicateOK`; localization lint; `renamedFrom`), `Scripts/verify/registry-report.py` (matrix md/json/html under `.build/control-report/`). Add accessibility identifiers where missing: all 13 Bandcamp sidebar rows, Bandcamp player bar, YouTube volume slider (`nil` today), Digging rows. ADR **0070 "Control registry and release gate"**.
- **Acceptance:** Registry complete (completeness scan passes with a short allowlist). Every row has priority P0 to P3 and a status (`required`, `known-gap`, `branch-only`, `deprecated`). The report renders.
- **Tests:** `ControlRegistryTests`. **Depends on:** T3. **Size:** L.

#### T6 Baseline click-through of today's build (M)
- **Goal:** Know what works today before anything changes, so later phases can prove they removed nothing.
- **From:** Request 10; coverage audit 2 ("no early baseline pass before phases C and D").
- **Files / ADRs:** `Scripts/verify/c/baseline-*.cu`, output `.build/control-report/baseline-59de58f/` (PNG per step, transcript, matrix).
- **Acceptance:** Every P0 and P1 row clicked on the installed `59de58f` build (signed-in, owner's Mac, read-only actions only; writes only on test accounts) and marked works / broken / unreachable. The baseline answers "the wishlist buttons and the player don't work" with reproductions.
- **Tests:** this is the test. **Depends on:** T5, background-computer-use permissions. **Size:** M.

#### T7 Effect suites for menus, shortcuts and context menus (L)
- **Goal:** Close the biggest blind spots: no menu test, no context-menu test, zero YouTube and Bandcamp UI tests.
- **From:** Test strategy §3.
- **Files / ADRs:** `Tests/KasetUITests/MenuShortcutUITests.swift` (every menu item by menu and by shortcut, three sources), `ContextMenuUITests.swift` (parameterized: Song, Album, Playlist, Artist, Podcast, Episode, Search result, Home item, Player bar current track, Full screen More, queue NSMenu, Digging capture per host, Bandcamp card cover vs title), `YouTubeSurfaceUITests.swift`, `BandcampSurfaceUITests.swift`, `PlayerSurfacesUITests.swift` (player bar, full screen, mini player per source). Fix `AppLaunchUITests.testKeyboardShortcutNavigation` (asserts nothing).
- **Acceptance:** Every P0/P1 row has an X-tier effect proof or a `known-gap` with target behaviour encoded. Suite sharded to stay under the CI timeout.
- **Tests:** these. **Depends on:** T4, T5. **Size:** L (grows with B and C).

#### T8 Scripted entry points (K tier) (M)
- **Goal:** AppleScript, kasetctl, URL scheme, widget, media keys and Shortcuts proven by script.
- **From:** Test strategy §3, §6.
- **Files / ADRs:** `Scripts/verify/k/*.sh`; rewrite `Scripts/test-applescript.sh` as asserting; a small Swift tool for distributed notifications and media keys under `Scripts/verify/tools/`.
- **Acceptance:** Every sdef command, kasetctl verb (exit codes 0 to 5) and widget action passes against the UI-test bundle in mock mode.
- **Tests:** these. **Depends on:** T3. **Size:** M.

#### T9 Test machine and live accounts (M)
- **Goal:** GUI and live phases run unattended without touching the owner's session.
- **From:** Test strategy §6; AGENTS.md ("ask before UI tests").
- **Files / ADRs:** `Scripts/verify/run-all.sh`, nightly LaunchAgent in a dedicated macOS user on the second Mac (or a VM), live scripts `Scripts/verify/live/*.sh` (do/verify/undo with sentinel names, cleanup sweep).
- **Acceptance:** Nightly report posted (matrix summary). Needs test accounts (Q10).
- **Tests:** these. **Depends on:** T7, T8, Q10. **Size:** M.

### 2.3 Phase B: P0 wishlist and player fixes, plus firm decisions that need no merge

#### B1 Every heart and every wishlist path works (L, split)
- **Goal:** "The add-to-wishlist buttons in the player don't work" is fixed for every heart, with the real error shown when Bandcamp refuses.
- **From:** Request 4 (12-03, "the wishlist buttons don't work"), backlog B1, wishlist diagnosis.
- **Files / ADRs:** `ViewModels/Digging/DiggingLikeController.swift`, `Services/Bandcamp/BandcampClient.swift`, `BandcampParser.swift`, `BandcampAccount.swift`, `BandcampRequestLimiter.swift`, `DigBandcampAlbumCache`, `Views/Bandcamp/BandcampPlayerBar.swift`, `BandcampContentView.swift`, `BandcampAlbumView.swift`, `Services/Widget/KasetWidgetBridge.swift`, `AppDelegate.swift`, `Services/Scripting/ScriptCommands.swift`, `Services/AI/CommandExecutor.swift`, `Views/MiniPlayerViews.swift`, `Views/FullScreenPlayerView.swift`, `Services/Digger/DiggerToolbox.swift`. ADR-0043 (record the captured request format), ADR-0060 (update the like semantics: success only after the remote `ok`).
- Sub-items, in order:
  - **B1a Stop faking success (M).** Toast "Adding…" while pending; success toast only after `ok`; on failure, roll back the like (or keep the Find marked "wishlist failed") with the real reason and a Retry action; log through `DiagnosticsLogger.api`. Second tap after a failure retries collect, never unlikes.
  - **B1b Interactive lane (M).** User actions (album GET, `postAction`) skip background pauses, get a reserved slot, and pause background lanes (Influence, For you, community, follow feed) while pending. `postAction` goes through the limiter. Cool down on 503 too. Explicit taps bypass the 60 s album-cache cooldown once.
  - **B1c Account ready (M).** `BandcampAccount.restore()` at app launch; a 429 on refresh is an error state, not "signed out"; `reloadKeys` keeps the previous set on failure, has `keysLoaded`, merges toggles made during a reload; the controller waits for keys before choosing collect or uncollect; `DiggerToolbox.wishlistAdd` awaits restore and records a liked Find.
  - **B1d Request shape (M).** Capture one real `collect_item_cb` from Dia devtools on a **test account** (Q10). Parse `js-crumbs-data`, send the right crumb first, post to the album's own origin, `Referer` = album URL, `Origin`, `X-Requested-With`; non-JSON 200 means "sign in again" and triggers refresh; re-read cookies before each post. Record the format in ADR-0043.
  - **B1e One heart, the active source (M).** `DiggingLikeController.toggleNowPlaying(...)` used by widget (and its snapshot `isLiked`), Dock menu, AppleScript `like track`, command bar, mini player, full screen. Tooltips on YouTube and YTM hearts say what they do ("Like on YouTube"). The full-screen and mini player use the same heart glyph as the player bars (they show a thumbs-up today).
  - **B1f Small consistency fixes (S).** Cache key via `stripTracking`; lift the 5,000-key cap for wishlists; one in-flight guard per `tralbumKey` shared by album page and controller.
- **Acceptance:** On the installed build, signed in to a test Bandcamp account: player-bar heart, cover heart, album-page Wishlist button, widget heart (Bandcamp playing), Dock Like, `kasetctl wishlist-add` each add and remove the release on bandcamp.com (checked on the website), during a running Influence scan too. A forced failure shows the reason and leaves the heart empty. Registry rows `bc.playerBar.like`, `bc.card.like`, `bc.album.wishlist`, `shell.dock.like`, `shell.widget.like`, `ext.applescript.likeTrack`, `ext.kasetctl.wishlistAdd`, `ytm.playerBar.like`, `yt.playerBar.like`, `ytm.fullScreen.like`, `ytm.mini.like`, `ytm.commandBar.like` green.
- **Tests:** all items listed in the wishlist diagnosis "testsToAdd": `BandcampClientWishlistTests` (request shape, crumb retry, custom domain, 429 lane, HTML answer), `BandcampParserTests` (crumbs), `BandcampAccountTests`, `BandcampRequestLimiterTests`, `DiggingLikeControllerTests` (failure rollback, keys not loaded, cooldown), `KasetWidgetBridgeTests`, dock / AppleScript / command-executor routing tests, `DiggerToolboxTests` (unknown state, error envelope, Find recorded), UI tests for the three Bandcamp heart surfaces with a stubbed backend, L-tier `live/bandcamp-wishlist.sh`. Replace the test "A failing remote keeps the find and shows an error".
- **Depends on:** T4 (Bandcamp seam), T5. B1d needs Q10.
- **Size:** L total (6 sub-items).

#### B2 The player works, on all three sources (L)
- **Goal:** "The player does not work": reproduce from T6 and fix playback and transport across YouTube Music, YouTube and Bandcamp, on every surface.
- **From:** Request 10 ("the player does not work"), coverage audit 2.
- **Files / ADRs:** `PlayerBar.swift`, `YouTubePlayerBar.swift`, `BandcampPlayerBar.swift`, `FullScreenPlayerView.swift`, `MiniPlayerViews.swift`, `KasetApp.swift` (Playback menu routing), `AppDelegate.swift` (Dock transport), `NowPlayingManager.swift`, `PlaybackArbiter.swift`, `KasetWidgetBridge.swift`, `Services/Player/*`, `BandcampPlayerService.swift`, prev/next from `1790a39`.
- **Acceptance:** On the installed build, for each source: play, pause, previous, next, seek (drag and click), volume, queue, shuffle and repeat where they exist, from player bar, full screen, mini player, immersive, Playback menu, Dock, media keys, widget, AppleScript and kasetctl. Specific known defects fixed: Playback menu, Space, ⌘←/→, ⌘↑/↓ never reach Bandcamp; Dock transport ignores video routing; mini player and Playback menu shuffle are binary while player bar is 3-state (make all 3-state, or document the menu as "toggle" with a registry decision); YouTube has no mute command (add one, Music-style). Every defect found in T6 for the player is listed and closed.
- **Tests:** `PlaybackMenuRoutingTests` (routing per active source, including Bandcamp), `DockMenuRoutingTests`, `BandcampPlayerServiceTransportTests` (prev/next/seek/volume), tests for `1790a39` prev/next, UI tests per source in `PlayerSurfacesUITests`, K-tier media keys and AppleScript.
- **Depends on:** T6, T7. **Size:** L.

#### B3 Unexplained quit, 429 throttling, Influence cap (M)
- **Goal:** Diagnose the quit seen during the `cu` test; check the 429 fix live; stop a scan from getting the IP rate-limited again.
- **From:** Backlog B2, challenge 10; 07ba4d9 message (about 4,700 requests).
- **Files / ADRs:** crash logs in `~/Library/Logs/DiagnosticReports/Kaset*`, `BandcampInfluenceModel.swift`, `BandcampRequestLimiter.swift`, `BandcampCommunityService.swift`.
- **Acceptance:** Root cause of the quit named (crash report, or "not reproducible in N runs" with logs). A full Influence scan on a test account finishes without a 429, or backs off and resumes. Influence cap decided (Q14d; proposal: the 100 most recent follows first, rest progressive).
- **Tests:** `BandcampInfluenceScanBudgetTests` (request budget per scan, progressive load), L-tier live scan.
- **Depends on:** B1b. **Size:** M.

#### B4 Heart next to Play on every cover (M)
- **Goal:** Like without opening the item, on YouTube Music and YouTube covers too.
- **From:** User previous main session turn 32 (20:59) and 22:12; wave2-decisions "Card ♥"; coverage audit 1 and 2 (no owner today).
- **Files / ADRs:** `Views/SharedViews/HomeItemCell.swift` (AppKit, mirror `quickPlayFrame` / `.playControl` hit target), `HomeSectionItemCard.swift`, YouTube card views (`YouTubeHomeView`, `YouTubeSubscriptionsView`, `YouTubeChannelView`, playlist cards), per-item variants in `DiggingLikeController`. ADR-0060 amendment.
- **Acceptance:** Hovering any song, video, album or playlist cover in the three sources shows ♥ next to ▶. YTM/YouTube ♥ = like on the service + Find; Bandcamp ♥ = wishlist + Find (B1). Keyboard reachable. The heart stays visible while liked.
- **Tests:** `HomeItemCellTests` (heart hit target, state), `YouTubeCardLikeTests`, UI tests per source.
- **Depends on:** B1a/B1e. **Size:** M.

#### B5 No Siri, no Apple Intelligence on screen (S)
- **Goal:** Apply the firm decision now; it needs no merge.
- **From:** User (memory and wave2-decisions: "never Siri / Apple Intelligence"); coverage audit 2.
- **Files / ADRs:** `Services/AppIntents/KasetShortcuts.swift` (AppShortcutsProvider Siri phrases), `Views/IntelligenceSettingsView.swift` ("Apple Intelligence & Siri Settings" link, copy), `LyricsView.swift` and the Refine sheet copy, all strings mentioning Apple Intelligence or Siri. ADR-0066 (first part).
- **Acceptance:** No UI string contains "Siri" or "Apple Intelligence" (S-tier lint test). Until F1 lands, the AI features (⌘K, lyrics explain, refine) show "Choose an AI provider in Settings" instead of Apple branding; the existing behaviour stays reachable (principle 3) but is labelled neutrally. Shortcuts-app actions (App Intents) stay, because they are not Siri; only the Siri phrases go. Each removed phrase is a registry row set to `deprecated` with the user's quote. Confirm with Q7.
- **Tests:** `NoAppleIntelligenceCopyTests` (scan xcstrings and Swift literals), registry.
- **Depends on:** T5. **Size:** S.

#### B6 Localize every menu and NSMenu title (S)
- **Goal:** Fix the unlocalized titles found by the inventory.
- **From:** Inventory cross-cutting flag 1; "every string in 17 locales" (memory, binding).
- **Files / ADRs:** `KasetApp.swift` ternary titles (Play/Pause, Shuffle On/Off, Mute/Unmute, Show/Hide Lyrics, Switch to YouTube/Music), `KasetApp+Digger.swift` `RepeatMode.commandTitle`, `DiggerCommands.swift`, `QueueSidePanelView.swift` NSMenu, `MiniPlayerViews.swift` More menu, `AppDelegate.swift` Dock titles.
- **Acceptance:** UI suite run with `-AppleLanguages (fr)` finds no English menu title.
- **Tests:** localization lint in `ControlRegistryTests`; one French UI run in CI.
- **Depends on:** T5. **Size:** S.

#### B7 Broken wiring found by the inventory (M)
- **Goal:** Fix controls that exist but do nothing or cannot be reached.
- **From:** Inventory risks.
- **Fixes:** (1) `YouTubeChannelViewModel.loadMore()` never called: channel grid shows only page 1. (2) Bandcamp nested context menus: the card's Digging menu hides Purchases "Download…", the For you pick menu and the Influence release menu (verify with T7, then merge the menus into one per card: Digging items + the page's own items). (3) Vinyl finder "Watch label" discards its result: show a toast. (4) "New crate…" in capture menus only opens the editor: create the crate. (5) Sidebar profile error retry uses `onTapGesture`: make it a Button. (6) Command bar menu item stays enabled where it does nothing: disable it with a reason. (7) Toolbar DIGGER button help says ⇧⌘D but the shortcut is on the menu only: fine, keep, but test it. (8) Watch-list chip × and Bandcamp Sign Out have no confirmation or Undo: add Undo toasts. (9) Bulk status changes in Finds have no Undo: add it.
- **Files / ADRs:** `YouTubeChannelView.swift`, `BandcampItemCard` in `BandcampContentView.swift`, `BandcampLibraryView.swift`, `BandcampForYouCard.swift`, `BandcampInfluenceReleaseCard.swift`, `VinylFinderView.swift`, `DiggingCaptureMenuItems.swift`, `SidebarProfileView.swift`, `KasetApp.swift`, `VinylWatchListView.swift`, `BandcampSidebarProfileView.swift`, `DiggingFindsView.swift`.
- **Acceptance:** Each registry row flips from `known-gap` to `required` and green.
- **Tests:** one effect test per fix (X or U). **Depends on:** T7. **Size:** M.

#### B8 Bandcamp reachable from menus and settings (S)
- **Goal:** Bandcamp is a first-class source in the shell.
- **From:** Inventory (⇧⌘Y, ⌘F, ⌘1/2/3 ignore Bandcamp; App Mode hides Bandcamp; no launch page for YouTube/Bandcamp).
- **Files / ADRs:** `KasetApp.swift` (View menu: "Switch to Music / YouTube / Bandcamp" items with ⇧⌘Y cycling or ⌥⌘1/2/3; ⌘F opens Bandcamp search when Bandcamp is active; ⌘1/2/3 map to Bandcamp Home/Discover/Purchases), `GeneralSettingsView.swift` (App Mode copy names Bandcamp; launch page per source), `SourceToggleView.swift`. Record shortcut choices in `docs/keyboard-shortcuts.md` (Q14g).
- **Acceptance:** From any source, the keyboard reaches all three sources and their search. Registry rows for Bandcamp menu routing flip to `required`.
- **Tests:** `MenuShortcutUITests` Bandcamp leg. **Depends on:** T7. **Size:** S.

### 2.4 Phase C: merge unfinished branches and reconcile AI Digger

Every merge: rebase onto current main, renumber ADR (A3), run the full gate, click through, then push. One branch at a time.

#### C1 Merge `version-check` (`5a96576`): "Which record?" and the Discogs wantlist (M)
- **Goal:** Version check (track vs version vs release vs pressing) and the optional Discogs wantlist action on the heart.
- **From:** Memory roadmap item 3; wave2-decisions (Like ♥ extra); user's 15:59 answer: Bandcamp → wishlist, YouTube → Liked, **Discogs → wantlist as an extra** (the "Discord" question is closed).
- **Files / ADRs:** branch files; ADR-0062; `DiscogsClient.send`; heart context menu "Also add to Discogs wantlist"; Settings → Digging toggle.
- **Acceptance:** Version check reachable from the player bar and the Find inspector; Discogs wantlist add/remove works on a test token (L); the heart's default action unchanged. The Find inspector's Discogs link now appears because `discogsReleaseId` gets set. No uncommitted work left in its worktree.
- **Tests:** branch tests + `DiscogsWantlistTests` (request shape, 429), UI test for the heart menu item, L-tier on a test Discogs token.
- **Depends on:** B1, A3, A4. **Size:** M.

#### C2 Merge `scenes-explorer` (`bb5e145`) and put the Digging section in all three sidebars (L)
- **Goal:** Events and scenes (Next nights, Scenes, similar labels and artists, festivals with navigable lineups) and one identical Digging section everywhere.
- **From:** User 15:06 (events RA, Shotgun, others; festivals → artists → their events); 15:59 answer "Digging section everywhere" + decision relayed 16:06; wave2-decisions; coverage audit 1.
- **Files / ADRs:** branch files; ADR-0063; fix `SceneRoute .label`; RA off by default; `Views/Digging/DiggingSidebarSection.swift` gets Influence, Finds, Crates, Next nights, Scenes, Versions (C1), Watch list, Community purchases, Community wishlist, in the order of the Main board (Digging: Finds, Crates, Next nights, Scenes, Versions; Listen: Home, For you, Influence) for **all three hosts**; YTM and YouTube hosts get Influence (Bandcamp data, cross-source later in H1) and Watch list.
- **Acceptance:** The same Digging rows, same order, in YTM, YouTube and Bandcamp sidebars. Every row opens its page in each host. Events from allowed sources only (Q15). Registry rows for all three hosts green.
- **Tests:** branch tests (3 files) + `DiggingSidebarSectionTests` (row set per host), `SceneRouteTests`, UI test per host.
- **Depends on:** C1 (Versions row), A3. **Size:** L.

#### C3 Merge `digger-tools-digging` (`5afaacb`): digging tools and the Codex engine (L)
- **Goal:** DIGGER can use the digging memory (search, save, crate suggest, like, influence, for you, data chores), Codex becomes the 4th engine, `kasetctl mcp` exists. Fixes "DIGGER memory toggles do nothing on main" and "crate suggestions have no producer".
- **From:** wave2-decisions (engines, data chores on local model); inventory Digging findings (3) and (4).
- **Files / ADRs:** branch files; ADR-0064; add `scene_*` and `version_check` tools now that C1/C2 landed.
- **Acceptance:** With the toggles on, DIGGER reads finds, adds notes and suggestions; with them off, it gets a clear refusal. Crate "Suggested by DIGGER" Accept/Dismiss works end to end. Codex engine runs a turn with only Kaset tools.
- **Tests:** branch tests (`DiggerToolboxDiggingTests`, `CodexEngineTests`, `DiggerMCPServerTests`, `DiggerChoresTests`, kasetctl parsing) + K-tier `kasetctl memory`, `crate-suggest`, `mcp`.
- **Depends on:** C1, C2. **Size:** L.

#### C4 AI Digger reconciliation: one tool layer, one policy (L, then WP2..WP11)
- **Goal:** Merge the AI Digger policy (`ai-digger-wp1`, `b711673`) onto the C3 tool layer, so there is one DIGGER, one set of tools, one guardrail policy.
- **From:** Backlog C3 and challenge 9; coverage audit 2 (WP0 conflicts, WP1 pickups); user's 15:59 answer (AI may process the data: "open source project, we do what we want").
- **Files / ADRs:** `Sources/DiggerKit/AIDigger*.swift`, `Services/Digger/AIDiggerPolicyService.swift`, ADR renumbered to **0068**; update ADR-0057 (confirmations), ADR-0059 and ADR-0061 ("no data to any AI engine" becomes "AI processing allowed; local model by default for chores", per the user's answer), wave2-decisions.
- Steps:
  1. Rebase onto main after C3; re-check the veto fix `50a2968` (artist names matched against track titles gave false positives: make it whole-word, artist-field only, with tests).
  2. Resolve WP0 conflicts with binding decisions: default engine (wave2: Grok Bot DIGGER; WP0: Ollama `qwen3.8:27b`) → Q22; French reports vs English rule → reports in English with a French option; background watch 4×/day (09/13/17/21) → off by default, setting; daily quotas 30/15/10/3 → keep as defaults, editable; free tracklist sources only; eval scenarios S1-S6 kept as the offline eval.
  3. Implement WP1-report's 8 WP2 pickups: toolbox wiring, executing Undo, mode switch, 6 new write tools, prompts/docs parity, opt-in guard routing, settings UI, offline eval runner.
  4. Autonomy: write tools (auto-follow, auto-wishlist) stay behind the confirmation of ADR-0057 **until the user answers Q6**; reading and processing need no further question. Q6 answered 2026-12-03: "Yes, within limits + Undo"; autonomy is on by default (F1, ADR-0064).
  5. WP3..WP11 scoped only after P0-7.
- **Acceptance:** One `DiggerToolbox`, one policy service; `git grep` finds no second tool registry. Settings UI shows autonomy level, pause switch, quotas, veto list, audit export. Every write has Undo and an audit row.
- **Tests:** branch tests (`AIDigger*Tests`, `AIDiggerPolicyServiceTests`), new `DiggerPolicyIntegrationTests` (every write tool goes through the policy), eval S1-S6 runner in CI (offline).
- **Depends on:** C3, A3, P0-6, P0-7, Q6, Q22. **Size:** L for reconciliation and WP2; WP3..WP11 sized after P0-7.

#### C5 Immersive player for every source, plus extras (L)
- **Goal:** Finish what `584d896` started: immersive view for YouTube and YouTube Music (cover or video only), controls on mouse move, Up Next, expand button in all three player bars, heart and Want in the immersive view, and the extras the user asked for.
- **From:** User 19:39-19:40 (blurred cover backdrop, track info, ⌘⇧F, double-click the bar artwork, "think of everything that would make it nicer", recommendations by label/artist and events); backlog challenge 3; Immersive board.
- **Files / ADRs:** `Views/Immersive/*`, `ImmersivePlayerPresenter.swift`, the three player bars (expand button), `YouTubePlayerService` (video surface handoff), ADR-0067 update.
- **Acceptance:** ⇧⌘F and the expand button open immersive for the active source. Double-click on bar artwork opens it (today the YTM artwork opens the album: keep single-click = album, add double-click = immersive, registry note). Heart, Want, Close, Prev, Play/Pause, Next, Up Next, timeline, volume, Where to buy work in immersive for all three sources. Background renderer is the one D3 configures (one component, `ImmersiveBackgroundView`). Recommendations strip (same label, same artist, upcoming events from C2) under Up Next. Reduce Motion honoured.
- **Tests:** `ImmersivePlayerPresenterTests` (per source), key map tests, UI tests per source, C-tier with a real YouTube video.
- **Depends on:** A2, C2 (events), B4 (heart). **Size:** L.

### 2.5 Phase D: identity, redesign, appearance, waveform

#### D0 Identity decision page (S)
- **Goal:** The user picks the logo and the default mode from pictures, not text.
- **From:** Request 7 (logo for Mac, iPad and iPhone; "the Digger is a person who researches"); memory "show visuals, not text".
- **Files / ADRs:** an artifact page with all seven candidates from `digger-logos/` (crate pull, crate pull final, spade stylus, glass D, glass D final, digger character, groove radar, sound strata), each at 1024, 128, 32, 16 px, on the macOS dock, iPad and iPhone home screens, in light and dark, plus the Glass vs Solid main window. Open it with `open -a Dia` and tell the user which account owns it (a `ccN` sub-account: the user must share it with the main account).
- **Acceptance:** User's choice recorded in ADR **0071 "Digger identity"**.
- **Tests:** none. **Depends on:** nothing (can run now). **Size:** S.

#### D1 Rename the app to Digger, keep upstream mergeable (L)
- **Goal:** The app is Digger (name, icon, bundle id), with every user's data intact, and the weekly upstream merge still works.
- **From:** Memory (rename approved), backlog D1, coverage audit 2 (upstream merge after rename, MIT notice, Kaset credit).
- **Files / ADRs:** a thin rename layer: `Sources/Kaset/Branding.swift` (display name, bundle ids, URL scheme list, support URLs) used by About, menus ("About Digger", "Quit Digger", "Digger" window item, "What's New in Digger"), widget display name, notifications; `Scripts/build-app.sh` product name `Digger.app` with `CFBundleExecutable` `Digger`; keep Swift targets and folders named `Kaset` (upstream names); `kasetctl` stays and gets a `diggerctl` symlink; URL schemes `digger://` added, `kaset://` kept; AppleScript dictionary title "Digger" with the same four-char codes (scripts keep working); browser extension name and native-messaging id (today hard-coded `com.sertacozercan.Kaset`); LaunchAgent and scripts (`pkill -x Digger`, app path); docs. Migration on first launch of the new bundle id: copy UserDefaults domain, Application Support (digging memory, Bandcamp listening log, Influence store), cookie files, Discogs token, DIGGER helper registration; never delete the old data. MIT notice and "Built on Kaset by Sertaç Özercan" in About and the README. All 17 locales (the name appears in many strings). ADR-0071.
- **Acceptance:** After installing Digger next to the old Kaset, the user is still signed in to YouTube Music, YouTube and Bandcamp, sees all Finds, Crates, pins, settings, Discogs token, DIGGER engine. Upstream merge dry run (`git merge upstream/main --no-commit`) touches no more files than before the rename (compare conflict count on the last 3 upstream releases). Old `kaset://` links and AppleScripts work.
- **Tests:** `BrandingTests` (no user-facing "Kaset" except credit lines: string scan), `DataMigrationTests` (temp home: defaults, App Support, cookies, token), `URLHandlerTests` (both schemes), `ScriptingDefinitionTests` (codes unchanged), K-tier scripts with both `kasetctl` and `diggerctl`, registry `renamedFrom` for renamed menu titles.
- **Depends on:** D0, C-phase done, T5. **Size:** L.

#### D2 Build the approved redesign (XL)
- **Goal:** The Main, Solid and Immersive boards become the app, with every control of section 3 kept.
- **From:** Request 2 (icon and redesign "much more stylish", MonoCode and Agentik OS, glass and opaque modes); memory "Digger redesign approved ('j'adore')"; request 11; the user's question "were the icons and redesign thought through and built?" (honest answer today: only the Lucide sidebar icons are built).
- **Files / ADRs:** `Sources/Kaset/Design/DiggerTokens.swift` (colours incl. Crate red `#ff4433`, type scale SF 11 to 14 px, radii, spacing, glass levels), `GlassPane` modifier (opacity 0.52, blur 28 by default; Solid = 1.0), Lucide icon set at 1.75 stroke for **every** icon (player bars, cards, menus, toolbars, context menus), sidebar regroup per the Main board (Listen / Digging / Library, plus a source-specific Browse group for the controls the board does not show), player bar layout (left: art, title, artist, Like, Want; centre: transport over the waveform lane; right: options; an overflow "More" menu for controls that do not fit, wired to the customization menu), DIGGER panel restyle, toolbar ⌘K and "Ask DIGGER". No side accent bars. ADR **0072 "Digger design system"**.
- **Acceptance:** Every row in section 3 is reachable at its "Digger place", with the same accessibility id or a `renamedFrom` entry; `ControlRegistryTests` green; screenshots match the boards in Glass and Solid; the old Liquid Glass look is available as a preset (D3) so the approved look is never lost; works on macOS 26 and the macOS 15 legacy UI.
- **Tests:** full registry pass, snapshot tests of the main surfaces (`DesignSnapshotTests`, per mode), `DiggerTokensTests`, UI suites unchanged and green.
- **Depends on:** D1, T7 complete. **Size:** XL.

#### D3 Appearance settings at Agentik quality (L)
- **Goal:** The Appearance board, built like Agentik-Hub's appearance model.
- **From:** Request 3 ("check how Agentik is set up on GitHub, appearance at Agentik-level quality"); Appearance board; backlog D2.
- **Files / ADRs:** port the model of Agentik-Hub `src/lib/appearance.ts` and `src/views/settings/AppearanceTab.tsx` to `Models/AppearanceSettings.swift` (typed, clamped defaults, versioned, presets Digger default · Agentik · MonoCode look · Solid, plus "Liquid Glass (classic)"), `Views/AppearanceSettingsView.swift`: presets, translucency (pane opacity, blur radius, **main pane glass**), full-screen background (Cover / Image incl. short loop video / Gradient / Colour) with Blur, Dim, Grain, Slow drift, accent swatches, live preview, Restore defaults. Honour Reduce Motion and Reduce Transparency. Settings travel with the app's export (and with G1 sync later). Settings sections per the Updates board: General, Appearance, Account & sync, Updates, About (existing tabs Music, YouTube, Equalizer, Scrobbling, AI, Digging, DIGGER, Extensions all kept). Shares `ImmersiveBackgroundView` with C5. ADR **0073 "Appearance settings"**.
- **Acceptance:** Every slider changes the UI at once; values clamp; presets round-trip; Reduce Transparency forces Solid; export/import includes appearance.
- **Tests:** `AppearanceSettingsTests` (clamping, presets, migration, round-trip), `ImmersiveBackgroundTests`, UI test per control (Settings → Appearance), snapshot per preset.
- **Depends on:** D2, C5. **Size:** L.

#### D4 Real waveform in every player bar (L)
- **Goal:** The SoundCloud-like waveform the user liked in the mock, drawn from the track's real audio, in all three bars, without dropping a control.
- **From:** Request 8; memory (2026-12-03 late); backlog D3.
- **Files / ADRs:** `Services/Waveform/WaveformService.swift` (peaks from `AVAssetReader`, cached on disk per track id, background priority), `Views/SharedViews/WaveformLane.swift` (replaces `PlayerBarProgressLane` visually; keeps scrub, snap to chapter markers, hover tooltips, seek hold, VoiceOver adjustable), Bandcamp: peaks from the stream URL already played (no extra download beyond the stream). YouTube and YouTube Music: no real audio is available to the app without extracting the audio, which was ruled out; plan an **honest fallback** per Q8: (a) a neutral bar with chapter and mix-segment markers, clearly not a waveform, or (b) hidden waveform with the old lane. Fit test in the narrowest supported width for all three bars. ADR **0074 "Waveform lane"**.
- **Acceptance:** Bandcamp tracks show their real waveform within 2 s of play (cached after); progress, scrub, chapter markers and segment tooltips still work; YT/YTM show the chosen fallback; no player-bar control disappears at any width (overflow menu catches them).
- **Tests:** `WaveformServiceTests` (peaks from a fixture mp3, cache hit, cancellation), `WaveformLaneTests` (seek mapping, markers, accessibility), `PlayerBarLayoutTests` (all controls reachable at 560, 648, 900 pt).
- **Depends on:** D2. **Size:** L.

#### D5 Menus, buttons and icon polish (M)
- **Goal:** "A really beautiful, clean menu", aligned across the three sources, icons never too big and all consistent; fix the fat Community purchases icon.
- **From:** User 19:55 (turn 29); coverage audits 1 and 2.
- **Files / ADRs:** `BandcampSidebar.swift` (`person.3` → a Lucide icon at standard size), icon size tokens in `DiggerTokens` (one sidebar size, one toolbar size, one player size), menu parity: same order and names for the shared items in YTM, YouTube and Bandcamp context menus; queue side panel NSMenu gets the missing items (Like/Dislike, Add to Playlist, Library, Play Next, Go to Artist/Album, Finds); duplicate shortcut decisions (⌘K kept twice with `duplicateOK`; ⌘S for Shuffle: keep or move per Q14g); restore the system "Toggle Sidebar" (⌃⌘S) removed by `CommandGroup(replacing: .sidebar)`.
- **Acceptance:** A lint test enforces icon size tokens; context menus share one builder per item type across sources; registry green.
- **Tests:** `IconSizeLintTests`, `ContextMenuParityTests`, `ContextMenuUITests`.
- **Depends on:** D2. **Size:** M.

### 2.6 Phase E: updates and the first release

#### E1 Check for Updates you can see (M)
- **Goal:** A visible button in the app menu and in Settings, and a Settings → Updates page per the Updates board.
- **From:** User 12-03 (visible Check for Updates, Settings Updates page); backlog E1; Updates board.
- **Files / ADRs:** `KasetApp.swift` app menu, `Views/UpdatesSettingsView.swift` (current version and build, channel, last check, auto-check toggle and interval 6 h, "Install and relaunch", release notes), `UpdaterService.swift`, What's New source switched to the fork's GitHub releases (today upstream), About → GitHub link to the fork.
- **Acceptance:** Every update control works against a local test appcast (`file://` feed in UI-test mode).
- **Tests:** `UpdaterServiceTests` (feed URL, interval, channel), `WhatsNewProviderTests` (fork source), UI test with a mock appcast, S-tier feed lint (A1).
- **Depends on:** D1 (names). **Size:** M.

#### E2 Signing, versioning and the bundle-id move (L)
- **Goal:** A release build that does not hang on the Keychain, real version numbers, and a safe move from the Debug bundle and file cookies.
- **From:** Coverage audit 2 (release signing risks; ad-hoc Release builds hang on the Keychain; `.debug` bundle id; file cookies); backlog E2.
- **Files / ADRs:** `Scripts/build-app.sh` (Release config with the real signing identity), `Scripts/agentik-release.sh` (version `MAJOR.MINOR` from tags, `CFBundleVersion` = commit count, EdDSA signing with the key in the login Keychain account `agentik-kaset`, never in git), cookie storage migration (file → Keychain for release builds, keep file for Debug), appcast hosting (GitHub Releases + `agentik-appcast.xml` on `main`, or GitHub Pages), repo rename decision (Q3). ADR **0075 "Releases and signing"**.
- **Acceptance:** A Release build signed with Developer ID (Q4) or, if none, with the free Apple Development certificate and a documented Gatekeeper path; it launches, keeps sessions, and does not hang. Widget buttons work with that certificate (closes the ffd5bbf caveat). `CFBundleVersion` strictly increases.
- **Tests:** `Scripts/verify/tests/release-build.sh` (build, codesign verify, spctl assess when notarised), `CookieStoreMigrationTests`.
- **Depends on:** D1, Q3, Q4. **Size:** L.

#### E3 First GitHub release, update proven, both Macs (M)
- **Goal:** Digger 1.0 published; a real update from N to N+1 proven; MacBook and Studio on the same build.
- **From:** User (first GitHub release); memory two-host rule (MacBook and Studio run the identical build); backlog E2; first release needs the user's OK (memory).
- **Files / ADRs:** release notes, appcast, `docs/agentik-fork.md`.
- **Acceptance:** Release N installed on the MacBook and on the second Mac, release N+1 published, both Macs update by themselves within the check interval, signature verified, data intact. Release gate (section 4.3) attached to the release.
- **Tests:** the full gate; C-tier "Check for Updates shows the fork appcast"; L-tier update N → N+1 on a clean user.
- **Depends on:** E1, E2, user OK (Q4). **Size:** M.

#### E4 Upstream sync becomes a release pipeline (M)
- **Goal:** Keep receiving official Kaset updates with the fork's features, without two update paths fighting.
- **From:** User 12-02 14:55 (keep official updates and the fork features); previous main session 20:26 (LaunchAgent vs Sparkle conflict); coverage audit 2.
- **Files / ADRs:** `Scripts/agentik-sync-upstream.sh`: merge `upstream/main` on a branch, run the full gate (unit, UI, registry), open a PR, and on the lead's approval cut a release through `agentik-release.sh`; it never installs locally any more (Sparkle does it). LaunchAgent re-enabled with the new behaviour. Conflict report when the rename layer is touched.
- **Acceptance:** A simulated upstream release flows to a fork release with no manual step except approval; no local install by the script; `CFBundleVersion` ordering always above the installed build.
- **Tests:** script test on a fixture repo.
- **Depends on:** E3, D1. **Size:** M.

### 2.7 Phase F: an AI provider instead of Apple Intelligence

#### F1 AI tab shared with DIGGER (L)
- **Goal:** One AI provider choice for the app and DIGGER: Grok Bot DIGGER, Claude Code (subscription, helper), OpenAI / ChatGPT via Codex CLI, local Ollama with "Install Qwen" (size, progress). ⌘K command bar, lyrics explanation, queue analysis and playlist Refine run on it with structured JSON output.
- **From:** wave2-decisions (NO SIRI, AI tab); memory; user 15:59 (local Qwen 3.8, Claude Code or OpenAI for the data work).
- **Files / ADRs:** `Views/AISettingsView.swift` replacing `IntelligenceSettingsView` in the tab list (upstream file kept compiling, not shown), `Services/AI/AIProvider.swift` (protocol; adapters reuse DIGGER engines from C3/C4), `CommandBarViewModel`, `LyricsView` explain, `PlaylistDetailView+RefineSheet`. ADR-0066 (second part).
- **Acceptance:** Each AI feature works with each installed provider; with none installed, it says which to install; Apple Intelligence never appears. Registry rows for ⌘K, Refine, Explain lyrics flip from `apple-intelligence` requirement to `ai-provider`.
- **Tests:** `AIProviderTests` (JSON schema per feature, adapter per engine with stubs), UI tests with `MOCK_AI_PROVIDER`, M-tier on each real engine.
- **Depends on:** C3, C4, B5. **Size:** L.

### 2.8 Phase G: sync with Clerk + Cloudflare, web, iPhone and iPad

#### G0 Proposal and feasibility answer (M)
- **Goal:** The design proposal artifact for sync, and a straight answer on what a web app, an iPad app and an iPhone app can do.
- **From:** Request 6; Sync and Everywhere boards.
- **Files / ADRs:** an artifact page: data model, what syncs (Finds, Crates, pins, settings incl. appearance, watch list, veto/audit, listening log) and what never does (cookies, tokens), Clerk + Worker + D1 (+ R2 for images, + a Durable Object per user if live push is needed), conflict rule (per-field last-write-wins with version and tombstones, as on the Sync board), offline-first; feasibility per platform: Bandcamp streams can play on web and iOS; YouTube and YouTube Music only through the official embedded player (no background audio, no cookie-based YTM library on web; App Store rules on iOS); Discogs and shop data fine; DIGGER on iOS through a remote engine only. iPad included. Open with `open -a Dia`; tell the user which account owns it and to share it with the main account.
- **Acceptance:** User approves or amends (Q13). ADR **0076 "Account sync"** drafted.
- **Tests:** none. **Depends on:** E3 (do not start the build before the first release). The proposal can be written earlier if the user asks. **Size:** M.

#### G1 Sync backend and Mac client (XL)
- **Goal:** One account, digging everywhere: replaces manual JSON export between MacBook and Studio.
- **From:** Request 6; backlog G1; wave2-decisions (manual export for now).
- **Files / ADRs:** `server/digger-sync/` (Cloudflare Worker, D1 schema, migrations, tests), `Services/Sync/*` in the app (Clerk sign-in "Sign in to sync…" in the app menu per the Updates board, Settings → Account & sync with devices list), migration from the JSON store, ADR-0076.
- **Acceptance:** Two Macs edit offline and converge; deleting a Find on one does not resurrect from the other; sign-ins and tokens never leave the Mac (test asserts the payload).
- **Tests:** Worker unit tests (vitest), `SyncMergeTests` (field LWW, tombstones), `SyncPayloadPrivacyTests`, L-tier two-machine run.
- **Depends on:** G0, E3, D3 (appearance schema). **Size:** XL.

#### G2 Web app (XL, later) and G3 iPhone and iPad app (XL, later)
- **Goal:** Browse and play from a browser, an iPhone and an iPad on the same account.
- **From:** Request 6 (Mac, iPad and iPhone named by the user); Everywhere board.
- **Files / ADRs:** G2 `web/` (scope after G0); G3 a SwiftUI app sharing `DiggerKit` models, Bandcamp player, YouTube official player.
- **Acceptance:** to be defined in G0. **Tests:** to be defined. **Depends on:** G1. **Size:** XL each.

### 2.9 Phase H: later phases (ordered)

#### H1 Cross-source Influence and For you (L)
- YouTube subscriptions and YTM library artists as seeds; seeded from digging memory. From wave2-decisions (later phase). Depends on C2, C4. Tests: `CrossSourceInfluenceTests`.

#### H2 Digger Studio, full scope (XL)
- **Goal:** Digging to production: stems, MIDI transcription, seeded reproducible variations, corrections, comparative listening, export to Ableton and Logic, MCP for Claude Code, Codex/ChatGPT and DIGGER.
- **From:** `.build/kaset-studio-prompt.md` §12-14, `kaset-studio-decisions.md`; user 20:11 answer (Python ML worker + **official Swift MCP SDK**; MCP clients Claude Code, Codex/OpenAI, DIGGER; connectable from Claude Code or ChatGPT).
- **Files / ADRs:** uv worker (Demucs, Basic Pitch, beat/key), `kaset-mcp` target renamed `digger-mcp` after D1 (keep a `kaset-mcp` alias), AbletonMCP, Logic via export bundle + logic-pro MCP, Max for Live fallback, UI / kasetctl / MCP parity, requirement → code → proof matrix, in-repo progress journal, the 15 acceptance tests from the prompt. No YouTube audio extraction. Mastering project location (Q16).
- **Depends on:** C4, E3. **Size:** XL.

#### H3 Record-shop new arrivals as a digging source (L)
- **Goal:** Follow what Juno, Deejay.de, HHV, Decks, Hard Wax, Phonica, Rush Hour and Clone list as new records, then check which exist on Discogs and Bandcamp.
- **From:** User turn 6 (2026-12-02 15:29).
- **Files / ADRs:** `Services/Vinyl/ShopArrivalsService.swift` (official feeds or RSS where they exist; polite cached reads otherwise, per shop terms), a "Shop arrivals" page in Digging, match to Discogs/Bandcamp, watch-list integration. ADR needed. Shops allowed and method: Q18.
- **Tests:** parser tests per shop with scrubbed fixtures, `ArrivalMatchTests`. **Depends on:** C1. **Size:** L.

#### H4 Grok Bot ↔ Digger, both ways (M)
- **Goal:** DIGGER in Grok Bot can drive the app (kasetctl through Grok Bot local exec), and ideally show Digger in its own interface.
- **From:** User turn 6 + 16:44 answer; backlog challenge 13.
- **Files / ADRs:** ADR-0057 update; test of the Automation (TCC) grant for Grok-launched kasetctl; docs for the Grok agent instructions.
- **Acceptance:** A Grok Bot DIGGER prompt plays a track and adds a Find in Digger on the installed build; failure modes documented.
- **Tests:** M/L-tier with Grok Bot installed. **Depends on:** C4, P0-6. **Size:** M.

#### H5 Wave-2 critic gaps (L)
- Track-to-track connections (samples, remixes, mix tracklists such as 1001tracklists, within allowed sources), a browsable people graph from Discogs credits, one shared evidence/source model, a resumable digging trail, and consolidated read-only `Sources/APIExplorer` probes for scenes and Discogs. From `wave2-specs.json critic.gaps`. Depends on C2, C4. Each needs an ADR and tests.

#### H6 Try before buying, and mastering (decision first)
- **Goal:** The user's need: try records in DJ sets before buying (Downie-style downloads of any album, track or followed artist in the best MP3), with an option to master the downloads with the earlier Claude Code mastering project.
- **From:** previous main session queued message 2026-12-03 13:30.
- **Position:** Downloading releases the user has not bought from Bandcamp or YouTube breaks those services' terms and the artists' rights, and a previous session already declined it. This plan does not build a downloader for unpurchased audio. It offers instead (Q5): (1) offline in-app caching of streams for listening only (no export); (2) one-click "buy and download" for Bandcamp (purchase downloads already exist, ADR-0065) plus free / name-your-price releases the artist offers as downloads; (3) a "Test crate" that sends a Bandcamp preview list to the DJ's prep flow as links; (4) "Master this file" for files the user owns (purchases, own productions), using the mastering project ("connect your AI agent") inside Digger Studio (H2).
- **Depends on:** user answer Q5, H2 for mastering. **Size:** M to L once decided.

#### H7 "Follows feed" sidebar row (S)
- The rename went into a heading inside Influence; the row the user renamed no longer exists. Restore a "Follows feed" row (opens Influence scrolled to the timeline) if the user wants it (Q9). From turn 25 (19:01). Depends on C2.

#### H8 Recurring verification (ongoing)
- The old backlog H3 ("full computer-use pass, last") is replaced by the T phase plus the nightly run (T9) and the release gate. It runs after every phase merge, not once at the end.

### 2.10 Item count

Phase 0: 7 · A: 7 · T: 9 · B: 8 (B1 has 6 sub-items) · C: 5 · D: 6 · E: 4 · F: 1 · G: 4 (G0, G1, G2, G3) · H: 8. **Total: 59 items (64 counting B1 sub-items).**

---
## 3. Redesign preservation checklist

Every control from the inventory (main `07ba4d9`, plus what `584d896` added), grouped by area. Columns:

- **Test id**: the registry id (`Tests/ControlRegistry/controls.json`). A row that lists several controls expands into one registry entry per control, suffixing the id (`ytm.sidebar.discover.charts`, `.moods`, …).
- **Current place**: where it is today.
- **Digger place**: where it goes in the Digger design (D2), using the zones below. "Same" means it stays where it is, restyled.
- **Board**: `shown` = visible on an approved design board (Main, Solid, Immersive, Appearance, Updates, Sync, Everywhere, Identity); **`NOT SHOWN`** = the boards do not show it yet. A NOT SHOWN control is kept anyway; D2 must place it and the user sees it in the D2 review screenshots.

Nothing in this list may be dropped. Rows marked `deprecated` need the user's quoted decision (only the Siri phrases, B5).

**Digger zones** (from the Main, Immersive and Updates boards):

| Zone | Meaning |
|---|---|
| `SB:header` | Sidebar top: source switcher (board "Source": Music / Video / Bandcamp). |
| `SB:Listen` | Sidebar group Listen: Home, For you, Influence (board). Also holds Search and each source's Home-like rows. |
| `SB:Digging` | Sidebar group Digging, identical in all three sources: Finds, Crates, Next nights, Scenes, Versions (board), plus Watch list, Community purchases, Community wishlist (C2). |
| `SB:Library` | Sidebar group Library: Purchases, Wishlist, Following on Bandcamp (board); Library, Liked, History, Playlists on YTM; Liked videos, Watch Later, Playlists, History on YouTube. |
| `SB:Browse` | New source-specific group for browse rows the board does not show (YTM Explore, Charts, Moods, New Releases, Podcasts; YouTube Explore, Shorts, Subscriptions; Bandcamp Discover, Vinyl). |
| `SB:Pins` | Pinned playlists and albums (YTM), below Library. |
| `SB:footer` | Profile and account button. |
| `TB` | Window toolbar: ⌘K field and "Ask DIGGER" (board). |
| `PG` | The page itself (content unchanged, restyled with D2 tokens). |
| `PB:L` | Player bar left: artwork, title, artist, Like ♥, Want (board). |
| `PB:C` | Player bar centre: Previous, Play/Pause, Next (board) and the other transport buttons of that source. |
| `PB:W` | Waveform lane with times (board), replacing the progress lane (D4). |
| `PB:R` | Player bar right: Copy link, Full screen player (board) and the other options. |
| `PB:More` | New overflow menu at the right end of the player bar, holding every option that does not fit; mirrors the customization menu. |
| `IM` | Immersive player (board: Close, Like, Prev, Pause, Next, Want, Up next; keys Space, ←/→, Q, Esc). For YTM it absorbs the full-screen Now Playing controls (C5). |
| `MINI` | Mini player window (same layout, restyled). |
| `DP` | DIGGER panel (board). |
| `MENU:<menu>` | Menu bar (board shows Digger, File, Edit, Playback, Digging, Window). |
| `CTX` | Context menu of the same object. |
| `SET:<tab>` | Settings, sections per the Updates board (General, Appearance, Account & sync, Updates, About) plus the kept tabs Music, YouTube, Equalizer, Scrobbling, AI (was Intelligence), Digging, DIGGER, Extensions. |
| `EXT` | Outside the window: Dock, widget, media keys, AppleScript, kasetctl, URL scheme, Shortcuts, browser extension, notifications. |

### 3.1 App shell: menus, windows, toolbar, Dock

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| shell.menu.app.checkForUpdates | Check for Updates… | Kaset menu | MENU:Digger (same) | shown |
| shell.menu.app.whatsNew | What's New in Kaset | Kaset menu | MENU:Digger, renamed "What's New in Digger" (`renamedFrom`) | NOT SHOWN |
| shell.sheet.whatsNew.learnMore / .continue | What's New sheet: Learn more, Continue (Return) | Sheet on main window | Same sheet, fork release notes (E1) | NOT SHOWN |
| shell.menu.app.about / .settings / .hide / .quit | About, Settings… ⌘,, Hide, Quit ⌘Q (quit flushes scrobbles, queue, digging memory, Bandcamp log, Influence) | Kaset menu | MENU:Digger; adds "Sign in to sync…" (G1) | shown (About, Settings, Quit); Hide NOT SHOWN |
| shell.menu.playback.playPause | Play/Pause (Space), routed to active player | Playback menu | MENU:Playback; must also route to Bandcamp (B2) | NOT SHOWN |
| shell.menu.playback.next / .previous | Next ⌘→ / Previous ⌘← | Playback menu | MENU:Playback, Bandcamp routing added (B2) | NOT SHOWN |
| shell.menu.playback.volumeUp / .volumeDown | Volume Up ⌘↑ / Down ⌘↓ | Playback menu | MENU:Playback, Bandcamp routing added | NOT SHOWN |
| shell.menu.playback.mute | Mute / Unmute (Music only, no shortcut) | Playback menu | MENU:Playback, all sources (B2) | NOT SHOWN |
| shell.menu.playback.shuffle | Shuffle On/Off ⌘S (binary) | Playback menu | MENU:Playback; 3-state or kept binary per B2; shortcut per Q14g | NOT SHOWN |
| shell.menu.playback.repeat | Repeat cycle ⌘R | Playback menu | MENU:Playback | NOT SHOWN |
| shell.menu.playback.lyrics | Show/Hide Lyrics ⌘L | Playback menu | MENU:Playback | NOT SHOWN |
| shell.menu.digging.save | Save to Finds ⌘D | Digging menu | MENU:Digging | shown (menu title) |
| shell.menu.digging.saveEdit | Save and Edit… ⌥⌘D | Digging menu | MENU:Digging | shown (menu title) |
| shell.menu.view.digger | DIGGER ⇧⌘D | View menu | MENU:View (or Digging) + TB "Ask DIGGER" | shown (as TB button) |
| shell.menu.view.refresh | Refresh ⇧⌘R (Home, YouTube Home, Bandcamp For you shuffle) | View menu | MENU:View | NOT SHOWN |
| shell.menu.view.home / .explore / .library | Home ⌘1 / Explore ⌘2 / Library ⌘3 | View menu | MENU:View, Bandcamp mapping added (B8) | NOT SHOWN |
| shell.menu.view.switchSource | Switch to YouTube / Music ⇧⌘Y | View menu | MENU:View, three sources (B8) | NOT SHOWN |
| shell.menu.view.search | Search ⌘F | View menu | MENU:View, Bandcamp search when Bandcamp is active (B8) | NOT SHOWN |
| shell.menu.view.commandBar | Command Bar ⌘K (duplicate binding with toolbar, `duplicateOK`) | View menu | MENU:View + TB ⌘K field | shown (TB) |
| shell.menu.view.floatOnTop | Float on Top (YouTube video) | View menu | MENU:View | NOT SHOWN |
| shell.menu.view.appearance | Appearance picker System/Light/Dark | View menu | MENU:View + SET:Appearance | shown (SET) |
| shell.menu.view.toggleSidebar | Toggle Sidebar ⌃⌘S (system item, currently removed by `replacing: .sidebar`) | missing | MENU:View restored (D5) | NOT SHOWN |
| shell.menu.window.miniPlayer | Switch to Mini Player ⇧⌘M | Window menu | MENU:Window | shown (menu title) |
| shell.menu.window.main | Kaset ⌘0 | Window menu | MENU:Window, renamed "Digger" | shown (menu title) |
| shell.menu.window.fullScreenPlayer | Full Screen Player ⇧⌘F (from 584d896) | Window menu | MENU:Window + PB:R + IM | shown |
| shell.window.closeHides | Red close / ⌘W hides, playback continues | Main window | Same | NOT SHOWN |
| shell.dock.reopen | Dock icon click reopens window or mini player | Dock | EXT (same) | NOT SHOWN |
| shell.dock.playPause / .next / .previous / .like | Dock menu: Play/Pause, Next Track, Previous Track, Like/Unlike | Dock right-click | EXT, routed to active source (B1e, B2), titles localized (B6) | NOT SHOWN |
| shell.toolbar.commandBar | Sparkles button (⌘K) | Toolbar | TB ⌘K field | shown |
| shell.toolbar.digger | DIGGER button | Toolbar | TB "Ask DIGGER" | shown |
| shell.overlay.commandBar.field / .clear / .chips / .dismiss | Command bar field (submit), clear ×, suggestion chips, click outside / Esc | Overlay | Same overlay, AI provider (F1) | shown (⌘K) |
| shell.nav.swipeBack | Trackpad swipe back | Every stack | Same | NOT SHOWN |
| shell.nav.pullToRefresh | Pull to refresh | Feeds | Same | NOT SHOWN |
| shell.toast.undo / .accountError | Undo toast (Undo, extra action, ×), account error toast | Window overlays | Same, restyled | NOT SHOWN |
| shell.onboarding.loginSheet.close / .retry / .signOut | Sign-in sheet: close ×, Retry, Sign Out recovery | Sheet | Same | NOT SHOWN |
| shell.onboarding.signInRequired.signIn / .exitGuest | SignInRequiredView: Sign In, Exit Guest Mode | Gated pages | Same | NOT SHOWN |
| shell.sidebar.source.music / .video / .bandcamp | Source switcher segments (icons-only option) | Sidebar footer | SB:header | shown |
| shell.sidebar.profile.button / .switcher / .account / .guest / .signOut / .signOutAlert | Google profile button, account switcher popover, account rows, Guest Mode, Sign Out (Retry/OK alert) | Sidebar footer (Music, YouTube) | SB:footer | NOT SHOWN |
| shell.sidebar.profile.loadingRetry / .errorRetry / .guestSignIn | Loading retry, Failed to load (tap to retry, make a Button in B7), Guest "Sign in for your library" | Sidebar footer | SB:footer | NOT SHOWN |
| shell.notification.nowPlaying | Now Playing banner (Music only) | Notification Center | EXT, YouTube and Bandcamp added later (registry known-gap) | NOT SHOWN |
| shell.notification.extensionReview | Extension update needs review | Notification Center | EXT | NOT SHOWN |
| shell.widget.like / .previous / .playPause / .next / .subscribe / .volumeDown / .volumeUp | Widget (small, medium, large) | Desktop / NC widget | EXT; board adds **Want** next to Like (new row `shell.widget.want`) | shown (Like, controls, Want) |
| shell.extension.toolbar / .pageMenu / .linkMenu | Browser extension: toolbar button, "Open in Kaset", "Open Link in Kaset" | Chrome/Dia, Safari | EXT, renamed "Open in Digger", native-messaging id fixed (D1) | NOT SHOWN |
| shell.urlScheme.open / .play / .playlist / .album / .artist / .youtubeLink | `kaset://` routes and YouTube / YTM links (playlist, album, artist are stubs: known-gap) | Open URL | EXT, plus `digger://` (D1) | NOT SHOWN |

### 3.2 Settings

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| settings.general.signOut | Account Sign Out (Retry/OK) | General | SET:General (Google account) and SET:Account & sync shows sync account separately | shown (Sync "Sign out" is the sync account; this one is NOT SHOWN) |
| settings.general.appearance | App Appearance picker | General | SET:Appearance | shown |
| settings.general.appMode | App Mode (Music & YouTube / Music Only / YouTube Only) | General | SET:General, copy names Bandcamp (B8) | NOT SHOWN |
| settings.general.iconsOnly | Show only icons in source switcher | General | SET:Appearance | NOT SHOWN |
| settings.general.haptics / .swipeBack | Haptic Feedback, Swipe to Go Back | General | SET:General | NOT SHOWN |
| settings.general.launchPage | Default Page on Launch (8 options) | General | SET:General, per source (B8) | NOT SHOWN |
| settings.general.contentLanguage | Content Language (12) | General | SET:General | NOT SHOWN |
| settings.general.clearCache | Clear Cache | General | SET:General | NOT SHOWN |
| settings.general.legacyUI | Use Legacy macOS 15 UI (Debug only) | General | SET:General (Debug) | NOT SHOWN |
| settings.general.autoUpdate / .checkNow / .lastChecked | Automatically check, Check Now, last checked | General | SET:Updates (E1) | shown |
| settings.general.version / .github | Version label, GitHub link (upstream today) | General | SET:About, fork link + Kaset credit + MIT (D1) | shown (About section) |
| settings.music.notifications / .nowPlayingControls / .miniOnTop / .rememberShuffle | Now Playing notifications, Controls picker, Mini on top, Remember shuffle & repeat | Music | SET:Music | NOT SHOWN |
| settings.music.smartShuffle / .every / .burst / .ahead | Smart Shuffle + 3 number fields | Music | SET:Music (add range validation) | NOT SHOWN |
| settings.music.audioQuality | Playback Audio Quality | Music | SET:Music | NOT SHOWN |
| settings.music.syncedLyrics / .romanize | Synced Lyrics, Romanize Lyrics | Music | SET:Music | NOT SHOWN |
| settings.youtube.ambient / .ambientStyle / .controlsOnVideo / .autoAdvanceShorts / .floatOnTop / .popOut | Ambient backdrop + style, Controls on video, Auto-advance Shorts, Float on Top, Pop out on navigate | YouTube | SET:YouTube | NOT SHOWN |
| settings.eq.enable / .status / .reset / .preset / .bands / .preamp | Equalizer: enable, status + Open Settings, Reset, preset, 6 bands, preamp | Equalizer | SET:Equalizer | NOT SHOWN |
| settings.scrobbling.enable / .connect / .cancel / .disconnect | Last.fm per service | Scrobbling | SET:Scrobbling | NOT SHOWN |
| settings.intelligence.status / .siriLink / .enable / .commandBarInfo / .refresh | Intelligence tab | Intelligence | SET:AI (F1). `.siriLink` → `deprecated` (B5, user quote); others → provider status, enable, refresh | NOT SHOWN |
| settings.digging.discogsToken / .createLink / .connect / .check / .disconnect | Discogs token | Digging | SET:Digging | NOT SHOWN |
| settings.digging.currency | Currency | Digging | SET:Digging | NOT SHOWN |
| settings.digging.reveal / .export / .import / .revisitDays / .diggerRead / .diggerNotes / .diggerSuggest | Digging memory section | Digging | SET:Digging (toggles become effective in C3) | NOT SHOWN |
| settings.digger.engine | Engine radio (Grok / Claude / Ollama; Codex added C3) | DIGGER | SET:DIGGER, shared with SET:AI (F1) | shown (panel shows "Claude Code") |
| settings.digger.grok.agentId / .copyInstructions / .copySymlink / .path | Grok Bot section | DIGGER | SET:DIGGER | NOT SHOWN |
| settings.digger.claude.install / .uninstall / .loginItems / .refresh / .model | Claude section | DIGGER | SET:DIGGER | NOT SHOWN |
| settings.digger.ollama.status / .model | Ollama section (+ "Install Qwen", F1) | DIGGER | SET:DIGGER / SET:AI | NOT SHOWN |
| settings.extensions.add / .get / .checkUpdates / .toggle / .options / .remove / .review / .restart | Extensions installed list | Extensions | SET:Extensions | NOT SHOWN |
| settings.extensions.install / .appStore / .permissionReview / .restartAlert | Extensions catalog | Extensions | SET:Extensions | NOT SHOWN |
| settings.appearance.* (new) | Presets, pane opacity, blur radius, main pane glass, background mode, image, blur, dim, grain, slow drift, accent, preview, restore defaults | none | SET:Appearance (D3) | shown |
| settings.updates.* (new) | Version/build, channel, last check, Install and relaunch, What's new | none | SET:Updates (E1) | shown |
| settings.sync.* (new) | Account, synced time, Sign out, What syncs, Devices | none | SET:Account & sync (G1) | shown |

### 3.3 YouTube Music source

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| ytm.sidebar.search | Search row (reselect pops to root) | Sidebar top | SB:Listen (first) | NOT SHOWN |
| ytm.sidebar.home | Home row | Sidebar top | SB:Listen | shown |
| ytm.sidebar.discover.explore / .charts / .moods / .newReleases / .podcasts | Explore, Charts, Moods & Genres, New Releases, Podcasts | Discover section | SB:Browse | NOT SHOWN |
| ytm.sidebar.collection.library / .liked / .history | Library, Liked Music, History | Collection section | SB:Library | shown (group) / rows NOT SHOWN |
| ytm.sidebar.createPlaylist | Create Playlist (+), hover only | Playlists header | SB:Pins header, visible on focus too | NOT SHOWN |
| ytm.sidebar.pin.open / .drag | Pinned rows, drag reorder | Playlists section | SB:Pins | NOT SHOWN |
| ytm.sidebar.pin.ctx.up / .down / .top / .end / .remove | Pin menu | Right-click pin | CTX (same) | NOT SHOWN |
| ytm.sidebar.digging.finds / .crates (+ C2 rows) | Digging section | Sidebar | SB:Digging | shown |
| ytm.home.card.open | Shelf card click / Space / Return, accessibility actions | Home, Explore, Charts, New Releases, Moods | PG | shown (cards) |
| ytm.home.card.hoverPlay | Hover Play on album/playlist cards | Card hover | PG card hover (▶ + ♥, B4) | shown |
| ytm.home.card.like | Inline Like on song cards | Card | PG card hover ♥ (B4) | shown |
| ytm.home.shelf.arrows | Shelf arrows and wheel scroll | Shelves | PG | NOT SHOWN |
| ytm.home.loadMore | Load More footer | Home, search | PG | NOT SHOWN |
| ytm.home.favorites.tile / .drag / .ctx.top / .ctx.end | Favorites: tiles, drag, Move to Top/End | Top of Home | PG | NOT SHOWN |
| ytm.home.card.ctx | Home item context menu (Song/Album/Playlist/Artist) | Right-click card | CTX | NOT SHOWN |
| ytm.error.tryAgain | Error view Try Again / No Connection | Any page | PG | NOT SHOWN |
| ytm.moods.category / .item / .item.ctx | Moods & Genres tiles, category items, menus | Moods pages | PG | NOT SHOWN |
| ytm.search.field / .submit / .arrowKeys / .escape | Search field, Enter, ↑/↓, Esc | Search page | PG (and ⌘F) | NOT SHOWN |
| ytm.search.clear | Clear × | Search field | PG | NOT SHOWN |
| ytm.search.suggestion | Suggestion rows | Dropdown | PG | NOT SHOWN |
| ytm.search.chip.* | Filter chips (All, Songs, Videos, Albums, Artists, Profiles, Featured playlists, Community playlists, Podcasts, Episodes) | Search | PG | NOT SHOWN |
| ytm.search.row.open / .like / .ctx | Result row click, Like, context menu | Search results | PG / CTX | NOT SHOWN |
| ytm.search.loadMore | Load More | Search results | PG | NOT SHOWN |
| ytm.library.chip.* | Library chips (All, Playlists, Albums, Uploads, Artists, Podcasts) | Library | PG | NOT SHOWN |
| ytm.library.card.playlist / .album / .uploads / .podcast / .artist | Library cards | Library grid | PG | NOT SHOWN |
| ytm.library.ctx.playlist / .delete | PlaylistContextMenu + Delete Playlist… | Right-click library playlist | CTX | NOT SHOWN |
| ytm.playlist.header.play | Play | Playlist/album header | PG | NOT SHOWN |
| ytm.playlist.header.playNext / .addToQueue | Play Next, Add to Queue | Header | PG | NOT SHOWN |
| ytm.playlist.header.sidebar | Add to Sidebar / In Sidebar | Header | PG | NOT SHOWN |
| ytm.playlist.header.library | Add to Library / Added | Header | PG | NOT SHOWN |
| ytm.playlist.header.refine / .refine.prompt / .chips / .cancel / .run / .retry / .close / .remove | Refine (AI) and sheet | Header + sheet | PG, provider from F1 (no Apple Intelligence copy, B5) | NOT SHOWN |
| ytm.playlist.header.delete | Delete Playlist | Header | PG | NOT SHOWN |
| ytm.playlist.header.author | Author / artist links | Header | PG | NOT SHOWN |
| ytm.playlist.row.play / .artist / .like | Track row play, artist link, Like | Track list | PG | NOT SHOWN |
| ytm.playlist.row.ctx / .remove | SongContextMenu + Remove from Playlist | Right-click track | CTX | NOT SHOWN |
| ytm.artist.shuffle / .mix | Shuffle, Mix | Artist header | PG | NOT SHOWN |
| ytm.artist.subscribe | Subscribe / Subscribed | Artist header | PG | NOT SHOWN |
| ytm.artist.topSongs.row / .seeAll | Top songs rows, See all | Artist page | PG | NOT SHOWN |
| ytm.artist.shelf.* | Albums, Singles & EPs, Playlists, Podcasts, Related, Episodes (+ See all, menus) | Artist page | PG | NOT SHOWN |
| ytm.podcasts.show / .episode / .playLatest / .subscribe / .showAll / .played / .errorOK | Podcasts controls | Podcasts pages | PG | NOT SHOWN |
| ytm.history.refresh / .row | History Refresh, rows | History | PG | NOT SHOWN |
| ytm.ctx.song.play | Play | Every song menu | CTX | NOT SHOWN |
| ytm.ctx.favorites | Add to / Remove from Favorites | Song, album, playlist, artist, podcast menus | CTX | NOT SHOWN |
| ytm.ctx.song.like / .unlike / .dislike / .removeDislike | Rating items | Song menus | CTX | NOT SHOWN |
| ytm.ctx.song.startRadio | Start Radio | Song menus, queue | CTX | NOT SHOWN |
| ytm.ctx.song.library | Add to / Remove from Library | Song menus | CTX | NOT SHOWN |
| ytm.ctx.song.addToPlaylist.list / .loading / .empty / .retry / .create | Add to Playlist submenu | Song menus | CTX | NOT SHOWN |
| ytm.ctx.share | Share (Copy Link first) | All item menus, queue panel | CTX | NOT SHOWN |
| ytm.ctx.finds.save / .saved / .saveEdit / .crate / .newCrate / .remove | Digging capture items | Song, album menus | CTX (see 3.6) | NOT SHOWN |
| ytm.ctx.playNext / .addToQueue | Play Next, Add to Queue | Song, album, episode menus | CTX | NOT SHOWN |
| ytm.ctx.song.goToArtist / .goToAlbum | Go to Artist / Album | Song menus | CTX | NOT SHOWN |
| ytm.ctx.album.* | View Album/Audiobook, Play, Play Next, Add to Queue, Favorites, Share, Finds | Album menu | CTX | NOT SHOWN |
| ytm.ctx.playlist.* | View Playlist, Play, Library, Favorites, Share | Playlist menu | CTX | NOT SHOWN |
| ytm.ctx.artist.* | View Artist/Profile, Favorites, Share | Artist menu | CTX | NOT SHOWN |
| ytm.ctx.podcast.* / ytm.ctx.episode.* | View Podcast, Play, Play Next, Add to Queue, Share | Show, episode menus | CTX | NOT SHOWN |
| ytm.playerBar.artwork | Artwork (Go to Album); double-click opens IM (C5, new) | PB left | PB:L | shown (artwork) |
| ytm.playerBar.expand | Now Playing expand button | PB left | PB:R "Full screen player" | shown |
| ytm.playerBar.title / .artist | Title (opens full screen), artist link | PB left | PB:L | shown |
| ytm.playerBar.ctx | Current track context menu | Right-click info | CTX on PB:L | NOT SHOWN |
| ytm.playerBar.like / .like.option / .like.ctx | Like ♥, Option-click save and edit, menu (Save without liking, Save and edit, customization) | PB | PB:L | shown (Like) / option + menu NOT SHOWN |
| ytm.playerBar.want (new) | Want (Discogs wantlist / local want, C1) | none | PB:L | shown |
| ytm.playerBar.dislike | Dislike | PB | PB:L next to Like, or PB:More | NOT SHOWN |
| ytm.playerBar.mixTracks | Mix tracks menu | PB | PB:W (segment markers + menu) | NOT SHOWN |
| ytm.playerBar.airplay | AirPlay | PB | PB:R | NOT SHOWN |
| ytm.playerBar.shuffle | Shuffle off/on/smart | PB | PB:C | NOT SHOWN |
| ytm.playerBar.previous / .playPause / .next | Transport | PB centre | PB:C | shown |
| ytm.playerBar.repeat | Repeat | PB | PB:C | NOT SHOWN |
| ytm.playerBar.volume | Volume button + vertical slider | PB | PB:R | NOT SHOWN |
| ytm.playerBar.seek | Seek timeline (drag, hover tooltip, snap) | PB lane | PB:W | shown (waveform) |
| ytm.playerBar.copyLink | Copy link | PB options | PB:R | shown |
| ytm.playerBar.whereToBuy | Where to buy | PB options | PB:R or PB:More | NOT SHOWN |
| ytm.playerBar.lyrics | Lyrics toggle | PB | PB:R | NOT SHOWN |
| ytm.playerBar.queue | Queue toggle | PB | PB:R | NOT SHOWN |
| ytm.playerBar.video / .videoHiddenShortcut | Video toggle ⇧⌘V (+ hidden fallback, `duplicateOK`) | PB | PB:R | NOT SHOWN |
| ytm.playerBar.mini | Mini Player toggle | PB | PB:R or PB:More | NOT SHOWN |
| ytm.playerBar.customize.* | Customization menu: 13 Show in Player Bar toggles + Show All | Right-click PB groups | CTX on PB + mirrored in PB:More | NOT SHOWN |
| ytm.playerBar.retry | Playback error Retry | PB error state | PB:L | NOT SHOWN |
| ytm.fullScreen.close / .toMini | Close (Esc), Switch to Mini Player | Full screen top | IM Close (Esc) + IM "Mini player" | shown (Close) / toMini NOT SHOWN |
| ytm.fullScreen.lyricsPane / .queuePane | Lyrics / Queue side panes | Full screen | IM Up next (Q) + IM Lyrics pane | shown (Up next) / Lyrics NOT SHOWN |
| ytm.fullScreen.artist / .like / .more | Artist button, Like, More menu | Full screen | IM | shown (Like) / artist, More NOT SHOWN |
| ytm.fullScreen.shuffle / .previous / .playPause / .next / .repeat | Transport | Full screen | IM | shown (prev/play/next) / shuffle, repeat NOT SHOWN |
| ytm.fullScreen.seek / .volume / .mute / .airplay | Capsule sliders (drag, arrow keys), Mute, AirPlay | Full screen bottom | IM (←/→ seek kept) | shown (seek keys) / volume, mute, AirPlay NOT SHOWN |
| ytm.mini.close / .minimize / .expand | Traffic lights | Mini player | MINI | NOT SHOWN |
| ytm.mini.return / .panel / .lyrics / .queue / .airplay / .mute | Hover icon row | Mini player | MINI | NOT SHOWN |
| ytm.mini.like / .more.library / .more.dislike | Like, More menu | Mini player | MINI (heart glyph, B1e) | NOT SHOWN |
| ytm.mini.shuffle / .previous / .playPause / .next / .repeat / .seek | Transport + seek | Mini player | MINI | NOT SHOWN |
| ytm.lyrics.explain / .retry | Explain lyrics with AI, Retry | Lyrics header | Lyrics pane, provider from F1 | NOT SHOWN |
| ytm.lyrics.tapToSeek | Tap a synced line to seek | Lyrics | Lyrics pane | NOT SHOWN |
| ytm.lyrics.legacy | SimpleLyricsView (macOS 15) | Lyrics | Same | NOT SHOWN |
| ytm.queuePopover.clear / .edit / .row.play / .row.like / .row.ctx / .row.remove | Queue popover | Overlay | Same, restyled | NOT SHOWN |
| ytm.queuePanel.removeDuplicates / .done | Side panel header | Queue panel | Same | NOT SHOWN |
| ytm.queuePanel.undo / .redo / .shuffle / .saveToPlaylist / .clear | Side panel footer | Queue panel | Same | NOT SHOWN |
| ytm.queuePanel.row.play / .like / .drag | Rows | Queue panel | Same | NOT SHOWN |
| ytm.queuePanel.row.ctx.favorites / .startRadio / .share / .remove | Row NSMenu (+ missing items added in D5) | Queue panel | CTX | NOT SHOWN |
| ytm.nowPlayingQueue.clear / .row.play / .row.ctx / .row.remove | Full-screen queue pane | Full screen | IM Up next | shown (Up next) |
| ytm.signIn.button | Sign In required screen | Content | PG | NOT SHOWN |
| ytm.legacy.playlist.play / .shuffle | macOS 15 playlist page | Playlist (macOS 15) | Same | NOT SHOWN |
| ytm.applescript.* | 18 music commands (play, pause, playpause, next track, previous track, set volume, toggle shuffle, cycle repeat, toggle mute, get player info, like track, dislike track, get play queue, play track at index, play videos, add to queue, remove from queue, play video) | sdef | EXT, dictionary titled Digger, codes unchanged | NOT SHOWN |
| ytm.appIntents.* | 13 App Intents (Play Music, Play Song, Play Playlist, Play Album, Play Liked Music, Play or Pause, Pause, Resume, Next, Previous, Get Current Song, Like, Dislike) | Shortcuts | EXT; Siri phrases `deprecated` (B5) | NOT SHOWN |
| ytm.spotlight.index | Spotlight library indexing | System | EXT | NOT SHOWN |
| ytm.mediaKeys.* | Media keys, Control Center (play, pause, toggle, next, previous, skip ±, scrub) | System | EXT | NOT SHOWN |

### 3.4 YouTube source

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| yt.sidebar.search / .home | Search, Home | YouTube sidebar | SB:Listen | shown (Home) / Search NOT SHOWN |
| yt.sidebar.subscriptions | Subscriptions (signed in) | YouTube sidebar | SB:Browse | NOT SHOWN |
| yt.sidebar.explore / .shorts | Explore, Shorts | Discover | SB:Browse | NOT SHOWN |
| yt.sidebar.finds / .crates (+ C2 rows) | Digging | YouTube sidebar | SB:Digging | shown |
| yt.sidebar.liked / .watchLater / .playlists / .history | Collection | YouTube sidebar | SB:Library | NOT SHOWN |
| yt.menu.home / .explore / .library / .search | ⌘1/⌘2/⌘3 (→ Playlists)/⌘F on YouTube | View menu | MENU:View | NOT SHOWN |
| yt.menu.refresh | ⇧⌘R (YouTube Home only) | View menu | MENU:View | NOT SHOWN |
| yt.home.pullToRefresh | Pull to refresh | Home | PG | NOT SHOWN |
| yt.home.card.open | Video card | Home rails and grid | PG (+ hover ♥ ▶, B4) | shown (cards) |
| yt.home.rail.scroll | Rail carousel controls | Home | PG | NOT SHOWN |
| yt.home.loadMore | Load more topics, grid pagination | Home | PG | NOT SHOWN |
| yt.home.ctx.finds.* | Card menu: Save, Saved/add sighting, Save and edit, Add to crate, New crate, Remove | Right-click card | CTX | NOT SHOWN |
| yt.home.ctx.notInterested / .dontRecommend | Feedback items | Right-click card | CTX | NOT SHOWN |
| yt.toast.undo / .dismiss | Feedback toast | Home overlay | Shared toast host | NOT SHOWN |
| yt.error.retry | Error Retry (Home, Subscriptions, Channel) | Pages | PG | NOT SHOWN |
| yt.subs.rail | Channel avatar rail | Subscriptions | PG | NOT SHOWN |
| yt.subs.card / .loadMore | Grid card, pagination | Subscriptions | PG | NOT SHOWN |
| yt.subs.ctx.finds.* | Digging items | Right-click | CTX | NOT SHOWN |
| yt.channel.playAll | Play all | Channel page | PG | NOT SHOWN |
| yt.channel.sort.* | Sort menu: Release date, Views, Likes, Title × direction | Channel page | PG | NOT SHOWN |
| yt.channel.cancel | Cancel while building | Channel page | PG | NOT SHOWN |
| yt.channel.stopQueue | Stop the channel queue | Channel page | PG | NOT SHOWN |
| yt.channel.similar | Similar / featured channel shelves | Channel page | PG | NOT SHOWN |
| yt.channel.card / .ctx.finds.* / .loadMore | Grid card, Digging menu, loadMore (unwired today: B7) | Channel page | PG / CTX | NOT SHOWN |
| yt.watch.playVideo | Thumbnail "Play video" | Watch page | PG | NOT SHOWN |
| yt.watch.moveHere | Move Video Here | Watch placeholder | PG | NOT SHOWN |
| yt.watch.channelLink / .collaborators | Channel link, collaborator links | Watch metadata | PG | NOT SHOWN |
| yt.watch.subscribe | Subscribe / Subscribed | Watch metadata | PG | NOT SHOWN |
| yt.watch.chapters.toggle / .jump / .arrows | Chapters header, Jump to chapter, arrows | Watch | PG | NOT SHOWN |
| yt.watch.related | Related row | Watch right column | PG | NOT SHOWN |
| yt.watch.ask | Ask (sparkles) toolbar button | Watch toolbar | TB on watch page | NOT SHOWN |
| yt.ask.input / .clear / .collapse / .chips / .newChat / .tapOutside / .escape | Ask panel | Floating panel | Same | NOT SHOWN |
| yt.comments.field / .post | Add a comment, Post | Comments | PG | NOT SHOWN |
| yt.comments.more | Show more comments | Comments | PG | NOT SHOWN |
| yt.comments.like / .dislike / .reply | Comment Like, Dislike, Reply | Comment row | PG | NOT SHOWN |
| yt.comments.replyField / .replyCancel / .replyPost / .replyEscape | Reply field | Inline | PG | NOT SHOWN |
| yt.comments.viewReplies | View / Hide replies | Threads | PG | NOT SHOWN |
| yt.comments.author / .textSelect | Author link, text selection | Comment row | PG | NOT SHOWN |
| yt.playerBar.details | Thumbnail + marquee title (chapter preview) | PB left | PB:L | shown |
| yt.playerBar.channel | Channel name button | PB left | PB:L | shown (artist line) |
| yt.playerBar.like / .like.option / .like.ctx | Like, Option-click, menu | PB | PB:L | shown (Like) |
| yt.playerBar.want (new) | Want | none | PB:L | shown |
| yt.playerBar.dislike | Dislike | PB | PB:L or PB:More | NOT SHOWN |
| yt.playerBar.previous / .playPause / .next | Transport | PB centre | PB:C | shown |
| yt.playerBar.back30 / .forward30 | ±30 s | PB centre | PB:C | NOT SHOWN |
| yt.playerBar.volume | Volume + slider (a11y id missing: T5) | PB | PB:R | NOT SHOWN |
| yt.playerBar.timeline | Scrub, chapter markers, segment hover, VoiceOver | PB lane | PB:W (fallback per D4) | shown |
| yt.playerBar.copyLink | Copy link | PB options | PB:R | shown |
| yt.playerBar.whereToBuy | Where to buy | PB options | PB:R or PB:More | NOT SHOWN |
| yt.playerBar.fullView | Full view / Exit | PB options | PB:R "Full screen player" (IM for video, C5) | shown |
| yt.playerBar.watchLater | Watch Later | PB options | PB:More | NOT SHOWN |
| yt.playerBar.airplay | AirPlay | PB options | PB:R | NOT SHOWN |
| yt.playerBar.captions | Captions menu | PB options | PB:More | NOT SHOWN |
| yt.playerBar.speed | Playback speed | PB options | PB:More | NOT SHOWN |
| yt.playerBar.settings.audioTrack / .quality | Gear: audio track, quality | PB options | PB:More | NOT SHOWN |
| yt.playerBar.floatOnTop | Float on Top (detached window) | PB options | PB:R in detached window | NOT SHOWN |
| yt.playerBar.pip | Pop out / pop back in | PB options | PB:R | NOT SHOWN |
| yt.playerBar.customize.* | 16 Show in Player Bar toggles + Show All | Right-click PB | CTX + PB:More | NOT SHOWN |
| yt.video.overlayControls | Controls on video, auto-hide | Inline surface | Same | NOT SHOWN |
| yt.video.doubleClick | Double-click → Full view redirect | Video surface | Same | NOT SHOWN |
| yt.video.autonav | Autonav auto-disable | Hidden | Same | NOT SHOWN |
| yt.video.scrollForward | Scroll forwarding | Video surface | Same | NOT SHOWN |
| yt.popout.chrome / .drag / .close | Pop-out window chrome, drag strip, close | Floating window | Same | NOT SHOWN |
| yt.popout.auto | Auto pop-out on navigate away | Behaviour | Same | NOT SHOWN |
| yt.nav.swipeBack | Swipe back | Stack | Same | NOT SHOWN |
| yt.menu.playPause / .next / .previous / .volume | Playback menu routed to video | Menu | MENU:Playback (+ YouTube mute, B2) | NOT SHOWN |
| yt.menu.floatOnTop | Float on Top | View menu | MENU:View | NOT SHOWN |
| yt.menu.digging.save / .saveEdit | ⌘D, ⌥⌘D on video | Digging menu | MENU:Digging | shown (menu) |
| yt.mediaKeys.* | Media keys routed to video | System | EXT | NOT SHOWN |
| yt.widget.* | Widget actions when video plays (play/pause, next, previous, like, subscribe, volume) | Widget | EXT | shown (widget) |
| yt.digger.playback | `kasetctl call playback` video branch | CLI | EXT | NOT SHOWN |
| yt.deepLink.watch | youtube.com/watch, youtu.be | Open URL | EXT | NOT SHOWN |
| yt.settings.* | see 3.2 `settings.youtube.*` | Settings | SET:YouTube | NOT SHOWN |

### 3.5 Bandcamp source

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| bc.sidebar.search | Search | Bandcamp sidebar | SB:Listen | NOT SHOWN |
| bc.sidebar.influence | Influence | Digging leading slot | SB:Listen (board puts Influence in Listen, with badge) | shown |
| bc.sidebar.communityPurchases / .communityWishlist | Community purchases, Community wishlist (fat `person.3` icon: D5) | Digging leading slot | SB:Digging | NOT SHOWN |
| bc.sidebar.finds / .crates | Finds, Crates | Digging | SB:Digging | shown |
| bc.sidebar.watchlist | Watch list | Digging trailing slot | SB:Digging | NOT SHOWN |
| bc.sidebar.nextNights / .scenes / .versions (new, C1/C2) | Next nights, Scenes, Versions | none on main | SB:Digging | shown |
| bc.sidebar.discover / .vinyl | Discover, Vinyl | Dig section | SB:Browse | NOT SHOWN |
| bc.sidebar.forYou | For you | Your Bandcamp | SB:Listen | shown |
| bc.sidebar.purchases / .wishlist / .following | Purchases, Wishlist, Following | Your Bandcamp | SB:Library | shown |
| bc.sidebar.home (new?) | Board shows "Home" in Listen; Bandcamp has no Home today | none | SB:Listen; decide what Bandcamp Home shows (Q11) | shown |
| bc.sidebar.task.restore | Restore account + auto-heard (invisible) | Sidebar task | Moves to app launch (B1c) | n/a |
| bc.footer.signIn | Sign in to Bandcamp | Sidebar footer | SB:footer | NOT SHOWN |
| bc.footer.account.open / .refresh / .signOut | Account popover | Sidebar footer | SB:footer (+ Undo/confirm on Sign Out, B7) | NOT SHOWN |
| bc.signInSheet.cancel / .webLogin | Sign-in sheet | Modal | Same | NOT SHOWN |
| bc.empty.signIn | Sign in buttons in empty states | Library, Community, For you, Influence | PG | NOT SHOWN |
| bc.discover.tag | Tag field (Return) | Discover controls | PG | NOT SHOWN |
| bc.discover.format | Format picker | Discover | PG (board chips: All, Vinyl, Labels, Close to you on Influence) | NOT SHOWN |
| bc.discover.sort | Sort Top/New | Discover | PG | NOT SHOWN |
| bc.discover.quickTags | 10 quick tag chips | Discover | PG | NOT SHOWN |
| bc.discover.card / .infinite / .loadMore | Grid card, infinite scroll, Load more | Discover | PG | NOT SHOWN |
| bc.search.field / .scope | Search field, Music / Fans scopes | Search | PG | NOT SHOWN |
| bc.search.row | Result rows (no capture menu today: add one in D5) | Search | PG / CTX | NOT SHOWN |
| bc.card.hoverPlay | Cover hover Play/Pause (quick play) | Every release card | PG card hover | shown |
| bc.card.like | Cover heart | Every release card | PG card hover | shown |
| bc.card.badge | Physical format badge | Card | PG | shown (badges) |
| bc.card.ctx.finds.* | Card capture menu | Right-click card | CTX (merged with page menus, B7) | NOT SHOWN |
| bc.album.artist | Artist link | Album header | PG | NOT SHOWN |
| bc.album.play | Play | Album header | PG | NOT SHOWN |
| bc.album.wishlist | Wishlist / In Wishlist | Album header | PG | NOT SHOWN |
| bc.album.buy | Buy / Open on Bandcamp | Album header | PG | NOT SHOWN |
| bc.album.download | Download (owned) | Album header | PG | NOT SHOWN |
| bc.album.whereToBuy | Where to buy | Album header | PG | NOT SHOWN |
| bc.album.track / .track.ctx | Tracklist rows, row capture menu | Tracklist | PG / CTX | NOT SHOWN |
| bc.album.tags | Tag chips | Below tracklist | PG | NOT SHOWN |
| bc.album.playPreviews | Play previews (recommendation rows) | Recommendation header | PG | NOT SHOWN |
| bc.album.recs.release / .seller / .fan / .quote | Recommendation cards, similar artists/labels, fans who bought, quotes | Album and band pages | PG | NOT SHOWN |
| bc.band.follow | Follow / Following (single click unfollow) | Band header | PG (+ Undo toast, B7) | shown (DIGGER card "Follow") |
| bc.band.open | Open on Bandcamp | Band header | PG | NOT SHOWN |
| bc.band.roster | Label roster | Band page | PG | NOT SHOWN |
| bc.playAll.play / .order.* / .vinylOnly / .cancel | Play all bar: 5 orders, Vinyl only, Cancel | Band, fan, Purchases, Wishlist, Community, Influence, For you | PG | NOT SHOWN |
| bc.fan.open / .shelf / .filter / .grid | Fan page | Fan profile | PG | NOT SHOWN |
| bc.library.followingPicker | Following: Artists & labels / Fans | Following | PG | NOT SHOWN |
| bc.library.filter / .open / .loadMore | Filter, Open, Load more | Library pages | PG | NOT SHOWN |
| bc.library.purchases.ctx.download | Purchases card "Download…" (probably hidden by inner menu: B7) | Right-click Purchases card | CTX | NOT SHOWN |
| bc.download.format / .showInFinder / .openPage / .done | Download sheet | Sheet | Same | NOT SHOWN |
| bc.community.refresh | Community Refresh | Community pages | PG | NOT SHOWN |
| bc.forYou.mode | Mode picker (Mix, Deepen, Back in time, Detour) | For you | PG | NOT SHOWN |
| bc.forYou.seed.* | From: seed menu (Purchases, Wishlist, Followed, Choose a record…) | For you | PG | NOT SHOWN |
| bc.forYou.options.* | Options popover (6 toggles, Released, Range, Reset) | For you | PG | NOT SHOWN |
| bc.forYou.shuffle | Shuffle (+ ⇧⌘R) | For you | PG | NOT SHOWN |
| bc.forYou.chips | Filter chips (tap to remove) | For you | PG | NOT SHOWN |
| bc.forYou.breadcrumb.back / .clear | Record breadcrumb | For you | PG | NOT SHOWN |
| bc.forYou.newPicks | New picks ready banner | For you | PG | NOT SHOWN |
| bc.forYou.hero.artwork / .artist / .preview | Hero links, preview circle | For you hero | PG | NOT SHOWN |
| bc.forYou.hero.playPreview / .playRelease / .whereToBuy / .dig / .notForMe | Hero actions | For you hero | PG | NOT SHOWN |
| bc.forYou.hero.alternates | Alternates list | For you hero | PG | NOT SHOWN |
| bc.forYou.hero.source | Source link | Hero reason card | PG | NOT SHOWN |
| bc.forYou.keys.left / .right / .p / .d / .x / .space | Keyboard ← → P D X Space | For you | PG (document in Help, D5) | NOT SHOWN |
| bc.forYou.card.preview / .badges | Card hover preview, Owned/Wishlisted badges | For you card | PG | NOT SHOWN |
| bc.forYou.card.ctx.* | Pick menu (9 items) | Right-click For you card | CTX (merged, B7) | NOT SHOWN |
| bc.forYou.card.axActions | Accessibility actions | VoiceOver | Same | n/a |
| bc.forYou.shelf.playPreviews / .seed / .chips | Shelves | For you | PG | NOT SHOWN |
| bc.forYou.undo / .dismiss | Undo toast | For you | Shared toast host | NOT SHOWN |
| bc.forYou.retry / .reset | Empty states | For you | PG | NOT SHOWN |
| bc.forYou.seedPicker.cancel / .from / .search / .row | Seed picker sheet | Sheet | Same | NOT SHOWN |
| bc.influence.followFeed / .influences / .refresh | Header (scroll jumps, Refresh) | Influence | PG (+ "Follows feed" row option, H7) | shown (page) |
| bc.influence.filter.format / .period / .source / .unheard | Filter bar | Influence | PG (board chips) | shown (chips) |
| bc.influence.tag / .tag.explore | Tag chips + "Explore this tag" | Influence | PG / CTX | NOT SHOWN |
| bc.influence.markAllHeard / .undoHeard | Mark all as heard + Undo | Influence | PG | NOT SHOWN |
| bc.influence.card / .showMore | Timeline cards, Show N more | Influence | PG | shown (cards) |
| bc.influence.card.ctx.heard / .open / .whereToBuy / .openBandcamp / .copyLink | Release card menu (probably hidden: B7) | Right-click | CTX (merged) | NOT SHOWN |
| bc.influence.candidate.link / .follow / .preview / .notInterested / .sources | Candidate card | Influences to follow | PG; DP shows "Follow / Not now" | shown (Follow, Not now) |
| bc.influence.undoHide / .undoFollow | Undo pills | Influence | Shared toast host (ADR-0060) | NOT SHOWN |
| bc.playerBar.details | Artwork, title, subtitle (opens release) | PB left | PB:L | shown |
| bc.playerBar.previous / .playPause / .next | Transport | PB centre | PB:C | shown |
| bc.playerBar.volume | Volume + slider | PB | PB:R | NOT SHOWN |
| bc.playerBar.timeline | Scrub / seek | PB lane | PB:W (real waveform, D4) | shown |
| bc.playerBar.like / .like.option / .like.ctx | Heart, Option-click, menu | PB options | PB:L | shown |
| bc.playerBar.want (new) | Want | none | PB:L | shown |
| bc.playerBar.copyLink | Copy link | PB options | PB:R | shown |
| bc.playerBar.whereToBuy / .openRelease / .buy | Where to buy, Open release, Buy on Bandcamp | PB options | PB:R / PB:More | NOT SHOWN |
| bc.playerBar.expand (new, C5) | Full screen player | none on main bar | PB:R | shown |
| bc.menu.digging.save / .saveEdit | ⌘D, ⌥⌘D on Bandcamp | Digging menu | MENU:Digging | shown (menu) |
| bc.menu.refresh | ⇧⌘R (For you only) | View menu | MENU:View | NOT SHOWN |
| bc.menu.playback.* | Playback menu, ⌘F, ⌘1/2/3, ⇧⌘Y (do not reach Bandcamp: known-gap → B2/B8) | Menu | MENU:Playback / MENU:View | NOT SHOWN |
| bc.mediaKeys.* | Media keys when Bandcamp active | System | EXT | NOT SHOWN |
| bc.widget.* | Widget play state, volume (Like routing: B1e) | Widget | EXT | shown (widget) |
| bc.applescript.search / .play / .open / .similar / .wishlist / .diggerTool / .findVinyl | Bandcamp AppleScript commands | sdef | EXT | NOT SHOWN |
| bc.kasetctl.* | Bandcamp verbs (search, release, artist, discover, similar, play, open, wishlist-add, pause, resume, toggle, next, previous, now-playing, page, where-to-buy, vinyl, tools, status, call) | CLI | EXT (+ `diggerctl`) | NOT SHOWN |
| bc.digger.card.play / .open / .whereToBuy | DIGGER tool card release rows | DIGGER panel | DP | shown (panel) |
| bc.navigator | Navigator deep routing (invisible) | Internal | Same | n/a |
| bc.immersive.open | Full Screen Player ⇧⌘F (on main since 584d896) | Window menu | MENU:Window + PB:R + IM | shown |
| bc.immersive.close / .doubleClickClose / .esc / .space / .seek / .q / .upNextButton / .previous / .playPause / .next / .whereToBuy / .volume / .timeline / .hideUpNext / .upNextRow | Immersive controls | IM | IM (+ Like, Want added, C5) | shown (Close, Prev, Play, Next, Up next, keys) / Where to buy, volume NOT SHOWN |

### 3.6 Digging, Vinyl, DIGGER

| Test id | Control | Current place | Digger place | Board |
|---|---|---|---|---|
| dig.toolbar.digger / dig.menu.digger | DIGGER toolbar button, ⇧⌘D | Toolbar, View menu | TB "Ask DIGGER", MENU | shown |
| dig.panel.exclusive | DIGGER panel vs lyrics/queue exclusivity | Right overlay | DP | shown (panel) |
| dig.menu.save / .saveEdit | ⌘D, ⌥⌘D, "Nothing is playing" toast | Digging menu | MENU:Digging | shown (menu) |
| dig.sidebar.finds.badge / .crates | Finds (inbox badge), Crates, ×3 hosts | Sidebars | SB:Digging (board shows badges 64, 7) | shown |
| dig.like.* | Every like entry point routed through DiggingLikeController (3 player bars, full screen, mini, Dock, widget, `like track`, command bar) | Many | see per-source rows; routing B1e | shown (Like) |
| dig.like.ctx.saveNoLike / .saveEdit | Heart menu: Save without liking, Save and edit… | Right-click heart | CTX on PB:L | NOT SHOWN |
| dig.whereToBuy.* | 10 Where to buy entry points (3 player bars, Bandcamp album, For you card and hero, Influence card menu, Find inspector, Watch list rows, DIGGER cards, DIGGER tool) | Many | Same places; PB:R or PB:More in bars | NOT SHOWN |
| dig.capture.save / .saved | Save to Finds / Saved in Finds: add a sighting | Capture menus (all hosts) | CTX | NOT SHOWN |
| dig.capture.saveEdit | Save and edit… | Capture menus | CTX | NOT SHOWN |
| dig.capture.crate / .newCrate | Add to crate ▸ (8 recent, New crate… creates a crate after B7) | Capture menus | CTX | NOT SHOWN |
| dig.capture.remove | Remove from Finds… (confirm + Undo) | Capture menus | CTX | NOT SHOWN |
| dig.toast.undo / .action / .dismiss | Undo toast | Window bottom | Shared toast host | NOT SHOWN |
| dig.finds.search | Search finds | Finds toolbar | PG | NOT SHOWN |
| dig.finds.export.json / .csv / .import | Export / import menu | Finds header | PG | NOT SHOWN |
| dig.finds.inspectorToggle | Inspector toggle | Finds header | PG | NOT SHOWN |
| dig.finds.errorBanner.reveal / .restore / .keep | Storage error banner | Finds header | PG | NOT SHOWN |
| dig.finds.dueStrip | "N finds due to revisit" | Finds header | PG | NOT SHOWN |
| dig.finds.chip.* | Filter chips (To relisten, Due, Kept, Wanted, Owned, Liked, Passed, All) | Finds header | PG | NOT SHOWN |
| dig.finds.source / .use / .crate | Source, Use, Crate menus | Finds header | PG | NOT SHOWN |
| dig.finds.sort | Sort picker | Finds header | PG | NOT SHOWN |
| dig.finds.list.select / .play / .delete | Multi-select, double-click/Return plays, Delete key | Finds list | PG | NOT SHOWN |
| dig.finds.row.timestamp | Row timestamp button | Find row | PG | NOT SHOWN |
| dig.finds.ctx.play / .edit / .kept / .relisten / .pass / .want / .owned / .crate / .exportJSON / .exportCSV / .delete | Finds context menu (bulk; Undo added B7) | Right-click finds | CTX | NOT SHOWN |
| dig.inspector.title / .artist / .version | Title, Artist, Version fields | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.like / .want | "I like it", "I want to buy it" chips (local only; Want semantics Q12) | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.verdict / .acquisition / .markOwned | Verdict, Acquisition, Mark owned | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.why | "Why I like it" | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.uses | Uses chips | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.tags / .rating / .bpm / .key | Tags, stars, BPM, Key | Inspector | PG inspector | NOT SHOWN |
| dig.revisit.tomorrow / .nextWeek / .inDays / .beforeGig / .date / .clear | Revisit controls | Inspector, quick edit | PG inspector | NOT SHOWN |
| dig.inspector.heard.play / .open | Where heard list | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.purchase.* | Purchase section (formats, max price, condition, stores, note, saved offers) | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.links.* | Links (Play, Bandcamp, YouTube, Discogs, Where to buy) | Inspector | PG inspector | NOT SHOWN |
| dig.inspector.digger | Suggested by DIGGER section | Inspector | PG inspector | NOT SHOWN |
| dig.crateMembership.toggle / .newField / .add | Crate membership | Inspector, quick edit | PG inspector | NOT SHOWN |
| dig.inspector.delete | Delete find… | Inspector | PG inspector | NOT SHOWN |
| dig.quickEdit.* | Quick edit sheet (Version, Why, chips, Uses, Revisit, Crates, Done, Esc) | Sheet | Same | NOT SHOWN |
| dig.crates.new / .card / .archived | Crates grid | Crates page | PG | NOT SHOWN |
| dig.crate.back / .name / .purpose / .gigDate / .budget / .meter | Crate detail header | Crate detail | PG | NOT SHOWN |
| dig.crate.actions.exportJSON / .exportCSV / .copyText / .archive / .delete | Crate actions menu | Crate detail | PG | NOT SHOWN |
| dig.crate.entry.drag / .role / .price / .play / .remove | Crate entry row | Crate detail | PG | NOT SHOWN |
| dig.crate.suggestion.accept / .dismiss | DIGGER suggestions (no producer until C3) | Crate detail | PG | NOT SHOWN |
| vinyl.finder.artist / .title / .search / .done | Vinyl finder header | Sheet | Same | NOT SHOWN |
| vinyl.finder.connect.settings / .searchDiscogs | Discogs connect prompt | Sheet | Same | NOT SHOWN |
| vinyl.finder.pressing.buy / .ctx.release / .ctx.forSale / .ctx.watchLabel | Pressing row (Watch label feedback, B7) | Sheet | Same | NOT SHOWN |
| vinyl.finder.shop.search / .offer | Record shops | Sheet | Same | NOT SHOWN |
| vinyl.finder.digital.* / .attribution | Digital buttons, Discogs attribution | Sheet | Same | NOT SHOWN |
| vinyl.watch.checkNow / .autoCheck | Check now, auto check | Watch list | PG | NOT SHOWN |
| vinyl.watch.connect | Connect Discogs prompt | Watch list | PG | NOT SHOWN |
| vinyl.watch.add.kind / .search / .watch | Add section | Watch list | PG | NOT SHOWN |
| vinyl.watch.chip.remove | Stop watching × (Undo, B7) | Watch list | PG | NOT SHOWN |
| vinyl.watch.feed.filter / .markSeen / .whereToBuy / .openDiscogs | Feed | Watch list | PG | NOT SHOWN |
| dig.recs.bandcampAlbum.* / .bandcampBand.* | Bandcamp recommendations (see bc.album.recs) | Album, band pages | PG | NOT SHOWN |
| dig.recs.youtubeChannels | YouTube similar / featured channels | Channel page | PG | NOT SHOWN |
| digger.panel.newChat / .close / .status | Panel header | DP | DP | shown (panel, engine label) |
| digger.panel.field / .send / .stop | Composer (Return, ⌘Return, Stop) | DP bottom | DP | shown ("Ask DIGGER") |
| digger.grok.open / .copyContext / .copyInstructions | Grok handoff buttons | DP (Grok engine) | DP | NOT SHOWN |
| digger.card.release.* / .song.play / .song.queue / .vinyl.open | Tool cards | DP transcript | DP | shown (cards: Follow, Not now, Version check) |
| digger.confirm.wishlist | Wishlist confirmation alert | Modal | Same (policy from C4) | NOT SHOWN |
| digger.pageContext | Page context tracking | Invisible | Same | n/a |
| digger.engine.grok / .claude / .ollama / .codex | Engines (Codex from C3) | Settings | SET:DIGGER / SET:AI | shown (Claude Code label) |
| digger.tools.* | 16 DIGGER tools (+ digging tools C3, scene/version tools) | Toolbox | EXT / DP | NOT SHOWN |
| digger.applescript.diggerTool / .named.* / .likeTrack | `digger tool`, named commands, `like track` | sdef | EXT | NOT SHOWN |
| digger.kasetctl.* | kasetctl verbs and options, exit codes 0-5 | CLI | EXT (+ `diggerctl`) | NOT SHOWN |
| digger.agentApi | Digging memory agent API (used from C3) | Model layer | Same | n/a |
| digger.policy.* (branch) | AI Digger policy, autonomy, pause, quotas, veto, audit (C4) | branch `ai-digger-wp1` | SET:DIGGER (new section) | NOT SHOWN |
| digger.codex.* (branch) | Codex engine settings, data chores toggle (C3) | branch `digger-tools-digging` | SET:DIGGER | NOT SHOWN |

### 3.7 Count

- Inventory: **about 475 entries** across the five audits (YouTube Music about 125, YouTube about 83, Bandcamp about 89, Digging/Vinyl/DIGGER about 95, App shell about 83). Many entries appear in two audits (for example the menus, the Digging menus and the Settings tabs); after merging duplicates they make the **409 checklist rows** above (shell 46, settings 29, YouTube Music 101, YouTube 73, Bandcamp 93, Digging/Vinyl/DIGGER 67).
- Each row expands to one registry entry per listed control: about 650 registry entries.
- Board status: **80 rows shown** on an approved board, **11 partly shown** (some of the row's controls), **313 NOT SHOWN**, 5 invisible behaviours (n/a). So about 80 % of today's controls are not on any board yet: D2 must place each of them and show them in the review screenshots.
- New controls the boards add: Want in every player bar, in immersive and in the widget; Sign in to sync; Settings Appearance, Updates, Account & sync; Next nights, Scenes, Versions rows; a Bandcamp "Home" row (open question); double-click artwork to immersive; the player-bar overflow menu.

---
## 4. Test matrix and release gate

### 4.1 Proof tiers (from the test strategy)

| Tier | Proves | Runs |
|---|---|---|
| U | Unit, Swift Testing, stubbed network (`MockURLProtocol`) | CI every push |
| S | Static lint: registry complete, shortcuts unique, strings localized, feed URLs, no "Siri / Apple Intelligence", ADR numbers unique, icon sizes | CI every push |
| X | XCUITest on the UI-test bundle, mock clients, call log and `get ui state` asserts | CI (macos-26, macos-15) and nightly |
| K | Scripted entry points: osascript, kasetctl, `open kaset://` / `digger://`, widget notifications, media keys, `shortcuts run` | Nightly on the test machine |
| C | `cu` click-through on the installed, signed build, PNG per step + transcript | Nightly and every release candidate |
| L | Live on dedicated test accounts, do/verify/undo with sentinels | Opt-in nightly (`KASET_LIVE=1`) and every RC |
| M | Manual with a dated sign-off and a waiver expiry | RC only |

Rule: **only `asserts: effect` proofs count** for P0 and P1 rows.

### 4.2 Matrix by area: required tiers per control group

P0 = can lose user data or money, or the user reported it broken. P1 = a primary control. P2 = secondary. P3 = cosmetic or debug.

| Area / group | Priority | U | S | X | K | C | L | M | Notes |
|---|---|---|---|---|---|---|---|---|---|
| Hearts and wishlist on every surface (3.3-3.6 `*.like`, `bc.album.wishlist`, widget, Dock, AppleScript, kasetctl) | P0 | ✔ | | ✔ | ✔ | ✔ | ✔ (YTM, YouTube, Bandcamp, Discogs) | | B1, B4, C1 |
| Transport, seek, volume on 3 sources × player bar, immersive, mini, menus, media keys, widget, scripts | P0 | ✔ | | ✔ | ✔ | ✔ | stream smoke | | B2 |
| Data migration on rename and bundle-id move | P0 | ✔ | | | | ✔ | | | D1, E2 |
| Updates (feed, signature, N → N+1) | P0 | ✔ | ✔ | ✔ (mock appcast) | | ✔ | ✔ (real release) | | E1-E3 |
| Digging memory (capture, Finds, inspector, crates, export/import, Undo) | P0 | ✔ | | ✔ | ✔ (`get digging state`) | | | | B7, C3 |
| Sync payload privacy (no cookie, no token) | P0 | ✔ | | | | | ✔ | | G1 |
| Sidebars (3 sources, Digging section identical) | P1 | ✔ | ✔ | ✔ | | ✔ | | | C2, D2 |
| Menus and shortcuts (every item, every source) | P1 | | ✔ | ✔ | | | | | T7, B8 |
| Context menus (every type, every source, Bandcamp cover vs title) | P1 | | | ✔ | | | | | T7, B7, D5 |
| YouTube watch page (comments, subscribe, chapters, Ask) | P1 | ✔ | | ✔ (stub surface) | | ✔ (real video) | ✔ (sentinel comment) | | T7 |
| YouTube video window (controls on video, double-click, autonav, pop-out) | P1 | ✔ | | | | ✔ | network | | live DOM |
| Bandcamp pages (Discover, album, band, fan, library, For you, Influence, Community, downloads) | P1 | ✔ | | ✔ (fixtures) | | ✔ | ✔ (follow, download $0) | | T4 |
| Vinyl finder and watch list | P1 | ✔ | | ✔ | | | ✔ (Discogs, read-only + sentinel watch) | | C1 |
| DIGGER panel, tools, engines, policy | P1 | ✔ | | ✔ (echo engine) | ✔ (every tool, exit codes) | | engines per machine | Grok, Claude, Ollama, Codex | C3, C4, H4 |
| AI features (⌘K, Explain lyrics, Refine) | P1 | ✔ | ✔ (no Apple copy) | ✔ (mock provider) | | | | real provider | B5, F1 |
| Appearance (presets, sliders, backgrounds, Reduce Motion/Transparency) | P1 | ✔ | | ✔ | | ✔ (screenshots vs boards) | | visual sign-off | D3 |
| Waveform lane | P1 | ✔ | | ✔ | | ✔ | | | D4 |
| Immersive (3 sources) | P1 | ✔ | | ✔ | | ✔ | | | C5 |
| Settings tabs (General, Music, YouTube, Equalizer, Scrobbling, AI, Digging, DIGGER, Extensions) | P2 | ✔ | | ✔ | | | Last.fm | EQ permission prompt | |
| External entry points (sdef, kasetctl, URL, App Intents, Spotlight, browser extension) | P2 | ✔ | ✔ | | ✔ | ✔ (extension click) | | | T8 |
| Notifications, What's New, swipe back, pull to refresh | P2-P3 | ✔ | | ✔ | | ✔ | | swipe physics | |
| Branch-only rows (none left after C) | — | | ✔ | | | | | | registry `branch-only` |

The generated matrix (`Scripts/verify/registry-report.py`) has one line per registry entry: id, priority, required tiers, result per tier, last run, status (`required`, `known-gap`, `branch-only`, `deprecated`), waiver.

### 4.3 Per-phase gate

| Phase | Extra gate before the phase counts as done |
|---|---|
| 0, A | Reflog clean (only the lead writes), `ADRNumberingTests`, `InfoPlistFeedTests` green, worktrees pruned with logs |
| T | CI green twice on both OSes; registry complete; baseline report `baseline-59de58f` published to the user (artifact page opened in Dia) |
| B | All B registry rows green in U+X+K; B1 and B2 green in C and L on the installed build |
| C | Each merge passes the full gate on its own before the next starts; no `branch-only` rows left |
| D | Registry diff: zero ids lost; screenshots of every surface in Glass and Solid compared with the boards; French UI run green; macOS 15 legacy run green |
| E | Real N → N+1 update on both Macs |
| F | No row requires `apple-intelligence` any more |
| G | Two-machine convergence test; privacy payload test |

### 4.4 Release gate (every release, including 1.0)

A build ships only when every line holds:

1. CI green on macos-26 and macos-15 for unit and UI jobs, from this commit. No reruns-until-green.
2. `ControlRegistryTests` green: complete, no orphan ids or shortcuts, refs resolve, shortcut uniqueness, localization lint, no expired waiver, no lost id without `renamedFrom`.
3. Every `required` P0 and P1 entry has a passing effect proof from this commit.
4. UI suite passes once with `-AppleLanguages (fr)` and once with the legacy macOS 15 UI.
5. K pass green against the UI-test bundle (AppleScript, kasetctl and `diggerctl` with exit codes, URL schemes, widget, media keys, Shortcuts).
6. L pass green on test accounts within 24 h on the release candidate, sentinel sweep finds zero leftovers.
7. C pass on the installed, signed RC: Dock menu, AirPlay and Share pickers, a real YouTube video (controls on video, double-click full view, pop-out, autonav), a Bandcamp stream with its waveform, widget click, Check for Updates showing the fork appcast, DIGGER helper install. Transcript and PNGs attached to the GitHub release.
8. M items signed with a date: trackpad swipe, AI provider outputs, Grok Bot, Claude, Ollama and Codex engines, Equalizer permission prompt.
9. `known-gap` list reviewed: nothing new compared with the previous release. Known gaps today: Bandcamp menu routing (until B2/B8), YouTube channel loadMore (until B7), DIGGER memory toggles and crate suggestions (until C3), URL-scheme playlist/album/artist stubs, nested Bandcamp menus (until B7), Now Playing notifications for YouTube and Bandcamp.
10. Every string in 17 locales; SwiftLint and SwiftFormat clean; ADRs for every decision in the release; `docs/agentik-fork.md` and release notes updated.
11. Same build installed on the MacBook and on the second Mac after release.
12. The user has given the OK for this release (first public release explicitly; later ones per Q4 answer).

---
## 5. Appendix: every coverage gap and where it went

### 5.1 Audit 1 (user prompts in session previous main session): missing requests

| # | Gap | Went to |
|---|---|---|
| 1-1 | Download tracks to test before buying (Downie-like, any album, track, followed artist or fan, best MP3) | **H6** (decision first, Q5): no downloader for unpurchased audio; legal alternatives listed |
| 1-2 | AI mastering of the downloaded MP3s ("connect your AI agent") | **H6** + **H2** ("Master this file" on owned files), Q16 |
| 1-3 | Heart next to hover Play on every cover, not only Bandcamp | **B4** |
| 1-4 | Community purchases icon too fat; consistent icons | **D5** (and D2 Lucide everywhere) |
| 1-5 | Track record shops' new arrivals as a digging source | **H3**, Q18 |
| 1-6 | DIGGER in Grok Bot connects to the app, two-way | **H4**, P0-6 |
| 1-7 | Digging section in all three sidebars with Finds, Crates, Next nights, Scenes, Influence, Watch list | **C2** |
| 1-8 | AI (local Qwen, Claude Code, OpenAI) may process Influence and all data ("open source project, we do what we want") | **C4** step 4 and ADR-0059/0061 update; question narrowed to write autonomy only (Q6) |
| 1-9 | Like heart adds to the Discogs wantlist (user confirmed at 15:59) | **C1**; question closed (P0-2) |
| 1-10 | Kaset Studio: Python ML + official Swift MCP SDK; MCP clients Claude Code, Codex/OpenAI, DIGGER; connectable from Claude Code or ChatGPT | **H2** |
| 1-11 | Rename "New from who you follow" to a short name; the row was later removed | **H7**, Q9 |

### 5.2 Audit 1: wrongly marked done

| # | Claimed done | Reclassified as | Went to |
|---|---|---|---|
| 1-W1 | Quick play + purchase downloads (0a4bdbe) as the download request | Partly done: purchases only | H6 |
| 1-W2 | Follow feed renamed (9846399) | Unconfirmed: row no longer exists | H7, Q9 |
| 1-W3 | "Discord read as Discogs without confirming" | Wrong: user confirmed | C1, question closed |
| 1-W4 | Open question on Bandcamp terms and AI use | Wrong: user answered; main still enforces no-AI | C4, ADR updates |

### 5.3 Audit 2 (takeover requests): missing items

| # | Gap | Went to |
|---|---|---|
| 2-1 | One session drives Kaset; verify others finished; relay questions; close terminal-multiplexer sessions; single-writer rule | **P0-1, P0-2, P0-3, P0-4**, A6 |
| 2-2 | Backlog git snapshot stale | **Section 0** of this plan (re-checked; immersive now merged, version-check and scenes committed, WP1 fixes committed) |
| 2-3 | Build the approved redesign itself (tokens, presets, no side accent bars); honest answer on "were icons and redesign built?" | **D2** (+ principle 4; honest answer in D2 "From") |
| 2-4 | Appearance at Agentik-Hub quality (appearance.ts, AppearanceTab.tsx), main pane glass slider | **D3** |
| 2-5 | Redesign must not delete any feature or button: baseline inventory, old→new map, regression check | **Section 3**, **T5**, **T6**, principle 3, DoD line 8, gate line 2 |
| 2-6 | Extremely complete plan testing every button; per-button matrix; early baseline; done tied to matrix rows | **T5-T9**, **section 4**, DoD line 4 |
| 2-7 | "The player does not work" has no item | **B2** |
| 2-8 | Every heart, not only Bandcamp: YTM/YouTube hearts, digging memory, Undo toast, heart menu (Discogs) | **B1** (B1e), **C1** |
| 2-9 | Is the app up to date, does it auto-update (Debug build, feed URL) | **A1** (answer recorded), **E1-E3** |
| 2-10 | Weekly upstream-sync LaunchAgent vs Sparkle auto-install | **A6** (freeze), **E4** (pipeline) |
| 2-11 | Keep official Kaset updates through the rename | **D1** (thin rename layer, merge dry run), **E4** |
| 2-12 | Release build and signing risks (Keychain hang, .debug bundle id, file cookies, appcast hosting, repo rename) | **E2**, Q3, Q4 |
| 2-13 | Sync design proposal artifact + feasibility of web and mobile; iPad missing; open in Dia, account owner | **G0** (iPad included), G3 |
| 2-14 | Logo exploration for Mac, iPad, iPhone; "a person who researches"; all 7 candidates in a visual page in Dia | **D0** |
| 2-15 | Keep the SoundCloud-like waveform in every bar; fallback where real peaks are impossible; fit without dropping controls | **D4**, Q8 |
| 2-16 | Re-read every prompt (turns 33-62, x-bf prompts, the second Mac's kaset session) | **P0-5** |
| 2-17 | Talk to Grok Bot and DIGGER; record answers; WP2..WP11 missing from disk | **P0-6, P0-7** |
| 2-18 | Menu and button polish: align menus, cleaner buttons, consistent icon sizes, fat Community icon | **D5** |
| 2-19 | Immersive extras (blurred backdrop, track info, ⌘⇧F, double-click artwork, recommendations, shared background renderer) | **C5**, D3 |
| 2-20 | Card ♥ on YouTube and YTM covers has no owner | **B4** |
| 2-21 | No Siri / no Apple Intelligence fully applied (AppShortcuts phrases, Siri settings link, Grok Bot in provider list), not gated on C2 | **B5** (now), **F1** (provider list incl. Grok Bot) |
| 2-22 | Every string in 17 locales | **DoD line 5**, **B6**, D1, gate line 10 |
| 2-23 | Keep the MIT notice and credit Kaset in About | **D1** |
| 2-24 | AI Digger WP0 decisions conflicting with binding ones (default engine, 4×/day watch, French reports, quotas, free tracklists, S1-S6) and WP1's 8 WP2 pickups | **C4** steps 2-3, Q22 |
| 2-25 | Wave-2 critic gaps (track connections, people graph, evidence model, digging trail, APIExplorer probes) | **H5** |
| 2-26 | Wave-2 critic user decisions never asked (monetisation, memory details, For you defaults, Influence cap, pin storage, DIGGER private notes, shortcuts) | **Q14** (a-g), B3 (Influence cap), B8 (shortcuts) |
| 2-27 | Kaset Studio full scope (corrections, seeded variations, comparative listening, parity, Max for Live, 15 acceptance tests, proof matrix, journal, rename) | **H2** |
| 2-28 | Two-host rule: MacBook and Studio identical build | **E3**, gate line 11, Q20 |
| 2-29 | Done only when on main, pushed, installed and clicked through | **Section 1.2** (DoD) |

### 5.4 Audit 2: wrongly marked done

| # | Claimed done | Reclassified as | Went to |
|---|---|---|---|
| 2-W1 | Bandcamp wishlist (8e1dc32, 2ee166e, a4509f2, 25e9c39) | Broken per user; `setWishlisted` untested | B1 |
| 2-W2 | Heart in every player bar (7c0200b, 8cc203a) | Not clicked through; user says broken | B1, B2 |
| 2-W3 | Card heart + throttling fix (07ba4d9) | Same broken path; 429 fix unverified live | B1, B3 |
| 2-W4 | Follow feed page (6b8104f, 03308f3, 9846399) | Page removed by wave 2a | H7 |
| 2-W5 | Channel Play all + widget (ffd5bbf) | Widget buttons need a certificate | E2 |
| 2-W6 | Prev/next (1790a39) | No tests, not clicked | B2 |
| 2-W7 | Copy link in all bars (6442a7b) | Never clicked in a test; Bandcamp path untested | T7, B2 |
| 2-W8 | Vinyl finder + watch list (dae00d1, bd1eefa, 16a3264) | Never run live; fake fixture | A4, C1 (L tier with test token), Q17 |
| 2-W9 | DIGGER v1 Grok handoff (12eddde, 6d1df16) | One-way, Automation untested | H4 |
| 2-W10 | Weekly upstream sync (ee8aa35) | Can push untested work; conflicts with Sparkle and rename | A6, E4 |
| 2-W11 | Influence (e4b0a1e, 4687323) | First scan got the IP rate-limited; fix unverified | B3 |
| 2-W12 | Quick play + purchase downloads (0a4bdbe) | Not clicked through | T6, T7 |
| 2-W13 | A1 "push 07ba4d9" still open | Done (origin/main now 59de58f) | Section 0 |
| 2-W14 | C3 "commit WP1 fixes, write WP1 report" | Done (50a2968, b711673); veto fix to re-check | C4 step 1 |

### 5.5 Inventory risks folded into items

Bandcamp menus and shortcuts ignore Bandcamp → B2, B8 · nested Bandcamp context menus → B7 · YouTube channel `loadMore` unwired → B7 · DIGGER memory toggles and crate suggestions inert → C3 · unlocalized ternary titles and NSMenus → B6 · Toggle Sidebar removed → D5 · ⌘K and ⇧⌘V duplicates → T5 (`duplicateOK`) · mini player and menu shuffle binary → B2 · Dock ignores video routing → B2 · widget, Shortcuts phrases, UpdaterService, browser-extension JS, Safari handler, kasetctl send path untested → T7, T8, A2 · upstream feed, About link, What's New source → A1, E1 · native-messaging id hard-coded → D1 · Bandcamp sidebar rows without accessibility ids → T5 · YouTube volume slider id `nil` → T5 · Watch label result discarded, New crate… not creating a crate, Find bulk changes without Undo, Watch chip and Bandcamp Sign Out without confirmation → B7 · `YouTubeChannelQueueBuilder`, `endChannelQueue`, `KasetWidgetBridge`, `DigFindQuery`, `DiggingPlayback`, `VinylFinderModel`, `VinylWatchService`, `DiscogsTokenStore`, `VinylShopClient`, `DiscogsRateLimiter`, `DiggerPanelModel`, Ollama/Grok engines, `DiggerHelperService`, `DiggerConfirmation`, `DiggerScriptCommands`, `ClaudeRunner`/`HelperEnvironment`, `YouTubeSimilarChannelsLoader` untested → T7 backlog of unit tests (each named in the test strategy §3), tracked as registry proofs · URL-scheme playlist/album/artist stubs → registry `known-gap` (fix optional, Q21) · Smart Shuffle number fields unvalidated → D3/D5 polish · Influence uses its own Undo banners instead of the shared toast host → B7.

---
## 6. Open questions for the user (highest impact first)

Closed without asking again (already answered): "Discord" meant the **Discogs wantlist** (15:59 answer); AI **may read and process** Bandcamp and all app data with local Qwen, Claude Code or OpenAI (15:59 answer); the **Digging section goes in every sidebar** (15:59 + 16:06); Studio deps = **Python ML worker + official Swift MCP SDK**, clients Claude Code, Codex/OpenAI, DIGGER (20:11).

1. **One writer.** May I stop the other Kaset sessions and workflows (listed in P0-1) and be the only session that commits, pushes and installs? A session merged and pushed the immersive player (`584d896`, no tests) and reinstalled the app at 23:19-23:27 tonight: was that you, and should it stay on main (plan: keep it and add tests in A2) or be reverted?
2. **Logo and default look.** Which icon (crate pull, spade stylus, glass D, the "digger character" person, groove radar, sound strata), and is the default mode Glass or Solid? D0 shows them all as pictures first. Blocks D1.
3. **Names.** New bundle id (proposal `com.agentik.digger`), and rename the GitHub repo to `agentik-os/digger` (old URL redirects) or keep `agentik-os/kaset`?
4. **Signing and releases.** Do you have, or want, an Apple Developer account (Developer ID, notarisation)? Without it the release uses a free development certificate and Gatekeeper asks once per install. Also: OK to publish the first public release when the gate is green, and may later releases go out automatically after the gate, or do you approve each one?
5. **Try before buying.** I will not build downloads of releases you have not bought from Bandcamp or YouTube (their terms and the artists' rights; an earlier session declined it too). Which of these do you want instead: in-app offline listening cache (no export), one-click buy-and-download, free / name-your-price downloads the artist offers, a "test crate" for set prep, "Master this file" for files you own?
6. **AI write autonomy.** Reading and processing data is settled. May DIGGER **follow, like and wishlist on its own** (with quotas, Undo and an audit log), which reverses ADR-0057's "wishlist always confirmed, no follow tool"? Or keep a confirmation for those writes?
7. **No Siri, scope.** Remove the Siri phrases and the Apple Intelligence link (yes, per your decision). Should the **Shortcuts-app actions** (Play, Pause, Next, Like… usable without Siri) stay? Plan: keep them.
8. **Waveform on YouTube and YouTube Music.** Real peaks need the audio, which the app cannot read without extracting it (ruled out). Choose: a neutral bar with chapter and mix markers, clearly not a waveform, or the old progress lane on those sources?
9. **"Follows feed" row.** The rename landed as a heading inside Influence and the row disappeared. Bring back a short "Follows feed" sidebar row (opens Influence at the timeline)?
10. **Test accounts and test machine.** Can we create dedicated test accounts (YouTube Music / YouTube Google account, Bandcamp, Discogs, Last.fm) and a separate macOS user on the second Mac for nightly UI and live tests? Without them, live checks of writes (wishlist, follow, comments) can only run on your real accounts, which I will not do unattended.
11. **Bandcamp "Home".** The Main board shows Home first in Listen. What should Bandcamp Home show: Influence highlights + For you top picks + Next nights, or should Bandcamp keep no Home?
12. **"Want" semantics.** The boards put Want next to Like everywhere. Proposal: Want = Discogs wantlist when a token is set, plus the local "want to buy" flag; on Bandcamp, Like already fills the wishlist. OK?
13. **Clerk + Cloudflare.** Which Cloudflare account and Clerk instance (the Agentik OS ones?), free tier only, and a domain such as `digger.agentik-os.com`?
14. **Wave-2 decisions never asked:** (a) monetisation and permissions for Discogs prices, Resident Advisor, Skiddle; (b) digging memory: track-use list, currencies, macOS notifications vs in-app reminders for revisits; (c) For you defaults (Vinyl only, hide heard, cached first page); (d) Influence cap after the 429 incident (proposal: 100 most recent follows first, then progressive); (e) pins stored as Finds or as a separate pin list; (f) may DIGGER read your private "why" notes (off today); (g) shortcuts: ⌘D Save to Finds, ⇧⌘L, ⇧⌘R, ⌘S for Shuffle (it overrides Save), and a key for each source.
15. **Event sources.** Bandsintown, Skiddle, Shotgun, Dice, RA (off by default): which, which cities, how far ahead (proposal 60 days)?
16. **Mastering project.** Where is the earlier Claude Code mastering project (path or repo)?
17. **Discogs token.** Can you enter a Discogs personal token in Settings → Digging (or a test account's) so the Vinyl finder and watch list are checked live?
18. **Record-shop arrivals.** Which shops matter most (Juno, Deejay.de, HHV, Decks, Hard Wax, Phonica, Rush Hour, Clone), and is polite scraping acceptable where a shop has no feed?
19. **Missing texts.** The full "AI Digger dans Kaset – audit et plan" (WP0..WP11) and the ChatGPT digging conversation: can you paste them again if DIGGER does not have them?
20. **Second Mac install timing.** Install the current build on the second Mac now, or wait for release 1.0 and let it update itself from then on?
21. **URL scheme.** `kaset://playlist|album|artist` are parsed but ignored. Implement them (with `digger://`) or leave them as known gaps?
22. **Default AI engine.** wave2-decisions says Grok Bot DIGGER; WP0 says Ollama `qwen3.8:27b`. Which is the default for DIGGER and for the app's AI features?
23. **iPad and iPhone order.** After sync: iPhone first, iPad first, or one universal app?
