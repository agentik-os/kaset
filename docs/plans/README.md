# Plans and specs (Agentik fork)

Working plans for the fork, kept in git so no plan lives only in an untracked `.build/` folder. Each Markdown file starts with an authorship note. The copies were made on 2026-12-04; local paths are shortened to `~`, and personal addresses and account ids are removed.

| File | Author | Content |
|------|--------|---------|
| [digger-master-plan.md](digger-master-plan.md) | Lead engineer, takeover Claude Code session, 2026-12-03 | Plan of record from the Kaset fork to "Digger": principles, definition of done, phases, control registry, open questions |
| [takeover-backlog-20261203.md](takeover-backlog-20261203.md) | Takeover Claude Code session, 2026-12-03 | Merged backlog; the master plan replaces its section 3 |
| [wave2-decisions.md](wave2-decisions.md) | The user's decisions, written down by a Claude Code session, 2026-12-03 | Binding wave 2 decisions (naming, Like, AI policy, no Siri or Apple Intelligence) |
| [wave2-specs.json](wave2-specs.json) | Claude Code spec workflow, 2026-12-03 | Six wave 2 build specs with verification notes, user decisions and a critic pass. JSON cannot carry a header, so its authorship is recorded here |
| [kaset-studio-prompt.md](kaset-studio-prompt.md) | The user, prepared with ChatGPT, 2026-12-03 (French) | Kaset Studio mission text |
| [kaset-studio-decisions.md](kaset-studio-decisions.md) | The user's decisions, written down by a Claude Code session, 2026-12-03 | Kaset Studio timing, dependencies and integrations |
| [handover-20261203.md](handover-20261203.md) | The previous main Claude Code session, 2026-12-03 | Handover to the takeover: unmerged branches, merge order, queued work |

ADR numbers in these files may predate the renumbering of 2026-12-04. The fork registry in [docs/adr/README.md](../adr/README.md) is authoritative.

## Status of the takeover wave 1 cleanup (branch `takeover/w1-cleanup`)

| Item | Status | Open |
|------|--------|------|
| A3 ADR renumbering | Partly done | Main and this branch carry one number per ADR. The lead's table replaces the plan's assignment "AI Digger policy becomes 0068": 0068, 0069 and 0070 go to the renumbered fork ADRs, and AI Digger gets 0071. Branches `ai-digger-wp0` and `ai-digger-wp1` still carry `docs/adr/0064-ai-digger.md`, which collides with `digger-tools-digging`'s 0064; the lead renames it to `0071-ai-digger.md` (heading plus a "Renumbered from 0064" line) when those branches are rebased. |
| A6 Freeze the upstream sync | Done | The script does nothing without `--merge`, and `--merge` needs the writer lock. P0-4's lock script is not built yet; the sync script reads the lock file P0-4 will write. |
| B5 No Siri, no Apple Intelligence on screen | Not done | Depends on T5: the removed control `settings.intelligence.siriLink` and the deleted App Shortcuts phrases need deprecated rows with the user's quote in `Tests/ControlRegistry/controls.json`, which does not exist yet. Until then they are recorded only in ADR-0072. No waiver from the lead. |
| B6 Localize every menu and NSMenu title | Not done | Depends on T5 (registry rows). Unit tests resolve every menu title through the French `.lproj` bundle; the UI pass with `-AppleLanguages (fr)` was not run. No waiver from the lead. |
