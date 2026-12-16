-- target: 0c0065
-- Player checker: Link injects the mini and draws every bar; stray collisions are ignored.

local data = Utils.getData(self)
ok("checker has a linked token and max values", data.token ~= nil and data.max_hp ~= nil and data.max_stress ~= nil, self.getGMNotes())

local function barCount(id)
    local grid = Utils.UI_findElementById(self.UI.getXmlTable(), id)
    return grid and #(grid.children or {}) or -1
end

-- Requirement: back-to-back bar redraws work (TTS 2.0 empties getXmlTable while a set is pending).
local good, err = pcall(function()
    Injector_setMaxHP(data.max_hp, nil, data.hp)
    Injector_setMaxStress(data.max_stress, nil, data.stress)
end)
ok("consecutive bar redraws do not raise", good, err)

-- Requirement: a collision that is not a player's drop changes nothing.
local mini = getObjectFromGUID(data.token)
if mini then
    local notes = self.getGMNotes()
    local held = mini.getVar("last_held_by")
    mini.setVar("last_held_by", nil)
    local okCall, cerr = pcall(onCollisionEnter, { collision_object = mini })
    ok("non-player collision does not raise", okCall, cerr)
    ok("non-player collision keeps GM notes", self.getGMNotes() == notes)
    mini.setVar("last_held_by", held)
end

-- Requirement: Link injects the mini script and the bars match the max values.
ClickLink(self, "Black")
after(10, function()
    local d = Utils.getData(self)
    ok("hp bar has max_hp pips", barCount("hp") == tonumber(d.max_hp), barCount("hp") .. " vs " .. tostring(d.max_hp))
    ok("stress bar has max_stress pips", barCount("stress") == tonumber(d.max_stress), barCount("stress") .. " vs " .. tostring(d.max_stress))
    if d.max_hope then
        ok("hope bar has max_hope pips", barCount("hope") == tonumber(d.max_hope), barCount("hope") .. " vs " .. tostring(d.max_hope))
    end
    local m = getObjectFromGUID(d.token)
    ok("mini exists", m ~= nil)
    if m then
        local s = m.getLuaScript()
        ok("mini runs the injected script", s:find("function set_data", 1, true) ~= nil)
        ok("mini script has no setLuaScript", s:find("setLuaScript", 1, true) == nil)
        -- Requirement: two hits in one frame mark two pips (UI reads lag a frame in TTS 2.0).
        local okHp, hp = pcall(m.call, "getHP")
        ok("mini answers getHP with a number", okHp and type(hp) == "number", tostring(hp))
        ok("mini has at least 3 hp for the two-hit test", type(hp) == "number" and hp >= 3, tostring(hp))
        if type(hp) == "number" and hp >= 3 then
            m.call("sufferHP")
            m.call("sufferHP")
            ok("two same-frame hits lower mini hp by 2", m.call("getHP") == hp - 2, tostring(m.call("getHP")) .. " vs " .. (hp - 2))
            after(0.5, function()
                local a, b = m.UI.getAttribute("hp_" .. hp, "image"), m.UI.getAttribute("hp_" .. (hp - 1), "image")
                ok("both pips show empty", a ~= nil and a == b and a ~= m.UI.getAttribute("hp_1", "image"), tostring(a) .. " / " .. tostring(b))
                m.call("healHP")
                m.call("healHP")
                ok("two heals restore mini hp", m.call("getHP") == hp)
            end)
        end
    end
end)
