# ADR-0074: Bandcamp playback starts fast

## Status

Accepted (Agentik fork). Item B9 of the master plan ("Bandcamp playback buffers very slowly", user P0, 2026-12-04). Builds on the request limiter lanes of ADR-0070 and the like routing of ADR-0060.

## Context

The read-only diagnosis of 2026-12-04 (`.build/b9-bandcamp-playback-diagnosis.md`) found that most of the delay comes before any audio code runs:

1. Play all waited for up to 200 album pages, six at a time, before it played anything.
2. Play requests shared the limiter's normal slots with For you scans (four in parallel).
3. After a 429, normal requests slept through the 10–60 s pause, then ran one at a time.
4. The interactive lane covered album pages and likes, but not the play paths.
5. The player was a plain `AVPlayer`, created the next item only when a track ended, and waited for its default buffer.
6. Signed stream URLs were cached without an expiry (queue builder) or for 6 h (For you); a dead URL stalled for ever.
7. Playing from a cover always fetched the album page again.

## Decision

### Request lanes

- Every play path runs in the interactive lane (`BandcampRequestLimiter.$isInteractive`): the cover ▶, For you "Play release", a Digging find, the Influence preview, DIGGER's `play_bandcamp`, the first release of Play all, and the stream URL refetch. Interactive requests take the reserved slot, skip the 429 pause and are not retried.
- A Digging find, the cover ▶ and DIGGER go through `DigBandcampAlbumCache` with `bypassingCooldown: true`, so a tap is never a silent no-op during the 60 s cooldown.
- For you runs its scan, its enrichment, its lazy sections and its collection lookup in the background lane, next to Influence (which replaced the follow feed, ADR-0059) and Community. Background requests run one at a time and wait while a user request is pending.

### Play all

- Releases are put in order before any page is fetched: titles A–Z / Z–A by item title, shuffle by shuffling the items, newest first in page order and oldest first in reverse page order. Inside each batch the existing date order still applies, so newest and oldest are exact within a batch and follow the page across batches.
- The first release that has a stream (and vinyl, when "Vinyl only" is on) is fetched in the interactive lane and played at once. The Play all bar goes back to idle, so Play all and the order menu stay usable.
- The rest is fetched in batches of six in the normal lane and appended with `BandcampPlayerService.append(_:)`. Filling stays at most 8 releases ahead of the track that plays (`BandcampReleaseQueueBuilder.lookahead`) and stops when another queue replaces it, when Play all runs again, or on Cancel. The cap of 200 releases stays.

### Stream URLs

- `BandcampStreamURLCache` keeps one URL per track id with its expiry. Every album fetched by `BandcampClient.album(at:)` and every queue handed to the player is remembered; a newer URL replaces an older one, a stale copy from an older cache does not.
- The expiry is the `ts` query parameter of a `*.bcbits.com` stream URL, read as Unix seconds. This was checked on real URLs during the For you research of 2026-12-03 (`docs/plans/wave2-specs.json`: "redirecting to t4.bcbits.com with ts=now+86400"), and the fixture in `BandcampForYouParserTests` has the same shape (`t4.bcbits.com/stream/…/mp3-128/<track id>?p=0&ts=…&t=…&token=…`). Without a plausible `ts` (other hosts, values before 2001) the URL is kept for one hour from when it was seen.
- A URL within 10 minutes of its expiry is fetched again (album page, interactive) before playback or preload. If that fails, a URL that has not expired yet is still tried.
- When an item fails, its URL is invalidated and fetched again once; if it fails again the player skips to the next track. After three failures in a row it stops and shows "This track could not be played." A failed preload is dropped and refetched when that track is reached.

### Player

- `BandcampPlayerService` drives a `BandcampAudioEngine`. The live engine wraps `AVQueuePlayer`; tests use a fake.
- Each item has `preferredForwardBufferDuration` = 10 s. The engine calls `playImmediately(atRate: 1)` once the new item is ready and likely to keep up, and keeps `automaticallyWaitsToMinimizeStalling` on for stalls mid-track.
- The next track is inserted into the queue as soon as the current one is likely to keep up, and at the latest 30 s before its end. "Next" uses the preloaded item when there is one.
- Engine events carry a tag (queue generation, index), so events from a replaced queue are ignored.

### Measuring

- Launch with `KASET_TRACE_BANDCAMP_PLAYBACK=1` to log time to first audio (`Player` category, `notice` level): one line when a track loads (with "cacheHit") and one when it starts playing, with the elapsed milliseconds. The trace is off by default.
- Measure with `log stream --predicate 'subsystem == "com.sertacozercan.Kaset" AND category IN {"Player","API"}' --style compact`, five cold plays per path (cover, For you, find, Play all), idle and during a For you scan, and compare medians.

## Consequences

- A tap plays after one album page at most, even while a scan runs or after a 429.
- For you loads more slowly on a cold start, because its requests now run one at a time in the background lane; playback no longer waits behind it.
- Newest and oldest Play all orders follow the page order across batches instead of a global date sort.
- Stream URLs are never persisted to disk.
