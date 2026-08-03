# Changelog

## 0.4.2 - 2026-08-03

- Removes the redundant `crystallize` and `distill` alias skills; the main skill metadata already handles those triggers.
- Keeps the main `vault-crystallize` skill and native command wrappers as the supported invocation surfaces.
- Rejects reintroducing the removed alias skill directories during artifact validation.

## 0.4.1 - 2026-07-02

- Clarifies the rule-of-two boundary: it fires only on other-project wiki entries actually read or explicitly cited this session, never on private agent memory, model recall, or unread sources.
- Documents that vault wrap-up rules may propose crystallize when a non-trivial task ends; the proposal path lives in the vault protocol, promotion behavior stays in this skill.
- Adds a failure mode for overclaiming rule-of-two coverage.

## 0.4.0 - 2026-07-02

- Adds a reuse-scope routing step to `crystallize`: general conclusions go to `global/llm-wiki/<topic>.md` topic pages, projects keep application details plus a pointer (single ownership, rule of two, read-before-write merge).
- Review checklist now enforces cross-layer dedupe and llm-wiki-format entry schemas: claim pages key by stable subject name, event pages key by date.
- Adds a failure mode for appending dated entries to claim pages instead of merging in place.

## 0.3.3 - 2026-06-30

- Removes Codex plugin metadata and the duplicate `codex/` alias mirror.
- Keeps `skills/` as the single shared ordinary alias source for Codex and Claude.
- Adds validation that plugin manifests and duplicate alias directories do not return.

## 0.3.2 - 2026-06-30

- Removes the Claude plugin manifest path; Claude explicit invocation now uses ordinary skills and legacy command files only.
- Documents the ordinary Codex and Claude sibling-skill layouts for `vault-crystallize`, `crystallize`, and `distill`.
- Updates validation and docs so Claude does not require `.claude-plugin` and Codex aliases are plugin-neutral.

## 0.3.1 - 2026-06-30

- Adds Codex plugin metadata and `$crystallize` / `$distill` alias skills under `skills/` and `codex/`.
- Adds root `commands/crystallize.md` / `commands/distill.md` files for bare Claude slash-command registration.
- Adds artifact validation for manifests, command wrappers, and alias skills.

## 0.3.0 - 2026-06-30

- Adds native slash-command source files for Codex, Claude Code, and Gemini CLI.
- Keeps `SKILL.md` as behavior authority while exposing `/crystallize` and `/distill` explicit invocation adapters.
- Documents agent-specific registration paths and smoke-test expectations.

## 0.2.0 - 2026-06-30

- Moves crystallize behavior authority into `SKILL.md`.
- Removes the dependency on `llm-wiki-protocol.md ## Crystallize`.
- Drops junction/local discovery guidance from the public skill repo.
- Updates smoke tests for the new authority boundary.

## 0.1.0 - 2026-06-29

- Initial public-repo staging version.
- Includes `crystallize` and `distill` command workflows.
- Documents agent-specific discovery instead of relying on workspace `.agents/skills`.
