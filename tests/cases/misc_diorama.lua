-- target: ffbc70
-- Diorama stacker: pasting links adds layers and the panel redraws; players cannot edit it.

local gm = Player["Black"]
local function layers()
    local n = 0
    for _, x in ipairs(self.UI.getXmlTable()) do n = n + 1 end
    return n
end

ok("panel has UI", layers() > 0)

-- Requirement: a non-GM player cannot add layers.
local red = Player["Red"]
local function saved() return #((JSON.decode(onSave() or "{}") or {}).layers or {}) end
local before = saved()
onPasteChanged(red, "https://example.invalid/red.png")
onAddLinks(red)
ok("a player cannot add layers", saved() == before, tostring(before) .. " -> " .. tostring(saved()))

-- Requirement: the GM pastes a link and gets one more layer, and the panel redraws.
onPasteChanged(gm, "https://example.invalid/layer.png")
onAddLinks(gm)
after(1, function()
    ok("GM link adds exactly one layer", saved() == before + 1, tostring(before) .. " -> " .. tostring(saved()))
    ok("panel still renders after adding", layers() > 0)
end)
