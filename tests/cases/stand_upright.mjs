// Stand upright: tokens on a tagged map, and tagged pieces anywhere, do not fall over on a slope.
// Builds its own two 20 degree ramps beside the table, one tagged, and removes them at the end.
const TILT = 20;
const AT = { tagged: [60, 20, 0], plain: [60, 20, 20] };

export default async function ({ lua, tts, sleep }) {
  const results = [];
  const ok = (name, pass, detail) => results.push({ name, pass: !!pass, detail: detail == null ? undefined : String(detail) });
  const act = (action, guid, extra = {}) => tts(['call', 'player.action', '--args', JSON.stringify({ action, guid, ...extra })]);

  const spawn = async (type, position, { rotation = [0, 0, 0], scale = [1, 1, 1], tags = [], lock = false } = {}) => {
    const list = (v) => `{${v.join(', ')}}`;
    const guid = lua(`local o = spawnObject({ type = "${type}", position = ${list(position)}, rotation = ${list(rotation)}, scale = ${list(scale)}, sound = false })
      o.setLock(${lock}) o.setName("__stand_upright_test") o.setTags({${tags.map((t) => `"${t}"`).join(', ')}}) return o.guid`);
    return guid;
  };
  const state = (guid) => JSON.parse(lua(`local o = getObjectFromGUID("${guid}") local up = o.getTransformUp().y
    return JSON.encode({ lean = math.deg(math.acos(math.max(-1, math.min(1, up)))), yaw = o.getRotation().y,
      frozen = o.getComponent("Rigidbody").get("freezeRotation"), y = o.getPosition().y })`));
  const above = ([x, y, z], side = 0) => [x + side, y + 4, z];
  const show = (s) => `lean=${s.lean.toFixed(1)} frozen=${s.frozen} y=${s.y.toFixed(1)}`;
  const pawn = (position, tags, rotation) => spawn('Chess_Pawn', position, { scale: [0.5, 0.5, 0.5], tags, rotation });
  const onRamp = (s) => s.y > 15;

  try {
    const ramp = { rotation: [0, 0, TILT], scale: [12, 0.5, 8], lock: true };
    await spawn('BlockRectangle', AT.tagged, { ...ramp, tags: ['stand_upright'] });
    await spawn('BlockRectangle', AT.plain, ramp);
    await sleep(500);

    const token = await pawn(above(AT.tagged), ['movement_measurement']);
    const other = await pawn(above(AT.tagged, 2), []);
    const bare = await pawn(above(AT.plain), ['movement_measurement']);
    const own = await pawn(above(AT.plain, 2), ['stand_upright']);
    const lying = await pawn(above(AT.tagged, -2), ['movement_measurement'], [0, 0, 90]);
    await sleep(3500);

    let s = state(token);
    ok('a token that spawns above a tagged map stands on it', s.frozen && s.lean < 1 && onRamp(s), show(s));
    s = state(own);
    ok('a tagged piece stands on any map', s.frozen && s.lean < 1 && onRamp(s), show(s));
    s = state(bare);
    ok('a token on an untagged map keeps its normal physics', !s.frozen && s.lean > 10, show(s));
    ok('a piece that is no token is left alone on a tagged map', !state(other).frozen);
    ok('a token laid on its side is left alone', !state(lying).frozen);

    act('rotate', token, { amount: 90 });
    await sleep(1500);
    s = state(token);
    ok('a standing token turns all the way and stands again', s.frozen && s.lean < 1 && Math.abs(s.yaw - 90) < 1, `${show(s)} yaw=${s.yaw.toFixed(1)}`);
    act('flip', token);
    await sleep(2000);
    s = state(token);
    ok('a standing token flips all the way', s.lean > 179, show(s));
    act('flip', token);
    await sleep(2000);
    s = state(token);
    ok('and back', s.frozen && s.lean < 1, show(s));

    act('grab', token);
    await sleep(800);
    ok('picking it up frees it', !state(token).frozen);
    act('move', token, { position: above(AT.plain, -2) });
    await sleep(1500);
    act('drop', token);
    await sleep(3000);
    s = state(token);
    ok('dropped on an untagged map it stays free', !s.frozen, show(s));

    lua(`getObjectFromGUID("${token}").setRotation({0, 0, 0}) return ""`);
    act('grab', token);
    await sleep(500);
    act('move', token, { position: above(AT.tagged) });
    await sleep(1500);
    act('drop', token);
    await sleep(3000);
    s = state(token);
    ok('dropped on the tagged map it stands again', s.frozen && s.lean < 1 && onRamp(s), show(s));
  } finally {
    lua('for _, o in ipairs(getAllObjects()) do if o.getName() == "__stand_upright_test" then o.destruct() end end return ""');
  }
  return results;
}
