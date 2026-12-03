# ADR-0065: Quick play on covers, and downloading Bandcamp purchases

## Status

Accepted (Agentik fork)

## Quick play on covers

- On YouTube Music shelves (`HomeItemCell`), album and playlist covers show a glass play button in the corner on hover. Clicking it plays the release; clicking anywhere else on the card still opens it. The shelf's document view hit-tests the button as a separate press target, like the like control.
- The `playlistPlayAction` providers (Home, Explore, Moods & Genres, Charts) now also return an action for albums, which calls `AlbumPlaybackActions.playAlbum`.
- YouTube playlist cards show the same button. It loads the playlist with `getPlaylist(playlistId:)`, leaves Shorts out, and starts a locked queue: the playlist reuses `YouTubeChannelQueue` with a `playlist:` id, so related videos never break in.
- Bandcamp cards already work the same way.

## Bandcamp purchase downloads

- Only releases the signed-in fan has bought can be downloaded. Kaset never saves streams of releases that were not bought.
- `fancollection/1/collection_items` pages carry `redownload_urls`, keyed by `sale_item_type` + `sale_item_id`. `BandcampDownloadParser` maps them to the item's `tralbum_type` + `tralbum_id`.
- The download page's `data-blob` lists `download_items[0].downloads` by encoding (FLAC, WAV, AIFF, ALAC, MP3 320, MP3 V0, AAC, Vorbis). Lossless formats are listed first.
- A chosen link is polled through its `/statdownload/` twin (`.vrs=1`) until Bandcamp answers `result: ok`. The file is then saved to `~/Music/Kaset/Bandcamp`, which needs the `com.apple.security.assets.music.read-write` entitlement, and zips are unpacked with `ditto`.
- The response shapes follow Bandcamp's own download page as used by community downloaders, and they have not been checked against a signed-in account. The sheet always offers "Open the download page", where Bandcamp's own UI does the same job.
