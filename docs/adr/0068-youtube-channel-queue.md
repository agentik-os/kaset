# ADR-0068: YouTube channel queue ("Play all")

## Status

Renumbered from fork ADR-0041 on 2026-12-04, because upstream also uses 0041.

Accepted (Agentik fork)

## Context

The YouTube channel page showed only the channel's Home tab. Playing a video filled "Up next" with YouTube's related videos, so skipping or reaching the end jumped to other channels. The request: one button that plays every video of a channel, and only that channel, ordered by views, likes, release date or title, ascending or descending.

## Decision

- `YouTubeClient.getChannelVideos` browses the channel with the Videos-tab params (`EgZ2aWRlb3PyBgQKAjoA`). `ChannelVideosParser` reads the selected tab's `richGridRenderer`: videos, the grid continuation, and the three sort chips (Latest, Popular, Oldest, by position because the labels are localized).
- `YouTubeChannelQueueBuilder` pages through a chip's continuation chain (capped at 80 pages) and caches each list:
  - date: YouTube's Latest / Oldest order (exact, server-side);
  - views: YouTube's Popular order, reversed for ascending;
  - title: the Latest list sorted with `localizedStandardCompare`;
  - likes: one `next` request per video (8 at a time), reading the exact count from `likeButtonViewModel`'s accessibility text.
- `YouTubePlayerService` gains a `channelQueue`. While it is set, `setUpNext` ignores related videos, `skipForward` never falls back to related videos, autoplay recovery is skipped, and a finished video advances to the next queue entry. Playing a video outside the queue, `stop()`, or the queue running out clears it.

## Consequences

- Sorting by likes costs one request per video; the builder shows progress and can be cancelled.
- If YouTube drops the sort chips, views fall back to parsing the abbreviated view counts and "oldest" to the reversed Latest list.
