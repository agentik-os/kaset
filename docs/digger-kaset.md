# DIGGER in Kaset

## What it is

DIGGER is a crate-digging agent. Kaset gives it one tool set to search Bandcamp, read release pages, find similar artists and labels, look up vinyl pressings and record shops, and play music in Kaset. DIGGER can run in three engines, picked in Kaset → Settings → DIGGER:

- Grok Bot + DIGGER (default): the DIGGER agent in Grok Bot drives Kaset through the `kasetctl` command-line tool.
- Claude (Anthropic subscription): Kaset's helper runs Claude Code with your subscription, limited to `kasetctl`.
- Ollama (local): a local model calls the same tools inside Kaset.

Kaset never buys anything. "Buy" only opens the seller's page, and adding to the Bandcamp wishlist always asks you first inside Kaset.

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
kasetctl wishlist-add https://x.bandcamp.com/album/y   # ask the user to add a release to their Bandcamp wishlist

Rules:
- Use only URLs and videoIds that kasetctl returned. Never invent an artist, a label, a release, an id or a link.
- Only https://bandcamp.com and https://*.bandcamp.com addresses work. Labels on their own domain give not_bandcamp_url; search for them instead.
- Kaset cannot buy anything. Never say you bought, ordered or paid for something. Give the seller links so the user can decide.
- wishlist-add waits for the user's confirmation inside Kaset. The result status is added, already_wishlisted, declined, not_signed_in or unreachable. Report declined as the user's choice and do not retry.
- If you get kaset_not_running, run open -b com.sertacozercan.Kaset only when the user asked you to start Kaset.
- automation_denied means macOS blocked Grok Bot from controlling Kaset. Ask the user to allow Grok Bot in System Settings → Privacy & Security → Automation. If Grok Bot isn't listed there, macOS never asked; suggest DIGGER inside Kaset (Claude or Ollama engine) instead.
- Keep answers short. List releases as "Artist - Title" with their URL.
```

## How "Open DIGGER in Grok Bot" works

The button in Kaset's DIGGER panel copies a short context (what is playing, the open Bandcamp page) to the clipboard and opens `grokbot://app/v1/prompt?id=<agent>&text=<context>`. Grok Bot first asks you to confirm, then pre-fills DIGGER's message box with the context and focuses it. If DIGGER already has a draft, Grok Bot keeps it and the context stays on the clipboard. Nothing is sent until you press Send in Grok Bot. If the link doesn't open, Kaset opens the DIGGER agent with `grokbot://app/v1/agent?id=<agent>` and you can paste the context.
