# ADR-0062: "Which record?" version check and the optional Discogs wantlist action

## Status

Accepted (Agentik fork)

## Context

A digger hears a track on YouTube Music, YouTube or Bandcamp and wants the record. Five levels are easy to mix up:

- **Track**: the song.
- **Version**: original, remix, dub, edit, extended, radio, instrumental, VIP, rework or live.
- **Release**: a Discogs release (single, EP, album, compilation, box).
- **Pressing**: catalogue number, year, country, label, format, colour, barcode and runout.
- **Copy**: condition. Kaset never shows copies here.

Discogs groups the pressings of one record under a master. A stream can identify a version but never a pressing, and Discogs data is often incomplete (empty durations, "Needs Vote", versions named differently on different pressings). The sheet has to say what it knows and what stays ambiguous.

The user's wave 2 decisions (2026-12-03) add an optional "Add to Discogs wantlist" for the Like ♥: a setting plus a secondary action, built on `DiscogsClient.send`, resolved through the "Which record?" sheet when the match is ambiguous, with Undo.

Verified facts (read-only requests with the debug token, never printed; `swift run api-explorer discogs-get …`):

- Since 2026-12-01 every endpoint used here answers 401 without a token, so the sheet needs the Settings → Digging token.
- `GET /database/search?type=release&artist=…&track=…` and `…&track=…&credit=…` return `results[]` with `id`, `master_id` (0 when ungrouped), `title`, `year`, `country`, `catno`, `label[]`, `formats[]`, `uri`. A credit search pinpoints a remix (Heike + Nelson Machado returned exactly releases 105494 and 2771028).
- `GET /masters/{id}` returns the main release's tracklist; `GET /masters/{id}/versions` returns `versions[]` with `id`, `label`, `catno` (can be comma-separated), `country`, `released`, `format`, `major_formats`, plus `stats.user`, which Kaset ignores. Ungrouped releases (39149760) are missing from versions and only come from search.
- `GET /releases/{id}` returns `tracklist[]` (with `heading` rows and track-level `extraartists`), release-level `extraartists` with a `tracks` field, `formats[].descriptions` and `text` (colour), `identifiers[]` (Barcode, Matrix / Runout), `data_quality`. `master_id` is absent for an ungrouped release.
- `GET /oauth/identity` returns `username`. `GET /users/{username}/wants/{release_id}` answers 200 when the release is in the wantlist and 404 when it is not. `PUT` and `DELETE` on the same path add and remove a want (documented; Kaset sends them only when the user chooses a record, and they were not sent while building this).
- API Terms of Use: tracklists, identifiers, credits and versions are CC0; marketplace data, images and the user's wantlist are restricted. Discogs data needs "Data provided by Discogs" next to it, linked to the discogs.com page, and an app-wide non-affiliation notice.

## Decision

### Matching

- `TrackVersionParser` reads version groups from the end of a title (several stacked groups, `[ ]` too, or a trailing ` - … Remix`), strips "feat." credits, maps keywords to a `TrackVersionKind` and keeps the remaining words as credit names. "Remastered" is release information, not a version. `TitleNormalizer` folds case and diacritics, turns `&` into "and", drops apostrophes and a leading "the", and strips Discogs' `*` and `(n)` from artist names.
- `VersionMatcher` is pure. It requires the artist on the release, on the track (compilations) or as remixer, then finds tracks with the same base title (or token Jaccard ≥ 0.8). Version evidence, in order: an original request matches a track without a version name or with "Original" and no remix credit; a credit request matches a Discogs remix credit (track level, or release level when its `tracks` field covers the position, or when it is empty and only one track carries the title); identical version names match; credit words inside the version name match; overlapping version names of a compatible kind make it "probably". Length agrees within ±3 s (YouTube Music, Bandcamp), −3/+20 s (YouTube, which adds intros) or ±5 s (memory, manual).
- Verdicts: **exact** (same version, and length agrees or Discogs has no length and the evidence was exact), **likely**, **other version** (named), **not on this record**, **not checked yet** (a master version stub). Every verdict carries reasons, shown under "Why" and prefixed with "Discogs:" when they come from Discogs data. Remastered, unofficial and "Needs Vote" are always reported.
- `PressingAmbiguityAnalyzer` compares the records that carry the version: white label, colour, catalogue number, barcode, runout (physical, ranked by how easy they are to check), then country, year, format and notes. It names the first physical difference ("A photo of the label tells them apart", "The runout etching tells them apart", "The vinyl colour tells them apart"), says when Discogs lists nothing that tells pressings apart, gives up above six candidates, and always adds "The audio you played can't tell pressings apart; it identifies the version only" for stream sources, including when a single record remains. When records of the current format are still unchecked it says how many, because one of them may carry the version too.
- Tracklist rows are matched by their place in the tracklist, so two identical rows (empty positions are common on File and CD releases) are handled.

### Requests

- One check costs at most 20 Discogs requests: two searches (artist + track, and track + credit when there is a credit) plus one fallback query when both come back empty, `master` and `versions` for the two largest masters, up to 12 full releases, three at a time, credit hits first, and one refresh of a pin older than six hours. Remaining stubs show "Not checked yet" with "Check" and "Check N more".
- Versions are fetched for the format the sheet opens on. Switching the format picker away from a filtered format fetches the versions again (one request per expanded master); the group header names the format its count belongs to ("N versions on Discogs (Vinyl)").
- A 429 stops the run, keeps what was already loaded (search hits included) and offers "Try again", which checks the remaining records or, when none were listed yet, searches again. "Discogs has no release with this track" is never shown while Discogs is asking to slow down. There is no automatic retry loop.
- All requests go through the existing `DiscogsClient.get/send` and the shared `DiscogsRateLimiter`. Releases and masters are cached in memory for six hours (300 entries, least recently used first) and never written to disk.
- The sheet never shows prices and never stores images; thumbnails are display-only.

### Pins live on the find

- The chosen release is stored on the digging-memory find (`DigFind.pinnedRelease`), the single source of truth. There is no separate pin store. Pinning also fills `subject.ids.discogsReleaseId` and `discogsMasterId`, so the existing "Discogs release page" link and CSV export keep working; unpinning clears them only when they still point at the pin.
- `DigPinnedRelease` holds CC0 fields only: release and master id, title, artists, label, catalogue number, year, country, format summary, the matched track (position, title, length), the version shown, the confidence (exact, likely or chosen by you), the other candidates that remained, and when it was pinned and verified. When the sheet opens on a pin older than six hours it refreshes these fields from Discogs; a 404 keeps the pin and says the release is no longer on Discogs.
- Pinning a record that does not carry the heard version is allowed after a confirmation and is labelled "Chosen by you". Replacing or removing a pin asks first, in the sheet and in Where to buy. Pinning from the player bar or Where to buy creates the find if needed. Every pin has an Undo toast.
- Where to buy from a player bar carries the player's capture candidate, and from the find inspector the find id, so the pin lands on the find the ♥ created. Without either, the find is looked up with the same `DigVersionParser` split that captures use, so the text key matches.
- A pin without a master id (a Where to buy pressing) keeps the master id the find already had, unless it replaces a pin of another release.
- "Which record?" and "Add to Discogs wantlist" are offered for tracks, videos and identified mix moments only: a release, artist or label find cannot be matched to a track version.
- Imports keep a pin when the merged find has none.

### Entry points

- Where to buy: "Which record?" next to the Discogs section title, and "Which record is it?" in each pressing's menu (that release is checked first; the format filter starts on Vinyl).
- The ♥ context menu in all three player bars (`DiggingPlayerBarMenuItems`), the Finds context menu and the find inspector open the same sheet through `VersionCheckPresenter`; their format filter starts on All.
- Finds rows and the inspector show `PinnedReleaseBadge`.

### Discogs wantlist

- A Settings → Digging switch, "Offer “Add to Discogs wantlist”", off by default. When on, "Add to Discogs wantlist" appears in the ♥ context menu, in each Where to buy pressing menu, in the find inspector and in the sheet's bottom bar.
- `DiscogsWantlistController` is the only Discogs wantlist writer. From the ♥ menu or a find, a pinned release is used directly; otherwise the sheet's search runs in the background and a match is added directly only when it is the single exact match, every listed record of the format was checked, Discogs did not ask to slow down, and the record is physical (or the format filter is not All). Anything else opens "Which record?" in want mode so the user picks the record. From Where to buy the chosen pressing is used.
- The identity comes from `/oauth/identity`, cached in memory per SHA-256 of the token. Before the `PUT /users/{username}/wants/{release_id}` Kaset reads the want. The find is created and pinned only after Discogs answers: a failed add (expired token, 429, network error) leaves the find, its pin and its ids untouched. A release that is already wanted is reported as such and gets no Discogs Undo, because Kaset did not add it; when the pin or the find changed, an Undo restores the find only. After an add the toast shows what was added (artists, title, label, catalogue number, year, country), marks the find as wanted, pins the release, and offers "Open on Discogs" and Undo. Undo restores the find and sends `DELETE` on the same path (a 404 counts as removed).
- Kaset never buys, never lists, never writes notes or ratings on a want, and never caches the user's wantlist.

### Notices

- "Data provided by Discogs" sits in the sheet's summary card, linked to the master page or the Discogs search. `DiscogsAttribution` gained an optional URL for this.
- Settings → Digging shows the non-affiliation notice in English in every language, and its copy now says Kaset adds to the wantlist only when asked.

### Tools

- `swift run api-explorer discogs-get <path> [key=value …]` makes read-only catalogue GETs (search, releases, masters, identity) with the debug token file and saves owner-only output. The test fixtures under `Tests/KasetTests/Fixtures/Discogs` come from it, trimmed to CC0 fields.

## Consequences

- Discogs data is incomplete: Heike has no durations anywhere, its remix is "Villalobos Mood Mix" on one pressing and "Mood Mix" on another. The sheet stays at "probably" and explains why instead of claiming certainty.
- YouTube is the weakest source (intros, uploader titles); the asymmetric tolerance and the reasons say so.
- Where to buy and the sheet share the 60-per-minute budget; opening both quickly can hit it, which shows partial results and "Try again".
- Version stubs stay unchecked until fetched, and ungrouped releases come only from search.
- The pin travels with the find, so the manual JSON export and import between the MacBook and the Studio carry it.
- DIGGER reads the version check through the `version_check` tool (ADR-0064). The tool never pins and never touches the Discogs wantlist.
- "Master" is Discogs's own name for the release group (`/masters/{id}`, `master_id`), so the code keeps it (`masterID`, `DiscogsMaster`). SwiftLint's `inclusive_language` rule flags it; `.swiftlint.yml` lists `master` in `override_allowed_terms` next to the default `mastercard`. A per-line `swiftlint:disable` would have been narrower, but ADR-0042 bans new linter-suppression comments and the comment ratchet rejects them.
