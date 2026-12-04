# ADR-0063: Events and scenes ("Next nights" and "Scenes")

## Status

Accepted (Agentik fork), phase 1

## Context

Diggers want to know where and when they can hear the artists they listen to, and who is close to them in the scene. The wave 2 decisions of 2026-12-03 put two new rows, **Next nights** and **Scenes**, in the cross-source **Digging** section of all three sidebars, keep Resident Advisor behind an off-by-default switch, and ask for "recommendations by label and by artist, simple and pushed all the way": similar labels and similar artists, each with a one-line reason and their upcoming shows when a source has them, on Bandcamp artist and label pages and in Scenes.

Sources were checked with read-only requests on 2026-12-03:

| Source | Access | Use |
|---|---|---|
| MusicBrainz WS/2 | GET, no key, honest User-Agent, about 1 request per second, 503 when busy (seen) | On by default. Identity hub (URL reverse lookup from a Bandcamp root, url-rels to RA, Discogs and Songkick), events by artist, festival → day → stage events with `main performer` and a `time` attribute. Core data is CC0 |
| Bandcamp `mobile/25/band_details` | The same request the catalog core already sends | On by default. `shows[]` carries `venue`, `loc`, `uri` (Songkick, with `utm_*`) and an exact `utc_date`. The band page `#showography` block is the fallback when only a URL is known; its dates have no year, so the year is inferred and flagged |
| Discogs API | The existing personal token, the shared 55-per-minute `DiscogsRateLimiter` inside `DiscogsClient.send` | On when a token exists. Artist aliases, groups, members and `urls` (which often list the Bandcamp page, used as corroboration); artist releases (labels, co-credits); label details (`urls`, sublabels) and label releases (roster); release search by artist (first label of each hit) |
| Resident Advisor GraphQL `POST https://ra.co/graphql` | No auth. Terms 4.4(a) and 4.4(f) forbid automated access not authorised in writing | **Off by default.** Turning it on opens a disclosure that quotes the terms; the acceptance date is stored. Best coverage: artist upcoming and past events, line-ups with RA ids, promoters, venues with coordinates, city listings, related artists, labels |
| Shotgun, Dice, Xceed | Bot challenges, organiser-only APIs | Link-outs only ("Search tickets" menu). The Shotgun and Dice search URL formats could not be verified automatically |
| Bandsintown, Songkick API, Eventbrite, Fatsoma, Ticketmaster, setlist.fm, Skiddle | Approval, payment, removed search, undocumented or a personal key | Not used in phase 1 |

## Decision

### Placement and navigation

- `DiggingDestination` gains `.nights` and `.scenes`, so both rows appear in the Digging section of the YouTube Music, YouTube and Bandcamp sidebars.
- The Digging section is one shared row set in the Main board order for all three hosts: Finds, Crates, Next nights, Scenes, Versions, then Influence, Watch list, Community purchases and Community wishlist. `DiggingDestination.rows(for:bandcampReachable:)` is the single source; `DiggingSidebarSectionTests` pins it. Versions is a board of the finds that have a pinned Discogs record or still need "Which record?" (ADR-0062). Watch list opens in place in every host. Influence and the two Community pages read Bandcamp data and keep their Bandcamp navigation, so in the YouTube Music and YouTube sidebars those rows switch to the Bandcamp source with that page selected (`BandcampNavigator.openSection`); when the app experience forbids the Bandcamp source the rows are hidden there rather than shown dead. In-place cross-source pages for them are left to H1.
- `SceneRoute` (`artist`, `event`, `venue`, `promoter`, `label`) is one `navigationDestination` per stack: registered once at the root of the Bandcamp stack (so a Bandcamp band page can push scene pages and scene pages can push `BandcampRoute.band`), and on the Next nights and Scenes roots in the YouTube Music and YouTube hosts. Outside the Bandcamp stack, a Bandcamp link goes through `BandcampNavigator`. Browsing never ends: artist → events → event or festival line-up → other artists → their events, and artist → labels → roster → artists.
- The Bandcamp band page gets one embedded section under the existing recommendations: upcoming shows from the page, **Similar labels** and **Similar artists**, "Explore the scene" and the ticket search links. It reuses the recommendations that view already loaded. On its own the shelf uses only data already loaded or cached (recommendations, the Bandcamp roster, cached identities, Discogs lookups and events); Discogs, RA and Bandcamp show lookups run only when the user presses **More reasons** or opens "Explore the scene". "Data provided by Discogs" shows under the shelf whenever a reason comes from Discogs.

### Models and cache

- Models live in `Models/Digging/Scenes`: `SceneArtist`/`SceneArtistRef`, `SceneEvent` (one type for nights, festival editions, days and stages, linked by `parentID`/`childIDs`), `SceneFestivalEdition`/`SceneFestivalDay`/`SceneStage`/`SceneSlot`, `SceneVenue`, `ScenePromoter`, `SceneLabelRef`, `SceneEvidence`, `SceneContext`, `SceneSeed`. Dates are `SceneDay` values (local calendar days) with a `SceneDatePrecision` (`exact`, `localDay`, `localTimeOnly`, `inferredYear`, `year`), because RA and MusicBrainz give local times without a zone.
- Every event keeps one `SceneSourceRecord` per source (source, URL, fetch date). Nothing is shown that does not come from a cached source record.
- `SceneStore` is an actor that persists one JSON file, `Application Support/Kaset/Scenes/scenes.json`, with a debounced atomic write through `JSONFileStore`. It holds identities, pins and rejections, events (capped at 5,000; past events with the oldest fetch date go first), per-artist fetch marks per source, seeds, city listings and Discogs lookups. TTLs: upcoming lists 12 h, upcoming detail 24 h, past 30 days, MusicBrainz 7 days, Discogs 30 days, Bandcamp shows 24 h, city listings 6 h, seeds 12 h. Settings → Digging has "Clear scene cache…", which can keep confirmed artists. The cache is per machine; the MacBook and the Studio rebuild it on demand.

### Requests

- `SceneHTTPClient` is an actor with per-host spacing (musicbrainz.org 1.1 s; ra.co 2 s and at most 30 requests per 10 minutes; other hosts 10 s). A request whose RA slot is more than 20 s away fails as rate limited instead of sleeping, and a request cancelled while it waits gives its slot back. It retries 429 and 503 with 2, 4 and 8 s back-off, sends no cookies, and uses the honest User-Agent `Kaset/1.0 ( https://github.com/agentik-os/kaset )`. Bandcamp requests go through the shared `BandcampRequestLimiter`; Discogs requests through `DiscogsClient`.
- RA requests are POSTs of a fixed whitelist of nine `query` documents in `ResidentAdvisorQueries`. Free text (search terms, slugs) goes only in `String!` variables, the type verified on 2026-12-03; event, promoter, venue and area ids are validated integers and dates are ISO days, written as literals in the forms verified that day. A GraphQL `errors` answer with no data is reported as a parse error, not as an empty result. The client refuses any document that does not start with `query` or contains a mutation, ticketing, guest list, presale, payment or `user` field. A 401 or 403 turns RA off for the session and the page says so.
- Budgets per page: at most 12 event details per artist page, 20 Bandcamp band pages and 10 MusicBrainz identity lookups per Next nights refresh, 6 Discogs release searches for a label's roster, 2 label rosters for an artist's label mates, 6 Bandcamp show lookups for similar artists. Everything else comes from the cache.
- Nothing is written to any account: no follow, wishlist, wantlist or RSVP, and no ticket purchase.

### Identity

- Artists are keyed by a normalized name (case, diacritics and punctuation folded, " - Topic" and Discogs "(8)" suffixes dropped, "&" = "and"). The identity record pins external ids per source.
- Resolution order: a pinned mapping; MusicBrainz URL reverse lookup of the Bandcamp root (`linked`); MusicBrainz search with an exact name, accepted only with a corroboration (a url-rel equal to a known URL, or a unique best match in the known country); RA search with an exact name, accepted when RA's `bandcamp` field equals the Bandcamp root or MusicBrainz already links the slug; Discogs from MusicBrainz or RA links, or a search accepted when the Discogs artist's `urls` contain the Bandcamp root.
- A name-only match never feeds Next nights silently. A line-up slot counts for a seed only when it carries the seed's resolved or pinned id (RA slug or id, MBID, Discogs id, Bandcamp root) or the event came from the seed's own identified fetch; a slot with a rejected id never counts. A namesake slot with an id the seed does not have yet appears **Possible matches — "Is this X?"** with Confirm (pins it) and Not this artist (rejects it); both persist.
- Aliases, groups, members and real names from MusicBrainz, Discogs and RA are shown as chips with their source; merging is visible, never silent.

### Proximity ("Close in the scene", "Artists you might like from this lineup")

- `SceneProximityEngine` is pure. A context is one documented co-appearance: B2B (1.0), adjacent slot on a timed stage (0.8), same room or stage on a night (0.6), shared label (0.4), club night (0.5), festival stage-day (0.2), whole festival edition with no stage (0.05), and "listed as related" by a source (0.3, labelled as a third-party computation and never counted as an independent context).
- Weight = base × `1 / (1 + ln(max(1, n − 1)))`, n = artists in the context. Contexts are grouped by an independence key (promoter or series id, else venue + month; festival series + year; label id) and only the best context per group counts.
- Score = Σ group weights / √(N_seed × N_candidate), N = independent groups the artist appears in across the cache, at least 3. With "Hide headliners who play everywhere" (on), candidates above the 95th percentile of N whose score comes only from festival contexts are dropped.
- A candidate is shown with at least two independent contexts, or one context of base ≥ 0.8. The reason text is templated and localized from the top three contexts, and the "Why?" sheet keeps "Documented" facts apart from "Computed by Kaset".
- Cross-source duplicates (dates within one day, and the same venue name and city or coordinates under 300 m) merge into one event that keeps every source badge. Songkick ids from Bandcamp shows key their events (`sk:<id>`), so artists who list the same show share one event.

### Next nights

- Seeds: Bandcamp following (1.0), YouTube Music library (1.0), Bandcamp purchases (0.9), digging memory finds (0.8), Bandcamp wishlist (0.7), YouTube subscriptions (0.6; only auto-generated "Artist - Topic" channels, since other channels can be promoters, labels or media), YouTube Music history (0.5 + 0.1 × plays, at least 2 plays). Capped at 60, recomputed at most every 12 h or on Refresh. Each source can be turned off in Settings.
- Purchases and wishlist seeds use the Bandcamp page they are sold on together with that page's own name; digging memory finds give a Bandcamp root only for artist finds, because a release URL can sit on a label page. MusicBrainz URL lookups of a Bandcamp root are accepted only for an artist of the same name.
- Next nights and artist pages show the cached result first, then the refreshed one; event details for an artist page load after the first render.
- Fetch plan: Bandcamp shows (band details from the catalog cache first), MusicBrainz events for resolved seeds, and with RA on, batched artist searches and upcoming events (10 per request) plus city listings for home places that carry an RA area id.
- Filter by scope (My cities: city name, or radius when both sides have coordinates; My countries: country code; Anywhere) and horizon (default 60 days). Rank by the sum of matched seed weights, +0.3 for a city-listing event with two or more seeds, +0.2 for small nights. Festivals are listed apart. When RA is off a dismissible note says club nights are only partly covered, and every list names the sources searched.

### Similar labels and similar artists

- `SceneSimilarityEngine` is pure and every item carries its reasons:
  - **shared roster**: other labels where at least two of this label's artists released (the artist's Discogs releases when the id is known; otherwise a Discogs release search by name that counts only hits credited exactly to that name, without a Discogs number, and only when there are at least two);
  - **co-release**: artists credited together with this artist on a Discogs release;
  - **recommendation overlap**: sellers that come back in Bandcamp "fans also bought" recommendations of this page, counted;
  - **shared scenes**: the proximity engine's "Close in the scene" result with its reason;
  - **label mate**: artists on this artist's two main labels (shown only together with another reason);
  - **listed as related** by RA;
  - for artists, labels where at least two of the similar artists released.
- One line per item shows the strongest reason and "+N more"; the "Why?" sheet lists all of them. Upcoming shows come from the cache and from the Bandcamp shows of up to six similar artists; label showcases match event titles or promoters with the label name.
- `SceneRoute.label` opens `SceneLabelView`: Discogs label (resolved through the label's Bandcamp URL in its Discogs `urls`), roster by release count, sublabels and parent, latest releases, upcoming label nights, similar labels and artists.

### AI

The DIGGER scene tools are `scene_search`, `scene_artist` (events, scene neighbours, similar artists and labels), `scene_label` and `scene_next_nights` (ADR-0064). They return only engine results with their evidence and reasons, through the same caches and source switches as the pages.

## Consequences

- Without RA, club nights are thin: MusicBrainz upcoming coverage is sparse and Bandcamp shows exist only where artists linked Songkick. The UI says so.
- Markup and GraphQL can change without notice. The parsers are covered by fixtures trimmed from the responses captured on 2026-12-03.
- RA stays a user decision with a terms risk; it is off by default, low volume, cached, and turns itself off on refusal.
- Common names (Shed, Midland) can still collide. Corroboration rules and the Possible matches list make a wrong merge visible and reversible.
- Discogs requests share the 55-per-minute budget with the vinyl finder and the watch list.
- Phase 2: Skiddle (needs a key fixture), per-club adapters the user picks (Berghain verified), festival JSON-LD enrichment, YouTube Music and YouTube artist-page shelves and API explorer probes.
