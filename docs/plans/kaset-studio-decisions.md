> Authorship: The user's Kaset Studio decisions of 2026-12-03, written down by the Claude Code session that collected them. Copied from the untracked `.build/` folder into git on 2026-12-04 (plan item A5). Local paths are shortened to `~`, personal addresses and account ids are removed; otherwise the text is unchanged, so file references such as `.build/...` point at the old location. ADR numbers follow `docs/adr/README.md` (fork registry), which supersedes any number written here.

# Kaset Studio — user decisions (2026-12-03)
- Timing: build AFTER the current Digger wave (wave 2a install, wave 2b: versions+Discogs wantlist, events/scenes, DIGGER tools+Codex engine).
- Dependencies approved: isolated uv-managed Python env inside a separate KasetStudioWorker helper (Demucs/python-audio-separator, Basic Pitch, a drum transcription engine, beat/tempo/key), models downloaded to Application Support with hash + licence registry (never in Git); official Swift MCP SDK in a separate `kaset-mcp` target (app stays lean).
- Ableton: reuse the AbletonMCP remote script already installed in Live 12 Suite (Claude Code MCP `ableton`); Kaset prepares the bundle, objects created and read back; a Kaset Max for Live device only if gaps remain.
- Logic: bundle + guided import; the existing Logic Pro MCP (`logic-pro`) for operations proven to work.
- MCP clients: Claude Code (stdio), Codex CLI / OpenAI (stdio), DIGGER in Kaset (same Studio tools). ChatGPT web (remote) out of scope for now.
- No audio extraction from YouTube streams; analysable assets come from Bandcamp purchase downloads, local files, manual import.
- Full spec: .build/kaset-studio-prompt.md (user's ChatGPT-prepared mission).
