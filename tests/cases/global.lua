-- target: global
-- Global: nested-script safety, infinite containers, NPC Commander spawning.

local function containsSetLuaScript(list, path, hits)
    for _, od in ipairs(list or {}) do
        if (od.LuaScript or ""):find("setLuaScript", 1, true) then
            table.insert(hits, path .. "/" .. (od.Nickname ~= "" and od.Nickname or od.Name) .. ":" .. tostring(od.GUID))
        end
        containsSetLuaScript(od.ContainedObjects, path, hits)
        for _, st in pairs(od.States or {}) do containsSetLuaScript({st}, path, hits) end
    end
    return hits
end

-- Requirement: Global copies infinite-bag contents and our tokens; TTS 2.0 stops Global if any of
-- those scripts contain setLuaScript.
local copyable = {}
for _, tag in ipairs({"infinite_container", "monster_token", "boss_token", "clever_notecard"}) do
    for _, o in ipairs(getObjectsWithTag(tag)) do copyable[o.guid] = o end
end
local hits = {}
for _, o in pairs(copyable) do
    local d = o.getData()
    -- Global copies a bag's contents, never the bag itself.
    if o.hasTag("infinite_container") then
        containsSetLuaScript(d.ContainedObjects, o.getName(), hits)
    else
        containsSetLuaScript({d}, o.getName(), hits)
    end
end
ok("no copyable object contains setLuaScript", #hits == 0, table.concat(hits, ", "))

-- Requirement: infinite containers reject drops unless searched; ordinary bags accept.
local infinite = getObjectsWithTag("infinite_container")
ok("at least one infinite container exists", #infinite > 0)
local probe = getObjectsWithTag("monster_token")[1] or getObjectsWithTag("clever_notecard")[1]
for _, bag in ipairs(infinite) do
    ok("rejects drop: " .. bag.getName(), tryObjectEnterContainer(bag, probe) == false)
    onObjectSearchStart(bag, "Black")
    ok("accepts drop while searched: " .. bag.getName(), tryObjectEnterContainer(bag, probe) == true)
    onObjectSearchEnd(bag, "Black")
end
for _, o in ipairs(getAllObjects()) do
    if o.type == "Bag" and not o.hasTag("infinite_container") then
        ok("ordinary bag accepts drop: " .. o.getName(), tryObjectEnterContainer(o, probe) == true)
        break
    end
end

-- Requirement: taking an object out of an infinite container leaves it on the table and refills the bag.
for i, bag in ipairs(infinite) do
    local before = bag.getObjects()
    if #before > 0 then
        local name = before[1].name
        local p = bag.getPosition()
        local taken = bag.takeObject({
            index = 0, smooth = false,
            position = {p.x, p.y + 15 + i * 3, p.z},
            callback_function = function(o) o.setLock(true) end,
        })
        after(3, function()
            local now = bag.getObjects()
            local refilled = false
            for _, x in ipairs(now) do if x.name == name then refilled = true end end
            ok("take-out stays on table: " .. bag.getName(), taken ~= nil and not taken.isDestroyed())
            ok("bag keeps its count: " .. bag.getName(), #now == #before, #before .. " -> " .. #now)
            ok("bag holds a copy of " .. name, refilled)
            if taken and not taken.isDestroyed() then taken.destruct() end
        end)
    end
end

-- Requirement: NPC Commander CREATE spawns the requested number of tagged tokens.
local npc = getObjectsWithTag("npc_commander")[1]
ok("NPC Commander exists", npc ~= nil)
if npc then
    local data = Utils.getData(npc).exportData or {}
    local want = tonumber(data.number) or 1
    local tag = data.boss and "boss_token" or "monster_token"
    local existing = {}
    for _, o in ipairs(getObjectsWithTag(tag)) do existing[o.guid] = true end
    npc.call("create_thing")
    after(6, function()
        local spawned = {}
        for _, o in ipairs(getObjectsWithTag(tag)) do
            if not existing[o.guid] then table.insert(spawned, o) end
        end
        ok("CREATE spawns " .. want .. " " .. tag, #spawned == want, "got " .. #spawned)
        for _, o in ipairs(spawned) do
            ok("spawned token is named: " .. o.guid, o.getName() ~= "" and not o.getName():find("/", 1, true), o.getName())
        end
    end)
end
