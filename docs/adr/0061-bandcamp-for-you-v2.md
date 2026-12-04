# ADR-0061: Bandcamp For you v2

## Status

Accepted (Agentik fork)

## Context

The first Bandcamp "For you" page (ADR-0056) ranked the "If you like" blocks of a fan's 8 newest purchases and 6 newest wishlist items, and showed them as one grid. It could not be steered, it did not say why a record was there, and it read the supporters line with nothing more than the raw text.

For you v2 turns it into a crate-digging page for DJs and producers: a large hero with the top pick, short sections that each say where their picks come from, user options that persist, and a Shuffle. It stays in the Bandcamp sidebar's "Your Bandcamp" section.

The request and response shapes below were checked with real read-only requests on 2026-12-03, without cookies. None of them changes an account.

## Decision

### Seeds

- **Sources:** purchases, wishlist, and the artists and labels the fan follows, or one chosen record ("Choose a record…" or "Dig from here"). The default is purchases and wishlist.
- **Range:** "Latest records" takes the 8 newest seeds, alternating between the selected sources. "Mixed" takes the 4 newest and 4 random ones out of the 40 fetched. "Whole collection" takes 8 random ones out of up to 200.
- Randomness comes from a `SplitMix64` generator seeded with the persisted `shuffleSeed`, so a given seed always gives the same page.
- **Followed seeds:** at most 3 per load. Each costs one `band(at:)` read, and its first release becomes the seed album.
- Seed albums are read with `album(at:)`. The album page carries the "If you like" block and the tags, so no other request is needed per seed.

### Pool, enrichment and scores

- Recommendations from every seed are merged by tralbum key (`a<albumid>`), never by URL, because album links can point to custom domains. Each pick keeps the seeds that recommended it, its average position, the largest supporters count, the first fan comment and the preview. The seeds' own keys are excluded.
- **Enrichment:** the top 12 picks get `POST /api/mobile/25/tralbum_details` (the follow feed's request, now shared through `tralbumDetailsJSON`), for release date, pre-order flag, label, seller name, tags (with `isloc`), vinyl packages and the featured track. When followed sources are seeds, the first batch shrinks to 8 so the load cycle still fits its cap. When "Vinyl only" or a release-date filter is on, enrichment continues in batches of 12 until 12 picks pass, from a separate sub-budget of 24 details (36 in all).
- Vinyl is detected from `package_details_lite` titles (vinyl, dubplate, LP, 7"/10"/12", "2 x 12"), because the mobile API gives no package type there. Discover results use `packageInfo.format == "vinyl"` or `typeId == 2`.
- **Scores** (`jitter` is ±0.25 from the shuffle seed, and 0 when the seed is 0):
  - Mix: `occurrences + 0.15 (fan comment) − 0.04 × average position + jitter`. Without jitter this equals the v1 consensus order, which `BandcampForYouRanking` keeps for its existing test.
  - Deepen: `occurrences + depth`, with `depth = 1.2 × (1 − log10(s + 1) / log10(max + 1))`, and 0.6 when the supporters count is unknown. A second hop reads the albums of the top 4 Mix picks. New keys score `0.6 × occurrences + depth`.
  - Back in time: the 4 most frequent sellers in the pool get `band_details`. Releases at least 3 years old are kept, 2 per seller, oldest first, without owned, wishlisted, hidden or seed keys. At most 7 of them get `tralbum_details` for their URL and preview. The rest of the pool is re-ranked oldest first.
  - Detour: tags that appear on at least 2 enriched picks but on less than 25 % of the seeds (locations, the seller's own name and generic tags such as electronic, dance and vinyl removed). The first 2 become one `discover_web` request each, with slice `top`, or `rand` after a shuffle. If none qualifies, the top seed tag is used with `rand`.
  - New for you: one `discover_web` request with slice `new` for the top seed tag, plus pool picks released in the last 60 days or on pre-order. The chips above it are the top 6 seed tags. Choosing one costs one request, cached for an hour; ⌘-click opens the tag page.
- `/api/tag_search/2/related_tags` is allowed by robots.txt, but it returned `{}`, `{"single_results":[]}` or `UnexpectedParamError` for every body tried, so Detour relies on tag co-occurrence instead.

### Filters

Filters run after ranking, in memory, and cost no request:

- Hide what I own (`collectionKeys`) and Hide my wishlist (`wishlistKeys`), both on by default.
- Hide what I've heard: a release counts as heard after 30 seconds of play, and owned records count as heard. For you reads the one shared `BandcampListeningLog` that Influence introduced (ADR-0059): a JSON file in Application Support, keyed by tralbum key plus `u:host/path` URL aliases. A pick is heard when its key or the alias of its URL or resolved URL is in the log. For you registers its picks' key and URL with the log, so a preview played from For you is also stored under its key. The log's own player observer marks heard; `BandcampPlayerService` is not changed. The log is on-device only and is kept on sign-out.
- "Not for me" and "Hide this artist or label" are local, undoable hides (`com.kaset.bandcamp.forYou.hidden`, newest 1000 kept), with a 5-second Undo. The artist hide stores the seller's band id (`data-artistid` or the discover `bandId`), which is the label for label releases. The menu says "artist or label" and the Undo toast names the seller (the `tralbum_details` band name, or the seller's subdomain), so the user sees what was hidden.
- Vinyl only, release date (any time, last year, last 3 months; undated picks drop out only while the filter is on), and New names only (drops followed sellers and the hosts of the fan's purchases). The purchase hosts come from the purchases list, read once (up to 200, cached) when New names only is on, whatever the seed sources are.

### Page

- Mix shows the hero (the top pick and 4 alternates), up to 3 "Because you bought / wishlisted / follow …" shelves, then Deeper, Back catalogue, Detour and New for you, then a "More picks" grid and the existing "Artists & labels you don't follow yet" row. A pick appears once per page, and hero picks never appear in the sections.
- Deepen, Back in time and Detour focus the page on that mode: its hero, then its pool as a grid (Detour as one shelf per tag).
- Every card says in one line why it is there, and its tooltip names the source: the seed album's "If you like" block, a Bandcamp Discover tag, or a discography. Reasons are built only from Bandcamp data. Kaset never invents an id or a link.
- The lazy sections sit in a `LazyVStack`, and each one fetches only when it first appears on screen. The page can show early while the seeds load, so a placeholder's task is keyed on the section id and `readyGeneration`, which grows each time the page becomes ready (or a lazy pool is reset). A placeholder that appeared during the load therefore asks again once the page is ready.
- The hero stays fixed once shown, until the next shuffle. A shuffle never brings back the previous top pick.
- ⇧⌘R (Refresh) shuffles For you while it is on screen. On the page, ←/→ change the hero pick, P plays or pauses its preview, D digs from it and X hides it. `docs/keyboard-shortcuts.md` lists them.

### Requests, caching and limits

- Every Bandcamp request goes through the shared `BandcampRequestLimiter` inside `BandcampClient` (taken unchanged from the Influence branch, ADR-0059): at most 4 at a time across all pages, fewer after a throttle, and a pause with backoff on 429 or 503.
- For you adds its own cooldown across load cycles (`BandcampForYouCooldown`): a 429 or 503 stops further For you requests for 30 s, doubling on each new throttle up to 8 min, and resets only after a quiet spell. Shuffle, ⇧⌘R and option changes create new budgets, but a budget refuses every request while the cooldown runs, so they cannot send a fresh burst. The page keeps what was found and shows "Bandcamp is slowing down requests."
- A load cycle has a hard cap of 40 automatic requests, and `BandcampForYouEngine.requestPlan` fits every option set under it (tests check all source, filter and record combinations). Default options: base 22 (2 library, 8 seed albums, 12 details), plus 4 for Deeper, 11 for Back in time, 2 for Detour and 1 for New for you. With followed sources: 3 library, 3 bands, 8 seed albums and 8 details. The base has its own budget sized to the plan, and each lazy section has its own budget sized to its share, so a section never finds the cycle spent by another.
- Outside the cap, and each with its own small budget: the filter enrichment sub-budget (24 details, per load or per option change that needs it), the enrichment of Deeper picks when a filter is on (12), a chip choice (1), and a lazy section reloaded after an option change (Vinyl only, Shuffle). All of them are user-initiated.
- A budget that refuses for its cap says so: the page shows "Reached the request limit for this load. Refresh to load more." instead of a silent empty section. When every seed album fails, the page shows a failure with Retry (the throttle message when rate-limited), not "Nothing matches these options".
- An in-memory cache (`BandcampForYouCache`, least recently used entries evicted first): albums and bands 6 h / 60, details 24 h / 400, discographies 24 h / 60, discover 1 h / 30, library lists 15 min. A shuffle with the same seeds costs no album request.
- Preview links (`stream_redirect`) redirect to CDN links that expire after about 24 h, and stale ones return 404, so Kaset treats a preview older than 6 h as stale: cached details drop it and the page hides its preview button.
- **Snapshot:** after each load, the page (up to 150 picks, the seeds and seed tags) is written to `Application Support/Kaset/Bandcamp/for-you-<fanID>.json` in the app container. A cold launch paints it at once. If it is older than 6 h, a background refresh runs and a "New picks ready" button appears instead of reordering the page. The snapshot also keeps the seller fields of the raw recommendations (item and band id, up to 200), so a cold launch rebuilds the "Artists & labels you don't follow yet" row. The snapshot and the cache are deleted on sign-out, including when a refresh finds the session gone.

### Supporters text is localized

The "supported by … fans" line follows `Accept-Language`, and URLSession sends the system language: French gives "appuyé par 1 234 fans qui ont aussi acheté « Hooked EP »", Japanese gives "“Hooked EP” のサポーター: 690人". `BandcampForYouParser.supportersCount` removes the quoted title (“…”, « … », 「…」, „…“, "…") and takes the first integer, accepting `,`, `.`, space, NBSP, narrow NBSP and apostrophes as thousands separators. No English-only pattern is used. Three blocks in seven have no supporters line, so the count is optional.

### Data and AI policy

For you never writes to the account: it sends no wishlist, follow or purchase request ("Where to buy" and "Open" only open pages). Its reasons are computed on the device. For you itself calls no AI engine. Since the user's answer of 2026-12-03 15:59, AI may process Bandcamp data: DIGGER reads For you through `foryou_list` and `data_chores` (ADR-0064), and cloud engines may receive those picks. Chores run on the local model by default.

## Consequences

- Robots.txt disallows `/api/` except `discover_web`; the mobile endpoints are the same ones the follow feed already uses (ADR-0058). Everything stays user-initiated, lazy, cached and bounded, with no background polling beyond the one stale-snapshot refresh.
- The mobile API version 25 and the album markup are undocumented. Parsers are unit-tested with trimmed real samples and fail soft to fewer picks.
- The location-tag heuristic for album tags (capitalised names) can misclassify; `tralbum_details` `isloc` wins whenever it is known.
- The first release on a followed page's `/music` grid may not be its newest when the artist orders the page by hand.
- The details cache, vinyl detector and supporters parser overlap with the Influence work; they should merge into one Bandcamp catalog core.
- To keep the merge with Influence clean, this branch carries Influence's `BandcampListeningLog`, `BandcampRequestLimiter`, `JSONFileStore` (with their tests), its `BandcampClient` limiter change, its `BandcampNavigator.push(_:)` and its sidebar `startAutoHeard()` call, byte for byte. If Influence changes them before it merges, take Influence's version.
