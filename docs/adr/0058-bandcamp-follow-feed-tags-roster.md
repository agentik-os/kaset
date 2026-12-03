# ADR-0058: Bandcamp "New from who you follow", clickable tags and label rosters

## Status

Accepted (Agentik fork). The "New from who you follow" page is superseded by Influence (ADR-0059); tags and label rosters stand.

## Context

The Bandcamp side of the fork lists the artists and labels a user follows, but it never shows what they released lately. Album tags are plain text, so they lead nowhere. Label pages show the label's releases but not the artists it works with.

Every request and response shape below was checked with real read-only requests on 2026-12-03. None of them changes an account, and none needs the user's cookies.

## Decision

### "New from who you follow"

- A new "Your Bandcamp" sidebar row opens the feed. It needs a signed-in fan, and shows the usual sign-in prompt otherwise.
- **Followed pages** come from `POST /api/fancollection/1/following_bands`, the call the Following page already makes. Rows come most recently followed first.
- **Release dates** come from `POST https://bandcamp.com/api/mobile/25/band_details` (`{"band_id": …}`). Its `discography` lists every release of a page with `item_id`, `item_type`, `artist_name`, `band_name`, `title`, `art_id`, `release_date` and `band_id`.
  - The `/music` grid has no dates, and an album page per release would cost far more, so the mobile endpoint is the cheapest dated source.
  - `discography` is not sorted (473 unsorted items on theBasement Discos), so Kaset sorts it by date, newest first. Entries without a date go last, in their original order.
  - On a label, `band_id` can be the artist's own account. `artist_name` can be null, and then `band_name` is used.
- **Release URLs** come from `POST https://bandcamp.com/api/mobile/25/tralbum_details` (`band_id`, `tralbum_type`, `tralbum_id`), because `band_details` has no URL. The URL can be a custom domain, so Kaset never builds one by hand. A release whose details fail is dropped. Errors arrive as HTTP 200 with `{"error": true}`.
- **Caps:**
  - 40 most recently followed pages.
  - 3 newest releases per page.
  - 4 pages fetched at a time.
  - One refresh costs up to 160 small requests, about 2.6 MB.
- **Caching:** results are kept in memory for the app session (`BandcampFollowFeed.shared`) and fill in progressively, page by page. "Refresh" reloads them. Leaving the section does not cancel a load; the load is single-flight, as `docs/common-bug-patterns.md` describes.
- **Merging:** the same release reached through a followed label and a followed artist appears once (deduped by tralbum key). The list is sorted newest first.
- **Labels:**
  - Releases dated in the future, or flagged `is_preorder`, are labelled "Pre-order".
  - Release days are formatted in GMT, the time zone Bandcamp gives them in, so a release dated 11 Dec never shows as 10 Dec west of GMT.
  - When the followed page is not the release's artist (a label follow), the card names that page.
- **No cookies:** `postJSON` gained `sendCookies`, and both mobile endpoints pass `false`. The web session cookie never goes to Bandcamp's app API.

### Clickable tags

- Album tags link to `https://bandcamp.com/discover/<slug>?from=tralbum…`, and the path holds Bandcamp's own slug: "drum &amp; bass" gives `drum-bass`, "r&amp;b/soul" gives `r-b-soul`, "hip-hop/rap" gives `hip-hop-rap`.
- Kaset reads that slug from the href (`/discover/` or `/tag/`), and falls back to `normalizedTag` for other links.
- Each tag opens Discover filtered by that tag, through the new `BandcampRoute.tag`.
- `normalizedTag` used to give `drum-&-bass` and `hip-hop/rap`, which `discover_web` answers with zero results. It now splits on every non-alphanumeric character and joins the parts with `-`.
  - Verified against `discover_web`: `drum-bass`, `r-b-soul`, `hip-hop-rap` and `são-paulo` each return results, while `drum-&-bass` and `hip-hop/rap` return none.
  - The function is idempotent on slugs, so the Discover client keeps calling it unchanged.

### Label roster

- A page is a label when `data-band.is_label` is true on its HTML. Only then does Kaset load `<band root>/artists` and show "Artists on this label" as a row of circles that open each artist page.
- `band_details.artists` has names and ids but no URL, so the roster comes from the HTML.
- Hrefs lose their `?label=…&tab=artists` query. Lazy images are read from `data-original`, and a placeholder-only image gives no picture.
- Accounts that act like labels but are not Bandcamp labels (theBasement Discos: `is_label` false, `/artists` returns 404, `band_details.artists` is empty) show no roster.

### Open questions settled

- **Cap:** the feed checks the 40 most recently followed pages, with no time window. Scanning every followed page would make a refresh with hundreds of follows cost tens of megabytes. The page says when only the latest 40 are shown.
- **Mobile API:** acceptable for the fork. If it fails, a page is skipped quietly and the rest of the feed still works. A page counts as failed when its discography fails or none of its release details can be read. If every followed page fails, the feed shows the error instead of an empty list. Cancelled requests are not logged as errors. No slower `/music` plus album-page fallback was added.
- **Label-like accounts:** hiding the row is the right call. Discography artist names would have no verified link, and Kaset never invents a link.
- **Truncated band pages:** `BandcampParser.band` still reads only the 16 server-rendered `/music` items and ignores `data-client-items`, so Play all on a big label sees 16 releases. This is pre-existing and left for a separate change.

## Consequences

- The feed depends on Bandcamp's undocumented mobile API (version 25 in the path). The parsers are covered by unit tests built from real shapes captured on 2026-12-03.
- Tag links and the roster depend on Bandcamp's album and `/artists` markup, which is also covered by tests built from real snippets.
- A label page costs one extra HTML request. Artist pages cost nothing extra.
