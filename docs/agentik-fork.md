# Agentik fork

This is `agentik-os/kaset`, a fork of [sozercan/kaset](https://github.com/sozercan/kaset) with extra features:

- YouTube channel **Play all** with sorting and a channel-only queue ([ADR-0041](adr/0041-youtube-channel-queue.md)).
- **Now Playing widget** for Notification Center and the desktop ([ADR-0042](adr/0042-desktop-widget.md)).
- **Bandcamp** as a third source: search, Discover and Vinyl by tag and format, album and artist/label pages, native playback ([ADR-0043](adr/0043-bandcamp-source.md)).
- YouTube player bar previous/next buttons.
- **One heart everywhere**: player bars, widget, Dock, AppleScript, command bar and cover hearts next to ▶ reach the service of what is playing (Bandcamp wishlist, YouTube Music or YouTube like) plus Finds; "Adding…" while pending, success only after the service answers, the real reason and Retry on failure ([ADR-0060](adr/0060-digging-memory-and-like.md), [ADR-0043](adr/0043-bandcamp-source.md)).
- Watch page links to every channel of a collaboration video; the player bar's channel name falls back to the watch page's channel.

## Following official updates

`Scripts/agentik-sync-upstream.sh` merges official Kaset into `main`, so official changes arrive while the fork's features stay:

1. fetches `upstream` (sozercan/kaset) and `origin` (agentik-os/kaset);
2. merges `upstream/main`; on a conflict it aborts the merge, changes nothing, and posts a notification naming the files;
3. builds and runs the fork's tests; on failure it undoes the merge;
4. pushes `main` to `agentik-os/kaset` (skip with `--no-push`);
5. packages the debug build and installs it into `/Applications/Kaset.app`. If Kaset is running, the build is staged and installed on the next run, unless `--install-now` is given, which quits Kaset first.

A LaunchAgent (`~/Library/LaunchAgents/com.agentik.kaset-sync.plist`) runs it every Monday at 10:00 and logs to `~/Library/Logs/kaset-sync.log`. Run it by hand with:

```bash
Scripts/agentik-sync-upstream.sh            # merge, verify, push, install or stage
Scripts/agentik-sync-upstream.sh --install-now
launchctl kickstart gui/$(id -u)/com.agentik.kaset-sync
```

Sparkle automatic updates are disabled in the fork: the official appcast would replace the fork with the official build.

## Releases and automatic updates

Installed copies check `agentik-appcast.xml` every 6 hours and update themselves. To publish what is on `main`:

```bash
./Scripts/agentik-release.sh            # build, sign, GitHub release, appcast
./Scripts/agentik-release.sh --dry-run  # build and sign only
```

The weekly sync runs it after each successful push. The signing key is in the login Keychain (account `agentik-kaset`); see ADR-0067.
