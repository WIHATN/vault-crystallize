#!/usr/bin/env node

import fs from 'node:fs';
import path from 'node:path';

function resolveDefaultVaultRoot(startDir = process.cwd()) {
  let cur = path.resolve(startDir);
  let policyCandidate = null;
  let triggerCandidate = null;

  while (cur) {
    const agentsFile = path.join(cur, 'AGENTS.md');
    if (fs.existsSync(agentsFile)) {
      try {
        const raw = fs.readFileSync(agentsFile, 'utf8');
        if (/<!--\s*AGENT_POLICY_START\s*\{[\s\S]*?\}\s*AGENT_POLICY_END\s*-->/.test(raw)) {
          policyCandidate = cur;
          break;
        }
      }
      catch {
        // ignore unreadable AGENTS.md and continue walking upward
      }
    }
    if (!triggerCandidate && fs.existsSync(path.join(cur, 'global', 'llm-wiki', 'index.md'))) {
      triggerCandidate = cur;
    }
    const parent = path.dirname(cur);
    if (!parent || parent === cur) break;
    cur = parent;
  }

  return policyCandidate ?? triggerCandidate ?? path.resolve(startDir);
}

function parseArgs(argv) {
  const args = { root: '', json: false, reportPath: '' };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--json') args.json = true;
    else if (arg === '--root') args.root = path.resolve(argv[++i]);
    else if (arg === '--report-path') args.reportPath = path.resolve(argv[++i]);
    else if (arg === '-h' || arg === '--help') {
      console.log('Usage: node <skill-dir>/scripts/vault-trigger-smoke.mjs [--root <vault>] [--json] [--report-path <file>]');
      process.exit(0);
    }
    else throw new Error(`Unknown argument: ${arg}`);
  }
  return args;
}

function sectionBody(content, heading) {
  const lines = content.split(/\r?\n/);
  const start = lines.findIndex((line) => line.trim() === `## ${heading}`);
  if (start < 0) return '';
  const body = [];
  for (let i = start + 1; i < lines.length; i++) {
    if (/^##\s+/.test(lines[i])) break;
    body.push(lines[i]);
  }
  return body.join('\n');
}

function parseTriggers(indexContent) {
  const body = sectionBody(indexContent, 'Triggers');
  const entries = [];
  for (const line of body.split(/\r?\n/)) {
    const match = line.match(/^\s*-\s+(.+?)\s*->\s*\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|[^\]]+)?\]\]\s*$/);
    if (!match) continue;
    entries.push({ condition: match[1].trim(), topic: match[2].trim(), line: line.trim() });
  }
  return entries;
}

function parseFixtures(smokeContent) {
  const fixtures = [];
  for (const line of smokeContent.split(/\r?\n/)) {
    if (!/^\|\s*S\d+\s*\|/.test(line)) continue;
    const parts = line.split('|');
    if (parts.length < 5) continue;
    const id = parts[1].trim();
    const query = parts[2].trim();
    const expected = parts[3].trim();
    const hit = expected.match(/^hit\s*->\s*([A-Za-z0-9_-]+)\s*$/);
    const miss = expected.match(/^miss\s*->\s*(.+)$/);
    fixtures.push({
      id,
      query,
      expected,
      kind: hit ? 'hit' : miss ? 'miss' : 'invalid',
      topic: hit ? hit[1] : '',
    });
  }
  return fixtures;
}

function reportMarkdown(result) {
  const lines = [
    '# Trigger Smoke Report',
    '',
    `- Root: ${result.root}`,
    `- Trigger count: ${result.triggerCount}`,
    `- Fixture count: ${result.fixtureCount}`,
    `- Finding count: ${result.findingCount}`,
    '',
  ];
  if (result.findings.length === 0) {
    lines.push('No findings.');
  }
  else {
    lines.push('## Findings');
    for (const finding of result.findings) {
      lines.push(`- [${finding.code}] ${finding.target} - ${finding.message}`);
    }
  }
  return lines.join('\n');
}

const args = parseArgs(process.argv.slice(2));
const root = args.root ? path.resolve(args.root) : resolveDefaultVaultRoot();
const indexPath = path.join(root, 'global', 'llm-wiki', 'index.md');
const smokePath = path.join(root, 'global', 'llm-wiki', 'trigger-smoke.md');
const findings = [];

if (!fs.existsSync(indexPath)) {
  findings.push({ code: 'missing-index', target: 'global/llm-wiki/index.md', message: 'Global trigger router is missing.' });
}
if (!fs.existsSync(smokePath)) {
  findings.push({ code: 'missing-smoke', target: 'global/llm-wiki/trigger-smoke.md', message: 'Trigger smoke fixture file is missing.' });
}

let triggers = [];
let fixtures = [];
if (findings.length === 0) {
  triggers = parseTriggers(fs.readFileSync(indexPath, 'utf8'));
  fixtures = parseFixtures(fs.readFileSync(smokePath, 'utf8'));

  if (triggers.length === 0) findings.push({ code: 'no-triggers', target: 'global/llm-wiki/index.md', message: 'No trigger entries parsed under ## Triggers.' });
  if (triggers.length > 12) findings.push({ code: 'too-many-triggers', target: 'global/llm-wiki/index.md', message: `Trigger count is ${triggers.length}; protocol max is 12.` });
  if (fixtures.length === 0) findings.push({ code: 'no-fixtures', target: 'global/llm-wiki/trigger-smoke.md', message: 'No S-number smoke fixtures parsed.' });
  const fixtureCap = triggers.length + 4;
  if (fixtures.length > fixtureCap) findings.push({ code: 'too-many-fixtures', target: 'global/llm-wiki/trigger-smoke.md', message: `Smoke fixture count is ${fixtures.length}; protocol max is trigger count + 4 = ${fixtureCap}.` });

  const missCount = fixtures.filter((fixture) => fixture.kind === 'miss').length;
  if (missCount < 2) findings.push({ code: 'too-few-miss-fixtures', target: 'global/llm-wiki/trigger-smoke.md', message: `Smoke fixtures include ${missCount} miss scenario(s); protocol minimum is 2.` });

  const topicMap = new Map(triggers.map((trigger) => [trigger.topic, trigger]));
  for (const fixture of fixtures) {
    if (fixture.kind === 'invalid') {
      findings.push({ code: 'invalid-fixture-expectation', target: fixture.id, message: `Invalid expectation: ${fixture.expected}` });
      continue;
    }
    if (fixture.kind !== 'hit') continue;
    const trigger = topicMap.get(fixture.topic);
    if (!trigger) {
      findings.push({ code: 'fixture-topic-not-in-triggers', target: fixture.id, message: `Fixture expects topic '${fixture.topic}', but no trigger points to it.` });
      continue;
    }
    const topicPath = path.join(root, 'global', 'llm-wiki', `${fixture.topic}.md`);
    if (!fs.existsSync(topicPath)) {
      findings.push({ code: 'fixture-topic-file-missing', target: fixture.id, message: `Fixture expects missing topic file: global/llm-wiki/${fixture.topic}.md` });
    }
  }

  for (const trigger of triggers) {
    if (!fixtures.some((fixture) => fixture.kind === 'hit' && fixture.topic === trigger.topic)) {
      findings.push({ code: 'trigger-without-hit-fixture', target: trigger.topic, message: `Trigger topic '${trigger.topic}' has no hit fixture.` });
    }
  }
}

const result = {
  root,
  triggerCount: triggers.length,
  fixtureCount: fixtures.length,
  findingCount: findings.length,
  findings,
};
const output = args.json ? `${JSON.stringify(result, null, 2)}\n` : `${reportMarkdown(result)}\n`;

if (args.reportPath) {
  if (fs.existsSync(args.reportPath)) throw new Error(`ReportPath already exists: ${args.reportPath}`);
  fs.writeFileSync(args.reportPath, output, 'utf8');
}
else {
  process.stdout.write(output);
}

if (findings.length > 0) process.exit(1);
