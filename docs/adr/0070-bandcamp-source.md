# ADR-0070: Bandcamp as a third source

## Status

Renumbered from fork ADR-0043 on 2026-12-04, because upstream also uses 0043.

Accepted (Agentik fork), milestone 1

## Context

The fork is becoming a digging app: YouTube Music, YouTube and Bandcamp side by side, then a vinyl crate (Discogs and record shops) and the DIGGER agent. Bandcamp has no public API for fans, so the client reads the same JSON endpoints and page data the website uses.

## Decision

- `AppSource.bandcamp` adds a third segment to the source toggle, with its own sidebar (Search, Discover, Vinyl) and a `NavigationStack` of album and artist/label pages.
- `BandcampClient` (no sign-in) uses:
  - `POST /api/bcsearch_public_api/1/autocomplete_elastic` for search;
  - `POST /api/discover/1/discover_web` for Discover, with `category_id` as the format filter (2 vinyl, 3 CD, 4 cassette), `slice` `top`/`new`, `tag_norm_names`, and cursor paging;
  - album and track pages' `data-tralbum` attribute for tracks, `mp3-128` stream URLs, release date and `packages` (physical formats; `type_id` 2 is vinyl, `quantity_available` 0 is sold out), plus `<a class="tag">` for tags;
  - `/music` grids for an artist's or label's discography.
- `BandcampPlayerService` plays the `mp3-128` streams with `AVPlayer`. `PlaybackArbiter` treats Bandcamp as a source: starting one source pauses the others. While Bandcamp is the active source, `NowPlayingManager` routes media keys and transport App Intents to it, and the widget shows it.
- Nothing is bought in the app: "Buy on Bandcamp" opens the release page.

## Consequences

- Page and endpoint shapes can change without notice, like YouTube's; the parser is covered by unit tests on representative structures.
- Milestone 2 adds sign-in (collection, wishlist, following, fan feed, wishlist/follow actions). The vinyl crate and the DIGGER agent build on these models.

## Milestone 2: signed-in Bandcamp (2026-12-03)

- Sign-in runs in a `WKWebView` on its own persistent `WKWebsiteDataStore` (fixed identifier), so Bandcamp cookies never mix with the YouTube store or its cookie backup. The `identity` or `js_logged_in` cookie marks a session.
- `BandcampClient` uses an ephemeral `URLSession` that never stores cookies; the account copies the Bandcamp cookies into a `Cookie` header for `bandcamp.com` hosts only.
- The fan comes from `pageContext.identity` on the homepage (`HomepageApp` blob), with `pagedata.identities.fan` as a fallback.
- Purchases, wishlist and followed artists come from `POST /api/fancollection/1/{collection_items,wishlist_items,following_bands}` with an `older_than_token` cursor; these endpoints are public for public profiles, which is how the shapes were verified.
- Wishlist and follow use the same form posts as Bandcamp's own web code: `/collect_item_cb`, `/uncollect_item_cb` (`fan_id`, `item_id`, `item_type` a/t, `band_id`) and `/fan_follow_band_cb` (`action` follow/unfollow). A missing crumb returns `invalid_crumb` with a fresh one, which the client retries with. Nothing in Kaset can buy.

## Wishlist request shape and interactive lane (2026-12-04, B1)

The wishlist hearts reported as broken were traced to the request shape and to the throttling shared with background scans. The client now sends what Bandcamp's own page sends, built from data the app already fetches. No live account-changing request was sent to confirm it; a capture from a test account (plan Q10) is still owed and will be recorded here.

- Album and track pages carry `<meta id="js-crumbs-data" data-crumbs="{…}">`. `BandcampParser.crumbs(fromHTML:)` reads it (either attribute order) into `BandcampAlbum.crumbs`, and the first `collect_item_cb` / `uncollect_item_cb` post sends `crumb` for its endpoint. The `invalid_crumb` retry with the fresh crumb stays (up to three attempts).
- Posts go to the album's own origin when it is `bandcamp.com` or a `*.bandcamp.com` subdomain, with `Referer` set to the album URL without tracking parameters, `Origin` set to that origin, `X-Requested-With: XMLHttpRequest` and a JSON-or-script `Accept`. The cookie header is re-read from the Bandcamp data store before every post. A page on any other host (a label's custom domain, a lookalike host) posts to `https://bandcamp.com/<endpoint>` with `Origin` and `Referer` set to `https://bandcamp.com`, so the session cookie never leaves Bandcamp hosts; plain GETs attach the cookie only to the same exact host set.
- A 200 answer that is not JSON means the session was dropped: the client throws `BandcampError.signInAgain` ("Bandcamp asked you to sign in again.") and the account refreshes. A 429 or 503 reads "Bandcamp asked Kaset to slow down (HTTP …)".
- `BandcampRequestLimiter` has an interactive lane (`@TaskLocal isInteractive`). User actions (album page GET, heart and album-page wishlist, DIGGER `bandcamp_wishlist_add`, follow) run in it: they skip a throttle pause, take one reserved slot above the normal limit, are not retried on 429, and hold back new background-lane requests (Influence, community scans) until they finish. `postAction` now goes through the limiter.
- `BandcampAccount.restore()` runs at launch. A refresh that fails (for example on 429) leaves the state `unreachable(reason)` instead of `signedOut`; the sidebar offers a retry. A failed key reload keeps the previous keys, `keysLoaded` tells whether a full wishlist was ever read, edits made during a reload are merged into its result, and the wishlist key load has no 5,000-key cap. `waitUntilReady()` lets callers wait for the session and the keys before choosing collect or uncollect; it restores again after an `unreachable` refresh and retries the key load while `keysLoaded` is false. `setWishlisted(_:album:)` posts collect or uncollect from the wanted value, never from the current keys. When the keys still are not loaded, or Bandcamp is unreachable, hearts and the album page show the reason with Retry and leave the Find unchanged; the album page keeps the state the user saw when tapping, so an add never turns into an uncollect. Library, For you, Community and Influence show "Bandcamp unreachable" with Retry, and `bandcamp_wishlist_add` returns `unreachable`.
