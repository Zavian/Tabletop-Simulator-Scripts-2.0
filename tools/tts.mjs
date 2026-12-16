// Thin wrapper around the official TTS CLI (tts.exe), shared by tests/run.mjs and tools/deploy.mjs.
import { execFileSync } from 'node:child_process';

export const TTS = process.env.TTS_EXE || 'E:\\SteamLibrary\\steamapps\\common\\Tabletop Simulator\\tts.exe';

export function tts(args, input) {
  let out;
  try {
    out = execFileSync(TTS, ['--json', ...args], { input, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  } catch (e) {
    out = e.stdout; // a failed command still prints its JSON envelope with the error
    if (!out) throw e;
  }
  const json = JSON.parse(out);
  if (json.error) throw new Error(`${args.slice(0, 2).join(' ')}: ${json.error.message}`);
  return json.result;
}

export const lua = (code, guid = 'global') => tts(['lua', 'run', '--guid', guid, '--stdin'], code).value;
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Waits for the table and for Global's Lua to answer. Global stays down after TTS 2.0's nested-script
// protection stops it; only loading a save restarts it then.
export async function waitGlobal() {
  tts(['wait', 'ready', '--seconds', '25']);
  // lua run still answers while scripts are paused (the Script Play/Pause button), so check that
  // Global's own code is loaded, not just that Lua responds.
  for (let i = 0; i < 30; i++) {
    try { if (lua('return type(onLoad) == "function" and "up" or "down"') === 'up') return; } catch { /* Lua not initialized yet */ }
    if (i === 5) resumeScripts();
    await sleep(1000);
  }
  throw new Error('Global script is not running: check the Script Play/Pause button and Chat → Permissions');
}

// Presses the on-screen script "Play" button, shown while scripts are paused. Once paused,
// TTS 2.0 also loads later saves paused in the same session.
export function resumeScripts() {
  const view = tts(['menu', 'inspect', '--scope', 'screen', '--limit', '200', '--query', 'Play']);
  const play = view.controls.find((c) => c.label === 'Play' && c.tooltip === 'Script');
  if (!play) return false;
  tts(['menu', 'act', play.id, 'activate', '--snapshot', view.snapshot, '--revision', play.revision]);
  return true;
}

export function setScript(guid, file) {
  const { revision } = tts(['scripts', 'get', guid]);
  tts(['scripts', 'set', guid, '--revision', revision, '--file', file]);
}
