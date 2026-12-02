# ADR-0043: Bandcamp as a third source

## Status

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
