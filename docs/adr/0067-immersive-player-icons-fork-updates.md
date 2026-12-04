# ADR-0067: Immersive player, Lucide sidebar icons, and fork auto-updates

## Status

Accepted (Agentik fork)

## Immersive player

- `ImmersivePlayerPresenter.shared.toggle(source:)` opens the full-screen player for the given source, or for the playing source when `source` is nil:
  - Bandcamp opens the new `BandcampImmersivePlayerView`;
  - YouTube opens the existing full view (`YouTubeVideoWindowController.toggleFullView`);
  - YouTube Music opens the existing Now Playing view.
- ⇧⌘F in the Playback menu calls it. `KasetApp` registers the handlers at launch, so player-bar buttons can call the presenter directly.
- The Bandcamp view shows only the cover over a blurred backdrop.
  - Moving the pointer shows a glass control panel (title, seekable timeline, transport, volume, Where to buy) and a close button. After 2.5 s without activity they fade out and the cursor hides.
  - An Up Next side panel (`Q`) lists the queue, and clicking a track plays it.
  - Keys: Space plays or pauses, ←/→ seek 10 s, Esc closes, and double-clicking the cover also closes.

## Sidebar icons

- `KasetSidebarRow`, used by all three sidebars, and the source toggle draw icons through `KasetIcon`. It maps the SF Symbol names the sidebars already use to bundled Lucide SVGs: `Resources/Lucide`, stroke 1.75, ISC license in `LUCIDE-LICENSE.txt`.
- An icon without a mapping falls back to its SF Symbol, so callers keep passing symbol names.
- Rows use a fixed 20 pt icon column, 16 pt icons, secondary tint, the accent colour when selected, and 13 pt labels.

## Fork auto-updates

- Fork builds read the Sparkle feed from `agentik-appcast.xml` on `agentik-os/kaset` main, a file upstream never touches. Each update is verified against the fork's own EdDSA public key.
  - The private key lives only in the release Mac's login Keychain, under the account `agentik-kaset`.
  - Automatic checks run every 6 hours, and updates install automatically.
- `CFBundleVersion` is `git rev-list --count HEAD`, so every build of the same commit carries the same number. A build installed locally by the weekly sync is never older than the matching release, so it doesn't update over itself.
- `Scripts/agentik-release.sh`:
  - builds the same debug configuration the fork installs, zips and signs it;
  - publishes a GitHub release tagged `agentik-<build>`;
  - prepends the item to the appcast and pushes it.

  `Scripts/agentik-sync-upstream.sh` runs it after each successful weekly push.
- Builds are ad hoc signed. The first install needs a right-click → Open, and later updates come through Sparkle.

## Player bar entry points (2026-12-04)

- The Bandcamp player bar gains a Full Screen Player button that calls `ImmersivePlayerPresenter.shared.toggle(source: .bandcamp)`.
- The YouTube player bar's existing Full view button now goes through `ImmersivePlayerPresenter.shared.toggle(source: .video)` (configuring the presenter's video handler if the Playback menu has not done so yet), so the menu item, `⇧⌘F` and both bars share one path. Its behaviour, customization key (`.fullView`) and accessibility identifier are unchanged.
