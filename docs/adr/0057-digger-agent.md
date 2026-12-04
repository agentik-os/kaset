# ADR-0057: DIGGER agent inside Kaset

## Status

Accepted (Agentik fork). The confirmation rule for account writes below is superseded by ADR-0064 (user decision of 2026-12-03: DIGGER may like, follow and wishlist on its own within daily quotas, with Undo; it never buys).

## Context

The user digs records with an agent called DIGGER. It should search Bandcamp, read release pages, find similar artists and labels, look up vinyl pressings and shops, and play what it finds, all inside Kaset. Three engines are wanted:

- Grok Bot + DIGGER, the default. The DIGGER agent (`b659b8b2-8277-4301-99e6-d3b1699294ab`) runs in Grok's cloud and reaches this Mac only through Grok Bot's local-exec daemon, which runs shell commands.
- Claude, through the locally installed Claude Code and the user's subscription. Never an API key.
- Ollama, a local model with tool calling.

Kaset is sandboxed. It cannot exec `claude`, and Grok Bot has no public API that lets another app send DIGGER a message.

## Decision

### One tool set, three transports

- `DiggerKit` is a Foundation-only library. It holds:
  - the tool list (`DiggerTool`) and its JSON schemas;
  - argument parsing and validation (`DiggerToolCall`);
  - the result envelope `{ok, tool, result|error}` and the typed payloads;
  - the prompts;
  - the Ollama wire types and client;
  - the helper protocol and the Claude stream-json parser;
  - the Grok deep-link builder;
  - the `kasetctl` argv grammar.

  The app, `kasetctl` and the helper share it, and unit tests cover it without the app.
- `DiggerToolbox` runs every tool inside Kaset with the existing clients (`BandcampClient`, `DiscogsClient`, `VinylShopClient`, `YTMusicClient`, the players). It records every call in `DiggerActivityLog`, whatever the origin. The panel draws its tool cards from that log, so a card looks the same whether Ollama, Claude or Grok's DIGGER made the call.
- The tools reach Kaset three ways:
  - in process, for the Ollama engine;
  - through the AppleScript command `digger tool` (code `Kastdtoo`), which takes a tool name and a JSON argument string and returns the JSON envelope. It uses `NSScriptCommand.suspendExecution()`, so long tools and the wishlist confirmation answer when they finish. Named commands (`search bandcamp`, `play bandcamp`, `open bandcamp`, `get similar`, `find vinyl`, `add to bandcamp wishlist`) map to the same call;
  - through `kasetctl`, a non-sandboxed SwiftPM command-line tool. It sends that Apple Event to the running Kaset and prints the envelope. Bad JSON and bad arguments come back as `ok:false` envelopes, never as script errors, so a caller always gets JSON.
- `kasetctl` never launches Kaset. When Kaset isn't running it returns `kaset_not_running` (exit 3). A `--launch` flag was considered and left out: the agent should start the app only when the user asks, and the instructions say how.
- `kasetctl` tells Kaset who is calling in a hidden `origin` parameter: `claude` from the helper (environment variable `KASET_DIGGER_ORIGIN`), `grok` when Grok Bot launched it (`__CFBundleIdentifier`), otherwise `kasetctl`. The origin is only shown on the activity card.
- Exit codes: 0 ok, 1 tool error, 2 usage, 3 Kaset not running, 4 Automation denied (-1743), 5 timeout (-1712). The timeout defaults to 60 s, 120 s for `find_vinyl` and `bandcamp_similar`, and 300 s for `bandcamp_wishlist_add`, which waits for the user.

### Why not MCP

Grok Bot only takes remote MCP connector URLs and does not support stdio servers. A local HTTP MCP server would need an inbound listener in the sandboxed app and a public URL. Grok's DIGGER can already run shell commands, so a command-line tool is the smallest surface that works for Grok and Claude alike.

### Engines

- **Grok Bot + DIGGER (default).** The user already uses DIGGER in Grok Bot, and it costs Kaset nothing to run. Kaset gives it:
  - `kasetctl` and a paste-ready instruction block (`DiggerPrompts.grokInstructions`, contained verbatim in `docs/digger-kaset.md`, which a test checks);
  - an "Open DIGGER in Grok Bot" button. It copies a short context (what is playing, the open Bandcamp page) to the clipboard and opens `grokbot://app/v1/prompt?id=<agent>&text=<context>`, falling back to `grokbot://app/v1/agent?id=<agent>`.
- **Claude.** `KasetDiggerHelper` is a non-sandboxed LaunchAgent registered with `SMAppService.agent(plistName:)`. It runs `claude -p` and streams parsed events to Kaset. Details below.
- **Ollama.** `OllamaDiggerEngine` posts `/api/chat` to `http://127.0.0.1:11434` with `stream:false` and `think:false`. It runs the tool calls in process and loops up to 8 rounds. The tool results go back as `{role:"tool", tool_name, tool_call_id}` messages, matching the shapes verified against Ollama 0.40.19.

### Claude helper

- The helper listens on a loopback TCP port picked by the system (`NWListener`, `requiredLocalEndpoint` 127.0.0.1, port any). It writes `~/Library/Application Support/Kaset DIGGER/helper.json` (directory 0700, file 0600) with the port, a 32-byte random token, its pid, its version and the owning bundle id.
- Every connection must start with `hello` and the token, compared in constant time. The protocol is NDJSON, one object per line, at most 1 MiB, with `"v": 1` on every message.
- Loopback TCP plus a token file was chosen over XPC or a unix socket. The sandboxed app already has `network.client`. Reading the token needs only a read-only home-relative exception (`/Library/Application Support/Kaset DIGGER/`), the same mechanism as the existing Kaset Widget exception. A Mach service or socket path would need further sandbox exceptions and does not work with debug and release builds side by side.
- Subscription only:
  - before each chat the helper runs `claude auth status --json` and requires `loggedIn` and `authMethod == "claude.ai"`;
  - only `loggedIn`, `authMethod`, `subscriptionType` and the version reach Kaset, never email or organization;
  - the child environment holds only `HOME`, `USER`, `LOGNAME`, `LANG`, `TMPDIR` and a fixed `PATH`, and `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `ANTHROPIC_BASE_URL`, `CLAUDE_CODE_USE_BEDROCK` and `CLAUDE_CODE_USE_VERTEX` are removed explicitly;
  - the helper stops the run if the stream's `system/init` line does not report `apiKeySource: "none"`;
  - `--bare` is not used, because it skips the keychain reads that subscription sign-in needs.
- Limited permission. The arguments are `--tools Bash --allowedTools "Bash(kasetctl *)" "Bash(<abs kasetctl> *)" --permission-mode dontAsk --setting-sources "" --strict-mcp-config`, run in an empty working folder. Without an explicit mode, a run inherited `bypassPermissions` from user settings, so the helper passes `dontAsk` and also stops the run unless `init` reports `permissionMode: "dontAsk"`. A verified run denied `ls /` with `system/permission_denied` and allowed the allow-listed command. The panel shows denied commands.
- Chat continuity uses `--session-id` on the first turn and `--resume` after. Claude Code keeps those sessions under `~/.claude/projects` for the helper's folder. That is simpler than resending the history and matches how the user already uses Claude Code. "New chat" starts a new session id. Claude Code writes the session as soon as a turn starts, so the helper sends a `started` event when it sees `system/init`, and Kaset resumes from then on, even if that turn was stopped or failed. If a turn exits with an error before `system/init`, the helper retries it once with the other flag (`--resume` ↔ `--session-id`), which covers a session that was written before a very early Stop.
- The helper and `kasetctl` are not sandboxed. Under the hardened runtime they are signed with only `com.apple.security.automation.apple-events` (`KasetDigger.entitlements`), which the hardened runtime needs before `kasetctl` may send Apple Events. The Automation prompt for Claude's calls is attributed to `KasetDiggerHelper.app`, whose Info.plist carries `NSAppleEventsUsageDescription`.
- `Scripts/build-app.sh` builds both products in the per-arch loop. It installs `Contents/Helpers/kasetctl` and `Contents/Library/LoginItems/KasetDiggerHelper.app`, writes `Contents/Library/LaunchAgents/<bundle id>.digger-helper.plist` (`BundleProgram`, `AssociatedBundleIdentifiers`, `RunAtLoad`, `KeepAlive` on failure, `ProcessType` Background), and signs both before the widget and the app. Unbundled `swift run` builds can't register the agent, and Settings says so.

### Safety rules

- There are deliberately no tools to buy, follow, remove from a wishlist, delete or edit playlists, or post. "Buy" and "Open seller page" only open the seller's page in the browser.
- `bandcamp_wishlist_add` is the only mutating tool, and it is confirmation-gated:
  - signed out → `not_signed_in`, with no alert and no request;
  - Bandcamp unreachable when the account is restored → `unreachable` with the reason, with no alert and no request;
  - the release page is fetched, and if it is already wishlisted → `already_wishlisted`, with no request;
  - otherwise Kaset activates and shows an alert ("Add to your Bandcamp wishlist?", with Cancel as the default button). Cancel → `declined`;
  - only after "Add to Wishlist" does it call `BandcampAccount.setWishlisted(true, album:)`, after checking the state again; the call names the wanted state, so it can only add.

  There is no setting to skip the alert. Alerts are serialized, so two requests never stack.
- Bandcamp URLs must be `https` on `bandcamp.com` or a `*.bandcamp.com` subdomain, with no credentials or port. Query and fragment are stripped. Labels on their own domain are rejected with `not_bandcamp_url`. Accepting custom domains after a page-fingerprint GET was considered and deferred: it adds a request to every call and lets an agent point Kaset at any host.
- Tools use only ids and URLs that a previous tool returned, and the prompts tell every engine never to invent an artist, id or link.

### Panel and settings

- The DIGGER panel is a 400-point right overlay with `compatGlass`, in all three sources. The toolbar button and ⇧⌘D toggle it. Opening it closes lyrics and the queue, and opening those closes it. A sidebar destination in each source was rejected because the panel must follow the user across sources while something plays.
- Tool cards show the tool, the origin ("DIGGER via Grok / Claude / Ollama"), a spinner, the error, or result rows with Play, Open and Where to buy (which reuses ADR-0055's sheet).
- Page context:
  - `BandcampAlbumView` and `BandcampBandView` gain a one-line `.diggerPageContext(url:title:)` modifier that feeds `DiggerPageTracker`;
  - `MainWindow` records the visible section;
  - `BandcampContentView` gains a `BandcampNavigator` hook so `open_bandcamp` can push a page.
- Settings has a DIGGER tab with the engine picker, the Grok Bot status, the agent id and the instructions, the helper install and status, the Claude model, and the Ollama status and model picker. Models without tool support are disabled.

## Consequences

- **Fragile surfaces.** The Grok deep link is undocumented. The `grokbot`/`sand` schemes, the `app` authority, the routes `/v1/agent` and `/v1/prompt`, the id rule `[A-Za-z0-9_-]{1,128}`, the 1000-character text and the 2048-character URL limits were read from the Grok Bot 1.4.0 bundle. Grok Bot asks for confirmation first, keeps an existing draft, and never sends by itself. A future version may rename the routes. The context is therefore always on the clipboard too, and the agent link is the fallback. Bandcamp markup and Claude's stream-json schema are undocumented as well, and the parsers ignore unknown line types and fields.
- **Ollama models.** The default model is the first tool-capable model matching `^qwen\d`, then any Qwen, then any tool-capable model; on the user's Mac that is `qwen3.8:27b`. The abliterated `qwen-unlocked` is not preferred by default because tool-following matters more here than refusals; the user can pick it in Settings. Local models stay private, but small ones often pick the wrong tool or invent things. The 8-round cap stops loops, and the UI shows the last tool error.
- **TCC.** The first `kasetctl` call from each host (Grok Bot, the helper, Terminal) should trigger an Automation prompt. If it's denied, the result is `automation_denied` (exit 4). macOS attributes the request to the responsible app, and Grok Bot 1.4.0's main bundle has no `NSAppleEventsUsageDescription` (only its bundled `Grok Bot Computer Use.app` has one). macOS may then refuse every call without a prompt, and Grok Bot never appears under Automation. This has not been tested live; it must be checked before Grok Bot stays the default engine. If it is denied, the fallback is the Claude or Ollama engine. Forwarding Grok's calls through the helper (which has the usage string) was considered and not done: anyone able to read `helper.json` could then borrow the helper's Automation grant.
- **Helper approval.** With ad-hoc or development signing, the LaunchAgent may need approval in Login Items. Settings shows the status and an "Open Login Items" button.
- **Shared helper file.** Debug and release builds share `Kaset DIGGER/helper.json`. Only one helper should be registered at a time; the file records the owning bundle id and Settings shows it when it differs. A stale file (helper gone) is detected quickly: a loopback connection that is refused stays in `NWConnection` `.waiting`, which Kaset treats as "not running", and a link that gets no answer within 5 seconds is closed.
- **Quota.** Claude chats use the user's subscription quota.
