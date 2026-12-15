-- target: global
-- Clever notecard shows its name and parses into the NPC Commander; board mirror is loaded.

local card
for _, o in ipairs(getObjectsWithTag("clever_notecard")) do
    local okDecode, d = pcall(JSON.decode, o.getDescription())
    if okDecode and type(d) == "table" and d.name then card = o break end
end
ok("a notecard with JSON monster data exists", card ~= nil)

if card then
    card.call("setData")
    after(1, function()
        ok("notecard title shows its name", card.UI.getAttribute("title", "text") == card.getName(),
            tostring(card.UI.getAttribute("title", "text")) .. " vs " .. card.getName())
    end)

    -- Requirement: Parse sends the card's data to the NPC Commander inputs.
    local npc = getObjectsWithTag("npc_commander")[1]
    local want = JSON.decode(card.getDescription()).name
    card.call("parse")
    after(2, function()
        local name = npc and npc.getInputs()[1].value
        ok("Parse fills the NPC Commander name", name == want, tostring(name) .. " vs " .. tostring(want))
    end)
end

local okV, version = pcall(boardMirror_version)
ok("board mirror reports a version", okV and version ~= nil, version)
