# ADR-0056: Similar artists, labels and channels

## Status

Accepted (Agentik fork)

## Context

The fork is a digging app. Each artist, label, album and channel page should lead somewhere new: similar artists and labels on Bandcamp, similar channels on YouTube, and a personal "For you" page built from what the user bought and wishlisted.

## Decision

- **Bandcamp album pages:**
  - Recommendations come from the "If you like X, you may also like" block (`li.recommended-album`) in the album HTML that Kaset already downloads. Each entry carries its album id, artist, cover, supporters text, a fan comment and a featured-track stream (`data-audiourl`), so "Play previews" needs no extra request.
  - "Similar artists & labels" groups those recommendations by Bandcamp page (host). When the release is a compilation ("Various Artists"), the entry is shown as a label named after its subdomain.
  - "Fans who bought this" comes from `POST /api/tralbumcollectors/2/initial` (`tralbum_type`, `tralbum_id`, `reviews_count`, `thumbs_count`), the call Bandcamp's own page makes. Fan reviews (`why`) appear as quotes, and each fan opens their fan page.
- **Bandcamp artist and label pages:** "Similar artists & labels" and "Fans also bought" merge the recommendations of up to four releases.
- **Bandcamp "For you"** (signed in):
  - It takes the 8 latest purchases and 6 latest wishlist items, merges their recommendations, and ranks releases by how many seeds recommend them.
  - It leaves out releases the user owns or has wishlisted, and artists and labels the user already follows.
- **YouTube channel pages:**
  - "Similar channels" counts the channels that appear in the related videos (`next`) of the channel's first four videos. A channel is counted once per list.
  - Avatars come from cached `browse` calls for the top 12.
  - Featured channels come from `gridChannelRenderer`/`channelRenderer` shelves on the channel's home tab. That reuses the cached `browse` response of the channel page, so it costs no extra request.
- All new code lives in new files. The existing page views only host a shelf.

## Consequences

- Recommendations depend on Bandcamp's footer markup and YouTube's renderers, which are undocumented. The parsers are covered by unit tests built from real responses captured on 2026-12-03.
- An artist page costs up to four extra album requests, and "For you" up to 14. Both run in the background after the page appears.
