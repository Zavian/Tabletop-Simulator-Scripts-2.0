-- UI block
--
-- Lets an object script own a block of Global's screen UI. Each block sits
-- between a start and an end marker, just before the garden's MARK: the
-- garden rebuilds everything from its MARK to the end, so anything after it
-- would be wiped. Several blocks can live side by side; each one only ever
-- replaces its own markers' span.
--
-- `version` is part of the start marker: a block whose version is already in
-- the XML is left alone, so an object that reloads often (the cast book opens
-- and closes by reloading) does not re-send Global's whole XML every time.
--
-- Two scripts installing in the same frames race: TTS 2.0 returns the old XML
-- from UI.getXml() until the next frame, so the later write can be built from
-- a stale copy and put back the other block's previous version. Each install
-- therefore checks again once the UI has settled and repairs its own block.

local UiBlock = {}

local GARDEN_MARK = '<Panel id="garden_tab"'
local TRIES = 5

-- Markers are found by their id alone: UI.getXml() hands back TTS's own
-- serialisation (`active="false" />`), not the text that was set.
local function startPrefix(name)
    return '<Panel id="' .. name .. '_start_'
end

local function startId(name, version)
    return startPrefix(name) .. version .. '"'
end

local function startMark(name, version)
    return startId(name, version) .. ' active="false"/>'
end

local function endPrefix(name)
    return '<Panel id="' .. name .. '_end"'
end

local function endMark(name)
    return endPrefix(name) .. ' active="false"/>'
end

local function count(xml, s)
    local n, at = 0, 1
    while true do
        local a = xml:find(s, at, true)
        if not a then return n end
        n, at = n + 1, a + #s
    end
end

-- Exactly one copy of the block, in this version.
local function installed(xml, name, version)
    return count(xml, startId(name, version)) == 1 and count(xml, startPrefix(name)) == 1
end

-- Removes every copy of the block `name`, whatever its version.
local function strip(xml, name)
    while true do
        local a = xml:find(startPrefix(name), 1, true)
        if not a then return xml end
        local b = xml:find(endPrefix(name), a, true)
        local c = b and xml:find("/>", b, true)
        if not c then return xml end
        xml = xml:sub(1, a - 1) .. xml:sub(c + 2):gsub("^%s*\n", "")
    end
end

-- Adds an image to Global's custom assets, keeping everyone else's.
function UiBlock.asset(name, url)
    local list = UI.getCustomAssets() or {}
    for _, a in ipairs(list) do
        if a.name == name and a.url == url then return end
    end
    local kept = {}
    for _, a in ipairs(list) do
        if a.name ~= name then kept[#kept + 1] = a end
    end
    kept[#kept + 1] = { name = name, url = url }
    UI.setCustomAssets(kept)
end

-- Installs `xml` as block `name`, unless this version is already there.
-- `ready` runs once TTS has applied the XML (attributes set earlier are lost).
-- Waits out any asset load first: an image whose asset is still loading when
-- the XML is set never shows.
function UiBlock.install(name, version, xml, ready, attempt)
    if not attempt then
        Wait.condition(function() UiBlock.install(name, version, xml, ready, 1) end,
            function() return not UI.loading end)
        return
    end
    local current = UI.getXml() or ""
    if not installed(current, name, version) then
        current = strip(current, name)
        local block = startMark(name, version) .. "\n" .. xml .. "\n" .. endMark(name) .. "\n"
        local m = current:find(GARDEN_MARK, 1, true)
        current = m and (current:sub(1, m - 1) .. block .. current:sub(m)) or (current .. "\n" .. block)
        UI.setXml(current)
    end
    -- a random wait, so two scripts that collided don't retry in step
    Wait.condition(function()
        Wait.frames(function()
            if attempt < TRIES and not installed(UI.getXml() or "", name, version) then
                UiBlock.install(name, version, xml, ready, attempt + 1)
            elseif ready then
                ready()
            end
        end, 5 + math.random(10))
    end, function() return not UI.loading end)
end

-- Removes block `name` (any version).
function UiBlock.remove(name)
    local current = UI.getXml() or ""
    local stripped = strip(current, name)
    if stripped ~= current then UI.setXml(stripped) end
end

return UiBlock
