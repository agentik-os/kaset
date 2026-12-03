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
