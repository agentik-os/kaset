# Agentik fork

This is `agentik-os/kaset`, a fork of [sozercan/kaset](https://github.com/sozercan/kaset) with extra features:

- YouTube channel **Play all** with sorting and a channel-only queue ([ADR-0068](adr/0068-youtube-channel-queue.md)).
- **Now Playing widget** for Notification Center and the desktop ([ADR-0069](adr/0069-desktop-widget.md)).
- **Bandcamp** as a third source: search, Discover and Vinyl by tag and format, album and artist/label pages, native playback ([ADR-0070](adr/0070-bandcamp-source.md)).
- **Fast Bandcamp starts**: every ▶ uses the interactive request lane, Play all plays the first release at once and appends the rest, stream URLs are cached by track until their expiry and refetched once on failure, and the next track is preloaded ([ADR-0074](adr/0074-bandcamp-playback-start.md)).
- YouTube player bar previous/next buttons.
- **One heart everywhere**: player bars, widget, Dock, AppleScript, command bar and cover hearts next to ▶ reach the service of what is playing (Bandcamp wishlist, YouTube Music or YouTube like) plus Finds; "Adding…" while pending, success only after the service answers, the real reason and Retry on failure ([ADR-0060](adr/0060-digging-memory-and-like.md), [ADR-0070](adr/0070-bandcamp-source.md)).
- Watch page links to every channel of a collaboration video; the player bar's channel name falls back to the watch page's channel.
- No Siri phrases and no Siri or Apple Intelligence copy on screen; Explain lyrics and Refine show disabled with a setup message when the chosen AI provider needs setup, and stay hidden when the user turned AI features off ([ADR-0072](adr/0072-no-siri-no-apple-intelligence-on-screen.md)).
- Settings → AI replaces the Intelligence tab: one provider choice shared with DIGGER (Claude Code subscription, ChatGPT / Codex subscription, local Ollama with Get Ollama / Open Ollama / Install Qwen, or Grok Bot + DIGGER with an in-app fallback). The ⌘K command bar, Explain lyrics, playlist Refine and queue analysis run on it with structured JSON answers; the upstream FoundationModels code stays compiling but unused ([ADR-0066](adr/0066-ai-provider-tab.md)).
- DIGGER acts on its own by default (user answer to Q6, 2026-12-03: "Yes, within limits + Undo"): likes, Bandcamp wishlist adds and follows within daily quotas (30 / 15 / 10, plus 3 playlists), each with Undo in the toast and the activity log, never buying; Settings → DIGGER lowers the quotas or switches to Ask first ([ADR-0064](adr/0064-digger-digging-tools-and-codex-engine.md)).
- **Which record?** version check and an optional Discogs wantlist action ([ADR-0062](adr/0062-version-check-and-discogs-wantlist.md)).
- **Next nights** and **Scenes** in the Digging section, with similar labels and artists ([ADR-0063](adr/0063-events-and-scenes.md)).
- **DIGGER** digging tools (memory, Influence, For you, versions, scenes, follow), data chores on Ollama, the Codex engine, and likes, wishlist adds and follows on its own within daily quotas with Undo ([ADR-0064](adr/0064-digger-digging-tools-and-codex-engine.md)).

## Following official updates

`Scripts/agentik-sync-upstream.sh` is frozen until plan item E4: run with no options it logs "frozen until E4" and changes nothing. With `--merge` it merges official Kaset into the local `main`, so official changes arrive while the fork's features stay:

1. fetches `upstream` (sozercan/kaset) and `origin` (agentik-os/kaset);
2. merges `upstream/main`; on a conflict it aborts the merge, changes nothing, and posts a notification naming the files;
3. builds and runs the fork's tests; on failure it undoes the merge;
4. with `--push` only, pushes `main` to `agentik-os/kaset` and publishes a fork release;
5. with `--install` only, packages the debug build and installs it into `/Applications/Kaset.app`. If Kaset is running, the build is staged and installed on the next run with `--install`, unless `--install-now` is given, which quits Kaset first.

`--merge` refuses to start unless the writer lock (`~/.agentik/kaset-writer.lock`, plan item P0-4, ADR-0073) names the running session in `KASET_WRITER_SESSION`. Take it with `Scripts/agentik-writer-lock.sh acquire --session <id>`, see who holds it with `status`, and give it back with `release`; a lock older than 12 hours can be taken over only with `--force`. Even with `--merge` the script pushes nothing and installs nothing unless asked. `--dry-run` reports how many official commits are new; it adds no remote and moves no ref.

The weekly LaunchAgent (`~/Library/LaunchAgents/com.agentik.kaset-sync.plist`, Mondays at 10:00, log in `~/Library/Logs/kaset-sync.log`) is unloaded and disabled while the takeover plan runs (plan item A6): the plist is kept, and upstream merges are done by hand until the release pipeline (plan item E4) replaces it. Disabled means a login does not load it again; if it ran anyway, the default run does nothing. Run the script by hand with:

```bash
Scripts/agentik-sync-upstream.sh --dry-run          # report only
Scripts/agentik-sync-upstream.sh                    # frozen: logs and exits
Scripts/agentik-sync-upstream.sh --merge            # merge and test locally, no push, no install
Scripts/agentik-sync-upstream.sh --merge --push --install   # the old weekly behaviour
launchctl bootout gui/$(id -u)/com.agentik.kaset-sync                                     # unload (done 2026-12-04)
launchctl disable gui/$(id -u)/com.agentik.kaset-sync                                     # keep it off after login (done 2026-12-04)
launchctl enable gui/$(id -u)/com.agentik.kaset-sync                                      # at E4: allow it again
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.agentik.kaset-sync.plist      # load again
```

Sparkle automatic updates are disabled in the fork: the official appcast would replace the fork with the official build.

## Releases and automatic updates

Installed copies check `agentik-appcast.xml` every 6 hours and update themselves. To publish what is on `main`:

```bash
./Scripts/agentik-release.sh            # build, sign, GitHub release, appcast
./Scripts/agentik-release.sh --dry-run  # build and sign only
```

`agentik-release.sh` (but not `--dry-run`) refuses to run unless this session holds the writer lock (`KASET_WRITER_SESSION`, ADR-0073), and its refusal names the owner.

The sync script runs it after a successful push with `--push`. The signing key is in the login Keychain (account `agentik-kaset`); see ADR-0067.

## Plans

Plans, specs, decisions and handover notes live in [docs/plans/](plans/README.md), each with an authorship note. The plan of record is [digger-master-plan.md](plans/digger-master-plan.md).
