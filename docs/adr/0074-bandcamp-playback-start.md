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

- Every play path runs in the interactive lane (`BandcampRequestLimiter.$isInteractive`): the cover ▶, For you "Play release", a Digging find, the Influence preview, DIGGER's `play_bandcamp`, the first release fetched by Play all, and the stream URL refetch for the track being started. Interactive requests take the reserved slot, skip the 429 pause and are not retried.
- Work that is not a tap stays out of the interactive lane: the preload of the next track's URL, the rest of Play all's search for a first playable (or vinyl) release, and Play all's fill run in the normal lane, so they respect the 429 pause.
- A Digging find, the cover ▶ and DIGGER go through `DigBandcampAlbumCache` with `bypassingCooldown: true`, so a tap is never a silent no-op during the 60 s cooldown.
- For you runs its scan, its enrichment, its lazy sections and its collection lookup in the background lane, next to Influence (which replaced the follow feed, ADR-0059) and Community. Background requests run one at a time and wait while a user request is pending.

### Play all

- Releases are put in order before any page is fetched: titles A–Z / Z–A by item title, shuffle by shuffling the items, newest first in page order and oldest first in reverse page order. Inside each batch the existing date order still applies, so newest and oldest are exact within a batch and follow the page across batches.
- The first release is fetched in the interactive lane. If it has no stream (or is not vinyl, when "Vinyl only" is on), the search continues in batches of six in the normal lane, and the first match in page order plays. The Play all bar goes back to idle, so Play all and the order menu stay usable.
- The order and "Vinyl only" are read once when Play all starts; changing them during the fill affects the next run, not the queue being built.
- While the fill runs, the bar shows "Adding releases…" with a Cancel button.
- The rest is fetched in batches of six in the normal lane and appended with `BandcampPlayerService.append(_:)`. Filling stays at most 8 releases ahead of the track that plays (`BandcampReleaseQueueBuilder.lookahead`) and stops when another queue replaces it, when Play all runs again, or on Cancel. The cap of 200 releases stays.

### Stream URLs

- `BandcampStreamURLCache` keeps one URL per track id with its expiry. Every album fetched by `BandcampClient.album(at:)` and every queue handed to the player is remembered; a newer URL replaces an older one, a stale copy from an older cache does not.
- The expiry is the `ts` query parameter of a `*.bcbits.com` stream URL, read as Unix seconds. This was checked on real URLs during the For you research of 2026-12-03 (`docs/plans/wave2-specs.json`: "redirecting to t4.bcbits.com with ts=now+86400"), and the fixture in `BandcampForYouParserTests` has the same shape (`t4.bcbits.com/stream/…/mp3-128/<track id>?p=0&ts=…&t=…&token=…`). Without a plausible `ts` (other hosts, values before 2001) the URL is kept for one hour from when it was seen.
- A URL within 10 minutes of its expiry is fetched again before playback (album page, interactive) or preload (album page, normal lane). If that fails, a URL that has not expired yet is still tried.
- When an item fails, its URL is invalidated and fetched again once; if it fails again the player skips to the next track. After three failures in a row it stops and shows "This track could not be played."
- A failed preload (no URL, a failed queued item, or an item the queue refuses) is dropped and not tried again until that track becomes current; there it is refetched once like any other track.
- The live engine reports each item's failure once, even when both the item status and the failed-to-play-to-end notification fire. Each item's tag also carries an attempt number, so a late report about an earlier attempt of the same track is ignored.

### Player

- `BandcampPlayerService` drives a `BandcampAudioEngine`. The live engine wraps `AVQueuePlayer`; tests use a fake.
- Each item has `preferredForwardBufferDuration` = 10 s. The engine calls `playImmediately(atRate: 1)` once the new item is ready and likely to keep up, and keeps `automaticallyWaitsToMinimizeStalling` on for stalls mid-track.
- The next track is inserted into the queue as soon as the current one is likely to keep up, and at the latest 30 s before its end. "Next" uses the preloaded item when there is one.
- Engine events carry a tag (queue generation, index, attempt), so events from a replaced queue or an earlier attempt are ignored.
- While a new track's URL is refetched, the engine still holds the previous item, paused. The service only accepts time, keep-up and end events from the item it installed for the current track, so the old item can neither preload nor move the progress bar. Starting an item clears any queued next item, which matches the engine's `removeAllItems`.
- The service keeps the playback intent. Pause during a refetch is kept: the new item is started paused, and the play/pause control pauses rather than resumes while a start is pending.

### Measuring

- The trace stays in the code as an exception to the "remove the instrumentation" rule of AGENTS.md: it is the release-gate check for B9 (time to first audio must be measured on the installed build before B9 is called done), it is off unless the environment flag is set, and it only logs a track id and a duration.
- Launch with `KASET_TRACE_BANDCAMP_PLAYBACK=1` to log time to first audio (`Player` category, `notice` level): one line when a track loads (with "cacheHit") and one when it starts playing, with the elapsed milliseconds. The trace is off by default.
- Measure with `log stream --predicate 'subsystem == "com.sertacozercan.Kaset" AND category IN {"Player","API"}' --style compact`, five cold plays per path (cover, For you, find, Play all), idle and during a For you scan, and compare medians.

## Consequences

- A tap plays after one album page at most, even while a scan runs or after a 429. Play all on a page whose first release has no stream (or no vinyl) needs more pages, fetched in the normal lane.
- For you loads more slowly on a cold start, because its requests now run one at a time in the background lane; playback no longer waits behind it.
- Newest and oldest Play all orders follow the page order across batches instead of a global date sort.
- Stream URLs are never persisted to disk.
