// Movement measurement and flying, driven the way a player does it: grab, move and drop through the CLI.
// Each spawned helper (move token, height base) gets its script from Global via setLuaScript, so these
// checks also catch TTS 2.0 holding those scripts back.
const TOKEN = 'a71c94'; // Javier, a monster token with movement_measurement and flying tags

export default async function ({ lua, tts, sleep }) {
  const results = [];
  const ok = (name, pass, detail) => results.push({ name, pass: !!pass, detail: detail == null ? undefined : String(detail) });
  const g = (code) => lua(code);
  const act = (action, extra = {}) => tts(['call', 'player.action', '--args', JSON.stringify({ action, guid: TOKEN, ...extra })]);
  const moveTokens = () => Number(g(`local n = 0
    for _, o in ipairs(getAllObjects()) do if o.getVar("className") == "MeasurementToken_Move" then n = n + 1 end end
    return n`));
  const pos = JSON.parse(g(`local p = getObjectFromGUID("${TOKEN}").getPosition() return JSON.encode({p.x, p.y, p.z})`));

  // Requirement: picking a token up spawns a move token under it whose own script runs.
  const before = moveTokens();
  act('grab');
  await sleep(1500);
  const info = JSON.parse(g(`local m = getObjectFromGUID("${TOKEN}").getVar("moveToken")
    if not m or m.isDestroyed() then return JSON.encode({}) end
    return JSON.encode({ lines = #(m.getVectorLines() or {}), label = m.getButtons() and m.getButtons()[1].label or "" })`));
  ok('pick up spawns one move token', moveTokens() === before + 1, `${before} -> ${moveTokens()}`);
  ok('move token script drew its range circles', info.lines > 0, `lines=${info.lines}`);

  // Requirement: moving the held token updates the range label.
  act('move', { position: [pos[0] + 8, pos[1] + 2, pos[2]] });
  await sleep(1500);
  const label = g(`local m = getObjectFromGUID("${TOKEN}").getVar("moveToken") return m and m.getButtons()[1].label or ""`);
  ok('range label updates while moving', /Close|Far/.test(label), JSON.stringify(label));

  // Requirement: dropping removes the move token.
  act('drop');
  await sleep(1500);
  ok('drop removes the move token', moveTokens() === before, `${moveTokens()} left`);

  // Requirement: repeated pick-ups do not leak move tokens.
  for (let i = 0; i < 3; i++) { act('grab'); await sleep(600); act('drop'); await sleep(600); }
  await sleep(1000);
  ok('3 more pick-ups leave no move tokens', moveTokens() === before, `${moveTokens()} left`);

  // Requirement: Fly Up as the GM raises the token and spawns a height base whose script runs.
  g(`flyUp({ obj = getObjectFromGUID("${TOKEN}"), color = "Black" }) return ""`);
  await sleep(2500);
  const fly = JSON.parse(g(`local t = getObjectFromGUID("${TOKEN}") local b = t.getVar("groundIndicator")
    local btn = "" for _, x in ipairs(t.getButtons() or {}) do if x.click_function == "resetFlyButton" then btn = x.label end end
    return JSON.encode({ offset = t.getVar("flyOffset"), base = b ~= nil and not b.isDestroyed(),
      running = b ~= nil and pcall(function() b.call("updateLabel") end), label = btn })`));
  ok('fly up sets a height offset', fly.offset > 0, `offset=${fly.offset}`);
  ok('fly up spawns a height base', fly.base);
  ok('height base script is running', fly.running);
  ok('height button shows the height', /^\+\d+/.test(fly.label), JSON.stringify(fly.label));

  // Requirement: players other than the GM cannot fly monster tokens.
  g(`flyUp({ obj = getObjectFromGUID("${TOKEN}"), color = "Red" }) return ""`);
  await sleep(500);
  const after = Number(g(`return getObjectFromGUID("${TOKEN}").getVar("flyOffset")`));
  ok('non-GM fly up is ignored on monsters', Math.abs(after - fly.offset) < 1e-4, `${fly.offset} -> ${after}`);

  // Requirement: carrying a flying token keeps the base under it, and dropping releases it.
  act('grab');
  await sleep(800);
  const held = g(`local b = getObjectFromGUID("${TOKEN}").getVar("groundIndicator") return tostring(b and b.getVar("isTargetPickedUp"))`);
  act('drop');
  await sleep(1500);
  const dropped = g(`local b = getObjectFromGUID("${TOKEN}").getVar("groundIndicator") return tostring(b and b.getVar("isTargetPickedUp"))`);
  ok('height base knows the token is held', held === 'true', held);
  ok('height base knows the token was dropped', dropped === 'false', dropped);

  // Requirement: Fly Down back to the ground removes the base.
  for (let i = 0; i < 5 && Number(g(`return getObjectFromGUID("${TOKEN}").getVar("flyOffset") or 0`)) > 0; i++) {
    g(`flyDown({ obj = getObjectFromGUID("${TOKEN}"), color = "Black" }) return ""`);
    await sleep(800);
  }
  const down = JSON.parse(g(`local t = getObjectFromGUID("${TOKEN}") local b = t.getVar("groundIndicator")
    return JSON.encode({ offset = t.getVar("flyOffset"), base = b ~= nil and not b.isDestroyed() })`));
  ok('fly down returns to the ground', down.offset === 0, `offset=${down.offset}`);
  ok('fly down removes the height base', !down.base);

  // Requirement: auto snap is per player. Black turning it off disables snapping for Black only,
  // and another player's choice does not affect Black. The choice is saved with the table.
  const snapThreshold = async () => {
    act('grab'); await sleep(1200);
    const t = g(`local m = getObjectFromGUID("${TOKEN}").getVar("moveToken")
      local s = m and m.getVar("snapThreshold") return s == math.huge and "off" or tostring(s)`);
    act('drop'); await sleep(1200);
    return t;
  };
  g('SAVED_DATA.PLAYER.Black = { autoSnap = false } return ""');
  ok('Black with auto snap off gets no snapping', (await snapThreshold()) === 'off');
  g('SAVED_DATA.PLAYER.Black = nil SAVED_DATA.PLAYER.Red = { autoSnap = false } return ""');
  const black = await snapThreshold();
  ok("Red's choice does not change Black's snapping", black !== 'off' && Number(black) > 0, black);
  ok('auto snap choices are saved with the table', /"Red":\{"autoSnap":false\}/.test(g('return onSave()')), g('return onSave()'));
  g('SAVED_DATA.PLAYER.Red = nil return ""');
  return results;
}
