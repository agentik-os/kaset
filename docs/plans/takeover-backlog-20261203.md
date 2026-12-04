> Authorship: Merged backlog written by the takeover Claude Code session on 2026-12-03. History: `digger-master-plan.md` replaces its section 3. Copied from the untracked `.build/` folder into git on 2026-12-04 (plan item A5). Local paths are shortened to `~`, personal addresses and account ids are removed; otherwise the text is unchanged, so file references such as `.build/...` point at the old location. ADR numbers follow `docs/adr/README.md` (fork registry), which supersedes any number written here.

# Kaset → Digger: merged backlog (takeover, 2026-12-03)

Repo: `~/Projects/kaset-upstream-ref` (fork `agentik-os/kaset`, upstream `sozercan/kaset`).
Sources merged: 4 session audits (main session previous main session turns 0-32, AI Digger session fb3ae634, wave-2 decision/spec files, peer session x-bf via files), the outside check (Grok Bot / DIGGER, Cursor, Codex), and today's new user requests.

## 0. Git spot-check (read-only, done by the lead)

| Claim | Verified |
|---|---|
| main = `07ba4d9`, 1 commit ahead of `origin/main` (`6442a7b`) | Yes. `07ba4d9` (card heart + gentler Influence scan) is **not pushed**. |
| 20 "done-on-main" commits (ffd5bbf, ee8aa35, 49363b8, 1790a39, 8e1dc32, dae00d1, bd1eefa, 12eddde, 6d1df16, 2ee166e, 84bbab3, 7c0200b, e4b0a1e, eaae6aa, 9846399, 6442a7b, 07ba4d9, 0849ddf, 0a4bdbe, 16a3264) | All are ancestors of main. |
| `immersive-player` 77a6331 unmerged | Yes, 1 commit ahead. Its stat shows **0 test files**. Includes `Scripts/agentik-release.sh` (117 lines). |
| `digger-tools-digging` 5afaacb unmerged | Yes, 1 ahead. |
| `ai-digger-wp0` / `ai-digger-wp1` | 3 / 10 commits ahead of main, both unmerged. wp1 worktree has uncommitted edits (AuditLog, VetoList, their tests, ADR-0064) and untracked `WP0-prompt.md`. |
| `version-check`, `scenes-explorer` | **0 commits**: still at 6442a7b, all work uncommitted in *locked* worktrees. Calling these "in progress" is generous: nothing is saved in git. |
| Discogs wantlist on main | No code. "wantlist" only appears in Localizable string catalogs. |
| Apple Intelligence still visible | Yes, Sources still carry "Apple Intelligence" copy. The NO SIRI decision is unimplemented. |
| Fake Discogs fixture id 249504 ("Villalobos - Heike") | Still in `Tests/KasetTests/VinylFinderTests.swift` on main. |
| ADR duplicates | On main: 0041, 0042, 0043 each exist twice (fork vs upstream). 0062-0064 missing on main; 0064 claimed by **two** unmerged branches. |
| Waveform / Appearance settings / Digger rename | Nothing on main (no waveform view, no appearance-settings code). Tags stop at upstream `v0.9.0`; no fork release exists. |
| Bandcamp wishlist add | Code path: `BandcampAccount.toggleWishlist` → `BandcampClient.setWishlisted` → `postAction("collect_item_cb")`. **No test covers `setWishlisted`/`postAction`.** See item B1. |

## 1. Where the work drifted from the user's words (challenges)

1. **"Everything you said was done, I still don't see it"** (12-03 13:00). Claims of "done" were made from merges and test counts, not from the installed app. Test counts differ between reports (3,944 / 4,107 / 4,279 / 4,109), so different suites were run. Rule from now on: a feature is done only when it is on main, pushed, installed, and clicked through.
2. **Auto-update was reversed silently.** 49363b8 turned Sparkle off so the official build never replaces the fork; 77a6331 turns it back on with a fork appcast and EdDSA key. No release was ever published, so "auto-update" is not working for anyone. Today the user wants a *visible* Check for Updates button, a Settings Updates page and a first GitHub release: that is the real scope.
3. **Immersive player** was asked for Bandcamp **and YouTube** (cover or video only, controls on mouse move, Up Next panel). Only Bandcamp got the new view; YouTube/YTM reuse old full-screen views. The promised player-bar expand button is missing.
4. **Icons**: user asked for "nicer, consistent icons" across the app. Only sidebars and the source toggle use Lucide; player bars and cards still use SF Symbols. Bundled into the same unreviewed, untested commit as the auto-update and immersive player.
5. **Card heart**: requested next to play on covers; Bandcamp only. YouTube/YTM covers have no heart.
6. **"Discord" read as Discogs** without the user confirming. The Discogs wantlist is still uncommitted.
7. **Events (RA, Shotgun, others), festivals with navigable lineups**: asked at 15:06, still zero commits. "AI proposes" was implemented as a deterministic engine.
8. **NO SIRI / NO APPLE INTELLIGENCE** was a firm decision; nothing was done.
9. **Two parallel agent lines** (AI Digger WP0/WP1 driven by Grok DIGGER, and `digger-tools-digging` from the Claude workflow) build overlapping like/follow/wishlist tools, both claim ADR-0064, and AI Digger's full autonomy (auto-follow, auto-wishlist) reverses ADR-0057's "no follow tool, wishlist always confirmed". This needs one owner and one design.
10. **Tests skipped**: 1790a39 (prev/next), 84bbab3 (Bandcamp pass), 77a6331 (immersive + updater + icons) have no tests; WP0 skipped lint until DIGGER installed SwiftLint/SwiftFormat; the end-to-end `cu` test stopped half way, and an unexplained Kaset quit plus 4,700-request Bandcamp 429 throttling were never diagnosed live.
11. **Data honesty**: the "never invent IDs" rule is broken by the Rick Astley id in a test fixture. The new AI Digger veto fix also matches artist names against track titles (false positives).
12. **Plans outside git**: Kaset Studio plan lives only in untracked `.build/`; the AI Digger spec author is unknown (pasted by hand, "Altreality" author).
13. **Grok link is one-way**: Kaset can only pre-fill a Grok Bot draft; the Grok Bot → kasetctl Automation permission was never tested live (Grok Bot has no `NSAppleEventsUsageDescription`).

## 2. Done on main (verified in git)

Channel Play all + widget (ffd5bbf) · channel links for collab videos + weekly upstream sync (ee8aa35) · prev/next buttons (1790a39) · Bandcamp source, sign-in, purchases, wishlist, following, icon-only switcher (8e1dc32, 2ee166e, a4509f2, 25e9c39) · Bandcamp polish: glass bar, square covers, bar on every page, skeletons, infinite Discover (e0b415d, edcfee3, 47e6853, 7789c94, 84bbab3) · Vinyl finder (dae00d1) + watch list (bd1eefa, 16a3264) · Recommendations by label/artist (0849ddf) · DIGGER agent v1: kasetctl, Claude helper, Ollama, Grok handoff (12eddde, 6d1df16) · Follow feed + tags + rosters (6b8104f, 03308f3, renamed in 9846399) · Community purchases/wishlist (9846399) · Influence (e4b0a1e, 4687323) · Digging memory: Finds, Crates, heart in every player bar (7c0200b, 8cc203a) · For you v2 (eaae6aa, 593252a, c083a29) · Quick play + purchase downloads (0a4bdbe) · Copy link in all bars (6442a7b) · Bandcamp card heart + throttling fix (07ba4d9, **unpushed**).

Caveats still open on these: widget buttons need a signing certificate; Discogs never run against the live API (needs user token); shops mostly blocked (search-page links only); watch list only in the Bandcamp sidebar's Digging section; Copy link and Undo never clicked in a test.

## 3. Ordered backlog (dependencies first)

Size: S < half day, M ≈ 1 day, L ≈ 2-4 days, XL > 1 week.

### Phase A. Stabilise the repo (blocks everything)
- **A1 (S)** Push `07ba4d9` to origin; confirm the weekly sync LaunchAgent will not push untested work (widen its test filter).
- **A2 (S)** Commit (WIP) the uncommitted work in locked worktrees `version-check` and `scenes-explorer` so nothing is lost; unlock only after confirming the wave 2b workflow has stopped.
- **A3 (S)** ADR renumbering: pick one ADR-0064 (ai-digger vs digger-tools-digging), renumber the other; renumber fork ADRs 0041-0043 that collide with upstream; record 0062/0063 owners.
- **A4 (S)** Replace the fake Discogs fixture id 249504 with a real, verified release.
- **A5 (S)** Prune merged worktrees/branches (bandcamp-polish, bandcamp-pass, community-feed, recommendations, vinyl-crate, vinyl-watch, wave 1/2a worktrees) once A1 is done. Delete nothing unmerged.
- **A6 (S)** Move the Kaset Studio plan and AI Digger specs into git (`docs/plans/`), with authorship noted.

### Phase B. User-reported bugs
- **B1 (M) Bandcamp wishlist add bug (reported today).** Reproduce on the installed build first, then fix with a test. Suspects from reading `BandcampClient.setWishlisted`/`postAction` (unverified): (a) items from Discover/feed/cards may lack `itemID`/`itemType`/`bandID`, so the guard throws a "parse album page" error instead of loading the album page first; (b) the first POST is sent without a crumb and relies on an `invalid_crumb` reply carrying a fresh one; (c) custom-domain albums post to `bandcamp.com` root; (d) 429 throttling from the Influence scan. Add unit tests for `postAction` with a stubbed session; verify both heart paths (player bar, card) and Undo.
- **B2 (M)** Diagnose the unexplained Kaset quit seen during the `cu` test; re-check the 429 throttling fix against a full live Influence scan.

### Phase C. Merge the unmerged branches (each with tests and review)
- **C1 (L)** Split `immersive-player` 77a6331 into three reviewable commits: (1) Lucide icons, (2) immersive player, (3) updater. Add tests. Finish the scope: YouTube/YTM cover-or-video-only immersive view, mouse-move controls, Up Next panel, expand button in every player bar, Lucide everywhere (player bars, cards). Depends on A1-A3.
- **C2 (L)** Finish + merge wave 2b: version check "Which record?" + optional Discogs wantlist on the heart (confirm "Discord" = Discogs with the user), then scenes/events/festivals (fix SceneRoute `.label`, RA off by default), then `digger-tools-digging` (needs the scene_*/version_check tools after the other two land). Depends on A2, A3.
- **C3 (L)** Reconcile AI Digger (WP0/WP1) with `digger-tools-digging`: one tool layer, one policy. Commit WP1 review fixes, write WP1 report, fix the veto title-matching false positive, rebase onto main (it is behind by all of wave 2a), get an explicit user decision on full autonomy vs ADR-0057 confirmations and on Bandcamp terms. Then WP2..WP11 (DIGGER estimates 3-4 days). Depends on C2, A3.

### Phase D. Rename to Digger + Appearance (today's requests)
- **D1 (M) Rename the app to Digger** with its own icon (logo exploration running; candidate A crate pull / B spade / C glass D still open). Bundle name, display name, About, menus, kasetctl/AppleScript names, widget, Sparkle/appcast names, docs; keep the bundle id migration safe (settings, Keychain tokens, Digging memory, cookies must survive). Do this **before** the first public release so the release ships as Digger. Depends on C1 (icons) and the logo decision.
- **D2 (L) Appearance settings**: style presets (glass / solid), pane opacity, blur; full-screen background modes (blurred cover of the current track, custom image, gradient, solid colour) with blur, dim, grain, slow drift; accent colour. Persist in settings, honour Reduce Motion / Reduce Transparency, apply to every pane and the immersive player. Keep the approved Liquid Glass look as the default (never remove approved design). Depends on C1 (immersive player shares the background renderer), D1 optional.
- **D3 (L) Real waveform player bar** drawn from the actual audio of the track. Feasibility differs per source: Bandcamp streams (mp3-128) can be downloaded and analysed (AVAssetReader → peaks, cached per track); YouTube/YTM play inside a WebView, so real audio peaks need a separate audio fetch or WebAudio analyser tap, and YouTube audio extraction was ruled out for Kaset Studio; decide per source with the user before building. Seekable, shows progress, cached on disk. Depends on C1 (player bar layout).

### Phase E. Updates and the first release
- **E1 (M) Check for Updates**: a visible button (app menu + Settings) and a Settings → Updates page (current version, channel, last check, auto-check toggle, release notes). Uses the fork's Sparkle appcast from C1.
- **E2 (M) First GitHub release** of Digger: signed (EdDSA key stored safely, never in git), notarised if a Developer ID is available, appcast published, `agentik-release.sh` checked, build number = commit count. Verify a real update from release N to N+1 on a clean Mac. Depends on D1, E1. Also resolves the Apple Development certificate question for the widget buttons.

### Phase F. Settings: AI provider instead of Apple Intelligence
- **F1 (M)** Replace the Intelligence tab with the AI provider choice shared with DIGGER (Claude Code subscription, Codex/OpenAI, local Ollama with "Install Qwen"); route ⌘K, lyrics, queue and playlist features to it; keep upstream FoundationModels files compiling but hidden. Depends on C2 (Codex engine in digger-tools-digging).

### Phase G. Account sync and other clients
- **G1 (XL) Account sync with Clerk + Cloudflare**: Clerk sign-in in the Mac app; Cloudflare Worker API with D1 (Finds, Crates, pins, settings, watch list, veto/audit), R2 (custom backgrounds, exports, waveform caches if useful), a Durable Object per user for live sync/conflict resolution. Replaces manual JSON export between MacBook and Studio. Never sync Bandcamp/YouTube cookies or Discogs tokens. Needs an ADR (data model, offline-first, migration from the JSON store). Depends on D1 (naming), A-phase stability; schema should cover D2 settings.
- **G2 (XL) Web app** (later): reads the same Clerk + Cloudflare backend; scope to be defined (Finds/Crates/For you browse, maybe playback through embeds). Depends on G1.
- **G3 (XL) iPhone app** (later): shares models via a Swift package (DiggerKit), same sync. Depends on G1.

### Phase H. Later phases already decided
- **H1 (L)** Cross-source Influence and For you (YouTube subscriptions, YTM library artists, seeded from digging memory).
- **H2 (XL)** Kaset (Digger) Studio: uv Python worker (Demucs, Basic Pitch, beat/key), `kaset-mcp` target, Ableton via AbletonMCP, Logic via export bundle + logic-pro MCP, no YouTube audio extraction. Scheduled after the Digger wave (C2/C3). Needs the mastering project location from the user.
- **H3 (M)** Full end-to-end computer-use test pass of every feature on the installed build, with the user away from the app; repeat after each phase merge.

## 4. Open questions for the user
1. Did "Discord" mean the Discogs wantlist?
2. Logo choice for Digger, and the default appearance mode.
3. AI Digger full autonomy (auto-like/follow/wishlist with quotas) vs ADR-0057 confirmations; acceptance of the Bandcamp terms risk.
4. Which ADR keeps 0064.
5. Waveform for YouTube/YTM: allowed to fetch audio for analysis, or Bandcamp-only real waveform?
6. Apple Developer ID / Development certificate for signing, notarisation and widget buttons.
7. Discogs token entry (Settings → Digging) so the Vinyl finder can be tested live.
8. Install the same build on the second Mac?
9. Mastering project location for Kaset Studio.
10. Event sources and defaults (Bandsintown, Skiddle, cities, 60 days ahead).
11. The ChatGPT digging conversation: lost with the deleted account, or can it be re-pasted?
12. Clerk + Cloudflare: which Cloudflare account and Clerk instance; is sync free-tier only?
