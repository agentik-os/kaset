# ADR-0064: AI Digger, an autonomous crate-digging agent on the app's connected accounts

## Status

Accepted (Agentik fork)

Partly supersedes [ADR-0057](0057-digger-agent.md); see "What changes from ADR-0057".

## Context

ADR-0057 put the DIGGER agent inside Kaset: one tool set, three engines (Grok Bot, Claude, Ollama), and a single mutating tool, `bandcamp_wishlist_add`, behind a confirmation alert. The user wants more: an agent that digs on its own the way the DIGGER agent in Grok Bot does. Given a liked track or a set, it identifies the release, finds the label and its label-mates, imports set tracklists, likes, wishlists and follows what fits the user's taste, and reports in French.

Kaset is already signed in to the services this needs: Bandcamp through `BandcampAccount`, and YouTube and YouTube Music through `YTMusicClient` and `YouTubeClient`. The question is how far the agent may act on those accounts, and with which guardrails.

This ADR records the decisions the user took on 2026-12-03 and the foundation built in work package 0 (WP0): this record, a pure guardrail policy in `DiggerKit`, and an evaluation bench. WP0 adds no app wiring, makes no network call and writes nothing to any account.

## Decision

### The app's connected accounts are the only data and action layer

AI Digger reads and acts only through the in-app clients and the sessions they already hold:

- Bandcamp through `BandcampAccount` and `BandcampClient`: wishlist, collection, follows and fan feed.
- YouTube Music through `YTMusicClient`: liked songs, library, playlists, artist subscriptions.
- YouTube through `YouTubeClient`: video likes and subscriptions.

Rules:

- **No browser automation.** The WebView stays for sign-in and DRM playback only, as AGENTS.md requires. There is never a headless browser.
- **No secrets reach the agent.** The agent never receives a cookie, token or credential. Tools return data only, whatever the engine.
- **Source order:**
  1. The in-app client with the signed-in session.
  2. A public API: Discogs with the token from the Keychain, or MusicBrainz at 1 request per second.
  3. A public page, read-only, for free tracklists.
- **Every write goes through `AIDiggerPolicy`.** The policy enforces quotas, the blocklist and idempotency, and every allowed write can be undone. Each write is logged in `DiggerActivityLog` and in the digging memory (ADR-0060).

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

In the spec and in this table, `DiggerPolicy` names the policy that WP0 builds as `AIDiggerPolicy`.

### Autonomy, engine and schedule

- **Two autonomy modes.**
  - `confirm` keeps ADR-0057's behaviour: every write waits for the user.
  - `auto` acts without an alert, within the quotas, and every write can be undone.

  `auto` is AI Digger's default. In `confirm` mode the policy never allows a write on its own: it answers `deny(.confirmationRequired)`, and the caller asks the user, then evaluates the request again with `confirmedByUser: true`. Quotas, the blocklist and idempotency still apply to a confirmed write.
- **Background watch.** The watch runs inside the app 4 times a day, at 09:00, 13:00, 17:00 and 21:00 local time. A run that finds nothing new produces no report and no notification.
- **Default engine.** The default is Ollama with `qwen3.8:27b`, running locally. Claude and Grok stay available, as in ADR-0057.
- **Deterministic playbook.** The dig sequence is written in Swift. The model chooses among the candidates and writes the report; it does not drive the sequence.
- **Free tracklist sources only.** No paid setlist.id analysis.

### Guardrails (`AIDiggerPolicy`)

`Sources/DiggerKit/AIDiggerPolicy.swift` uses Foundation only. Every type is `Sendable`, and the configuration is `Codable` so Settings can store it.

- **Daily quotas.** Each quota is configurable and counted per local calendar day. The time zone is injectable and defaults to `Europe/Madrid`; the calendar and the clock are injectable too.

  | Quota | Counts | Default |
  |---|---|---|
  | likes | `ytm_like`, `yt_like_video` | 30 |
  | wishlist adds | `bandcamp_wishlist_add` | 15 |
  | follows | `bandcamp_follow`, `ytm_subscribe_artist` | 10 |
  | playlists created | `ytm_playlist_create` | 3 |
  | tracks per imported playlist | `ytm_playlist_add`, per playlist | 60 |

  A quota allows exactly its limit, then denies with `quotaExceeded`.
- **Idempotency.** An action on a target is allowed once per day; the key is the action kind, the playlist and the target. A repeat is denied with `alreadyDoneToday`, so the caller sends no second request. Recording the same request twice counts it once.
- **Per-import cap and no duplicates in any playlist.** The ledger keeps the tracks AI Digger added to each playlist, and unlike the daily counts these survive midnight. An import that runs across midnight still stops at 60 tracks, and a track already added to that playlist is denied with `alreadyInPlaylist`. The `ytm_playlist_add` service (WP2) must also check what the playlist already holds, because the ledger only knows AI Digger's own additions.
- **Blocklist.** Both lists are configurable.
  - Artists default to `David Guetta`. A name matches regardless of case and diacritics, as a whole run of words anywhere in a credit or title: "Sia & David Guetta", "feat. David Guetta", "x", "vs." and comma-separated credits all match, while "Guetta" alone or "David Guettard" do not.
  - Tags default to `big room`, `edm` and `commercial`. Tags match whole, regardless of case and separators: "big-room" matches, "big room house" does not.

  A blocked subject is never suggested (`evaluateSuggestion`) and never acted on (`evaluate`). The denial carries a log line that names the reason.
- **Always forbidden, in every mode and even when confirmed:**
  - purchase
  - delete
  - unlike, unfollow
  - remove from wishlist, remove from playlist, delete playlist
  - post or message
  - newsletter or email opt-in, which is always answered "no"
- **Never invent anything.** The agent uses only artists, labels, releases, ids and URLs that a tool returned, and never builds a URL by hand, as ADR-0057 and ADR-0058 already require.

`AIDiggerPolicy.evaluate(_:ledger:confirmedByUser:)` is pure and returns `allow` or `deny(reason)`. `authorize(_:ledger:confirmedByUser:)` evaluates the request and records it in `AIDiggerActionLedger` when it is allowed. The checks run in this order:

1. forbidden kind
2. missing target
3. blocklist
4. idempotency
5. playlist dedupe
6. quota or playlist cap
7. confirmation

### What changes from ADR-0057

- The wishlist confirmation alert now depends on the mode. It stays in `confirm` mode. In `auto` mode the policy replaces it, and the 300 s timeout ADR-0057 sets for waiting on the user does not apply.
- Follow (Bandcamp, plus YouTube Music artist subscribe), like (YouTube Music and YouTube) and private playlist creation and import become allowed agent actions, within the quotas.
- Still not allowed: buying, deleting, unfollowing, unliking, removing from a wishlist or playlist, and posting. "Buy" still only opens the seller's page.
- `DiggerPrompts` and the rest of ADR-0057 are unchanged by WP0. `DocsParityTests` pins the prompts, and they change with the tools in WP2.

### Bandcamp terms mitigations

- All Bandcamp traffic goes through one shared rate limiter, as Discogs traffic already does (`DiscogsRateLimiter`).
- Responses are cached so a watch run does not fetch the same page twice.
- The daily write quotas above cap what the agent does to the account.
- The background watch runs 4 times a day, not continuously.
- No downloads or stream saving: ADR-0065's rule that only purchases can be downloaded still holds.

### Evaluation bench

`AIDiggerEvalScenario` (`Codable`, in `DiggerKit`) describes a reference scenario: a seed, the facts known in advance, reference URLs, and typed expectations. The fixtures live in `Tests/DiggerKitTests/Fixtures/AIDiggerEval/S1…S6.json` and contain only facts the user supplied:

- **S1.** DJ F.E.X – Amor: release, label (Diskotek Records, 2002, parent label Robotronic), label-mates (Okain, Tripmastaz, Butch), reference Bandcamp URLs and reference likes, zero invented links.
- **S2.** CAP @ Automatic 10 Year Anniversary, Fvtvr Paris: a private tracklist playlist with at least 19 of 20 tracks identified, "I-F – K6" reported as not found, no duplicates.
- **S3.** A liked David Guetta track: no suggestion, no action, one log line.
- **S4.** Re-importing S2: 0 tracks added, 0 duplicates.
- **S5.** An empty watch: two runs with no change, no report, no notification.
- **S6.** Robotronic has no Bandcamp label page: Discogs and MusicBrainz fallback, no hand-built URL.

`AIDiggerEvalTests` loads every fixture and validates it: unique ids, every URL https, well-formed video ids, non-empty expectations, and known scenario references. WP0 checks the fixtures only. Later work packages run the agent against them.

## Consequences

- WP2 must wire the policy into `DiggerToolbox`. WP1 built the persistence, audit journal, Undo model and veto list (see "WP1" below); WP2 calls them from the write tools, performs the inverses, and mirrors denials into `DiggerActivityLog` and the digging memory.
- The ledger keys idempotency per day. Playlist contents are kept across days, but only for tracks AI Digger added itself. Tracks the user added by hand are caught only by the playlist service checking the playlist's contents.
- Name matching is word-based. A real artist whose name contains a blocked name as whole words is blocked too, which errs on the safe side. The user can edit the list.
- `auto` mode writes to real accounts without asking. The quotas, the always-forbidden kinds and Undo bound the damage a confused model can do. The deterministic playbook keeps the model from choosing which kind of write to make.
- Bandcamp, YouTube Music and YouTube response shapes stay undocumented. Every new endpoint in the table (notably `ytm_playlist_add`) is verified with `swift run api-explorer` before a parser is written, as AGENTS.md requires.

## WP1: persistence, audit journal, Undo, learned veto, opt-in guard, pause

WP1 makes the guardrails durable. It changes no tool behaviour and adds no UI: `DiggerToolbox`, the tools, `DiggerPrompts` and the ADR-0057 wishlist confirmation are unchanged. Wiring belongs to WP2.

### Persistence layout

- `AIDiggerPolicyState` (`schemaVersion` 1) holds the `configuration`, the action `ledger`, the `vetoes`, the `audit` journal and the `undo` stack. Every field decodes with a default, so older or partial files load.
- `AIDiggerPolicyStore` is an actor that owns one state per account key, such as `bandcamp:<fanID>` or `ytm:<accountID>`.
  - The file name is a safe slug of the key plus an 8-hex FNV-1a hash of the raw key (`bandcamp-123-1a2b3c4d.json`). Keys that slug alike still get different files, and no key can escape the directory.
  - Writes are atomic and debounced (1 s by default, injectable); `flush()` writes at once.
  - A file whose `schemaVersion` is newer than the app's loads read-only and is never written back, so a downgrade cannot destroy a newer app's state.
  - A file that is not valid JSON, or does not decode, is renamed `<name>.corrupt-<yyyyMMdd-HHmmss>.json` (UTC; `-1`, `-2` … when that name exists) and replaced by defaults. It is never deleted. If the rename fails, the store goes read-only rather than overwrite it.
- In the app, `AIDiggerPolicyService` (`@MainActor @Observable`) keeps one store per account key in `Application Support/Kaset/AIDigger/`. Under unit and UI tests the default directory is `nil` and state stays in memory; tests pass a temporary directory.
- `DiggerSettings` gains `aiDiggerAutonomy` (default `auto`) and `aiDiggerPaused` (default `false`) in `UserDefaults`. They are the source of truth for those two values: the service copies them into each account's configuration before every evaluation. Quotas, blocklist and time zone live in the per-account file.

### Pause switch

`AIDiggerPolicyConfiguration` gains `isPaused` (default `false`; JSON without it still decodes). While paused, `evaluate` answers `deny(.paused)` for every write, in both modes and even when the user confirmed. Forbidden kinds still answer `forbidden`. Reads and `evaluateSuggestion` are unaffected.

### Audit journal

- `AIDiggerAuditEntry` records an id, a timestamp, the action kind, a subject summary (artist, title, and the target id or URL, as given), the outcome (`allowed`, `denied(reason)`, `executed`, `failed(code)`, `undone`), the origin (the engine or trigger) and an optional note.
- The type has no field for a request body, cookie, header or token, and a test pins its field list.
- `AIDiggerAuditLog` keeps the newest 5,000 entries. It filters by date, kind and outcome, summarizes a local day per kind and outcome (`todaySummary`, for the French digest later) and exports tab-separated `lines()`.
- `AIDiggerPolicyState.evaluate` writes one entry per decision, so every denial lands once with `AIDiggerDenial.logLine` as its note.

### Undo semantics

- Each executed write pushes an `AIDiggerUndoEntry`: the action, its target, and the inverse (`unlikeTrack`, `removeFromWishlist`, `unfollow`, `removeTrackFromPlaylist`, `removeAgentCreatedPlaylist`). It expires after 7 days, and the stack keeps 200 entries.
- Inverses run only on an explicit user request. They are not agent actions: the policy still denies unlike, unfollow, delete and remove for the agent in both modes.
- Undo does not refund quota, which prevents like/unlike loops.
- Undoing an action adds its target to the veto list. Undoing a follow or subscribe also vetoes the artist.

### Learned veto

`AIDiggerVetoList` keeps up to 2,000 targets the user reverted, and later the ones they passed on. Entries are exact ids or URLs, or artists matched the same way as the blocklist, in credits and titles. `evaluate` answers `deny(.userVetoed)` for a vetoed target, for any kind and on any day. It runs after the blocklist and before idempotency, so the full order is now: forbidden kind, paused, missing target, blocklist, veto, idempotency, playlist dedupe, quota or playlist cap, confirmation.

### Opt-in guard

`AIDiggerOptInGuard.response(forPrompt:)` returns `.decline` for any email, newsletter, marketing or "keep me updated" consent question. It matches English, French, Spanish, German and Italian phrases, ignoring case and diacritics. Anything else gets `.notAnOptIn`. The response type has no accept case, so any future code path that meets such a prompt can only decline.
