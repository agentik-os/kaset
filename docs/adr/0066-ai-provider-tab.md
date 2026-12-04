# ADR-0066: AI provider tab shared with DIGGER, replacing Intelligence

## Status

Accepted (Agentik fork). Second part of the AI provider work; ADR-0072 was the first part (no Siri, no Apple Intelligence on screen). The number was reserved for this decision in `docs/plans/wave2-decisions.md`.

## Context

The user's decision of 2026-12-03 is firm: "NO SIRI / NO APPLE INTELLIGENCE ... Replace it with an "AI" provider choice shared with DIGGER: Claude Code (subscription, via helper), OpenAI / ChatGPT via the Codex CLI (subscription), and a local model (Ollama: detect install and models; if no Qwen model is installed, offer a one-click "Install Qwen" that pulls it, with size and progress). The command bar (⌘K), lyrics explanation, queue analysis and playlist refinement run on the chosen provider with structured JSON output; FoundationModels code paths are removed from the UI (keep upstream files compiling to limit sync conflicts, but never surface Apple Intelligence/Siri)." Master plan item F1 restates it.

Before this change, the four AI features ran only on Apple's on-device model (`FoundationModelsService`, ADR-0005), and the Settings → Intelligence tab described that model. DIGGER already had four engines (ADR-0057, ADR-0064): Grok Bot + DIGGER, Claude Code through the helper, Codex through the helper, and Ollama.

## Decision

### One choice, shared with DIGGER

- Settings → **AI** replaces the Intelligence tab in the tab list and is shown in every app mode. Its provider picker is bound to the same setting as the DIGGER engine (`DiggerSettings.engine`, key `diggerEngine`), so choosing a provider in either tab changes both. The choices are Claude Code (subscription), ChatGPT / Codex (subscription), Ollama (local) and Grok Bot + DIGGER.
- Grok Bot + DIGGER runs outside Kaset (the Grok handoff of ADR-0057 is unchanged), so it cannot answer in-app requests. When it is chosen, the tab shows "In-app features use" with the three in-app providers (key `aiFeatureProvider`, default Ollama). `AIProviderRouter` resolves the provider for a request: the DIGGER engine when it is Claude, Codex or Ollama, otherwise that fallback.
- "Enable AI Features" (key `aiFeaturesEnabled`, default on) replaces the on-device model's switch. On first launch after the update, when `aiFeaturesEnabled` is absent, it takes the opposite of the old switch's `intelligence.disabled` and stores it, so a user who had turned AI features off keeps them off. Off hides Explain lyrics and Refine (as before, `IntelligenceGate`) and makes the command bar use only its built-in parser.

### Providers

- **Claude Code** and **Codex** go through `KasetDiggerHelper`, the same helper, runners, subscription checks and environment scrubbing as the DIGGER engines (ADR-0057, ADR-0064). `HelperAIBackend` sends one fresh chat per request (never resumed), collects the streamed text and fails on a helper error or an error result. No API key is ever used.
- Feature requests carry third-party text (lyrics, titles), so they must not reach DIGGER's tools. The chat message gains `tools: false` (absent means true, so older apps keep working), and the helper runs such a chat **completion-only**: Claude Code with `--tools ""`, no `--allowedTools`, no DIGGER system prompt and no MCP servers, and the run is stopped if Claude's `system/init` still lists a tool; Codex with the same feature and sandbox overrides as a DIGGER chat but without the `kaset` MCP server and without the DIGGER developer instructions. A helper installed before this change would ignore the unknown `tools` key and run a full DIGGER chat, so the app never relies on the flag alone: the helper status gains `completionOnly: true` (absent means false), `HelperAIBackend` reads the status before every request and refuses with "Update the DIGGER helper in Settings → DIGGER." when the capability is missing, and the provider status shows the same setup message. If a tool call, tool result or permission denial still arrives, the backend cancels the chat and fails the request. As a further line of defence, the app suspends DIGGER's autonomous writes while a helper-backed feature request runs (`DiggerAutonomy.suspend()`).
- **Ollama** answers through `/api/chat` with `format: "json"`, no tools and `think: false` (`OllamaClient.generateJSON`), the same request shape as the data chores. The model is resolved on every request: the one selected in Settings → DIGGER when it is installed, otherwise the first Qwen model, otherwise any installed chat model. Embedding models (no `completion` capability, or an `embed` name when Ollama reports no capabilities) never count as a chat model or as Qwen. Concurrent status refreshes share one probe.
- Each feature asks for one JSON object with a fixed shape (`AIFeature.jsonContract`) appended to the existing prompt text. `AIJSON` extracts the last balanced JSON object from the answer (models often wrap it in prose or code fences) and decodes it into `AICommandJSON`, `AILyricsJSON`, `AIQueueJSON` or `AIPlaylistJSON`. Playlist answers are restricted to the video IDs that were sent; a reorder must be a full permutation of them (otherwise it is dropped), and tracks past the ones sent keep their place after the reordered part. An unknown command action or undecodable answer is `AIProviderError.invalidResponse`, which the command bar treats as a decoding failure and falls back to its built-in parser.

### Status and "Install Qwen"

- `AIProviderService.refresh()` reads the helper status (Claude path and subscription, Codex path and ChatGPT plan) and Ollama (`/api/version`, `/api/tags`), and maps them to ready or a setup message per provider. It runs at launch and when the tab opens; the command bar calls `refreshIfStale()`, which skips the probe when the last one is under 5 seconds old. Ollama feature requests reuse the cached tags (re-resolved against the current model choice) and probe only Ollama when no model is known or a request fails, never the helper. A provider that needs setup makes its features show disabled with the message; an unknown status does not block.
- `OllamaSetupState` has four states: Ollama missing, installed but not running, running without a Qwen model, ready. The tab turns them into one offer (`AIInstallOffer`): **Get Ollama** opens `https://ollama.com/download` in the browser (a sandboxed app cannot install Ollama itself), **Open Ollama** launches `/Applications/Ollama.app`, and **Install Qwen** pulls `qwen3.8:27b` (the Qwen model on the user's Mac, ADR-0057) through Ollama's `/api/pull` stream. Nothing downloads until the user clicks. `QwenInstaller` shows the pull status, a progress bar and downloaded / total bytes as soon as Ollama reports the size, can be cancelled, reports a failure or an early stop, and refreshes the status when the pull ends with `success`. Kaset does not show a size before Ollama reports it, so it never shows an invented number.
- When another model is installed but no Qwen model, the features run on that model and the tab still offers Install Qwen.

### Routing

- ⌘K command bar: `CommandBarViewModel.AIClient.live` now routes through `AIProviderService` (`AIClient.provider`). The deterministic parser, queue-inspection shortcuts, timeouts and fallbacks are unchanged. Queue analysis uses the same provider; there is no streaming of partial answers.
- Explain lyrics (`LyricsView`) and playlist Refine (`PlaylistDetailView`) call `AIProviderService.generate` with the upstream prompt text. Lyrics are middle-truncated to 12,000 characters, Refine sends up to 100 tracks and a request of up to 1,000 characters.
- The views keep their `@available(macOS 26.0, *)` gates, which come from the command bar's and the panels' UI; making the AI features available on macOS 15 is a separate change.

### Upstream code kept compiling, unused

`FoundationModelsService`, `FoundationModelsPromptLibrary`, the `@Generable` models, the tools and `IntelligenceSettingsView` stay in the tree with their upstream names so the weekly upstream merge stays small. Nothing in the fork's UI or request path calls the on-device model: the launch warm-up is replaced by `AIProviderService.refresh()`, the old command bar client is kept as `AIClient.foundationModels`, and the `@Generable` structs are only used as value types built from the decoded JSON. No new copy names Siri or Apple Intelligence (`NoAppleIntelligenceCopyTests`).

## Consequences

- The AI features now work on any Mac with one of the providers, and the user decides where the data goes: local with Ollama, or the user's own Claude or ChatGPT subscription.
- Cloud providers see the lyrics, queue titles, playlist titles and video IDs of a request, as the user allowed AI processing of app data (2026-12-03 15:59, ADR-0064).
- Answers are slower than the on-device model (a helper chat starts a CLI process), so the command bar's 12-second and 18-second timeouts more often fall back to the built-in parser or the local queue summary.
- Control registry rows `settings.intelligence.status`, `.enable`, `.commandBarInfo` and `.refresh` move to Settings → AI (provider status, Enable AI Features, Command Bar row, Refresh); `settings.intelligence.siriLink` stays deprecated (ADR-0072). The ⌘K, Refine and Explain lyrics rows change their requirement from the on-device model to an AI provider.
- Tests: `AIStructuredOutputTests` (DiggerKit: JSON extraction and shapes, Ollama setup states, pull progress) and `AIProviderTests` (router, shared selection, helper status, install offers, routing of every feature through a stub backend, the helper backend, its refusal of a helper without `completionOnly`, cancellation on a tool call, the `intelligence.disabled` migration, cached Ollama state and throttled refreshes, `QwenInstaller`).
