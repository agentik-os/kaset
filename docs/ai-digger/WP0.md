# AI Digger · WP0 — Foundation: ADR-0064, guardrail policy, evaluation bench

Status: in progress · branch `ai-digger-wp0` · worktree `~/Projects/kaset-ai-digger`
Plan: "AI Digger dans Kaset – audit et plan" (12 work packages, WP0 → WP11).

## Goal

AI Digger turns the existing DIGGER agent (ADR-0057) into an autonomous crate-digging agent that matches, then beats, the DIGGER agent Gareth uses in Grok Bot: identify a liked track or set, find its label and label-mates, import set tracklists, like / wishlist / follow what fits his taste, and report in French. WP0 lays the foundation only: the decision record, a pure guardrail policy in `DiggerKit`, and an evaluation bench with the reference scenarios. No app wiring, no network, no account writes.

## Decisions already taken by the user (2026-12-03)

- Full autonomy: AI Digger likes, wishlists and follows on its own, with Undo and a daily quota. No confirmation alert in `auto` mode; `confirm` mode keeps today's ADR-0057 behaviour.
- Background watch 4 times a day inside the app (09:00, 13:00, 17:00, 21:00 local time).
- Default engine: Ollama `qwen3.8:27b` (local). Claude and Grok stay available. The dig playbook is deterministic Swift; the model chooses and writes, it does not drive the sequence.
- Free tracklist sources only. No paid setlist.id analysis.
- Work runs in parallel with the wave-2 branches (Influence, Digging memory, For you v2) and with Gareth's own work on main.

## Core principle: the app's connected accounts are the data and action layer

Kaset is already signed in to Bandcamp (`BandcampAccount`) and to YouTube / YouTube Music (`YTMusicClient`, `YouTubeClient`). AI Digger reads and acts only through these in-app clients and sessions: likes, playlists, subscriptions, wishlist, collection, follows and fan feed.

- Never browser automation. The WebView stays for sign-in and DRM playback only (AGENTS.md).
- The agent never receives a cookie, token or credential; tools return data only.
- Source order: in-app client with the signed-in session → public API (Discogs with the keychain token, MusicBrainz at 1 request/s) → public page, read-only (free tracklists). Never a headless browser.
- Every write goes through `DiggerPolicy` (quota, blocklist, idempotency, Undo) and is logged in `DiggerActivityLog` and the digging memory.

### Agent tool → existing service

| Agent tool | Service wrapped | State |
|---|---|---|
| `now_playing`, `current_page` | `PlayerService`, `BandcampPlayerService`, `DiggerContextProvider` | exists |
| `bandcamp_search`, `bandcamp_release`, `bandcamp_artist`, `bandcamp_discover` | `BandcampClient` | exists |
| `bandcamp_similar` | `BandcampClient+Recommendations`, `BandcampRecommendationsParser` | exists |
| `find_vinyl`, `open_where_to_buy` | `DiscogsClient`, `VinylShopClient`, `VinylQueryParser` | exists |
| `music_search`, `play_music`, `queue_music`, `playback` | `YTMusicClient`, `PlayerService` | exists |
| `play_bandcamp`, `open_bandcamp` | `BandcampPlayerService`, `BandcampNavigator` | exists |
| `bandcamp_wishlist_add` (auto mode) | `BandcampAccount.isWishlisted` → `toggleWishlist`; `DiggerPolicy` replaces the `DiggerConfirmation` alert in auto mode | adapt (WP2) |
| `bandcamp_follow` | `BandcampAccount.isFollowing` → `toggleFollow(bandID:bandURL:)`; never unfollows | new (WP2) |
| `bandcamp_collection`, `bandcamp_wishlist`, `bandcamp_following` | `BandcampAccount` keys, `BandcampClient+Following` | new (WP2) |
| `bandcamp_fan_feed`, `bandcamp_new_releases` | account fan feed (ADR-0043 milestone 2), Influence `BandcampCatalog` | new (WP2/WP4) |
| `bandcamp_label_roster` | `band_details.artists`, `/artists` page (ADR-0058, 0059) | new (WP4) |
| `ytm_liked_songs`, `ytm_library` | `YTMusicClient.getLikedSongs` + `getLikedSongsContinuation`, `getLibraryContent`, `getLibraryPlaylists` | new (WP2) |
| `ytm_like` | `YTMusicClient.rateSong` via `SongLikeStatusManager` | new (WP2) |
| `ytm_subscribe_artist` | `YTMusicClient.subscribeToArtist` | new (WP2) |
| `ytm_playlist_create` | `YTMusicClient.createPlaylist` (private) | new (WP2) |
| `ytm_playlist_add` | new `YTMusicClient` method, endpoint verified with `swift run api-explorer` first; dedupes | to build (WP2) |
| `yt_like_video`, `yt_subscriptions` | `YouTubeClient.rateVideo`, `YouTubeClient` subscriptions | new (WP2) |
| `mix_tracklist` | `MixTracklistParser.parseTracklist(videoId:)` | new (WP5) |
| `memory_search/get/capture/note/suggest` | `DiggingMemoryStore+Agent` (ADR-0060) | new (WP3) |
| `listening_history` | `BandcampListeningLog` (ADR-0059) | new (WP3) |
| `discogs_label`, `discogs_credits` | `DiscogsClient.send` + `DiscogsRateLimiter` | new (WP4) |
| `vinyl_watch` | `VinylWatchService` | new (WP4) |

## Guardrails (what `AIDiggerPolicy` enforces)

- Autonomy modes: `confirm` (today's behaviour) and `auto` (no alert, Undo, quotas). Default for AI Digger: `auto`.
- Daily quotas, configurable, counted per local calendar day (time zone injectable, default `Europe/Madrid`):
  - likes (YouTube Music + YouTube): 30
  - wishlist adds (Bandcamp): 15
  - follows (Bandcamp follow + YouTube Music artist subscribe): 10
  - playlists created: 3 (tracks added to a playlist AI Digger created are capped per import, default 60)
- Idempotency: the same action on the same target is allowed once per day; a repeat is a no-op, never a second request.
- Blocklist: artists (default `David Guetta`, matched case- and diacritic-insensitively, also inside credits such as "feat." / "&" / "x" / "vs") and tags (default `big room`, `edm`, `commercial`), both configurable. A blocked subject is never suggested and never acted on; the reason is logged.
- Always forbidden, whatever the mode: purchase, delete, unlike, unfollow, remove from wishlist, remove from playlist, delete playlist, post or message, newsletter or email opt-in (always "no").
- Never invent an artist, label, release, id or link: only ids and URLs returned by a tool.
- No duplicates in any playlist.

## WP0 deliverables

1. `docs/adr/0064-ai-digger.md` (Accepted, Agentik fork): the decisions above, the connected-accounts principle, the tool → service table, the guardrails, which parts of ADR-0057 it supersedes (wishlist alert becomes mode-dependent; follow and like become allowed agent actions; still no buy/delete/unfollow/post), Bandcamp terms mitigations (shared limiter, caches, quotas, 4 watch runs a day), free tracklist sources only.
2. `Sources/DiggerKit/AIDiggerPolicy.swift` (Foundation only, `Sendable`, `Codable` config): `AIDiggerAutonomy`, `AIDiggerActionKind`, `AIDiggerQuotas` (defaults above), `AIDiggerBlocklist`, `AIDiggerActionLedger` (per-day counts + idempotency keys, injectable calendar and clock), `AIDiggerPolicy.evaluate(...) -> AIDiggerDecision` (`allow` / `deny(reason)`), and the always-forbidden kinds.
3. `Tests/DiggerKitTests/AIDiggerPolicyTests.swift` (Swift Testing): quotas hit at exactly the limit, day rollover in Europe/Madrid, idempotent repeat, blocklist matches ("David Guetta", "DAVID GUETTA", "Dávid Guetta", "Sia & David Guetta", "feat. David Guetta") and does not match unrelated names, forbidden kinds denied in both modes, `confirm` mode never auto-allows a write, config round-trips through JSON.
4. Evaluation bench: `AIDiggerEvalScenario` (Codable) in DiggerKit, fixtures `Tests/DiggerKitTests/Fixtures/AIDiggerEval/S1…S6.json`, and `AIDiggerEvalTests` that load every fixture and validate it (unique ids, every URL is https, expectations non-empty). Scenarios:
   - S1 DJ F.E.X – Amor (YouTube Music videoId `UYfcF87DMII`): release "Amor", B-side of "4 Your Soul", Diskotek Records, 2002; parent label Robotronic (no Bandcamp page); label-mates and remixers Okain, Tripmastaz, Butch; reference URLs `https://dj-fex.bandcamp.com/track/amor`, `https://tripmastaz.bandcamp.com`, `https://okain.bandcamp.com`; reference likes `UfjeNYKL95o`, `BcZdFAF_Gf0`, `PVdark59uJM`, `12FSQtoU3Bk`, `RSCGESRbWa0`, `rJ6eSQrGNic`; zero invented links.
   - S2 CAP @ Automatic 10 Year Anniversary, Fvtvr Paris (`VVgvFFSz1g8`, 1:22:30): private playlist "Tracklist – CAP @ Automatic 10 Years, Fvtvr Paris", at least 19 of 20 identified tracks, "I-F – K6" reported as not found, no duplicates.
   - S3 negative: a liked David Guetta track yields no suggestion and no action, one log line.
   - S4 re-import of S2: 0 tracks added, 0 duplicates.
   - S5 empty watch: two runs with no change → no report, no notification.
   - S6 Robotronic: no Bandcamp label page → Discogs/MusicBrainz fallback, no hand-built URL.
5. `docs/ai-digger/WP0-report.md`: files, tests run and results, review findings, what WP1 should pick up.

## Out of scope for WP0

No change under `Sources/Kaset/`, no localization change, no new dependency, no network call, no live account write, no UI test, no change to `DiggerPrompts` (DocsParityTests pins it).

## Acceptance

- `swift build` passes; `swift test --skip KasetUITests --no-parallel --filter AIDigger` passes; existing `DiggerKitTests` still pass.
- `swiftlint --strict` clean on touched files; `swiftformat` run on touched files only; `python3 Scripts/comment_lint.py --base <merge-base sha>` clean.
- ADR-0064 present and consistent with this spec.
- One or more commits on `ai-digger-wp0`; nothing pushed; no file outside this worktree touched.
