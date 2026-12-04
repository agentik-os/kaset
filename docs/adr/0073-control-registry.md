# ADR-0073: Control registry and the single-writer lock

## Status

Accepted (Agentik fork). Plan items T5 and P0-4 of `docs/plans/digger-master-plan.md`. The plan names this ADR "0070"; the lead fixed the number at 0073 because 0070 went to the renumbered Bandcamp ADR.

## Context

The user asked for every button and function to be tested and for no feature or button to be removed ("test every button and function", "no feature or button deleted"; plan principles 3 and 5). Section 3 of the master plan lists 409 checklist rows from the control inventory, but a list in a plan does not stop a change from dropping a control, and nothing tied a control to the test that proves it works.

The plan's principle 1 ("one writer") was also only a promise: two sessions committed to `main` and installed the app at the same time on 2026-12-03.

## Decision

**Control registry.** `Tests/ControlRegistry/controls.json` lists every user-facing control: menu items, shortcuts, Dock items, toolbar buttons, sidebar rows, context-menu items, settings controls, player-bar, full-screen, mini and immersive player controls, page controls, the widget, URL routes, media keys, App Intents, AppleScript commands and kasetctl verbs. It is seeded from section 3 of the master plan (each row expanded to one entry per control) and completed by the scan below; it has 1,174 entries.

Each entry has an `id`, `label`, `area`, `surface`, `priority` (P0 to P3, as in plan section 4.2), a `code` reference (file and, where useful, a symbol), and a `status`:

- `active`: the control exists and has a `proof` (test file, test function, `asserts: presence|effect`, tier). P0 and P1 controls count as active only with an `effect` proof (principle 5).
- `known-gap`: no sufficient proof yet, or the control is planned but not built (`planned: <item>`). It must give a `gapReason`, the `targetItem` that closes it (mostly T7 and T8) and a `waiverUntil` date.
- `deprecated`: removed on the user's written decision, quoted verbatim (`userQuote`, checked against `quoteSource`), with the ADR and a proof that it stays removed. The only deprecated controls are the Siri ones from ADR-0072: `settings.intelligence.siriLink` and the nine App Shortcut phrase sets `ytm.appShortcuts.*`. They close plan item B5 on the registry side. Plan item B6 (localize every menu and NSMenu title) has only its registry part here, the `titlesAreLocalized` lint over the rows that carry `titleKeys`; its French UI run is still open.

Optional fields bind entries to code: `titleKeys` (localized titles), `shortcut` with `shortcutScope`, `duplicateOK` and `shortcutSource`, `accessibilityId`, `sdefCommand`, `kasetctlVerb`, `appIntent`, `playerBarControl`, `sidebarItem`, `diggingDestination`, and `renamedFrom` for a control that moved.

`ControlRegistryTests` (Swift Testing) enforces:

- ids are unique and well formed; each status carries what it needs; no waiver has expired;
- every code reference and every proof resolves (the test function exists);
- active P0 and P1 controls have effect proofs, and an effect proof shared by more than four controls must be a parameterized Swift Testing test (`arguments:`) that runs each case; a proof that only parses arguments or calls the shared tool behind a scripted entry point counts as `presence`, so those P0 entry points stay known gaps for T8;
- shortcuts are unique per scope unless every holder is `duplicateOK`;
- shortcuts in both directions, per file: every `.keyboardShortcut` and every `.onKeyPress` key (`keys:` lists and `characters:` sets included) must be registered, and every registered shortcut must still be in its file. An omitted `modifiers:` means Command, as in SwiftUI; only `.cancelAction` and `.defaultAction` count as the plain Escape and Return dialog keys. A shortcut handled elsewhere names its `shortcutSource` (`onSubmit`, `onExitCommand`, `keyMonitor`, `system`, `planned`), and the file must contain that handler. A mutation test deletes a shortcut from a copy of the sources and expects the check to fail;
- menu titles in both directions: every menu and Dock title must be registered, and every `titleKeys` entry of a `menu` or `dock` row must still be a menu or Dock title (a mutation test removes one);
- completeness against the code: every command in `Kaset.sdef`, every `KasetctlArguments.verbs` entry, every App Intent and widget intent, every `PlayerBarControl` and `YouTubePlayerBarControl` case, every `NavigationItem`, `YouTubeNavigationItem`, `BandcampSection` and Digging sidebar row of the three hosts, every `AccessibilityID` constant (or a listed non-control), and every view file that declares a `Button`, `Menu`, `Toggle`, `Picker`, `Slider`, `Stepper`, context menu or `NSMenuItem` (shared building blocks are listed in `sharedControlFiles` with a reason);
- every registered title exists in `Localizable.xcstrings` with a French value and in all 17 non-English `.lproj` mirrors;
- deprecated controls stay out of the sources and the catalog;
- no orphans: `Tests/ControlRegistry/baseline-ids.txt` holds every id ever registered, so a control can only leave `controls.json` with a `renamedFrom` successor (or a written user OK recorded in this ADR), and a new control must be added to both files.

**Single-writer lock.** `Scripts/agentik-writer-lock.sh acquire|release|status|check` keeps `~/.agentik/kaset-writer.lock` (override with `KASET_WRITER_LOCK`). The first line is the holding session id (`--session` or `KASET_WRITER_SESSION`), followed by `acquired=<epoch>`, host and pid. A second session is refused with the owner's name (exit 3). A lock older than 12 hours (`KASET_WRITER_LOCK_STALE_HOURS`) is stale; another session may take it over or remove it only with an explicit `--force`, and `--force` never overrides a fresh lock. Creation is atomic (hard link of a temporary file), and `acquire` and `release` run behind a short mutex (`<lock>.mutex`, a directory created with `mkdir`, cleared if a crashed holder left it for 30 seconds), which re-reads the owner and age before a refresh, a `--force` takeover or a release; two sessions taking over a stale lock at once get one winner. `Scripts/agentik-sync-upstream.sh --merge` and `Scripts/agentik-release.sh` (except `--dry-run`, which publishes nothing) ask `check` and refuse, naming the owner, when the lock is missing or held by another session. `Scripts/build-app.sh` only builds into `.build/app` and prints a copy hint; it installs nothing, and a script test fails if an install step appears there without asking the lock.

**Report.** `Scripts/verify/registry-report.py` renders the registry as a priority-by-status matrix plus one row per control (evidence and target) in Markdown, JSON and HTML under `.build/control-report/`.

## Consequences

- A change that removes a control, a shortcut, a menu title, a script command or a sidebar row fails CI until the registry records a move or a deprecation with the user's quote.
- New controls cost two lines (registry and baseline) plus strings in 17 locales.
- At this commit 350 controls are active (314 with an effect proof), 814 are known gaps with a reason and a waiver until 2027-03-31, and 10 are deprecated. Most gaps are menus, context menus, player bars and pages whose effect needs the UI suites of T7, and scripted entry points that need T8.
- The Bandcamp sidebar rows, the Bandcamp player bar (except the timeline, which `PlayerBarProgressLane` gives no identifier) and the YouTube volume slider now have accessibility identifiers bound to their rows.
