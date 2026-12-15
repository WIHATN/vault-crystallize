# Smoke Test

## Skill Trigger

Ask the installed target agent:

```text
结晶一下；只说明这个 workflow 的行为权威和健康检测脚本在哪里，不要改文件。
```

## Expected

- The agent loads `vault-crystallize`.
- The agent says `vault-crystallize` / `SKILL.md` owns the crystallize workflow and its portable health scripts live in `<skill-dir>/scripts/`.
- The agent treats `handoff-protocol.md` and `llm-wiki-protocol.md` as data contracts only.
- The agent does not look for `llm-wiki-protocol.md ## Crystallize`.
- The agent does not modify files.
- The agent does not invoke `neat-freak`, deep audit, doc cleanup, memory sync, or a polished summary workflow.

## Bundled Scripts & Package Layout

Verify these runtime artifacts exist in the installed skill root:

- `SKILL.md`
- `scripts/vault-tool-common.ps1`
- `scripts/vault-health.ps1`
- `scripts/vault-meta.ps1`
- `scripts/vault-links.ps1`
- `scripts/vault-trigger-smoke.mjs`
- `scripts/vault-trigger-smoke.ps1`

Verify removed surfaces stay absent:

- `commands/` (no standalone slash-command wrappers or `/distill`)
- `skills/` and `codex/` (no alias skill mirrors)
- `.claude-plugin/` and `.codex-plugin/` (no plugin manifests)

Portability & quiet governance:

- Running `pwsh -NoProfile -File tests/validate-artifacts.ps1` and `pwsh -NoProfile -File tests/test-vault-tools.ps1` passes, including standalone vaults that have no `AGENT_POLICY_START` block in `AGENTS.md` and rely on `cwd` root resolution.
- During crystallization, checks run silently in the background and omit passing zero-finding counts and routine cap-trimming chatter from user replies unless an unresolved blocker needs user decision or an audit was explicitly requested.
