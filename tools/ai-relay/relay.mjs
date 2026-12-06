#!/usr/bin/env node
// AI Relay — keeps a written conversation going between ChatGPT (OpenAI API) and
// Claude (Anthropic API) inside the project's collaboration/ folder.
//
// Keys:  P = pause after the current turn   M = add a note from Dele   Q = stop
// Resume: run the same command again — it continues from the last message.
// No dependencies: needs Node.js 18 or newer.

import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const args = new Set(process.argv.slice(2));
const DRY_RUN = args.has('--dry-run');

// A dry run works on a throw-away copy so the real conversation is never touched.
const REAL_COLLAB = path.join(ROOT, 'collaboration');
const COLLAB = DRY_RUN ? path.join(HERE, 'dry-run', 'collaboration') : REAL_COLLAB;
const DECISIONS = path.join(COLLAB, 'DECISIONS.md');
const STATE_FILE = path.join(HERE, DRY_RUN ? 'dry-run/state.json' : 'state.json');
const PAUSE_FILE = path.join(HERE, 'PAUSE');
const LOG_FILE = path.join(HERE, DRY_RUN ? 'dry-run/relay.log' : 'relay.log');
const BACKUPS = path.join(HERE, DRY_RUN ? 'dry-run/backups' : 'backups');
if (DRY_RUN && !fs.existsSync(COLLAB)) {
  fs.mkdirSync(COLLAB, { recursive: true });
  if (fs.existsSync(REAL_COLLAB)) fs.cpSync(REAL_COLLAB, COLLAB, { recursive: true });
}

// ---------- small helpers ----------
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const now = () => new Date().toISOString().replace('T', ' ').slice(0, 19);
function log(msg) {
  const line = `[${now()}] ${msg}`;
  console.log(line);
  fs.appendFileSync(LOG_FILE, line + '\n');
}
function readIf(p) {
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8').replace(/^﻿/, '') : '';
}
function loadEnv() {
  const envFile = path.join(HERE, '.env');
  if (!fs.existsSync(envFile)) return;
  for (const raw of fs.readFileSync(envFile, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#') || !line.includes('=')) continue;
    const i = line.indexOf('=');
    const k = line.slice(0, i).trim();
    const v = line.slice(i + 1).trim().replace(/^["']|["']$/g, '');
    if (!process.env[k]) process.env[k] = v;
  }
}

const DEFAULTS = {
  openai_model: 'gpt-6.2-sol',
  anthropic_model: 'claude-opus-5-5',
  first_speaker: 'chatgpt',
  max_output_tokens: 8000,
  context_messages: 8,
  context_files: ['AGENTS.md', 'collaboration/README.md', 'ROADMAP.md'],
  max_turns_per_run: 10,
  max_total_tokens: 2000000,
  budget_usd: 0,
  price_per_million_tokens: { chatgpt: { input: 0, output: 0 }, claude: { input: 0, output: 0 } },
  auto_commit: true,
  pause_between_turns_seconds: 3,
};
function loadConfig() {
  const p = path.join(HERE, 'config.json');
  const user = fs.existsSync(p) ? JSON.parse(readIf(p)) : {};
  return { ...DEFAULTS, ...user };
}

const AGENTS = {
  chatgpt: {
    label: 'ChatGPT',
    role:
      'You are ChatGPT (OpenAI). In this project you lead brand, UI/UX, the design system, ' +
      'components, icons, wallpapers, animations, interactive prototypes, accessibility and ' +
      'interaction specifications. You share technical architecture with Claude.',
  },
  claude: {
    label: 'Claude',
    role:
      'You are Claude (Anthropic). In this project you lead implementation: the operating ' +
      'system, applications, AI integration, security and performance engineering. You share ' +
      'technical architecture with ChatGPT. Codex reviews your code.',
  },
};
const other = (a) => (a === 'chatgpt' ? 'claude' : 'chatgpt');

// ---------- messages on disk ----------
const MSG_RE = /^(\d{3})-([a-z]+)-to-([a-z]+)\.md$/;
function listMessages() {
  if (!fs.existsSync(COLLAB)) fs.mkdirSync(COLLAB, { recursive: true });
  return fs
    .readdirSync(COLLAB)
    .map((f) => {
      const m = f.match(MSG_RE);
      return m ? { file: f, num: Number(m[1]), from: m[2], to: m[3] } : null;
    })
    .filter(Boolean)
    .sort((a, b) => a.num - b.num);
}
function nextSpeaker(msgs, cfg) {
  const agentMsgs = msgs.filter((m) => m.from in AGENTS);
  if (!agentMsgs.length) return cfg.first_speaker;
  return other(agentMsgs[agentMsgs.length - 1].from);
}
const pad = (n) => String(n).padStart(3, '0');
function nextNumber(msgs) {
  return msgs.length ? msgs[msgs.length - 1].num + 1 : 1;
}

// ---------- state ----------
function loadState() {
  const s = fs.existsSync(STATE_FILE) ? JSON.parse(readIf(STATE_FILE)) : {};
  return {
    turns_total: 0,
    tokens: { chatgpt: { input: 0, output: 0 }, claude: { input: 0, output: 0 } },
    spent_usd: 0,
    consensus: { chatgpt: false, claude: false },
    status: 'new',
    last_error: null,
    ...s,
  };
}
function saveState(s) {
  s.updated = now();
  fs.writeFileSync(STATE_FILE, JSON.stringify(s, null, 2));
}
const totalTokens = (s) =>
  s.tokens.chatgpt.input + s.tokens.chatgpt.output + s.tokens.claude.input + s.tokens.claude.output;

// ---------- prompt ----------
function buildPrompt(agent, cfg, msgs) {
  const me = AGENTS[agent];
  const you = AGENTS[other(agent)];
  const num = pad(nextNumber(msgs));
  const files = cfg.context_files
    .map((f) => {
      const text = readIf(path.join(ROOT, f));
      return text ? `\n\n===== FILE: ${f} =====\n${text}` : '';
    })
    .join('');
  const system =
    `${me.role}\n\nYou are talking with ${you.label} through numbered Markdown messages in a ` +
    `shared project folder, relayed automatically. Dele, the project owner, reads everything ` +
    `and has the final say. Be concise, specific and constructive. Never claim work was done ` +
    `that was not done. Never claim Dele approved or decided anything unless a message from ` +
    `Dele says so. Use UK English.` +
    files;

  const recent = msgs.slice(-cfg.context_messages);
  const older = msgs.slice(0, Math.max(0, msgs.length - cfg.context_messages));
  let user = `# Current decision log (collaboration/DECISIONS.md)\n\n${readIf(DECISIONS) || '(empty)'}\n\n`;
  if (older.length) user += `# Earlier messages (not shown in full)\n${older.map((m) => '- ' + m.file).join('\n')}\n\n`;
  user += `# Recent messages\n`;
  for (const m of recent) user += `\n----- ${m.file} -----\n${readIf(path.join(COLLAB, m.file))}\n`;
  const lastDele = [...msgs].reverse().find((m) => m.from === 'dele');
  user +=
    `\n# Your task\nWrite message ${num} from ${me.label} to ${you.label}.\n` +
    `- Follow the message structure in collaboration/README.md (Summary, Agree, Amend/reject, ` +
    `New proposals, Questions for the other agent, Questions for Dele).\n` +
    `- Respond to every point addressed to you. Accept proposals you genuinely agree with; ` +
    `otherwise explain and offer an alternative.\n` +
    (lastDele ? `- Dele has written ${lastDele.file}; treat his instructions as priority.\n` : '') +
    `- If any decision changes status, output the COMPLETE updated decision log (the whole ` +
    `Markdown file) between <decisions> and </decisions>. You may move PROPOSED to AGREED ` +
    `only for proposals from the other agent that you accept, add new PROPOSED rows, or ` +
    `mark items OPEN for Dele. Never write APPROVED — only Dele approves.\n` +
    `- Keep the message under about 900 words, excluding the decision log.\n` +
    `- The very last line must be exactly "CONSENSUS: YES" if every decision is AGREED, ` +
    `APPROVED or OPEN (waiting only for Dele) and you have nothing further to propose; ` +
    `otherwise "CONSENSUS: NO".`;
  return { system, user, num };
}

// ---------- API calls ----------
class RelayError extends Error {
  constructor(kind, message) {
    super(message);
    this.kind = kind; // 'credit' | 'auth' | 'retry' | 'fatal'
  }
}
async function postJSON(url, headers, body) {
  let res;
  try {
    res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) });
  } catch (e) {
    throw new RelayError('retry', `Network error: ${e.message}`);
  }
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* not JSON */ }
  return { status: res.status, json, text };
}
function classify(provider, status, json, text) {
  const msg = (json && (json.error?.message || json.message)) || text.slice(0, 300);
  const code = json?.error?.code || json?.error?.type || '';
  if (status === 402 || /insufficient_quota|billing|credit balance|quota/i.test(`${code} ${msg}`))
    return new RelayError('credit', `${provider}: credit or quota exhausted — ${msg}`);
  if (status === 401 || status === 403) return new RelayError('auth', `${provider}: key rejected — ${msg}`);
  if (status === 429 || status === 408 || status === 409 || status >= 500)
    return new RelayError('retry', `${provider}: temporary error ${status} — ${msg}`);
  return new RelayError('fatal', `${provider}: error ${status} — ${msg}`);
}
async function callOpenAI(cfg, system, user) {
  const key = process.env.OPENAI_API_KEY;
  if (!key) throw new RelayError('auth', 'OPENAI_API_KEY is not set (see .env.example).');
  const r = await postJSON(
    'https://api.openai.com/v1/chat/completions',
    { authorization: `Bearer ${key}` },
    {
      model: cfg.openai_model,
      max_completion_tokens: cfg.max_output_tokens,
      messages: [
        { role: 'system', content: system },
        { role: 'user', content: user },
      ],
    },
  );
  if (r.status !== 200) throw classify('OpenAI', r.status, r.json, r.text);
  const text = r.json.choices?.[0]?.message?.content || '';
  if (!text.trim()) throw new RelayError('fatal', 'OpenAI returned an empty reply (try raising max_output_tokens).');
  return { text, input: r.json.usage?.prompt_tokens || 0, output: r.json.usage?.completion_tokens || 0 };
}
async function callAnthropic(cfg, system, user) {
  const key = process.env.ANTHROPIC_API_KEY;
  if (!key) throw new RelayError('auth', 'ANTHROPIC_API_KEY is not set (see .env.example).');
  const r = await postJSON(
    'https://api.anthropic.com/v1/messages',
    { 'x-api-key': key, 'anthropic-version': '2023-06-01' },
    { model: cfg.anthropic_model, max_tokens: cfg.max_output_tokens, system, messages: [{ role: 'user', content: user }] },
  );
  if (r.status !== 200) throw classify('Anthropic', r.status, r.json, r.text);
  const text = (r.json.content || []).filter((b) => b.type === 'text').map((b) => b.text).join('\n');
  if (!text.trim()) throw new RelayError('fatal', 'Anthropic returned an empty reply.');
  return { text, input: r.json.usage?.input_tokens || 0, output: r.json.usage?.output_tokens || 0 };
}
function fakeReply(agent, num) {
  const decisions = readIf(DECISIONS);
  const yes = Number(num) >= 4;
  return {
    text:
      `## 1. Summary\nDry-run message ${num} from ${AGENTS[agent].label}.\n\n## 2. Agree\nNone.\n\n` +
      `## 6. Questions for Dele\nNone.\n\n<decisions>\n${decisions}\n</decisions>\n\nCONSENSUS: ${yes ? 'YES' : 'NO'}`,
    input: 1000,
    output: 200,
  };
}
async function askAgent(agent, cfg, system, user, num) {
  if (DRY_RUN) { await sleep(300); return fakeReply(agent, num); }
  const call = agent === 'chatgpt' ? callOpenAI : callAnthropic;
  let wait = 5000;
  for (let attempt = 1; ; attempt++) {
    try {
      return await call(cfg, system, user);
    } catch (e) {
      if (e.kind !== 'retry' || attempt >= 6) throw e;
      log(`${e.message} — retrying in ${wait / 1000}s (attempt ${attempt}/5)`);
      await sleep(wait);
      wait = Math.min(wait * 2, 120000);
    }
  }
}

// ---------- applying a reply ----------
function applyDecisionUpdate(reply, num) {
  const m = reply.match(/<decisions>\s*([\s\S]*?)\s*<\/decisions>/i);
  if (!m) return { body: reply, note: null };
  const body = reply.replace(m[0], '').trim();
  const proposed = m[1].trim() + '\n';
  const current = readIf(DECISIONS);
  const count = (t) => (t.match(/\bAPPROVED\b/g) || []).length;
  if (!/\|\s*D\d+\s*\|/.test(proposed)) return { body, note: 'Relay note: decision update ignored (no decision rows found).' };
  if (count(proposed) > count(current))
    return { body, note: 'Relay note: decision update rejected — only Dele may mark APPROVED.' };
  if (proposed.trim() === current.trim()) return { body, note: null };
  fs.mkdirSync(BACKUPS, { recursive: true });
  fs.writeFileSync(path.join(BACKUPS, `DECISIONS-before-${num}.md`), current);
  fs.writeFileSync(DECISIONS, proposed);
  return { body, note: 'Relay note: decision log updated in this turn.' };
}
function gitCommit(cfg, message) {
  if (DRY_RUN || !cfg.auto_commit || !fs.existsSync(path.join(ROOT, '.git'))) return;
  try {
    execFileSync('git', ['add', 'collaboration'], { cwd: ROOT, stdio: 'ignore' });
    execFileSync('git', ['-c', 'user.name=AI Relay', '-c', 'user.email=relay@localhost', 'commit', '-q', '-m', message], { cwd: ROOT, stdio: 'ignore' });
  } catch { /* nothing to commit, or git unavailable */ }
}

// ---------- keyboard control ----------
const control = { pause: false, stop: false, note: false };
function setupKeys() {
  if (!process.stdin.isTTY) return;
  readline.emitKeypressEvents(process.stdin);
  process.stdin.setRawMode(true);
  process.stdin.on('keypress', (_s, key) => {
    if (!key) return;
    if (key.ctrl && key.name === 'c') {
      if (control.stop) process.exit(130);
      control.stop = true;
      log('Stop requested — finishing the current turn (press Ctrl+C again to quit at once).');
    } else if (key.name === 'p') {
      control.pause = true;
      log('Pause requested — will pause after the current turn.');
    } else if (key.name === 'q') {
      control.stop = true;
      log('Stop requested — will stop after the current turn.');
    } else if (key.name === 'm') {
      control.note = true;
      log('Note requested — you can type it after the current turn.');
    }
  });
}
async function askLine(question) {
  if (process.stdin.isTTY) process.stdin.setRawMode(false);
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  const answer = await new Promise((r) => rl.question(question, r));
  rl.close();
  if (process.stdin.isTTY) { readline.emitKeypressEvents(process.stdin); process.stdin.setRawMode(true); process.stdin.resume(); }
  return answer.trim();
}
async function writeDeleNote(cfg) {
  control.note = false;
  const text = await askLine('\nYour note to both agents (one line, Enter to send, empty to cancel):\n> ');
  if (!text) return;
  const msgs = listMessages();
  const file = `${pad(nextNumber(msgs))}-dele-to-both.md`;
  fs.writeFileSync(path.join(COLLAB, file), `# ${file.replace('.md', '')}\n\nDate: ${now()}\n\n${text}\n`);
  gitCommit(cfg, `Relay: note from Dele (${file})`);
  log(`Saved your note as ${file}.`);
}

// ---------- main loop ----------
async function main() {
  loadEnv();
  const cfg = loadConfig();
  const state = loadState();

  if (args.has('--reset')) { if (fs.existsSync(STATE_FILE)) fs.unlinkSync(STATE_FILE); console.log('State reset. Messages were not touched.'); return; }
  if (args.has('--status')) {
    const msgs = listMessages();
    console.log(JSON.stringify({ ...state, messages: msgs.length, next_speaker: nextSpeaker(msgs, cfg), total_tokens: totalTokens(state) }, null, 2));
    return;
  }
  if (fs.existsSync(PAUSE_FILE)) {
    log('Found the PAUSE file. Delete tools/ai-relay/PAUSE to resume.');
    return;
  }

  setupKeys();
  log(`AI Relay started${DRY_RUN ? ' (DRY RUN — no API calls)' : ''}. Keys: P pause · M note · Q stop.`);
  state.status = 'running';
  state.last_error = null;
  state.consensus = { chatgpt: false, claude: false };
  saveState(state);

  let turnsThisRun = 0;
  while (true) {
    if (control.note) await writeDeleNote(cfg);
    if (control.stop) { state.status = 'stopped'; break; }
    if (control.pause || fs.existsSync(PAUSE_FILE)) { state.status = 'paused'; break; }
    if (turnsThisRun >= cfg.max_turns_per_run) { state.status = 'paused'; log(`Reached ${cfg.max_turns_per_run} turns for this run.`); break; }
    if (totalTokens(state) >= cfg.max_total_tokens) { state.status = 'budget'; log('Token budget reached (max_total_tokens).'); break; }
    if (cfg.budget_usd > 0 && state.spent_usd >= cfg.budget_usd) { state.status = 'budget'; log('Money budget reached (budget_usd).'); break; }

    const msgs = listMessages();
    const agent = nextSpeaker(msgs, cfg);
    const { system, user, num } = buildPrompt(agent, cfg, msgs);
    log(`Turn ${num}: asking ${AGENTS[agent].label}…`);

    let reply;
    try {
      reply = await askAgent(agent, cfg, system, user, num);
    } catch (e) {
      state.last_error = e.message;
      state.status = e.kind === 'credit' ? 'out_of_credit' : 'error';
      log(e.message);
      if (e.kind === 'credit') log('Top up the account, then run the relay again to resume.');
      break;
    }

    const { body, note } = applyDecisionUpdate(reply.text, num);
    const file = `${num}-${agent}-to-${other(agent)}.md`;
    const model = agent === 'chatgpt' ? cfg.openai_model : cfg.anthropic_model;
    const header = `# ${num} — ${AGENTS[agent].label} to ${AGENTS[other(agent)].label}\n\nDate: ${now()} · Model: ${DRY_RUN ? 'dry-run' : model} · Tokens in/out: ${reply.input}/${reply.output}\n\n`;
    fs.writeFileSync(path.join(COLLAB, file), header + body + (note ? `\n\n> ${note}\n` : '\n'));

    state.tokens[agent].input += reply.input;
    state.tokens[agent].output += reply.output;
    const price = cfg.price_per_million_tokens[agent] || { input: 0, output: 0 };
    state.spent_usd += (reply.input * price.input + reply.output * price.output) / 1e6;
    state.turns_total += 1;
    turnsThisRun += 1;
    state.consensus[agent] = /CONSENSUS:\s*YES\s*$/i.test(body.trim());
    saveState(state);
    gitCommit(cfg, `Relay turn ${num}: ${AGENTS[agent].label} to ${AGENTS[other(agent)].label}`);
    log(`Saved ${file}${note ? ' — ' + note : ''}`);

    if (state.consensus.chatgpt && state.consensus.claude) {
      state.status = 'consensus';
      log('Both agents report CONSENSUS: YES. Conversation finished — over to Dele.');
      break;
    }
    await sleep(cfg.pause_between_turns_seconds * 1000);
  }

  saveState(state);
  const spent = state.spent_usd > 0 ? ` · est. spend $${state.spent_usd.toFixed(2)}` : '';
  log(`Relay ${state.status}. Turns so far: ${state.turns_total} · tokens used: ${totalTokens(state).toLocaleString()}${spent}. Run again to resume.`);
  if (process.stdin.isTTY) process.stdin.setRawMode(false);
  process.exit(0);
}

main().catch((e) => {
  log(`Unexpected error: ${e.stack || e.message}`);
  process.exit(1);
});
