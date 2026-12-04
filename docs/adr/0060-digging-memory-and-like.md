# ADR-0060: Digging memory, the "Digging" sidebar section and the single Like control

## Status

Accepted (Agentik fork)

## Context

The fork is turning into a crate-digging app for DJs and producers. A digger hears something on YouTube Music, on YouTube (often in the middle of a two-hour mix) or on Bandcamp, and needs to keep it: what it is, where it was heard, why it matters, what it is for, and whether it should be bought. Until now the only trace was a YouTube Music like, a YouTube liked video or a Bandcamp wishlist entry, each in its own silo and without any context.

The user's decisions of 2026-12-03 (wave 2) fix the shape:

- The cross-source sidebar section is called **"Digging"** and appears in all three sidebars. "DIGGER" stays the name of the AI agent.
- There is **one Like ♥ control** in every player bar. On a Bandcamp track it toggles the Bandcamp wishlist; on YouTube Music and YouTube it is the existing like. Every like is also saved to the digging memory. Writes happen at once, with an Undo toast from one shared toast host.
- DIGGER may read the memory, but not the private "why" notes unless the user allows it.
- MacBook and Studio are kept in step with manual JSON export and import, not iCloud.
- `⇧⌘D` (DIGGER panel) and `⌘L` are taken.

## Decision

### Storage

- One JSON file, `Application Support/Kaset/digging-memory.json` inside the sandbox container, written by the running app only. There is no SwiftData anywhere in the project, and every user store is already Codable JSON with debounced atomic writes.
- Writes are debounced 400 ms, encoded off the main actor with sorted keys and ISO 8601 dates, and written atomically. `flush()` runs from `applicationWillTerminate` and inside the `applicationShouldTerminate` task. Every write goes through one `DigMemoryWriter` that holds a lock and a generation number, so a background write that started before `flush()` can never land after it.
- On the first successful load of a launch the file is copied to `digging-memory.backup.json`. A file that does not decode is renamed `digging-memory.corrupt-<date>.json`, never overwritten, and the Finds page shows a banner with "Reveal in Finder", "Restore backup" and "Keep current memory". The rename also writes a `digging-memory.quarantined` marker: while it exists the backup is never refreshed and the banner comes back on every launch, until the user restores the backup or keeps the current memory. If the rename fails, the store becomes read-only so nothing is written over the original bytes.
- `schemaVersion` starts at 1. A file from a newer schema loads read-only and is never written back. Every field decodes with a default, and unknown enum values fall back (`DigFallbackEnum`), so older and newer builds can read each other's files.
- Persistence is off under unit and UI tests; tests pass a temporary file URL.

### Model

- A **find** (`DigFind`) holds the exact subject (track, release, mix moment, artist, label or video, with version, label, catalogue number, year and source identifiers), its **sightings** (source, page URL, the mix or video it was heard in, position, tracklist line or chapter, how it was captured, page context), the user's own **why**, tags, **uses** (opening, build, tension, peak, breather, closing, home listening, reference), rating, BPM and key typed by hand, a revisit date, a purchase plan, its **origin** (user or DIGGER with reason, source and engine) and DIGGER notes kept apart from the user's text.
- Three independent status axes: `liked` (I like it), `verdict` (to relisten, kept, passed) and `acquisition` (none, wanted, owned). Liking never means wanting to buy.
- A **crate** is an ordered selection with a purpose, an optional gig date and a budget. An entry can carry a role, a planned price and a pending DIGGER suggestion. Budgets add up per currency, skip owned finds and pending suggestions, and never convert currencies.
- Artwork URLs are stored only for bcbits.com, ytimg.com and Google image hosts. Signed Discogs image URLs are never stored.

### Identity and capture

- `DigIdentity` derives keys: `ytm:`, `yt:`, `bc:<host+path>` (with the track title for a track inside a release), `dg:`, a normalized `text:artist|title|version` key (case, diacritics and punctuation folded), kind-scoped keys for releases, artists and labels, and `mix:<videoId>@<30 s bucket>` for an unidentified moment in a mix.
- A capture that matches an existing find adds a sighting instead of a duplicate. The same page within ten minutes (and, for a mix moment, within 30 s of the same position) changes nothing, except that a like always records a `like` sighting. Unidentified mix moments also match an existing moment of the same video within 30 s, so two captures on either side of a bucket edge stay one find.
- `DigCaptureCandidateFactory` builds candidates from a YouTube Music song (using the mix tracklist entry at the playhead when there is one), a YouTube video (the chapter at the playhead, otherwise an unidentified mix moment for videos of ten minutes or more, otherwise artist and title parsed from the title), a Bandcamp track, card, or release, and a YouTube Music album. `DigVersionParser` pre-fills the version from "(… Mix)", "[Dub]" or " - Extended Mix" and leaves "(feat. …)" and "(Live at …)" alone.
- Capture points: the Like ♥ in all three player bars, and every other like entry point (full-screen and mini player, Dock menu, widget, AppleScript `like track`, the AI command bar), which all go through `DiggingLikeController`; its right-click menu and Option-click ("Save to Finds without liking", "Save and edit…"); the "Digging" menu (`⌘D` Save to Finds, `⌥⌘D` Save and Edit…); context menus on YouTube Music songs and albums, YouTube video cards (Home, Explore, Subscriptions, Channel, History, playlist detail, applied by the host views so `VideoCard` stays untouched), Bandcamp cards (`BandcampItemCard`, opt-out with `showsDiggingMenu: false` for pages that wrap the card with their own menu) and Bandcamp album track rows. The menu offers Save, Save and edit, Add to crate (recent crates or a new one) and Remove (confirmed).

### The single Like control

- YouTube Music and YouTube keep their existing `like` player-bar control (`PlayerBarControl.like`, `YouTubePlayerBarControl.like`), so customization (ADR-0052) and layout widths are unchanged; the icon becomes a heart. Signed in, it rates the track or video exactly as before and saves a liked find. Signed out, it only saves the find. Undo restores the previous rating (including a previous dislike) and the find's previous state; a new find is removed.
- `YouTubePlayerService.setRating(_:forVideoId:)` rates a specific video, so an Undo after the video changed never rates the wrong one. YouTube Music uses `rateCurrentTrack` while the song is current and `SongLikeStatusManager.enqueueRating` otherwise.
- The Bandcamp bar gains a heart (its fixed option count goes from 3 to 4). Bandcamp wishlists hold releases, so the heart is per track in the memory and per release on Bandcamp. The heart is filled when this track's find is liked, or when the release is wishlisted and no track of it is liked in the memory (wishlisted elsewhere, or from the album page). With a signed-in fan it loads the release through `DigBandcampAlbumCache` (15 min TTL, shared in-flight loads, 60 s back-off after HTTP 429, also used by Finds playback), then:
  - not wishlisted → adds it to the wishlist (the existing `collect_item_cb` path) and saves a liked find;
  - already wishlisted but the heart was empty → saves the find only and never removes the existing entry;
  - heart filled and another track of the release is still liked → unlikes this track only and keeps the wishlist entry;
  - heart filled otherwise → removes the wishlist entry and unlikes the track and release finds of that release;
  - owned → saves the find only.
  Signed out, it saves the find and says that signing in fills the wishlist. No Bandcamp request is made on track change. The album page's wishlist heart saves or unlikes a release find, so both hearts agree. Wishlisting single tracks (`item_type` t) was not used: it would need a new account-changing request shape that cannot be verified with read-only requests.
- In a mix, the like belongs to the video: the heart stays filled for the whole video once a moment of it is liked, and unliking at any position clears the finds this video's likes created (found through their `like` sightings with the same container video).
- Undo waits for the remote write to finish before reverting it, so an Undo pressed while a wishlist or rating request is still running can never be overtaken by that request.
- Success is shown only after the service answers (amended 2026-12-04, B1). While a remote write is pending the toast reads "Adding…" or "Removing…" (with Undo). Only an `ok` from Bandcamp, or a confirmed rating from YouTube Music or YouTube, shows the success toast. A failed write rolls the find back to its previous state, logs through `DiagnosticsLogger.api`, and shows an error toast with the service's reason (for example Bandcamp's `error_message`, HTTP 429, or "sign in again") and a Retry action. Because the like is rolled back, a second tap after a failure collects again; it never uncollects. When the Bandcamp release cannot be loaded nothing changes locally and the same error toast with Retry is shown. An explicit tap bypasses the album cache's 60 s cooldown, which now also starts on HTTP 503, and the cache keys releases by their URL without tracking parameters.
- The heart waits for `BandcampAccount.waitUntilReady()` before deciding, so a tap right after launch neither falls back to "sign in" nor uncollects a release whose keys were not loaded yet. One in-flight guard per release (album URL and tralbum key) is shared by the player-bar heart, the cover heart and the album page's Wishlist button, which now goes through `DiggingLikeController.toggleBandcampAlbum(_:)` and records the release find only after `ok`.
- `DiggingLikeController.toggleNowPlaying(_:)` picks the active source (Bandcamp when the arbiter says Bandcamp is playing, the video when media keys route to it, otherwise YouTube Music) and is used by the widget (whose snapshot `isLiked` follows the same controller), the Dock menu, AppleScript `like track` and the command bar. The YouTube Music full-screen and mini players keep liking the YouTube Music track they show and use the same heart glyph as the player bars. Hearts say what they do in their tooltip ("Like on YouTube Music and save to Finds", "Like on YouTube and save to Finds", or the Bandcamp wishlist text).

### Cover hearts (2026-12-04, B4)

- YouTube Music shelf covers (`HomeItemCell`) show a ♥ next to ▶ on hover, and keep it while liked: to the right of the centred play button on songs, and beside the quick-play button on albums and playlists. It has its own hit target (`likeButtonFrame`, checked before `quickPlayFrame` / `.playControl`), a focus stop for Tab, and an accessibility action. Songs: like on YouTube Music (when signed in with a personal account) plus a liked find, through `DiggingLikeController.toggleMusicItem(_:hasPersonalAccount:)`. Albums and playlists: a liked find only, since adding them to the library is a different action with its own control. Artists have no heart.
- YouTube `VideoCard` shows a ♥ on the thumbnail on hover (liked videos keep it): like on YouTube plus a find through `toggleYouTubeVideo(_:hasPersonalAccount:)`, or a find only without a personal account. `YouTubePlaylistCard` shows it beside its ▶ and saves a liked find (`toggleYouTubePlaylist(_:)`).
- Bandcamp cards keep their existing heart (`toggleBandcampRelease(_:)`).

### One toast host

`UndoToastCenter` (`@MainActor @Observable`, one current toast, optional Undo and extra actions such as "Add why…") is shown by `UndoToastHost` as a bottom overlay of the main window, above every player bar. Other features (Influence, For you) should post their Undo toasts here instead of adding their own overlay.

### Navigation

- `DiggingSidebarSection` renders "Digging" with Finds (badge: inbox count) and Crates in the YouTube Music sidebar (after Discover), the YouTube sidebar (after Discover) and the Bandcamp sidebar (above Dig). It takes leading and trailing row slots so Influence, Next nights and Scenes can join the same section.
- New cases: `NavigationItem.diggingFinds/diggingCrates`, `YouTubeNavigationItem.diggingFinds/diggingCrates`, `BandcampSection.diggingFinds/diggingCrates`. None requires sign-in. Every host renders the same `DiggingDestinationView`, inside its own navigation stack and player-bar inset. Crate details open in place, so no host needs a new navigation destination.

### Views

- **Finds**: counts, a due-to-revisit strip, filter chips (To relisten, Due, Kept, Wanted, Owned, Liked, Passed, All), source, use and crate menus, sort, search over title, artist, version, label, tags and notes, a multi-select list with double-click to play from where it was heard (YouTube Music, YouTube with seek, Bandcamp release and track with seek), bulk actions (kept, relisten, pass, want, owned, add to crate, export, delete with confirmation) and an inspector with every field.
- **Quick edit sheet** opened by "Save and edit…" or "Add why…".
- Removing a find from a crate, from the crate detail, the inspector or the quick edit sheet, shows the same "Removed from crate" Undo toast.
- **Crates**: a grid of glass cards with a cover mosaic and budget meter, archived crates in a disclosure group, and a detail view with editable name, purpose, gig date and budget, reorderable entries with role and planned price, DIGGER suggestions to accept or dismiss, export (JSON, CSV, copy as text), archive and confirmed delete.
- **Settings → Digging → Digging memory**: file location and Reveal in Finder, Export all and Import, default revisit delay, and the three DIGGER toggles (read memory: on; share private notes: off; add suggestions: on).

### Export and import

- JSON export is the storage format plus `exportedAt`, for everything, one crate (with only its finds) or a selection.
- CSV export follows RFC 4180 (UTF-8, CRLF, quoting, doubled quotes) with a formula-injection guard (`= + - @` or tab gets a leading apostrophe), ISO 8601 UTC dates and uses joined with "; ".
- Import is JSON only, previews counts, asks for confirmation, merges by id with the newest `updatedAt` winning, and never deletes. A find whose id is unknown but whose identity keys match an existing find (the same track saved on both Macs) is merged into it: sightings, tags, uses and DIGGER notes are joined, `liked` is kept if either side liked it, the newer side's other fields win, and crate entries are re-pointed to the existing find. The preview counts these as merged.

### DIGGER access (model API only)

`DiggingMemoryStore+Agent` exposes `agentSearch`, `agentGet`, `agentCrates`, `agentCapture`, `agentNote` and `agentSuggest`, gated by `DiggingMemorySettings.AgentAccess`. The agent can add finds (marked as DIGGER's, never liked, kept or wanted), append notes and add pending crate suggestions; it can never delete, change the three status axes, or edit the user's text. `why` is returned only when the user shares notes. No DIGGER tool, kasetctl verb or DiggerKit change is part of this ADR; the tools come in ADR-0064.

### Shortcuts

`⌘D` Save to Finds and `⌥⌘D` Save and Edit…, in a new "Digging" menu, acting on the active source's current item. Both are listed in `docs/keyboard-shortcuts.md`.

## Not in this change

- The Discogs wantlist mirror and "Save this pressing" / "Save offer" in Where to buy (versions and Discogs wave, ADR-0062); the vinyl finder files belong to another session.
- macOS notifications for revisit dates (in-app badge and strip only).
- Moving the vinyl watch list row into the Digging section (it is not on main yet).

## Consequences

- Data loss is the main risk; it is mitigated by atomic writes, a backup per launch, quarantine of corrupt files and read-only mode for newer schemas. Debug and release builds have separate containers, so their memories differ; Settings shows the location and export/import moves data.
- The YouTube Music and YouTube like buttons now show a heart and appear for signed-out users (memory only). The Bandcamp player bar options area is one button wider.
- Every like costs nothing extra on YouTube Music and YouTube. On Bandcamp the first like of a release costs one album page request.
- New enum cases in the three navigation enums touch their exhaustive switches; shared-file edits are additive so the parallel Influence and For you branches merge cleanly.
