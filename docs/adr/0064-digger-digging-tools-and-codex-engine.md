# ADR-0064: DIGGER digging tools, data chores and the Codex engine

## Status

Accepted (Agentik fork)

## Context

ADR-0057 gave DIGGER one tool set and three engines (Grok Bot, Claude through the helper, Ollama). Since then the fork added the digging memory and the single Like control (ADR-0060), Influence and the shared catalog core (ADR-0059) and For you v2 (ADR-0061). The user's wave 2 decisions of 2026-12-03 say:

- DIGGER may read all app data, Bandcamp data and the digging memory included, but not the private "why" notes unless the user allows it.
- DIGGER may act on its own (play, open, sort, like or wishlist) under the confirmation rules of ADR-0057. It never buys, never deletes without confirmation and never posts as the user.
- Full write autonomy (DIGGER likes, follows and wishlists on its own within daily quotas, with Undo, never buying) was open question Q6 of the master plan. It first shipped switched off. On 2026-12-03 the user answered Q6: "Yes, within limits + Undo" (recorded in `docs/plans/wave2-decisions.md`), so autonomy is now on by default (see below). The user also answered (15:59) that AI may process Bandcamp data ("open source project, we do what we want"), which removes the "no Bandcamp data to any AI engine" restriction of ADR-0059 and ADR-0061.
- A fourth engine: OpenAI through the Codex CLI and the user's ChatGPT plan, never an API key.
- Data chores (ranking, dedup, tagging, summaries) should be able to run on the local model.

## Decision

### Tools

Seven tools join `DiggerTool`, the argument parser, `kasetctl`, the AppleScript `digger tool` command (which already takes any tool name), the prompts and the paste block:

- `memory_search`: finds and crates, through `DiggingMemoryStore.agentSearch` and `agentCrates`. Notes are included only when "Share my private notes (why) with DIGGER" is on; the result says so in `notesIncluded`.
- `memory_save`: one target out of `find_id` (adds a DIGGER note), `from_now_playing`, `url` or `video_id`, plus a required `reason` (≤ 500 characters) and `source` (≤ 300). URLs must be https on Bandcamp (validated like every Bandcamp URL), YouTube, YouTube Music or Discogs. A Bandcamp URL is read with `BandcampClient` to fill in artist and title; video and Discogs URLs need a `title`. New finds go through `agentCapture`, so they are marked as DIGGER suggestions with the engine name and never change liked, verdict, acquisition or the user's notes.
- `crate_suggest`: pending suggestions for an existing crate or a new one, 1 to 25 find ids. The user accepts or dismisses each one.
- `like_current`: no arguments. It resolves what is playing (Bandcamp, YouTube Music or YouTube), gets approval (see "Autonomy within daily quotas" below), checks that the same track is still playing, then calls the same `DiggingLikeController` path as the player bar ♥. It only likes: a liked track answers `already_liked`, and there is no unlike tool. The success check reads the captured track, not whatever plays after the request, so a track change during the wishlist request cannot turn a like into a failure. The answer is `liked` only when an account changed (the release is in the Bandcamp wishlist, or the YouTube like went through); a release already in the Bandcamp collection, a signed-out like or an unreachable Bandcamp answer `saved_to_memory`, and a like already being sent for the same release answers `pending`.
- `influence_list` and `foryou_list`: read `BandcampInfluenceModel.shared` and `BandcampForYouModel.shared`, the same models as the pages, so every Bandcamp request still goes through the shared limiter, caches and listening log. If nothing is loaded, the tool starts a load and waits up to 150 seconds in total, then answers with what is ready and `status: loading` while the load goes on. The deadline covers the whole wait, including the influence suggestions that `BandcampInfluenceModel` loads after its phase is already `loaded`, so the tool stays inside its 180-second Apple Event timeout. `refresh` is ignored, with a `note` in the answer, while a load is running or when the list is less than 10 minutes old, so agent loops cannot reset the per-load request budgets of For you and Influence. Influences come with their evidence as plain reasons. There is no follow tool.
- `data_chores`: see below.

Six more tools came once the version check (ADR-0062) and the scenes explorer (ADR-0063) were merged:

- `version_check`: artist and title (default: the current track, through the same capture candidate as the player bar), a format filter (`all`, `vinyl`, `cd`, `digital`) and a limit. It runs `VersionCheckModel.search()` headless, with the same Discogs client, rate limiter, release budget and cache as the "Which record?" sheet, and answers the candidates ordered by verdict (`exact`, `likely`, `other_version`, `not_on_release`, `unchecked`) with the matcher's reasons, the ambiguity sentences and the existing pin. It never pins and never adds to the Discogs wantlist. Without a token it answers `needs_token` and sends nothing; after a 429 it answers `rate_limited` with what was checked.
- `scene_search`: artists (with the MusicBrainz id, Resident Advisor slug, Discogs id or Bandcamp URL of the source that found them), labels, venues and promoters, through `SceneRepository.search`.
- `scene_artist`: name plus optional ids from `scene_search`. The same `artistPage`, `enrichedArtistPage` and `similar` calls as the Scenes artist page: labels, upcoming and past events with their sources, artists close in the scene with the proximity reason, similar artists and labels with reasons.
- `scene_label`: name plus optional Discogs id or Bandcamp URL. `labelPage` and `similar` as on the label page: Discogs id, roster with release counts, recent releases, showcases, similar labels and artists with reasons.
- `scene_next_nights`: reads `NextNightsModel.shared`, the model behind the Next nights page, with the same wait-and-refresh rules as `influence_list` (150-second deadline, `refresh` ignored while loading or when less than 10 minutes old). Each night carries the match reason. Without home places it says so.
- `bandcamp_follow`: follows the Bandcamp artist or label of an artist, label or release URL through `BandcampAccount.toggleFollow`, only ever to follow (it reads the state first and again after approval). It answers `followed`, `already_following`, `declined` or `not_signed_in`.

The scene tools pass every request through the scenes explorer's caches, TTLs and source switches, so Resident Advisor is read only when the user turned it on.

### Write scopes instead of one mutating flag

`DiggerTool.isMutating` was a single boolean that only the wishlist tool set. It is now derived from `writeScope`:

- `account`: `bandcamp_wishlist_add`, `like_current` and `bandcamp_follow`. They pass through the autonomy gate below; `requiresConfirmation` stays true because the alert is still the path past a quota, and the tool waits up to 300 seconds for the user. Alerts are serialized in `DiggerConfirmation`.
- `local`: `memory_save` and `crate_suggest`. Reversible writes to the user's own memory, without an alert, controlled by the "Let DIGGER add suggestions" switch.
- `none`: everything else.

`kasetctl tools` and the MCP tool list publish `writes` and `confirmation`. `DiggerToolSchemaTests` pins the exact sets, so a new account write cannot appear without a test change. The forbidden-verb test bans buy, pay, order, unfollow, unlike, remove, delete, edit and post; "follow" left that list with the user's decision.

### Autonomy within daily quotas (on by default since the Q6 answer)

ADR-0057 said there is no way to skip the wishlist alert. Plan C4 step 4 kept that alert until the user answered Q6 (full write autonomy). The user answered on 2026-12-03: "Yes, within limits + Undo". `DiggerAutonomy` therefore defaults to acting on its own:

- One choice in Settings → DIGGER → Act on its own, "When DIGGER wants to like, wishlist, follow or make a playlist": **On its own, within daily limits** (the default, `DiggerAutonomy.enabledByDefault`) or **Ask first** (the ADR-0057 alert for every write). It is stored under the existing key `diggerAutonomyEnabled`, so a user who had switched it off before keeps Ask first. Four daily quotas: 30 likes, 15 wishlist adds, 10 follows and 3 playlists, each editable from 0 to 200; a quota of 0 brings back the alert for that action. No playlist tool exists yet, so the playlist quota is in place for when one lands and is not consumed today. Counters are per calendar day in Europe/Madrid (requirement MCP-18), whatever the Mac's time zone, and stored in UserDefaults; they reset at Madrid midnight.
- Autonomy belongs to DIGGER, not to every local process. Only callers with an engine name skip the alert: the panel engines and the `claude`, `codex` and `grok` clients of `kasetctl`/MCP. A plain `kasetctl` call, an AppleScript `digger tool` call (origin `script`) or any unnamed external caller always gets the ADR-0057 alert, even with the switch on and quota left, and uses no quota.
- Each account write first tries to reserve one unit of its quota. Within the quota the write happens without an alert and Kaset shows an Undo toast in the shared toast host: a like offers Undo that unlikes it (only while the same track is still the like target, so a later track is never unliked by mistake); a wishlist add offers Undo that removes the release; a follow offers Undo that unfollows.
- Every autonomous write is also logged in the DIGGER activity log (`DiggerActivityLog`) with the same Undo: the tool card shows an **Undo** button, and "Undone" once it ran. The toast and the card share one `DiggerUndoAction`, so the undo runs at most once whichever is used; a failed undo can be retried. The entry is found through a task-local id set by `DiggerToolbox.execute`. The tool's answer carries a `message` saying it acted on its own and how much of today's quota is used, so the agent can tell the user.
- Past the quota, or with the switch off, the ADR-0057 alert is shown, with Cancel as the default button. A declined alert still answers `declined`.
- A reserved unit is given back when nothing changed: the track changed, the item was already liked, wishlisted or followed, or the request failed. The refund names the day it was charged to, so a write reserved before midnight and refunded after it leaves the new day's counter alone.
- There is still no tool to buy, unfollow, unlike, remove from a wishlist, delete or post. Undo stays a user action in Kaset.

### Data chores on the local model

`DiggerChores` (in DiggerKit) holds both paths. The built-in path is deterministic: goal-word ranking, artist, title and version identity for duplicates (case and accents ignored; inside brackets only noise such as Original Mix, Remastered, years or Official Video is dropped, so a remix, a dub or an edit stays a different record), tag counts and a short factual summary. The Ollama path sends the list with `format: "json"`, no tools and `think: false`, a shape checked against Ollama 0.40.19. The answer is validated: refs that were not in the list are dropped, unranked items are appended in their original order, duplicate groups need two known refs, and anything unusable falls back to the built-in result with a note. The result names the engine (`ollama:<model>` or `builtin`).

The tool is open to every engine, so Grok, Claude or Codex can hand long lists to the Mac instead of reasoning over them in the cloud. "Run data chores on Ollama" (Settings → DIGGER, on by default) turns the local path off. Chores never include the private notes.

### OpenAI through the Codex CLI

- `KasetDiggerHelper` gets a `CodexRunner` next to `ClaudeRunner`. The chat request carries `engine` (`claude` by default, so older messages still decode) and an optional `codexModel`. The helper runs one chat at a time across both runners.
- Subscription only. Before each chat the helper runs `codex login status` (it prints to stderr) and requires "Logged in using ChatGPT". `OPENAI_API_KEY`, `CODEX_API_KEY`, `OPENAI_BASE_URL`, `OPENAI_ORG_ID`, `OPENAI_PROJECT_ID` and `CODEX_ACCESS_TOKEN` are removed from the child environment, which is rebuilt from a short allow-list anyway.
- Tool access. Codex 0.173's `codex exec` has no allow-list for shell commands like Claude Code's `--allowedTools`: execpolicy rules only add allow or forbid decisions for given prefixes, and unmatched commands still run in the sandbox. So the helper turns the shell off (`--disable shell_tool`), turns off every other built-in tool surface that 0.173 enables by default with `-c features.<name>=false` (apps, i.e. the ChatGPT connectors served as `codex_apps`, plugins, remote_plugin, tool_suggest, skill_search, image_generation, view_image, multi_agent, multi_agent_v2, browser_use, browser_use_external, computer_use, in_app_browser, standalone_web_search, memories, hooks and goals) plus `web_search="disabled"`, and gives Codex Kaset's tools over MCP instead: `-c mcp_servers.kaset.command=<kasetctl> -c mcp_servers.kaset.args=["mcp"]`, with `default_tools_approval_mode="approve"` (without it, `approval_policy="never"` rejects every MCP call) and a 330-second tool timeout for the confirmation alerts. It also passes `--ignore-user-config` and `--ignore-rules` (the user's MCP servers, profiles and rules stay out; auth still comes from `CODEX_HOME`), `--skip-git-repo-check`, `sandbox_mode="read-only"` and `approval_policy="never"`, and runs in an empty `Kaset DIGGER/codex` folder. The DIGGER prompt goes in `developer_instructions`. A verified run with these flags showed no shell tool to the model, answered "no local shell tool was available" to `ls /`, and completed the MCP call. A second check on 2026-12-03 compared the tool list the model reports: without the feature overrides it had `web.run`, `image_gen`, `view_image`, the goal tools and `request_plugin_install`; with them those were gone and an MCP call to a stdio server named `kaset` still completed. The `-c features.` form is used instead of `--disable` because `--disable` fails with "Unknown feature flag" on a Codex that lacks one of the names, while unknown `features.` keys are ignored. Codex 0.173 still keeps `apply_patch` (blocked by the read-only sandbox), MCP resource reads, the code-mode `exec` wrapper and sub-agent spawning; `code_mode_host=false` would also cut off MCP calls, so it stays on.
- The helper watches the `--json` stream as a second line of defence. Any `command_execution`, `file_change`, `web_search` or other non-Kaset item, or an MCP call to another server, is reported as a blocked command and stops the run, mirroring the Claude `system/init` check.
- `kasetctl mcp` is a small MCP stdio server in DiggerKit (`DiggerMCPServer`): `initialize`, `ping`, `tools/list` (schemas plus `readOnlyHint` from the write scope) and `tools/call`, each call sent to Kaset as the same Apple Event as `kasetctl call`. Unknown methods, including Codex's `server/discover` probe, get `-32601`. The Codex config passes `KASET_DIGGER_ORIGIN=codex`, so activity cards say "DIGGER via OpenAI".
- Sessions. Codex picks its own thread id. `CodexStreamParser` turns `thread.started` into a new `session` helper event; `CodexDiggerEngine` keeps the id and sends later turns with `resume`, which the helper runs as `codex exec resume <id>`. "New chat" forgets the id.
- Event mapping (from real `codex exec --json` output): `agent_message` → text, `mcp_tool_call` started/completed → tool call and tool result (failed when `status` is `failed` or `error` is set), `turn.completed` → done, `turn.failed` → done with the error, top-level `error` lines are kept as the last error for an unexpected exit.

## Consequences

- Grok, Claude, Codex and Ollama all see the same tools and rules, and a test keeps the Grok paste block in `docs/digger-kaset.md` verbatim.
- Cloud engines can now receive digging memory entries, Influence and For you data, version checks and scene data, as the user decided (AI may process Bandcamp data, 2026-12-03 15:59). The notes switch, the read switch and the suggestion switch in Settings → Digging still apply to every engine.
- The Codex engine depends on Codex CLI flags (`--disable shell_tool`, `--ignore-user-config`, `default_tools_approval_mode`) verified on 0.173.0. If a later Codex renames them, the run fails or the stream check stops it rather than running with a shell.
- DIGGER writes to the user's Bandcamp and YouTube accounts without a prompt by default, bounded by the quotas and always with Undo in the toast and the activity log. Setting a quota to 0, or choosing Ask first, brings back the confirmation.
- `kasetctl` gains `versions`, `scene-search`, `scene-artist`, `scene-label`, `nights` and `follow`. AppleScript reaches every tool through the generic `digger tool` command, which takes any tool name.
