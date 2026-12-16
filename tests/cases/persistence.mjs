// State that must survive an object reload (what a save/load or rewind does), plus reticle and fear-bowl regressions.
const MONSTER = 'fb0a57'; // Jim
const COMMANDER = '878b50';
const FEAR = '456c88';

export default async function ({ lua, sleep }) {
  const results = [];
  const ok = (name, pass, detail) => results.push({ name, pass: !!pass, detail: detail == null ? undefined : String(detail) });
  const on = (guid, code) => lua(code, guid);

  // Requirement: a hidden monster with a condition stays hidden, with the condition, after a reload.
  on(MONSTER, 'setVisible({ visible = false }) toggleCondition("bloodied", "true") return ""');
  await sleep(500);
  lua(`getObjectFromGUID("${MONSTER}").reload() return ""`);
  await sleep(4000);
  const st = JSON.parse(on(MONSTER, `return JSON.encode({ visible = is_visible(),
    bloodied = self.UI.getAttribute("bloodied", "active"), hidden = self.UI.getAttribute("hidden", "active") })`));
  ok('hidden monster is still hidden after reload', st.visible === false, JSON.stringify(st));
  ok('condition is still shown after reload', st.bloodied === 'true' || st.bloodied === true, JSON.stringify(st));
  ok('hidden marker is shown after reload', st.hidden === 'true' || st.hidden === true, JSON.stringify(st));
  on(MONSTER, 'setVisible({ visible = true }) toggleCondition("bloodied", "false") return ""');

  // Requirement: clicking the spawn reticle menu twice cancels instead of spawning a second reticle.
  const reticles = () => Number(lua(`local n = 0 for _, o in ipairs(getAllObjects()) do
    if o.getName():find("Place me where", 1, true) then n = n + 1 end end return n`));
  const before = reticles();
  on(COMMANDER, 'contextMenuFunction("Black", OBJECT_TAGS.monster_token, "monsterSpawnData") return ""');
  await sleep(1000);
  ok('reticle menu spawns one reticle', reticles() === before + 1, `${before} -> ${reticles()}`);
  on(COMMANDER, 'contextMenuFunction("Black", OBJECT_TAGS.monster_token, "monsterSpawnData") return ""');
  await sleep(1000);
  ok('second click cancels the reticle', reticles() === before, `${before} -> ${reticles()}`);

  // Requirement: moving the fear-bowl label keeps the bag links the +/- buttons use.
  const notes = on(FEAR, 'updateGMNote() return self.getGMNotes()');
  const parsed = JSON.parse(notes);
  ok('label change keeps the fear bowl bag links', parsed.add_bag && parsed.remove_bag, notes);

  // Requirement: label positions are three numbers; anything else is refused without an error.
  const vec = (s) => on(FEAR, `local v = createVector(${JSON.stringify(s)}) return v and (v[1] .. "," .. v[2] .. "," .. v[3]) or "nil"`);
  ok('"1 2 3" is a label position', vec('1 2 3') === '1,2,3', vec('1 2 3'));
  ok('extra spaces are fine', vec('  0  -2   1.5 ') === '0,-2,1.5', vec('  0  -2   1.5 '));
  ok('"5" is refused', vec('5') === 'nil' && on(FEAR, 'return tostring(isValidVector("5"))') === 'false');
  ok('"a b c" is refused', vec('a b c') === 'nil');

  // Requirement: an object that subscribes twice (as on every script reload) is called once per event.
  const RULER = 'bc8867';
  on(RULER, 'PROBE_HITS = 0 function probeHit() PROBE_HITS = PROBE_HITS + 1 end return ""');
  lua(`for i = 1, 2 do event_subscribe({ eventName = "__probe", guid = "${RULER}", functionName = "probeHit" }) end
    event_broadcast({ eventName = "__probe" }) return ""`);
  await sleep(500);
  ok('a twice-subscribed object is called once', on(RULER, 'return tostring(PROBE_HITS)') === '1', on(RULER, 'return tostring(PROBE_HITS)'));
  return results;
}
