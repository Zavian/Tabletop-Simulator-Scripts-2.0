// Push rebuilt bundles from dist/ to every object that runs them, then reload.
//
//   node tools/deploy.mjs monster_ui player_injector    deploy those bundles
//   node tools/deploy.mjs --save TS_Save_106.json main  also overwrite that save afterwards
//
// Run bundle.ps1 first. Objects are found by a marker string in their current script, so the
// tool updates what is actually running that code: objects on the table, plus the templates
// stored inside infinite_container bags (Global copies those, so they must be current too).
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { lua, resumeScripts, setScript, sleep, tts, waitGlobal } from './tts.mjs';

const DIST = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'dist');
const MARKERS = {
  monster_ui: 'function alignPivot',
  player_injector: 'function ClickLink',
  clever_notecard: 'events.EVENT_NAMES.parse_monster_data, self.getDescription()',
  npc_commander: 'function create_thing',
};

const args = process.argv.slice(2);
const saveIdx = args.indexOf('--save');
const saveFile = saveIdx >= 0 ? args[saveIdx + 1] : null;
const bundles = args.filter((a, i) => !a.startsWith('--') && (saveIdx < 0 || i !== saveIdx + 1));
if (bundles.length === 0) {
  console.log(`usage: node tools/deploy.mjs [--save <file>] <${['main', ...Object.keys(MARKERS)].join('|')}> ...`);
  process.exit(2);
}

await waitGlobal();
for (const name of bundles) {
  const file = path.join(DIST, `${name}.bundle.lua`);
  if (name === 'main') {
    setScript('global', file);
    console.log('main -> global');
    continue;
  }
  const marker = MARKERS[name];
  if (!marker) throw new Error(`unknown bundle ${name}`);
  const m = JSON.stringify(marker);

  const onTable = JSON.parse(lua(`
    local out = {}
    for _, o in ipairs(getAllObjects()) do
      if o.getLuaScript():find(${m}, 1, true) then table.insert(out, o.guid) end
    end
    return JSON.encode(out)`));

  // Take matching templates out of infinite bags (tag off, so nothing is cloned), update, put back.
  const taken = JSON.parse(lua(`
    local out = {}
    for _, bag in ipairs(getObjectsWithTag("infinite_container")) do
      local p = bag.getPosition()
      local n = 0
      for _, od in ipairs(bag.getData().ContainedObjects or {}) do
        if (od.LuaScript or ""):find(${m}, 1, true) then
          bag.removeTag("infinite_container")
          n = n + 1
          local o = bag.takeObject({ guid = od.GUID, smooth = false, position = {p.x, p.y + 10 + n * 2, p.z},
            callback_function = function(x) x.setLock(true) end })
          table.insert(out, { bag = bag.guid, guid = o.guid })
        end
      end
    end
    return JSON.encode(out)`));

  if (taken.length) await sleep(1500); // let the taken templates finish spawning
  for (const g of onTable) setScript(g, file);
  for (const t of taken) setScript(t.guid, file);
  if (taken.length) {
    lua(`
      for _, t in ipairs(JSON.decode(${JSON.stringify(JSON.stringify(taken))})) do
        local bag, o = getObjectFromGUID(t.bag), getObjectFromGUID(t.guid)
        o.setLock(false)
        bag.putObject(o)
      end
      Wait.frames(function()
        for _, t in ipairs(JSON.decode(${JSON.stringify(JSON.stringify(taken))})) do
          getObjectFromGUID(t.bag).addTag("infinite_container")
        end
      end, 30)
      return "ok"`);
    await sleep(2000); // the bag tags come back after 30 frames; reloading earlier would drop them
  }
  console.log(`${name} -> ${onTable.length} on table, ${taken.length} bag templates`);
}

tts(['scripts', 'reload']);
await waitGlobal();
if (bundles.includes('player_injector')) {
  // Minis only get the new injected script when Link is clicked on their checker.
  const checkers = JSON.parse(lua(`
    local out = {}
    for _, o in ipairs(getAllObjects()) do
      local notes = o.getGMNotes()
      if o.getLuaScript():find(${JSON.stringify(MARKERS.player_injector)}, 1, true) and notes:find('"token"', 1, true) then
        table.insert(out, o.guid)
      end
    end
    return JSON.encode(out)`));
  for (const g of checkers) lua('ClickLink(self, "Black")', g);
  console.log(`clicked Link on ${checkers.length} checkers`);
  // With TTS script autoplay off, the re-written mini scripts wait for the Play button.
  await sleep(1000);
  if (resumeScripts()) console.log('pressed Play: TTS script autoplay is off');
}
if (saveFile) {
  tts(['saves', 'save', saveFile, '--overwrite']);
  console.log(`saved ${saveFile}`);
}
console.log('deployed and reloaded');
