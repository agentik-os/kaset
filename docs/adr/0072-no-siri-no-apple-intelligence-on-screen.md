# ADR-0072: No Siri and no Apple Intelligence on screen

## Status

Accepted (Agentik fork). First part of the AI provider work; the AI tab that replaces the Intelligence tab is [ADR-0066](0066-ai-provider-tab.md).

## Context

The user's decision of 2026-12-03 is firm: "NO SIRI / NO APPLE INTELLIGENCE ... the Settings "Intelligence" tab must not use or mention Siri or Apple Intelligence" (`docs/plans/wave2-decisions.md`), restated in the master plan (principle 9, item B5, question 7: "Remove the Siri phrases and the Apple Intelligence link (yes, per your decision)").

Upstream Kaset (ADR-0033, ADR-0004, ADR-0005) ships:

- an `AppShortcutsProvider` (`KasetShortcuts`) whose spoken phrases ("Play music in Kaset", …) register the app with Siri and show those phrases in Siri and Spotlight;
- an Intelligence settings tab titled "Apple Intelligence" with an "Apple Intelligence & Siri Settings" link;
- "Apple Intelligence is not available" errors in the lyrics explanation and playlist refinement, a "Requires Apple Intelligence" tooltip, and Apple-branded command bar and error copy.

The AI provider choice (Claude Code, Codex CLI, Ollama) is not built yet, so the features still run on the on-device model through `FoundationModelsService`.

## Decision

- **Siri phrases go.** `KasetShortcuts` and `Resources/AppShortcuts.xcstrings` are deleted, and so is the call to `KasetShortcuts.updateAppShortcutParameters()`. The App Intents themselves stay: Play Music, Play Song, Play Playlist, Play Album, Play Liked Music, Play or Pause, Pause, Resume, Next, Previous, Get Current Song, Like and Dislike remain actions in the Shortcuts app and Spotlight's entity search still plays indexed playlists and albums. `Scripts/build-app.sh` now fails if App Shortcut phrases are extracted again, and `Scripts/verify-release-app.sh` fails if a packaged app carries an `AppShortcuts.strings` table.
- **The Apple Intelligence & Siri Settings link goes** (control `settings.intelligence.siriLink`, deprecated with the quote above). The tab keeps its status, Enable AI Features toggle, Command Bar section and Refresh AI Status button, with neutral copy: "AI", "the on-device AI model".
- **AI features stay reachable.** Explain lyrics (lyrics panel) and Refine (playlist header) are no longer hidden when the on-device model is unavailable: they show disabled, with the tooltip "Choose an AI provider in Settings." (the wording the plan's item B5 asks for until the provider choice lands). When the user has turned off Enable AI Features, they stay hidden as before, so a deliberate choice is not answered with a pointer to a control that does not exist yet (`IntelligenceGate`). The errors they and the command bar's queue summary show say "AI unavailable: …", "Choose an AI provider in Settings." or "AI wasn't available…" instead of naming Apple Intelligence; these strings are localized.
- **Settings status text is neutral.** The Intelligence tab describes the on-device model's state ("This Mac can't run the on-device AI model.", "The on-device AI model is currently unavailable.") without sending the user to a provider choice that is not built yet.
- `NoAppleIntelligenceCopyTests` scans the string catalog, every `.lproj` mirror and every string literal in `Sources/Kaset` (code comments and `Logger` lines excluded) for "Siri" and "Apple Intelligence", and checks that no `AppShortcutsProvider` is declared.
- The `FoundationModels` code paths and upstream file names stay so upstream merges stay small; ADR-0066 replaces the engine with the provider choice.

## Consequences

- Siri can no longer start Kaset actions by voice, and the Shortcuts app no longer lists ready-made App Shortcuts for Kaset; users build shortcuts from the same actions instead.
- Upstream changes to `KasetShortcuts.swift` or `AppShortcuts.xcstrings` will conflict on merge; resolve them by keeping the files deleted.
- Users whose on-device model is turned off no longer get a link to the system setting; the provider choice in ADR-0066 removes that dependency.
