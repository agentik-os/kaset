# ADR-0069: Now Playing widget (Notification Center and desktop)

## Status

Renumbered from fork ADR-0042 on 2026-12-04, because upstream also uses 0042.

Accepted (Agentik fork)

## Context

The request: a widget for the Notification Center and the desktop showing the cover, with next, like, subscribe and volume controls, built into the fork.

## Decision

- New SwiftPM targets: `KasetWidgetKit` (shared snapshot model, store paths, action names) and `KasetWidget` (the WidgetKit extension, small/medium/large). `build-app.sh` packages it as `Contents/PlugIns/KasetWidget.appex` (`com.apple.widgetkit-extension`), extracts its App Intents metadata the same way as the app's (ADR-0033), and signs it with `KasetWidget.entitlements`.
- Data: `KasetWidgetBridge` observes `PlayerService` and `YouTubePlayerService`, follows the same music/video routing as the media keys, and writes `now-playing.json` plus `artwork.jpg` to `~/Library/Application Support/Kaset Widget/`, then reloads the widget timeline. The app holds a read-write and the widget a read-only home-relative temporary-exception entitlement for that folder. An App Group would need a team-prefixed identifier; this works with ad-hoc and Personal Team signing alike.
- Actions: the widget's buttons run widget-local App Intents that post a distributed notification (`com.agentik.kaset.widget.<action>`, no `userInfo`, which sandboxed senders may post). The bridge routes them: play/pause, next and previous through `AppIntentsBridge.sendTransportCommand` (the media-key path, so a channel queue is respected), like through the YouTube rating or the YouTube Music like, subscribe through `YouTubeClient.setSubscribed` on the channel the `next` endpoint reports for the current video, volume in 10 % steps.

## Consequences

- The widget shows "Nothing playing" when Kaset is not running; its buttons do nothing until Kaset runs.
- Interactive widget buttons may need the app to be signed with an Apple Development certificate (free Personal Team) on some macOS versions, like the app's own App Intents (ADR-0033).
