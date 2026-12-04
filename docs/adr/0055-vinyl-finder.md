# ADR-0055: Vinyl finder ("Where to buy")

## Status

Accepted (Agentik fork)

## Context

The fork is a digging app. From any track on YouTube Music, YouTube or Bandcamp, a DJ wants to know whether a vinyl exists, which pressings there are, what they cost, and which record shops have them in stock. Kaset must never buy anything.

## Decision

- A `VinylQuery` (artist and title) opens the "Where to buy" sheet from:
  - a `findVinyl` control in the YouTube Music and YouTube player bars;
  - the Bandcamp player bar;
  - Bandcamp album pages.
- YouTube video titles go through `VinylQueryParser`, which:
  - splits "Artist - Title";
  - drops mix and official-video tags and catalogue tags;
  - falls back to the channel name, minus " - Topic".
- Discogs:
  - `DiscogsClient` uses the public API with a personal access token: `/database/search` with `type=release&format=Vinyl`, trying `artist`+`release_title`, then `artist`+`track`, then `q`.
  - For the first 8 pressings it calls `/marketplace/stats/{id}` to get the lowest price and the number of copies for sale, in the chosen currency.
  - The `/oauth/identity` call checks the token in Settings → Digging.
- The Discogs token is stored like the other secrets:
  - in the Keychain (`KeychainCredentialStore`) in release builds;
  - in a 0600 file in Application Support for `#if DEBUG` builds, which hang on the Keychain when ad-hoc signed.
- Record shops, verified with real requests on 2026-12-03:
  - Hard Wax (`/?find=`, HTML), Rush Hour (`/search?query=` plus the `add-to-cart` JSON for price and stock), and Clone (artist pages only) are parsed by `VinylShopParser`. Results are filtered against the query's artist and title words.
  - Juno, Deejay.de, HHV, Decks and Phonica sit behind Cloudflare or Sucuri JavaScript challenges. The sheet links to their search pages instead; Kaset does not try to get past the challenges.
- Digital stores (Bandcamp, Beatport, Juno Download, Traxsource) are search links.
- Every buy button opens the seller's page in the browser. Kaset sends GET requests only and never touches the shops' cart endpoints.

## Consequences

- Shop markup can change without notice. The parsers anchor on ids, `href` patterns and `itemprop`s rather than Hard Wax's generated class names, and unit tests cover representative markup.
- Discogs allows 60 authenticated requests per minute. One search uses at most 3 search calls plus 8 stats calls.
- A watch list for represses and new releases from followed labels builds on these clients.

## Watch list (2026-12-03)

- Labels and artists are watched by Discogs ID. `VinylWatchService` stores them in `Application Support/Kaset/vinyl-watchlist.json`.
- A check reads `/labels/{id}/releases` or `/artists/{id}/releases`:
  - sorted by year, newest first, 60 releases;
  - artist entries keep only the `Main` role;
  - only vinyl formats are kept.
- A release is a **repress** when another release with the same normalized title has an earlier year. It is **new** when its ID wasn't seen at the previous check. The first check marks everything as seen.
- Checks run when the watch list opens, if the last one is more than 12 hours old, or when the user asks. Every Discogs call goes through the shared `DiscogsRateLimiter`, 55 requests per rolling minute, and `DiscogsClient.send(method:path:parameters:body:token:)`.
- The "Where to buy" sheet can add a pressing's label to the watch list.

## Test fixtures (2026-12-04)

- The Discogs search fixture in `VinylFinderTests` is synthetic: release id `900000001`, "Synthetic Artist", "Synthetic Label", catalogue number `SYN 001`. The id is far above any id Discogs has issued, so it cannot point at a real record. It replaces id `249504`, which was invented, labelled as Ricardo Villalobos "Heike", and actually belongs to another record.
- Fixtures either come from a recorded and scrubbed live response, with the source named, or are synthetic and say so in their names. Never reuse a real-looking id for a different record.
