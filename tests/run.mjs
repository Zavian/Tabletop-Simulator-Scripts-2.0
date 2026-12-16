// Live tests for our TTS components, run through the official TTS CLI (tts.exe).
//
//   node tests/run.mjs                 run every tests/cases/*.lua and *.mjs
//   node tests/run.mjs global player   run only cases whose file name contains one of the words
//   node tests/run.mjs --keep          skip restoring the snapshot afterwards
//
// Each case is Lua executed in one object (header `-- target: global | <guid> | tag:<tag>`).
// It records results with ok(name, cond, detail) and schedules async checks with after(seconds, fn).
// A .mjs case exports an async function({ lua, tts, sleep }) that returns [{ name, pass, detail }].
// The table is saved to a snapshot first and reloaded from it at the end, so cases may change anything.
// New "Error in Script", "Lua Error" or "Stopped the script" lines in chat fail the run.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { lua, resumeScripts, sleep, tts, waitGlobal } from '../tools/tts.mjs';

const CASES = path.join(path.dirname(fileURLToPath(import.meta.url)), 'cases');
const SNAPSHOT = '__test_snapshot.json';
const CASE_TIMEOUT_MS = 45000;
const CHAT_ERROR = /Error in Script|Lua Error|Stopped the script/;
let warnedAutoplay = false;

const PRELUDE = `
__TEST = { results = {}, pending = 0 }
local function ok(name, cond, detail)
  table.insert(__TEST.results, { name = name, pass = cond and true or false, detail = detail ~= nil and tostring(detail) or nil })
end
local function after(seconds, fn)
  __TEST.pending = __TEST.pending + 1
  Wait.time(function()
    local good, err = pcall(fn)
    if not good then ok("async step raised", false, err) end
    __TEST.pending = __TEST.pending - 1
  end, seconds)
end
`;

function chatTotal() {
  return tts(['chat', 'read', '--channel', 'system', '--limit', '1']).total;
}

function chatSince(offset) {
  const lines = [];
  for (;;) {
    const page = tts(['chat', 'read', '--channel', 'system', '--offset', String(offset), '--limit', '100']);
    lines.push(...page.messages.map((m) => m.text));
    if (page.nextOffset == null) return lines;
    offset = page.nextOffset;
  }
}

function resolveTarget(spec) {
  if (!spec || spec === 'global') return 'global';
  if (!spec.startsWith('tag:')) return spec;
  const guid = lua(`local o = getObjectsWithTag(${JSON.stringify(spec.slice(4))})[1] return o and o.guid or ""`);
  if (!guid) throw new Error(`no object with ${spec}`);
  return guid;
}

async function runCase(file) {
  // A .mjs case drives the table from outside (grab, move, drop as a player) and returns its results.
  if (file.endsWith('.mjs')) {
    const mod = await import(new URL(`./cases/${file}`, import.meta.url));
    return { target: 'cli', results: await mod.default({ lua, tts, sleep }) };
  }
  const src = fs.readFileSync(path.join(CASES, file), 'utf8');
  const target = resolveTarget((src.match(/^--\s*target:\s*(\S+)/m) || [])[1]);
  lua(`${PRELUDE}\nlocal good, err = pcall(function()\n${src}\nend)\nif not good then ok("case raised", false, err) end\nreturn "started"`, target);
  const deadline = Date.now() + CASE_TIMEOUT_MS;
  for (;;) {
    // With the editor's autoplay off, a script written by another script (Link → mini) waits for Play.
    if (resumeScripts() && !warnedAutoplay) {
      warnedAutoplay = true;
      console.log('     ! pressed Play: TTS script autoplay is off, scripts set by scripts wait for it');
    }
    const state = JSON.parse(lua('return JSON.encode({ pending = __TEST.pending, results = __TEST.results })', target));
    if (state.pending === 0) return { target, results: state.results || [] };
    if (Date.now() > deadline) return { target, results: [...(state.results || []), { name: 'timed out', pass: false }] };
    await sleep(1000);
  }
}

async function main() {
  const args = process.argv.slice(2);
  const keep = args.includes('--keep');
  const filters = args.filter((a) => !a.startsWith('--'));
  const files = fs.readdirSync(CASES).filter((f) => f.endsWith('.lua') || f.endsWith('.mjs'))
    .filter((f) => filters.length === 0 || filters.some((w) => f.includes(w))).sort();

  await waitGlobal();
  tts(['saves', 'save', SNAPSHOT, '--overwrite']);
  const chatStart = chatTotal();
  let failed = 0;
  let passed = 0;

  try {
    for (const file of files) {
      let res;
      try { res = await runCase(file); } catch (e) { res = { target: '?', results: [{ name: 'runner', pass: false, detail: e.message }] }; }
      const bad = res.results.filter((r) => !r.pass);
      passed += res.results.length - bad.length;
      failed += bad.length;
      console.log(`${bad.length ? 'FAIL' : 'ok  '} ${file} (${res.target}): ${res.results.length - bad.length}/${res.results.length}`);
      for (const r of bad) console.log(`     ✗ ${r.name}${r.detail ? ` — ${r.detail}` : ''}`);
    }
    const errors = chatSince(chatStart).filter((t) => CHAT_ERROR.test(t));
    for (const e of errors) console.log(`     ✗ chat: ${e.split('\n')[0].slice(0, 200)}`);
    failed += errors.length;
  } finally {
    if (!keep) {
      tts(['saves', 'load', SNAPSHOT]);
      await waitGlobal();
    }
  }
  console.log(`\n${passed} passed, ${failed} failed${keep ? ' (table NOT restored)' : ', table restored'}`);
  process.exit(failed ? 1 : 0);
}

main().catch((e) => { console.error(e.message); process.exit(2); });
