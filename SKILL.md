---
name: vault-crystallize
description: Use when working in an agent-managed knowledge vault and the user says "结晶", "结晶一下", or "crystallize"; when a non-trivial vault task reaches settled completion (work and verification closed, no pending user decision, low revision uncertainty) and qualifies for automatic wrap-up crystallization; or for explicit checkpointing of vault recovery state and stable knowledge. Do not use during mid-iteration drafting/tuning, or for generic cleanup, deep audit, doc sync, memory sync, or polished-summary requests.
---

# Vault Crystallize

This skill is the behavior authority for crystallizing recovery state and stable long-term knowledge in a knowledge vault, and bundles portable read-only health scripts under `scripts/`. Vault protocols are data contracts:

- `AGENTS.md` defines workspace boundaries, startup tiers, and write ownership.
- [[global/agent-rules/handoff-protocol]] routes to [[global/agent-rules/handoff-format]] for `Handoff.md` format, [[global/agent-rules/handoff-context-gate]] for the read gate, and [[global/agent-rules/handoff-lifecycle]] for write timing and lifecycle events.
- [[global/agent-rules/llm-wiki-protocol]] routes to [[global/agent-rules/llm-wiki-schema]], [[global/agent-rules/llm-wiki-routing]], [[global/agent-rules/llm-wiki-evidence]], [[global/agent-rules/llm-wiki-operations]], and [[global/agent-rules/llm-wiki-health]].
- [[global/agent-rules/llm-wiki-format]] routes to per-type template leaves ([[global/agent-rules/llm-wiki-format-index]], [[global/agent-rules/llm-wiki-format-claims]], [[global/agent-rules/llm-wiki-format-records]], [[global/agent-rules/llm-wiki-format-subjects]]).

Do not look for a `## Crystallize` section in the protocol. If one exists in an old vault, prefer this skill for behavior and use the protocol only for data contracts.

## Boundary

Explicit triggers:

- `结晶`, `结晶一下`, `crystallize` -> checkpoint recovery state and stable long-term knowledge only when they changed.

Automatic wrap-up trigger:

- When a non-trivial task in a knowledge vault ends in **settled completion** — (1) requested deliverable and verification are closed, (2) the final reply asks the user nothing: no options to choose, no authorization, no clarifying question, and no "tell me if you want X" offer (optional follow-ups such as push or extra deployment go into `Handoff.md` `## Next Actions`, not into the reply as a question), and (3) low revision uncertainty (the result is settled rather than a tentative draft, subjective style/UI trial, or unconfirmed domain assumption likely to be revised next turn) — run this workflow automatically in the same final turn whenever recovery state, project state, or stable reusable knowledge changed.
- If any condition fails, do not run this workflow and do not write `llm-wiki/` at all (no timeline, decisions, methods, or global topics) and never emit `已结晶`; at most update `Handoff.md` with the pending choice under `## Open Questions`. An explicit user `结晶` request overrides this hold.

Do not use this skill for `neat-freak`, deep audits, broad doc cleanup, memory sync, or a polished "结晶版" summary unless the user explicitly asks for that separate task. Bare "整理一下" and "sync my notes" without vault recovery or knowledge-checkpoint intent are not crystallize triggers.

Vault wrap-up rules ([[global/agent-rules/handoff-lifecycle#Auto-Crystallize Gate]]) define when task wrap-up invokes auto-crystallize versus holding off; promotion, routing, causal-chain filtering, validation, and reporting behavior stay in this skill.

Agents that have not installed this skill are an installation/update concern, not a reason to duplicate crystallize behavior back into vault protocols. Do not create `.claude/skills`, `.agents/skills`, standalone slash-command wrappers, alias skills, junctions, or per-agent install paths unless the user explicitly asks for installation work.

## Language Defaults

Write `Handoff.md` and `llm-wiki/` content in Chinese by default. Keep stable technical identifiers in English, including code, commands, variable names, paths, API names, package names, and source titles when preserving the original title matters.

Use another language only when the user explicitly asks for it, when quoting source material, or when an existing project rule is more specific for that unit.

## Workflow

1. Identify the current unit:
   - Work under `projects/<name>/` -> that project.
   - Work under `research/<name>/` -> that research domain, unless a submodule has its own `Handoff.md`.
   - Standalone single-unit vault -> root `Handoff.md` and `llm-wiki/`.
   - Vault governance or cross-vault rules -> root `Handoff.md` and `global/llm-wiki/`.
2. Read the current unit `Handoff.md` before claiming current project state. If the unit is unclear in a multi-unit vault, read root `Handoff.md` as the active-project index; if still unclear, ask one concise question.
3. Decide whether anything actually changed:
   - Recovery point changed -> update the current unit `Handoff.md`.
   - Project state changed during a non-trivial session -> append one compact event to `llm-wiki/timeline.md` following [[global/agent-rules/llm-wiki-operations#Project Timeline]]; no event for a no-change session.
   - Stable conclusion another thread should know long-term -> update the matching existing `llm-wiki/` page.
   - No recovery, project-state, or long-term change -> write nothing and say why (or omit `已结晶` on automatic wrap-up evaluation).
4. Route each stable conclusion by reuse scope before writing (when the vault maintains `global/llm-wiki/` per [[global/agent-rules/llm-wiki-routing#Global LLM Wiki]]):
   - Ask: would this conclusion stay true and useful in a different project doing a similar task tomorrow? Yes -> write the general fact to the matching `global/llm-wiki/<topic>.md` page and keep only project-specific application details plus a wikilink pointer in the project wiki. Unsure -> keep it project-level (default down).
   - Rule of two: if this session used or rewrote a conclusion that lives in another project's wiki, promote it to a global topic page now. This rule fires only when the session actually read or explicitly cited that other project's wiki entry; it does not claim coverage of private agent memory, model recall, or sources never read this session — those cases route by the reuse-scope question above.
   - Read before write: read the target topic page first and merge into an existing same-subject entry when one exists; never blind-append. Create a new topic page only when no existing topic fits, and update `## Triggers` in `global/llm-wiki/index.md` in the same pass.
5. Write only the right layer:
   - `Handoff.md` gets current status, active files, open questions, next actions, and resume context following [[global/agent-rules/handoff-format#Standard Format]].
   - `llm-wiki/timeline.md` gets the chronological project-state change following [[global/agent-rules/llm-wiki-operations#Project Timeline]] and [[global/agent-rules/llm-wiki-format-records#timeline.md]]; it is not a transcript.
   - Other `llm-wiki/` pages get stable decisions, methods, pitfalls, memory, entity/concept, or evidence entries matching their [[global/agent-rules/llm-wiki-schema#Minimum Structure & On-Demand Pages]] roles and [[global/agent-rules/llm-wiki-format]] templates.
   - Before promoting any reusable conclusion, run the deep-extraction gate:
     1. **现象/触发：** what was observed and what task condition exposed it.
     2. **机制/根因：** why it happened; separate this from the chosen fix or decision.
     3. **干预：** what changed, including the rejected or ineffective alternatives when they explain the choice.
     4. **迁移判据：** when the conclusion applies to a new case, and when it does not.
     5. **证据与置信度：** cite the source or experiment and mark inference separately from direct evidence.
     If the source supports only the symptom and the fix, keep it as incident evidence or an explicitly scoped local note; do not promote it to a general method or pitfall. Missing mechanism or transfer criteria must be recorded as `待验证`, not filled with plausible prose.
   - `log.md` is only for genuinely major knowledge operations following [[global/agent-rules/llm-wiki-operations#Operation Log]], not routine crystallize.
   - Tool-private memory, process replay, and agent caches never become vault authority.
6. If `Handoff.md` has `## Tracks`, sweep all live tracks before finalizing. Preserve non-focus tracks unless the work explicitly closed them.
7. Run the Review Checklist and bundled Validation scripts below silently before reporting completion.
8. Report completion cleanly:
   - Whenever crystallization writes updates (or confirms at settled auto-wrap-up that recovery state was checkpointed and no new long-term wiki entry was needed), explicitly mark **`已结晶`** in the user-facing reply and summarize what was crystallized in 1–2 concise sentences. When auto-triggered at task completion, fold **`已结晶`** and this brief summary directly into the final deliverable response so the user knows no manual `结晶一下` follow-up is needed.
   - If nothing changed at all: on explicit invocation, write nothing and state why; on automatic wrap-up evaluation, write nothing and omit `已结晶`.
   - Keep validation checks and cap-compliance housekeeping silent (see Validation).

## Review Checklist

Handoff review:

- Exactly the required sections from [[global/agent-rules/handoff-format#Standard Format]]; `## Tracks` is optional only for parallel live tracks.
- If `## Tracks` exists, exactly one track has `[focus]`.
- `## Last Done` has at most 4 entries, reverse chronological, each ending with a date.
- `## Next Actions` has at most 3 concrete checkbox items.
- `## Active Files` explains why each file is active now, not what the file is.
- `## Decisions` contains a wikilink to `[[llm-wiki/decisions]]` or a decision block ID, or says `None`.
- `## Resume` tells the next agent what to read and what mental model to keep.

LLM wiki review:

- New or significantly changed pages have frontmatter required by [[global/agent-rules/llm-wiki-schema#Frontmatter]].
- The page type matches the content: decision, method, pitfall, memory, evidence, entity, concept, glossary, timeline, or operation log.
- New pages and new or materially changed reusable methods, decisions, or pitfalls on existing pages are discoverable through current task-routing descriptions per [[global/agent-rules/llm-wiki-routing#Integrate]]: if existing index or topic routing already covers the problem, leave it alone; otherwise add or update one concise task -> page/heading entry. Keep `Read First` <= 3 stable must-knows; task-specific entries use optional `Task Routes` (or existing relevant routing), no exhaustive catalog or one line per entry.
- Timeline entries are dated `## YYYY-MM-DD · <title>` headings following [[global/agent-rules/llm-wiki-operations#Project Timeline]] and summarize project-state changes, not session transcripts.
- Claims have confidence; evidence claims point to sources.
- Unresolved contradictions are recorded in the designated place following [[global/agent-rules/llm-wiki-evidence#Pending Contradictions]] instead of hidden.
- Cross-project reusable conclusions are routed to `global/llm-wiki/` topic pages following [[global/agent-rules/llm-wiki-routing#Global LLM Wiki]]; no fact is duplicated across layers (project keeps application details plus a pointer).
- Entry headings and field sets match the [[global/agent-rules/llm-wiki-format]] templates for the page type per [[global/agent-rules/llm-wiki-schema#Page Format Standard]]: claim pages ([[global/agent-rules/llm-wiki-format-claims]]) key by stable subject name, event pages ([[global/agent-rules/llm-wiki-format-records]]) key by date.
- No aliased wikilinks appear inside Markdown tables.

Behavior review:

- Do not run or invoke `neat-freak` unless explicitly requested.
- Do not broaden into doc cleanup, memory sync, or formatting churn.
- Do not manage agent-local skill installation unless explicitly requested.
- Do not write if nothing changed; reporting "nothing changed" is a valid outcome on explicit invocation.

## Validation

Run the read-only scripts bundled in `scripts/` (relative to this `SKILL.md` directory) silently as an internal agent self-check, passing `-Root "<vault-root>"` (or running from inside the target vault so `-Root` auto-detects the vault root):

- `pwsh -NoProfile -File "<skill-dir>/scripts/vault-health.ps1" -Root "<vault-root>"` — Handoff sections and format caps, root Handoff active-unit index (on multi-unit vaults), `Read First` cap, unit skeleton, agent-doc placement, frontmatter presence, `timeline.md` headings, and table aliased wikilinks.
- `pwsh -NoProfile -File "<skill-dir>/scripts/vault-meta.ps1" -Root "<vault-root>" -Audit` — `llm-wiki` frontmatter required fields, enum values, and `updated` dates (omit `-Audit` to query stale or low-confidence pages).
- `pwsh -NoProfile -File "<skill-dir>/scripts/vault-links.ps1" -Root "<vault-root>"` — broken `[[wikilinks]]` and unindexed `llm-wiki` pages.
- `node "<skill-dir>/scripts/vault-trigger-smoke.mjs" --root "<vault-root>"` (or `vault-trigger-smoke.ps1`) — run only when the vault maintains `global/llm-wiki/index.md` `## Triggers` and `global/llm-wiki/trigger-smoke.md`, and global triggers or topics were changed.

Portability and silent governance:

- The bundled scripts read an optional `<!-- AGENT_POLICY_START ... AGENT_POLICY_END -->` JSON block in the target vault's root `AGENTS.md` when present, and otherwise fall back to built-in portable defaults (supporting both `projects/*` + `research/*` multi-unit vaults and standalone single-unit vaults).
- If PowerShell 7 (`pwsh`) is unavailable on the host, apply the Review Checklist directly to the touched files. Missing host `pwsh` is not a crystallize failure.
- Fix any format, cap, frontmatter, or link issue introduced in the files touched by this pass silently before concluding; never auto-fix pre-existing findings in unrelated units without user approval.
- Unless the user explicitly asked for a health or validation audit, never report passing check counts, zero-finding outputs, unavailable optional-runtime notices, or routine cap-compliance housekeeping (such as sliding-window pruning of `Last Done` / `Next Actions` or `Read First` cap trimming). Surface validation details only when an unresolved error, semantic contradiction, or blocker requires user decision.

## Common Failure Modes

| Failure | Correction |
|---|---|
| "Other agents without the skill will not crystallize." | Install/update distribution solves that. Do not duplicate behavior into protocols. |
| Reads `llm-wiki-protocol.md ## Crystallize`. | Stop; this skill owns crystallize behavior. Protocols define formats, gates, and health checks only. |
| Auto-crystallizes during active trial/drafting or open decisions. | Hold off until work and verification are closed with no pending user decision or likely rework; omit `已结晶` while holding off. |
| Offers the user options, asks for authorization, or ends with "tell me if you want X", yet still writes `llm-wiki/` and reports `已结晶`. | Any question in the reply means not settled. Write only `Handoff.md` `## Open Questions`; move optional follow-ups to `## Next Actions` instead of asking. |
| Dumps passing validation zeroes or cap-trimming logs to the user. | Keep passing checks and routine sliding-window / `Read First` pruning silent; report only `已结晶` plus what state or knowledge changed (or unresolved blockers). |
| Broadens into "cleanup docs" or `neat-freak`. | Do not invoke doc cleanup, deep audit, or memory sync unless explicitly requested. |
| Writes process logs to `llm-wiki/`. | Only stable conclusions belong there. |
| Appends to stale Handoff lists. | Rewrite sliding windows within the documented caps. |
| Appends a new dated entry to a claim page (methods / pitfalls / topic) instead of merging. | Claim pages key by subject: locate the existing entry, rewrite it in place, bump `updated` / `验证于`. |
| Claims rule of two covers private memory or unread sources. | Rule of two needs an other-project wiki entry actually read or explicitly cited this session; otherwise route by the reuse-scope question. |
