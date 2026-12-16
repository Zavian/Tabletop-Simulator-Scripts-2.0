// Multiplayer rules, checked in a hotseat game (one PC, several seated colors; the CLI acts as the local one).
// Start one with: tts call session.start --args '{"mode":"hotseat","players":3}', load the table, and seat
// players 1-3 as Black, Red and Blue. Outside a hotseat game with Red seated, this case reports a skip.
const MINI = '806e78'; // Ash, a player mini
const MONSTER = 'a71c94'; // Javier

export default async function ({ lua, tts, sleep }) {
  const results = [];
  const ok = (name, pass, detail) => results.push({ name, pass: !!pass, detail: detail == null ? undefined : String(detail) });
  const players = () => tts(['call', 'players.list', '--args', '{}']).players;
  if (!players().some((p) => p.color === 'Red') || !players().some((p) => p.color === 'Black')) {
    return [{ name: 'skipped: needs a hotseat game with Black and Red seated', pass: true }];
  }
  const actAs = async (color) => {
    for (let i = 0; i < 6; i++) {
      const p = players().find((x) => x.color === color);
      if (p.local) return;
      if (p.actions.some((a) => a.action === 'pass-turn')) {
        tts(['call', 'players.action', '--args', JSON.stringify({ player: p.id, revision: p.revision, action: 'pass-turn' })]);
      }
      await sleep(1000);
    }
    throw new Error(`could not act as ${color}`);
  };
  const act = (action, guid, extra = {}) => tts(['call', 'player.action', '--args', JSON.stringify({ action, guid, ...extra })]);
  const g = (code) => lua(code);

  try {
    ok('Global sees Black and Red seated', g('return tostring(Player.Black.seated and Player.Red.seated)') === 'true');

    // Requirement: a player picking up a mini gets a move token that belongs to them.
    await actAs('Red');
    await sleep(1000); // a grab right after the turn passes can hit InvalidTarget
    act('grab', MINI);
    await sleep(1500);
    const mv = JSON.parse(g(`local m = getObjectFromGUID("${MINI}").getVar("moveToken")
      return JSON.encode({ exists = m ~= nil and not m.isDestroyed(), owner = m and m.getVar("myPlayer") or "" })`));
    ok('Red picking up a mini spawns a move token', mv.exists, JSON.stringify(mv));
    ok('the move token belongs to Red', mv.owner === 'Red', JSON.stringify(mv));
    act('drop', MINI);
    await sleep(1500);
    ok('dropping records who held it', g(`return tostring(getObjectFromGUID("${MINI}").getVar("last_held_by"))`) === 'Red');
    ok('dropping removes the move token', g(`local m = getObjectFromGUID("${MINI}").getVar("moveToken") return tostring(m == nil or m.isDestroyed())`) === 'true');

    // Requirement: players can fly their own minis but not monsters.
    g(`flyUp({ obj = getObjectFromGUID("${MINI}"), color = "Red" }) flyUp({ obj = getObjectFromGUID("${MONSTER}"), color = "Red" }) return ""`);
    await sleep(2000);
    ok('Red can fly a player mini', Number(g(`return getObjectFromGUID("${MINI}").getVar("flyOffset") or 0`)) > 0);
    ok('Red cannot fly a monster', Number(g(`return getObjectFromGUID("${MONSTER}").getVar("flyOffset") or 0`)) === 0);
    for (let i = 0; i < 4; i++) g(`flyDown({ obj = getObjectFromGUID("${MINI}"), color = "Red" }) return ""`);
    await sleep(1500);

    // Requirement: only the GM can hide monsters. (Whether a hidden object can be grabbed is TTS's call, and the
    // CLI grabs by GUID, which a player who cannot see it cannot do, so that is not checked here.)
    lua('toggleVisibilityMenu("Red") return ""', MONSTER);
    ok('Red cannot hide a monster', lua('return tostring(is_visible())', MONSTER) === 'true');
  } finally {
    await actAs('Black');
  }
  return results;
}
