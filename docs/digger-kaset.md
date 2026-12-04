# DIGGER in Kaset

## What it is

DIGGER is a crate-digging agent. Kaset gives it one tool set to search Bandcamp, read release pages, find similar artists and labels, look up vinyl pressings and record shops, play music in Kaset, and work with your digging memory, Influence and For you. DIGGER can run in four engines, picked in Kaset → Settings → DIGGER:

- Grok Bot + DIGGER (default): the DIGGER agent in Grok Bot drives Kaset through the `kasetctl` command-line tool.
- Claude (Anthropic subscription): Kaset's helper runs Claude Code with your subscription, limited to `kasetctl`.
- OpenAI (Codex CLI, subscription): Kaset's helper runs `codex exec` with your ChatGPT plan. Codex gets Kaset's tools over MCP (`kasetctl mcp`). Kaset turns off Codex's shell, web search, ChatGPT connectors (apps), plugins, image generation, image viewing, browser and computer use, multi-agent, memories, hooks and goals, and ignores your Codex config, rules and MCP servers. Codex 0.173 still keeps a few built-in tools that cannot be turned off from the command line (apply_patch, which the read-only sandbox blocks, MCP resource reads, and sub-agent spawning); if Codex reports any item other than a Kaset tool call, the helper stops the run.
- Ollama (local): a local model calls the same tools inside Kaset.

Kaset never buys anything. "Buy" only opens the seller's page. Adding to the Bandcamp wishlist and liking what is playing always ask you first inside Kaset.

## Setup

1. Install Kaset and open it once.
2. Optional: put `kasetctl` on your PATH. In Kaset → Settings → DIGGER, click "Copy symlink command" and run it in Terminal. It runs `ln -sf '/Applications/Kaset.app/Contents/Helpers/kasetctl' ~/.local/bin/kasetctl`.
3. In Grok Bot, open the DIGGER agent's instructions and paste the block below. Kaset → Settings → DIGGER → "Copy DIGGER instructions" copies the same text.
4. The first time DIGGER runs `kasetctl`, macOS should ask whether Grok Bot may control Kaset. Click Allow. This is not verified yet: Grok Bot 1.4.0's main app has no `NSAppleEventsUsageDescription` (only its bundled `Grok Bot Computer Use.app` has one), and macOS may then refuse without asking. Every call then fails with `automation_denied` (exit 4) and Grok Bot never shows up under Automation. If that happens, switch the engine to Claude or Ollama in Kaset → Settings → DIGGER.

## Paste block

```text
You can control the Kaset music app on this Mac with the command-line tool kasetctl (path /Applications/Kaset.app/Contents/Helpers/kasetctl, or kasetctl if on PATH). Every command prints one JSON object {ok, tool, result|error}. Read ok first; on failure, error.code and error.message say why.

Commands:
kasetctl tools                                  # list every tool and its JSON schema
kasetctl status                                 # is Kaset running
kasetctl call bandcamp_search '{"query":"dub techno","kind":"album"}'   # call any tool with JSON arguments
kasetctl now-playing                            # what is playing (source, title, artist, url or videoId)
kasetctl page                                   # what Kaset shows (source, section, open Bandcamp page)
kasetctl search "basic channel" --kind label    # search Bandcamp; --kind any|album|track|artist|label, --limit 1-25
kasetctl release https://x.bandcamp.com/album/y # tracks, tags, date, formats and prices of a release
kasetctl artist https://x.bandcamp.com --limit 25   # an artist or label page and its releases
kasetctl similar                                # recommended releases and similar artists & labels for the playing release or open album; or give a URL
kasetctl discover --tag techno --format vinyl --slice new   # Bandcamp Discover; --format all|vinyl|cd|cassette, --slice top|new
kasetctl vinyl                                  # Discogs pressings, record shop offers and store links for the current track; or --artist A --title T
kasetctl music-search "rhythm & sound" --limit 5   # YouTube Music songs with videoId
kasetctl play https://x.bandcamp.com/album/y    # play a Bandcamp album or track in Kaset; --track N starts at track N
kasetctl open https://x.bandcamp.com/album/y    # show a Bandcamp album, artist, label or fan page in Kaset
kasetctl music-play VIDEO_ID VIDEO_ID --start 1 # play YouTube Music videoIds from music-search
kasetctl queue VIDEO_ID --next                  # queue videoIds, at the end or next
kasetctl pause | resume | toggle | next | previous   # control playback of the active source
kasetctl where-to-buy --artist A --title T      # open Kaset's Where to buy sheet
kasetctl wishlist-add https://x.bandcamp.com/album/y   # add a release to the Bandcamp wishlist (Kaset asks the user past the daily quota)
kasetctl follow https://x.bandcamp.com          # follow a Bandcamp artist or label (Kaset asks the user past the daily quota)
kasetctl memory "dub" --status all --limit 20   # search the digging memory: finds (with ids and links) and crates
kasetctl memory-save --url https://x.bandcamp.com/track/y --reason "why" --source "bandcamp_similar on Z"   # save a find; or --now-playing, --video-id V, --find ID (adds a note)
kasetctl crate-suggest --new "Sunday set" FIND_ID FIND_ID --reason "why" --source "memory"   # suggest finds for a crate (or give a crate id); the user accepts in Kaset
kasetctl like                                   # like what is playing (Bandcamp wishlist, YouTube Music or YouTube like; Kaset asks past the daily quota)
kasetctl influence --section all                # new releases from followed artists and labels, and influences to follow; --heard includes heard ones, --refresh reloads
kasetctl foryou --limit 20                      # Bandcamp For you picks with reasons and sources
kasetctl chores rank --scope memory --goal "peak-time techno"   # data chores on the local model: rank, dedup, tags or summary; --scope memory|influence|foryou
kasetctl versions --format vinyl                # which Discogs records carry the current track's exact version; or --artist A --title T
kasetctl scene-search "basic channel"           # artists, labels, venues and promoters in Scenes, with their ids
kasetctl scene-artist "Rhythm & Sound"          # an artist's upcoming and past events, scene neighbours and similar artists; ids from scene-search sharpen it
kasetctl scene-label "Chain Reaction"           # a label's roster, releases, showcases and similar labels
kasetctl nights                                 # next nights near the user where artists they follow or dig play; --refresh reloads

Rules:
- Use only URLs, videoIds and find ids that kasetctl returned. Never invent an artist, a label, a release, an id or a link.
- Bandcamp commands accept only https://bandcamp.com and https://*.bandcamp.com addresses. Labels on their own domain give not_bandcamp_url; search for them instead.
- Kaset cannot buy anything. Never say you bought, ordered or paid for something. Give the seller links so the user can decide.
- wishlist-add, follow and like act on their own within the daily quotas the user set (Kaset shows an Undo toast) and wait for the user's confirmation past them. wishlist-add answers added, already_wishlisted, declined, not_signed_in or unreachable; follow answers followed, already_following, declined or not_signed_in; like answers liked, already_liked, declined, saved_to_memory or pending. Report declined as the user's choice and do not retry, and do not retry pending either.
- Check memory before suggesting records. memory-save always needs --reason and --source. Never claim the user liked, kept or bought something. Private notes stay hidden unless the user allows them.
- There is no way to unfollow, unlike, remove from a wishlist, or delete finds and crates. Say so if asked; the user can Undo from the toast in Kaset.
- If you get kaset_not_running, run open -b com.sertacozercan.Kaset only when the user asked you to start Kaset.
- automation_denied means macOS blocked Grok Bot from controlling Kaset. Ask the user to allow Grok Bot in System Settings → Privacy & Security → Automation. If Grok Bot isn't listed there, macOS never asked; suggest DIGGER inside Kaset (Claude or Ollama engine) instead.
- Keep answers short. List releases as "Artist - Title" with their URL.
```

## How "Open DIGGER in Grok Bot" works

The button in Kaset's DIGGER panel copies a short context (what is playing, the open Bandcamp page) to the clipboard and opens `grokbot://app/v1/prompt?id=<agent>&text=<context>`. Grok Bot first asks you to confirm, then pre-fills DIGGER's message box with the context and focuses it. If DIGGER already has a draft, Grok Bot keeps it and the context stays on the clipboard. Nothing is sent until you press Send in Grok Bot. If the link doesn't open, Kaset opens the DIGGER agent with `grokbot://app/v1/agent?id=<agent>` and you can paste the context.

## Tools

Every engine gets the same tools. `kasetctl tools` prints them with their JSON schemas, and each schema says whether the tool writes (`writes`: `none`, `local` or `account`) and whether Kaset asks you first (`confirmation`).

| Tool | kasetctl | Writes | What it does |
|------|----------|--------|--------------|
| `now_playing` | `now-playing` | none | What is playing |
| `current_page` | `page` | none | What Kaset shows |
| `bandcamp_search` | `search` | none | Search Bandcamp |
| `bandcamp_release` | `release` | none | Tracks, tags, formats and prices of a release |
| `bandcamp_artist` | `artist` | none | An artist or label page and its releases |
| `bandcamp_similar` | `similar` | none | Recommended releases and similar artists and labels |
| `bandcamp_discover` | `discover` | none | Bandcamp Discover |
| `find_vinyl` | `vinyl` | none | Discogs pressings, record shops and stores |
| `music_search` | `music-search` | none | YouTube Music songs |
| `play_bandcamp` | `play` | none | Play a Bandcamp release |
| `open_bandcamp` | `open` | none | Show a Bandcamp page |
| `play_music` | `music-play` | none | Play YouTube Music songs |
| `queue_music` | `queue` | none | Queue YouTube Music songs |
| `playback` | `pause`, `resume`, `toggle`, `next`, `previous` | none | Control playback |
| `open_where_to_buy` | `where-to-buy` | none | Open the Where to buy sheet |
| `bandcamp_wishlist_add` | `wishlist-add` | account, quota or confirmed | Add a release to the Bandcamp wishlist |
| `memory_search` | `memory` | none | Search your finds and crates |
| `memory_save` | `memory-save` | local | Save a find with a reason and a source, or add a DIGGER note to a find |
| `crate_suggest` | `crate-suggest` | local | Suggest finds for a crate; you accept or dismiss them |
| `like_current` | `like` | account, quota or confirmed | ♥ what is playing |
| `influence_list` | `influence` | none | New releases from who you follow, and influences to follow |
| `foryou_list` | `foryou` | none | Bandcamp For you picks with reasons |
| `data_chores` | `chores` | none | Rank, dedup, tag summary or summary, on the local model |
| `version_check` | `versions` | none | Which Discogs records carry this exact version |
| `scene_search` | `scene-search` | none | Artists, labels, venues and promoters in Scenes |
| `scene_artist` | `scene-artist` | none | An artist's events, scene neighbours and similar artists and labels |
| `scene_label` | `scene-label` | none | A label's roster, releases, showcases and similar labels and artists |
| `scene_next_nights` | `nights` | none | Next nights near you where artists you dig play |
| `bandcamp_follow` | `follow` | account, quota or confirmed | Follow a Bandcamp artist or label |

### Digging memory

- `memory_search` reads finds and crates. Your private "why" notes stay out unless you turn on "Share my private notes (why) with DIGGER" in Settings → Digging. If you turn off "Let DIGGER read my digging memory", the memory tools answer `memory_disabled`; if you turn off "Let DIGGER add suggestions", `memory_save` and `crate_suggest` answer `suggestions_disabled`.
- `memory_save` creates a find marked as a DIGGER suggestion (verdict "To relisten", not liked), or adds a note to a find you already have. It never changes liked, verdict, owned or your own notes. Saving needs `reason` and `source`, and a URL or videoId that a tool returned. URLs may be on Bandcamp, YouTube, YouTube Music or Discogs.
- `crate_suggest` adds pending suggestions to a crate (or a new crate). Nothing moves into the crate until you accept it.
- There are no tools to delete finds or crates, or to edit them.

### Acting on its own: like, wishlist and follow

DIGGER may like, add to the Bandcamp wishlist and follow on Bandcamp without asking. This is on by default, within daily quotas you can lower in Settings → DIGGER → "Act on its own" (by default 30 likes, 15 wishlist adds and 10 follows a day; a quota of 3 playlists a day is reserved for a future playlist tool and not shown yet). Each such write shows an Undo toast in Kaset and an Undo button on its card in the DIGGER activity log. When a quota is used up, when you set it to 0, or when you choose "Ask first", Kaset shows the confirmation alert instead, with Cancel as the default button. DIGGER never buys, never deletes and never posts as you.

### Like

`like_current` takes no arguments, so it can only act on what is playing. Within the daily quota Kaset likes it right away; otherwise it shows an alert first and checks that the track has not changed when you answer. On Bandcamp the like adds the release to your wishlist, on YouTube Music and YouTube it adds a like, and every like is also saved to Finds. The answer is `liked`, `already_liked`, `declined`, `saved_to_memory` (only Finds changed: signed out, the release is already in your Bandcamp collection, or Bandcamp could not be reached) or `pending` (a like for the same Bandcamp release is still being sent). DIGGER can never unlike.

### Influence and For you

`influence_list` and `foryou_list` read the same data as the Influence and For you pages, through the shared Bandcamp request limiter and caches. When nothing is loaded yet, Kaset loads it and waits up to 150 seconds in total, including the influence suggestions; a slower load answers `status: loading` with what is ready so far while Kaset keeps loading. `refresh` is ignored, with a `note` in the answer, while a load is running or when the list is less than 10 minutes old, so an agent cannot undo the per-load Bandcamp request budgets by refreshing in a loop. DIGGER follows with `bandcamp_follow`, under the same quota and Undo rules as likes.

### Versions and scenes

- `version_check` runs the same check as the "Which record?" sheet (ADR-0062): Discogs search by artist and by credit, master versions and up to 12 release pages through the Discogs rate limiter. Each candidate has a verdict (`exact`, `likely`, `other_version`, `not_on_release`, `unchecked`) and the reasons. It reads only: it never pins, never adds to the Discogs wantlist. Without a Discogs token it answers `needs_token`.
- `scene_search`, `scene_artist`, `scene_label` and `scene_next_nights` read the scenes explorer (ADR-0063) with its caches and source switches: Resident Advisor only when you turned it on in Settings → Digging. Events come with their sources; similar artists and labels come with their reasons.

### Data chores

`data_chores` ranks a list for a goal, finds duplicates, counts tags or writes a short summary. The list is your memory, your Influence releases or your For you picks. When Ollama is running and "Run data chores on Ollama" is on (Settings → DIGGER), Kaset sends the list to the local model with `format: "json"` and keeps only refs that were in the list. Otherwise, or when the model's answer can't be used, it uses built-in rules. The answer says which engine ran (`ollama:<model>` or `builtin`). Cloud engines can call it, so long lists are sorted on your Mac.

## OpenAI (Codex CLI)

1. Install the Codex CLI and sign in with your ChatGPT plan: `codex login`. Kaset checks `codex login status` before every chat and refuses API-key sign-ins.
2. Install the helper in Kaset → Settings → DIGGER (the same helper as Claude).
3. Pick "OpenAI (Codex CLI, subscription)" as the engine. Leave the model empty for Codex's default.

The helper runs `codex exec --json` in an empty folder with `--ignore-user-config`, `--ignore-rules`, `--disable shell_tool`, `sandbox_mode="read-only"`, `approval_policy="never"`, `web_search="disabled"` and `features.<name>=false` for apps, plugins, remote_plugin, tool_suggest, skill_search, image_generation, view_image, multi_agent, multi_agent_v2, browser_use, browser_use_external, computer_use, in_app_browser, standalone_web_search, memories, hooks and goals (the `-c features.` form, unlike `--disable`, does not fail on an older Codex that lacks a feature). Kaset's tools come from one MCP server, `kasetctl mcp`, whose calls are pre-approved. The environment has no `OPENAI_API_KEY` or `CODEX_API_KEY`. If Codex ever reports a shell command, a file change or another MCP server, the helper stops the run. Later turns use `codex exec resume <thread id>`.

`kasetctl mcp` serves the same tools over MCP on stdin and stdout, so any MCP client on this Mac can use DIGGER's tools with the same rules.
