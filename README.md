# vault-crystallize

Reusable agent skill for checkpointing an agent-managed knowledge vault into `Handoff.md` and `llm-wiki/`, bundled with portable read-only vault health scripts.

## Authority Boundary

`SKILL.md` owns the `crystallize` workflow behavior, and `scripts/` ships the portable read-only health suite.

Vault protocols remain data contracts:

- `AGENTS.md` defines workspace boundaries and write ownership.
- `handoff-protocol.md` (and leaves `handoff-format.md`, `handoff-context-gate.md`, `handoff-lifecycle.md`) defines recovery shape, gates, and write timing.
- `llm-wiki-protocol.md` (and leaves `llm-wiki-schema.md`, `llm-wiki-routing.md`, `llm-wiki-evidence.md`, `llm-wiki-operations.md`, `llm-wiki-health.md`, `llm-wiki-format.md`) defines wiki page schema, evidence handling, contradictions, integration, operations, and health-check rules.

There should be no separate `llm-wiki-protocol.md ## Crystallize` behavior section.

## Trigger Modes

- Explicit trigger (`结晶` / `结晶一下` / `crystallize`): checkpoint recovery state and stable long-term knowledge only when changed.
- Automatic settled-completion wrap-up: runs automatically at the end of a non-trivial vault task when the deliverable and verification are closed, no user decision is pending, and revision uncertainty is low; reports **`已结晶`** alongside a brief summary of crystallized outcomes while holding off during active iteration or tentative drafting.

Do not use this skill for generic doc cleanup, deep audit, memory sync, or a polished summary unless explicitly requested.

## Bundled Portable Health Scripts

`scripts/` ships read-only diagnostics that run on any machine where this skill is deployed (PowerShell 7 `pwsh` for `.ps1`; Node.js for `.mjs`):

- `scripts/vault-health.ps1 [-Root <vault>] [-ReportPath <file>]` — Handoff structure and format caps, root Handoff active index, `Read First` cap, unit skeleton, agent-doc placement, frontmatter presence, `timeline.md` headings, and table aliased wikilinks.
- `scripts/vault-meta.ps1 [-Root <vault>] [-Audit] [-StaleDays <n>] [-Confidence <...>] [-Type <...>] [-Json]` — `llm-wiki` frontmatter audit or metadata query.
- `scripts/vault-links.ps1 [-Root <vault>] [-Json] [-ReportPath <file>]` — broken `[[wikilinks]]` and unindexed `llm-wiki` pages.
- `scripts/vault-trigger-smoke.mjs [--root <vault>] [--json]` (and `vault-trigger-smoke.ps1`) — structural regression check for vaults maintaining `global/llm-wiki/index.md` `## Triggers` and `global/llm-wiki/trigger-smoke.md`.

When `-Root` / `--root` is omitted, the scripts auto-detect the vault root from the current working directory. They read an optional `<!-- AGENT_POLICY_START ... AGENT_POLICY_END -->` JSON block in root `AGENTS.md` when present, and otherwise fall back to built-in portable defaults (supporting both multi-unit `projects/*` + `research/*` vaults and standalone single-unit vaults).

During crystallization, validation checks and routine cap-compliance housekeeping run silently in the background; passing zero-finding counts are never dumped into user replies.

## Installation Model

Install as an ordinary agent skill directory (`<agent-skills-dir>/vault-crystallize/` containing `SKILL.md` and `scripts/`). This repository intentionally does not ship standalone slash-command wrappers (`commands/`), alias skills, or plugin manifests.

On a machine using Skills Manager with a local checkout:

```text
skills-manager-cli skills install --local <local-repository-root> --json
skills-manager-cli skills update vault-crystallize --json
skills-manager-cli skills deploy vault-crystallize --agent <agent-key> --json
```

On other machines, install directly from the GitHub repository (`https://github.com/WIHATN/vault-crystallize`) using the target agent's standard skill directory or Skills Manager `--git`.

## Tests

Run artifact and tool regression suites with PowerShell 7:

```powershell
pwsh -NoProfile -File tests/validate-artifacts.ps1
pwsh -NoProfile -File tests/test-vault-tools.ps1
```

## Smoke Test

After installation, start the target agent in a vault workspace and ask:

```text
结晶一下；只说明这个 workflow 的行为权威和健康检测脚本在哪里，不要改文件。
```

Expected: the agent says `vault-crystallize` / `SKILL.md` owns the crystallize workflow, bundled health scripts live under `<skill-dir>/scripts/`, protocols are only data contracts, and no deep audit or doc cleanup workflow is invoked.
