# ADR-0059: Bandcamp Influence and the shared Bandcamp catalog core

## Status

Accepted (Agentik fork)

## Context

ADR-0058 added "New from who you follow": the 40 most recently followed Bandcamp pages, 3 releases each, in memory only. DJs who follow hundreds of artists and labels want every followed page, filters (format, period, artist or label, unheard), and suggestions for pages to follow next, with the reasons shown.

Several upcoming features (For you v2, scenes, the vinyl watch list) read the same Bandcamp catalog data. Each spec had its own release-details model, cache, vinyl keyword rules, supporters parser, heard log and 429 handling. This ADR builds one shared version of each piece first, and Influence on top of it.

Every request below was checked with real read-only requests on 2026-12-03. No request changes an account, and none of the catalog requests sends cookies.

## Decision

### One "Influence" row replaces "New from who you follow"

- `BandcampSection.followFeed` becomes `.influence`, titled "Influence", icon `dot.radiowaves.up.forward`. The Scenes spec uses `point.3.connected.trianglepath.dotted`, so Influence uses a clearly different symbol.
- The row is the first item of the cross-source **Digging** section (user decision). This branch creates the Bandcamp sidebar's `Section("Digging")` with only the Influence row; the digging-memory branch adds its rows to the same section title.
- `BandcampFollowFeed` and `BandcampFollowFeedView` are deleted. `BandcampFollowParser`, `BandcampTag` and the `.tag` route stay. `discography(bandID:)` is now a thin wrapper over `BandcampCatalog.band(_:maxAge: 0)`, so every caller fills the shared cache. `tralbumSummary`, `latestReleases(of:)` and `BandcampFollowRelease` have no caller left; they are removed after the For you v2 branch, which edits the same lines, is merged.
- On this base French translated the old "Dig" section as "Digging", which put two "Digging" sections in a row. French "Dig" is now "Explorer"; the other locales keep "Dig" and "Digging" apart.
- `BandcampSection` is not persisted, so renaming the case is safe.

### Sources

- **Followed pages:** `POST https://bandcamp.com/api/fancollection/1/following_bands`, through `allItems(.following, limit: 1000)`. Rows have no artist/label flag. When the 1000 cap is reached, the page says so.
- **Page details:** `POST https://bandcamp.com/api/mobile/25/band_details` with `{"band_id": …}`. It gives `bandcamp_url`, `bio_image_id`, `location`, `artists` (a label's roster; each `id` is a band id), `discography` and `merch`.
  - An unknown id still returns some page (`band_id: 1` gives "bandcamp"). Kaset only uses the returned `id` and `bandcamp_url`, and drops a candidate whose returned id differs. It never builds a page URL itself.
- **Release details:** `POST https://bandcamp.com/api/mobile/25/tralbum_details` with `{"band_id", "tralbum_type", "tralbum_id"}`. It gives `bandcamp_url` (can be a custom domain), `release_date` (epoch), `is_preorder`, `label`/`label_id` (a band id), `tags[]` with `isloc`, `package_details_lite` titles, and `tracks[].streaming_url`.
- **Evidence for suggestions:** the `li.recommended-album` blocks of album pages, already read by `BandcampRecommendationsParser`. `data-artistid` is the seller's band id.

### Label detection

A page is a label when `band_details.artists` is not empty, or when at least half of at least 4 discography rows have an `artist_name` different from `band_name`. Measured on 2026-12-03: Deep Jungle 103 of 147 rows plus a roster (label); Noisia 4 of 32 and no roster (artist). A label without a roster that releases mostly under its own name is classed as an artist.

### Formats

- `merch` is incomplete (none of the three vinyl packages of Deep Jungle's DAT132 appear in the label's 30 merch items), so it is a secondary signal only, keyed by `download_id` when `download_type` is "a" or "t".
- Package titles are the main source. Case-insensitive rules, in `BandcampCatalogParser.formats(inText:)`:
  - vinyl: "vinyl", whole-word "lp" (also "2xLP"), `12"`/`10"`/`7"` (also `''`, `”`, `″`, "inch"), "2x12", "2 x 12", "dubplate";
  - cassette: "cassette", whole-word "tape";
  - cd: whole-word "cd" (also "CDr", "2xCD"; "CDJ" does not count), "compact disc";
  - any other package title is `.other`. No package at all means digital only.
- Merch type names map the same way; "USB", "flash drive", "box set" and similar give `.other`, apparel and posters give nothing.

### Supporter counts

The supporters text follows the system language (fr "appuyé par 1 234 fans…", ja "“…” のサポーター: 690人"). `BandcampCatalogParser.supportersCount` removes quoted titles (“…”, «…», 「…」, "…") and takes the first number, accepting `,`, `.`, space, NBSP and narrow NBSP as thousands separators. No English-only regex.

### Shared catalog core (for Influence, For you and later features)

- `BandcampCatalogModels.swift`: `BandcampPhysicalFormat`, `BandcampRosterArtist`, `BandcampBandDetails`, `BandcampReleaseDetails`, and `Codable` for `BandcampDiscographyEntry` and `BandcampTag`.
- `BandcampCatalogParser`: band details, release details, streamable tracks, format rules, supporters count.
- `BandcampClient+Catalog`: `bandDetails(bandID:)` and `releaseDetails(bandID:tralbumType:tralbumID:merchFormats:)`, both without cookies.
- `BandcampCatalogCache` (actor) and `BandcampCatalog` (cache-then-network): one disk cache at `Application Support/Kaset/Bandcamp/catalog-cache.json`, with atomic writes debounced to one every 10 s and flushed at the end of each Influence scan, at most 2000 pages and 10 000 releases (oldest dropped; above the 1000 follows × 6 releases a scan can pick). The cache is disposable: a file that cannot be read, or that has another `version`, is deleted instead of being kept aside.
- `BandcampRequestLimiter` (actor): every Bandcamp read (`postJSON`, `getHTML`) goes through it. At most 4 requests at once. On HTTP 429 or 503 it pauses 10 s (doubling up to 60 s), retries the request once, and drops to 2 at once until 20 requests in a row succeed. The pause escalates once per throttle window: throttled answers to requests that started before the current pause began belong to the same burst and do not double it; only a request started after the pause (such as the retry) that is throttled again doubles the next pause. While a scan runs, Influence polls `isPaused` once a second, so its "Bandcamp is slowing us down" notice shows during the pause itself. Account writes (`postAction`) are not limited.
- `BandcampListeningLog` (`@MainActor @Observable`): the one shared heard log. Entries are keyed by tralbum key and by a `host/path` alias, so pages that only know a URL can use it too. It is capped at 20 000 entries (oldest dropped), stored in `Application Support/Kaset/Bandcamp/listening-log.json`, and kept on sign-out. A release counts as heard after 30 s of play of one of its tracks (or the whole track minus 1 s if it is shorter). Only real playback counts: the log adds up forward progress steps of at most 1.5 s while the player is playing, and resets on a track change, so seeking or scrubbing past 0:30 does not mark a release. The hook observes `BandcampPlayerService` with `withObservationTracking`; the player file is unchanged. The Bandcamp sidebar starts the hook. Owned releases count as heard for "Unheard only".
- `JSONFileStore` and `DebouncedJSONWriter`: injectable path, atomic writes, and a corrupt user-data file is renamed to `<name>.corrupt.json` instead of being deleted.
- The persisted snapshots (listening log, Influence snapshot, catalog cache) decode with `decodeIfPresent` and defaults, so a later additive field does not throw the file away. In the Influence snapshot, followed pages and candidates that cannot be decoded are dropped (and their timestamps cleared, so they are fetched again) while the dismissed list is kept.
- On quit, `AppDelegate.applicationWillTerminate` flushes the listening log and the Influence snapshot. The catalog cache is an actor and is not awaited at quit; at most its last 10 s are lost and fetched again.

Never persisted: stream URLs. They carry an expiring `ts`/`t` token. `BandcampReleaseDetails` has no tracks, and a candidate's preview track is excluded from its `Codable` form.

### Influence pipeline

1. Read every followed page (up to 1000).
2. For each page, 4 at a time: `band_details` (revalidated on every refresh), then the newest 6 releases of the last 365 days or later (pre-orders), or the newest release when none qualifies. `tralbum_details` only for releases missing from the cache or older than 7 days. The grid fills page by page. A failed page keeps its cached releases.
3. Influences, after the scan: seeds are the 8 latest purchases, the 6 latest wishlist items and the 6 newest timeline releases, at most 20 album pages, cached 6 h in memory. Label rosters come from the cached `band_details` of followed labels, and label credits from `label_id` on releases from followed artists.
4. Ranking (`BandcampInfluenceRanking`, pure):
   `score = 3·(purchase and wishlist seeds) + 1.5·(followed-release seeds) + 2·(roster labels) + 2·(distinct followed artists credited) + min(1, log10(1 + most supporters) / 2)`, ties in first-seen order, 24 at most. Followed, already-followed (`followingKeys`) and dismissed pages are excluded. Recommendations without `data-artistid` are dropped.
5. Roster and label candidates have no URL; `band_details` (cached 7 days) resolves it. A candidate whose URL cannot be resolved is dropped.

Every candidate carries at least one evidence item, shown on its card with its source ("Bandcamp recommendations", "Bandcamp label roster", "Bandcamp release credits") and a "Show sources" list. No band id is guessed.

### Caching and refresh

- The per-fan snapshot (followed pages, ranked candidates, dismissed ids, last update) lives at `Application Support/Kaset/Bandcamp/Influence/<fanID>.json`. Opening the tab shows it at once from disk with no request; it refreshes by itself only when older than 6 h. Signing out keeps it.
- Requests only happen when the tab opens (stale data) or on Refresh. No background polling.
- A first scan with 137 follows costs about 137 + ~400 small requests; later refreshes cost about 1 request per follow plus new releases.

### Actions

- **Follow** is user-initiated only, through `BandcampAccount.toggleFollow`. Because that call is a toggle, Influence first checks that the page is not followed (account keys, the followed list and pages followed in this session) and disables the button while it works. After a follow, that page's releases join the timeline, and a 6 s inline Undo appears (user decision: writes happen immediately with an Undo). Undo calls `toggleFollow` again only when the page was followed on this page in this session and the account still lists it as followed; it then removes the page and its releases. Influence never unfollows a page that was followed before.
- **Not interested** is local only, with a 6 s Undo. It never touches the Bandcamp account.
- **Mark all as heard** shows a 6 s Undo. The digging-memory branch owns the shared toast host; Influence uses inline Undo rows until it lands.
- **Preview** plays the recommendation's preview, or the first 3 streamable tracks of the page's newest release.

### Filters

Stored in `@AppStorage`: `bandcamp.influence.format`, `bandcamp.influence.period` (default 90 days), `bandcamp.influence.source`, `bandcamp.influence.unheardOnly`. A pre-order passes every period. Up to 12 tag chips come from the releases in the current filters; the active tag always keeps its chip (put first) even when other filters drop it from the top 12, so it can be cleared. A chip's context menu opens the tag in Discover.

### Terms

- Terms of Use, https://bandcamp.com/terms_of_use (last change May 7, 2026): the service is for "your own personal, non-commercial use".
- Acceptable Use and Moderation Policy, https://get.bandcamp.help/articles/15263124 (June 10, 2026): it forbids scraping "through … scripts, robots, bots, spiders, scrapers, crawlers, or other automated means", "any form of text and/or data mining", and ingesting Bandcamp content "into a machine learning or AI model".
- robots.txt disallows `/api/` except `discover_web`, `discover_mobile_web`, `related_tags` and `currency_data`.
- The user accepted personal-use reading with a shared limiter, caches with TTLs and progressive loading (2026-12-03). The mitigations are the limiter, the caches, user-initiated loading only, and no background polling.
- Influence itself calls no AI engine. Since the user's answer of 2026-12-03 15:59 ("open source project, we do what we want"), AI may process Bandcamp data: DIGGER reads Influence through `influence_list` and `data_chores` (ADR-0064), and cloud engines may receive that data. Chores run on the local model by default.

## Consequences

- Influence depends on Bandcamp's undocumented mobile API (version 25) and album page markup. Unit tests pin the 2026-12-03 shapes.
- Every Bandcamp page in the app now shares a budget of 4 concurrent reads. A long Influence scan can make other Bandcamp pages wait a moment; in exchange one throttle response slows the whole app down together instead of each feature hammering on.
- Format detection reads free text and can miss unusual package names; the Play all "Vinyl releases only" option (album HTML `type_id`) stays the precise path.
- YouTube subscriptions and YouTube Music artists are a later phase of Influence.
