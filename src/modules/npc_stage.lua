-- NPC Stage
--
-- Object script for the stage (a long shelf on the table). Drop a card or token
-- on it: the piece stands up at a fixed height, in a row along the stage, facing
-- the way the stage faces. Up to MAX_ON pieces at once.
--
-- Leaving the stage sends a piece into the cast book (the object tagged
-- "cast_book"), so nobody is lost: the oldest piece when a new one arrives on a
-- full stage, and any piece picked up off the stage and dropped somewhere else.
-- An unnamed piece goes in only once someone names it (the book asks, after
-- the drop); left unnamed, it stays where it was dropped.
-- Moving a piece along the stage (picked up and dropped on it again) keeps it.
--
-- Pieces are not locked: gravity is off while they stand, so they can still be
-- grabbed.
--
-- Notes: a tab under the garden's opens a panel styled like the garden, with a
-- thumbnail per piece on the stage; each player picks whose notes they read.
-- Notes are appended to the piece's description (shown on hover, carried into
-- the book, saved with the table). Each seat has its own picture, notes and
-- input box, so players read and type independently.
--
-- Other scripts: stage.call("stagePresent", { guid = ... }) stands a piece up.

local UiBlock = require("src.core.ui_block")

local HEIGHT = 9.5      -- presented height in inches, whatever the piece's own size
local SPACING = 7.2     -- inches between standees
local MAX_ON = 4        -- pieces on the stage at once
local STEPS = 24        -- frames for the grow / shrink
local SHOWN = 14        -- notes visible in the panel (newest at the bottom)
local PRESENTABLE = { Card = true, Tile = true, Token = true }
local SEATS = { "White", "Brown", "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Purple", "Pink", "Grey", "Black" }
local SEP = "\n[i]Notes[/i]\n"
local UI_VERSION = "4"
local TAB_ICON = "https://steamusercontent-a.akamaihd.net/ugc/12013530082778121786/FE375CF4F13ECA861C9824CD2E78E3F3BF5121C6/"

-- garden.lua's theme
local INK, MUTED, GOLD, BG = "#e8e6d9", "#a59f8c", "#d9b45b", "#14161bf2"
local W, H, PAD = 340, 560, 16

local onStage = {}      -- ordered entries { obj, scale, drag, angular_drag }
local origScale = {}    -- guid -> scale before its first presentation
local lifted = {}       -- guid -> true while a piece picked up off the stage is held
local open = {}         -- player color -> true while their panel is open
local pick = {}         -- player color -> guid whose notes they are reading

------------------------------------------------------------------------------
-- Stage
------------------------------------------------------------------------------

local function grow(obj, from, to, done)
    local i = 0
    local function step()
        if obj.isDestroyed() then return end
        i = i + 1
        local t = i / STEPS
        t = t * t * (3 - 2 * t) -- smoothstep
        obj.setScale({ from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t, from.z + (to.z - from.z) * t })
        if i < STEPS then Wait.frames(step, 1) elseif done then done() end
    end
    step()
end

local function indexOf(obj)
    for i, e in ipairs(onStage) do if e.obj == obj then return i end end
end

local function book()
    return getObjectsWithTag("cast_book")[1]
end

-- Standing spots, centered on the stage along its own right axis.
local function layout()
    local top = self.getBounds().center.y + self.getBounds().size.y / 2
    local c, right = self.getPosition(), self.getTransformRight()
    for i, e in ipairs(onStage) do
        local off = (i - (#onStage + 1) / 2) * SPACING
        e.obj.setPositionSmooth({ c.x + right.x * off, top + HEIGHT / 2 + 0.1, c.z + right.z * off }, false, false)
        e.obj.setRotationSmooth({ 90, self.getRotation().y + 180, 0 }, false, false)
    end
end

-- Back to its own size and physics; `done` runs once the shrink has finished.
local function release(e, done)
    local obj = e.obj
    if obj == nil or obj.isDestroyed() then return end
    obj.use_gravity, obj.drag, obj.angular_drag = true, e.drag, e.angular_drag
    grow(obj, obj.getScale(), e.scale, done)
end

-- Into the cast book, lying flat. Without a book the piece just stays put.
local function archive(obj)
    local b = book()
    if not b or obj.isDestroyed() then return end
    obj.setRotation({ 0, b.getRotation().y, 0 })
    b.call("bookFile", { guid = obj.getGUID() }) -- the book asks for a name if it has none
end

local refreshAll -- defined with the notes

local function present(obj)
    lifted[obj.getGUID()] = nil
    if indexOf(obj) then layout() return end
    if #onStage >= MAX_ON then
        local old = table.remove(onStage, 1)
        release(old, function() archive(old.obj) end)
    end
    -- first-seen size per piece, so a re-drop mid-animation never compounds the scale
    origScale[obj.getGUID()] = origScale[obj.getGUID()] or obj.getScale()
    local base = origScale[obj.getGUID()]
    -- a piece still holding the stage's own drag (left over from a stage that lost track of it) gets the default back
    local held = obj.drag >= 50
    onStage[#onStage + 1] = { obj = obj, scale = base, drag = held and 0.1 or obj.drag,
        angular_drag = held and 0.1 or obj.angular_drag }

    -- unrotated length per unit of scale, so the standing height is HEIGHT for any piece
    local perUnit = obj.getBoundsNormalized().size.z / obj.getScale().z
    local k = HEIGHT / (perUnit * base.z)
    obj.use_gravity, obj.drag, obj.angular_drag = false, 50, 50
    layout()
    grow(obj, obj.getScale(), Vector(base.x * k, base.y, base.z * k), function()
        obj.setVelocity({ 0, 0, 0 })
        obj.setAngularVelocity({ 0, 0, 0 })
    end)
    refreshAll()
end

local function leave(obj, restore)
    local i = indexOf(obj)
    if not i then return false end
    local e = table.remove(onStage, i)
    if restore then release(e) end
    layout()
    refreshAll()
    return true
end

local function onTheStage(obj)
    local b, p = self.getBounds(), obj.getPosition()
    return math.abs(p.x - b.center.x) <= b.size.x / 2 + 1.5 and math.abs(p.z - b.center.z) <= b.size.z / 2 + 1.5
end

function onObjectDrop(_, obj)
    if obj == self or not PRESENTABLE[obj.type] then return end
    if onTheStage(obj) then
        present(obj)
    elseif lifted[obj.getGUID()] then
        lifted[obj.getGUID()] = nil
        Wait.frames(function() archive(obj) end, 10)
    end
end

function onObjectPickUp(_, obj)
    if leave(obj, true) then lifted[obj.getGUID()] = true end
end

-- A piece deleted while it stands on the stage is filed in the book instead:
-- a copy at its own size goes in, notes and all. Pieces that leave the stage
-- any other way (picked up, pushed off, archived) are already off `onStage`
-- by the time they are destroyed, so they are not copied twice.
function onObjectDestroy(obj)
    -- while a table closes TTS has torn objects down already: nothing to file
    local ok, guid = pcall(obj.getGUID)
    if not ok then return end
    lifted[guid] = nil
    local i = indexOf(obj)
    if not i then return end
    local e = onStage[i]
    local readable, data = pcall(obj.getData)
    leave(obj, false)
    local b = book()
    if not (readable and data and b) then return end
    local t = data.Transform
    t.scaleX, t.scaleY, t.scaleZ = e.scale.x, e.scale.y, e.scale.z
    t.rotX, t.rotY, t.rotZ = 0, b.getRotation().y, 0
    data.GUID = nil -- the original is going away; let the copy get its own
    spawnObjectData({
        data = data, position = b.getPosition() + Vector(0, 6, 0),
        callback_function = function(o) b.call("bookFile", { guid = o.getGUID() }) end,
    })
end

-- For other scripts (the cast book's summon): stands a piece up on the stage.
function stagePresent(params)
    local obj = getObjectFromGUID(params.guid or "")
    if obj and PRESENTABLE[obj.type] then present(obj) end
end

------------------------------------------------------------------------------
-- Notes
------------------------------------------------------------------------------

local function imageOf(obj)
    local c = obj.getCustomObject() or {}
    return c.face or c.image or ""
end

local function nameOf(obj)
    local n = obj.getName()
    return n ~= "" and n or "Unnamed"
end

local function notesOf(obj)
    local d = obj.getDescription() or ""
    local at = d:find(SEP, 1, true)
    return at and d:sub(at + #SEP) or ""
end

-- Description BBCode ([rrggbb]..[-], [i], [b]) becomes UI rich text.
local function toRich(s)
    return (s:gsub("%[(%x%x%x%x%x%x)%]", "<color=#%1>"):gsub("%[%-%]", "</color>"):gsub("%[/?[ib]%]", ""))
end

local function lines(s)
    local out = {}
    for line in s:gmatch("[^\n]+") do out[#out + 1] = line end
    return out
end

local function picked(color)
    for _, e in ipairs(onStage) do if e.obj.getGUID() == pick[color] then return e.obj end end
    local last = onStage[#onStage]
    return last and last.obj
end

local function refreshSeat(color)
    local id, obj = "stage_seat_" .. color, picked(color)
    if not obj then
        UI.setAttribute(id .. "_name", "text", "Nobody on the stage")
        UI.setAttribute(id .. "_count", "text", "")
        UI.setAttribute(id .. "_img", "active", "false")
        UI.setAttribute(id .. "_list", "text", "<color=" .. MUTED .. ">Put someone on the stage to take notes about them.</color>")
        return
    end
    local all = lines(notesOf(obj))
    UI.setAttribute(id .. "_name", "text", nameOf(obj))
    UI.setAttribute(id .. "_count", "text", #all == 1 and "1 note" or (#all .. " notes"))
    UI.setAttribute(id .. "_img", "image", imageOf(obj))
    UI.setAttribute(id .. "_img", "active", "true")
    UI.setAttribute(id .. "_list", "text", #all == 0 and "<color=" .. MUTED .. ">No notes yet.</color>"
        or toRich(table.concat(all, "\n", math.max(1, #all - SHOWN + 1))))
end

function refreshAll()
    for i = 1, MAX_ON do
        local e = onStage[i]
        if e then
            UI.setAttribute("stage_pick_" .. i .. "_img", "image", imageOf(e.obj))
            UI.setAttribute("stage_pick_" .. i, "tooltip", nameOf(e.obj))
        end
        UI.setAttribute("stage_pick_" .. i, "active", e and "true" or "false")
    end
    for color in pairs(open) do refreshSeat(color) end
end

function stageNotesToggle(player)
    open[player.color] = not open[player.color] or nil
    local list = {}
    for color in pairs(open) do list[#list + 1] = color end
    UI.setAttribute("stage_notes_panel", "visibility", #list > 0 and table.concat(list, "|") or "Nobody")
    UI.setAttribute("stage_notes_panel", "active", #list > 0 and "true" or "false")
    if open[player.color] then
        refreshSeat(player.color)
        pcall(Global.call, "sidebarOpened", { color = player.color, by = self.getGUID() })
    end
end

-- Global's garden closes this window when the player opens another one.
SIDEBAR_PANEL = true
function sidebarClose(params)
    if open[params.color] then stageNotesToggle({ color = params.color }) end
end

function stageNotesPick(player, _, id)
    local e = onStage[tonumber(id:match("(%d+)$"))]
    if not e then return end
    pick[player.color] = e.obj.getGUID()
    refreshSeat(player.color)
end

function stageNotesTyping(_, value, id)
    UI.setAttribute(id:gsub("_in$", "_hint"), "active", (value or "") == "" and "true" or "false")
end

function stageNotesSubmit(player, value, id)
    local text = (value or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]+", " ")
    UI.setAttribute(id, "text", "") -- this seat's own box only
    UI.setAttribute(id:gsub("_in$", "_hint"), "active", "true")
    if text == "" then return end
    local obj = picked(player.color)
    if not obj then
        broadcastToColor("Nobody is on the stage.", player.color, { 0.9, 0.7, 0.4 })
        return
    end
    local d = obj.getDescription() or ""
    if not d:find(SEP, 1, true) then d = d .. SEP end
    if d:sub(-1) ~= "\n" then d = d .. "\n" end -- each note on its own line
    -- seat color, lightened so Black and dark seats read on the dark panel
    local hex = Color.fromString(player.color):lerp(Color(1, 1, 1), 0.35):toHex(false)
    obj.setDescription(d .. "[" .. hex .. "]" .. (player.steam_name or player.color) .. "[-]: " .. text .. "\n")
    for color in pairs(open) do
        if picked(color) == obj then refreshSeat(color) end
    end
end

------------------------------------------------------------------------------
-- XML
------------------------------------------------------------------------------

local function seatXml(color)
    local id, G = "stage_seat_" .. color, self.getGUID()
    return table.concat({
        '<Panel id="' .. id .. '" visibility="' .. color .. '" width="' .. W .. '" height="' .. H .. '" raycastTarget="false">',
        '<Image id="' .. id .. '_img" rectAlignment="UpperRight" offsetXY="-' .. PAD .. ' -96" width="96" height="136"'
            .. ' preserveAspect="true" active="false"/>',
        '<Text id="' .. id .. '_name" rectAlignment="UpperLeft" offsetXY="' .. PAD .. ' -96" width="196" height="72"'
            .. ' fontSize="22" color="' .. GOLD .. '" alignment="UpperLeft"/>',
        '<Text id="' .. id .. '_count" rectAlignment="UpperLeft" offsetXY="' .. PAD .. ' -170" width="196" height="24"'
            .. ' fontSize="14" color="' .. MUTED .. '" alignment="UpperLeft"/>',
        '<Panel rectAlignment="UpperCenter" offsetXY="0 -242" width="' .. (W - 2 * PAD) .. '" height="1" color="#d9b45b40"/>',
        '<Text id="' .. id .. '_list" rectAlignment="UpperCenter" offsetXY="0 -252" width="' .. (W - 2 * PAD) .. '" height="240"'
            .. ' fontSize="15" color="' .. INK .. '" alignment="LowerLeft" verticalOverflow="Truncate"/>',
        '<InputField id="' .. id .. '_in" rectAlignment="LowerCenter" offsetXY="0 ' .. PAD .. '" width="' .. (W - 2 * PAD) .. '"'
            .. ' height="36" fontSize="15" placeholder=" " characterLimit="200"'
            .. ' colors="#ffffff10|#ffffff18|#ffffff20|#ffffff08" textColor="' .. INK .. '"'
            .. ' onValueChanged="' .. G .. '/stageNotesTyping" onSubmit="' .. G .. '/stageNotesSubmit"/>',
        -- the hint replaces `placeholder`, which TTS draws in a slanted fake italic
        '<Text id="' .. id .. '_hint" rectAlignment="LowerCenter" offsetXY="0 ' .. PAD .. '" width="' .. (W - 2 * PAD - 20) .. '"'
            .. ' height="36" fontSize="15" color="' .. MUTED .. '" alignment="MiddleLeft" raycastTarget="false"'
            .. ' text="Write a note, press Enter"/>',
        '</Panel>',
    })
end

local function notesXml()
    local G = self.getGUID()
    local out = {
        '<Panel id="stage_notes_tab" rectAlignment="MiddleRight" offsetXY="0 -62" width="46" height="54" color="' .. BG .. '"'
            .. ' outline="#d9b45b88" outlineSize="1 1" onClick="' .. G .. '/stageNotesToggle"'
            .. ' tooltip="Notes on whoever is on the stage" tooltipPosition="Left">',
        '<Image image="stage_tab_notes" width="30" height="30" raycastTarget="false"/></Panel>',
        '<Panel id="stage_notes_panel" rectAlignment="MiddleRight" offsetXY="-54 -30" width="' .. W .. '" height="' .. H .. '"'
            .. ' color="' .. BG .. '" outline="#d9b45b55" outlineSize="1 1" active="false" visibility="Nobody"'
            .. ' showAnimation="FadeIn" hideAnimation="FadeOut" animationDuration="0.2">',
        '<Text rectAlignment="UpperLeft" offsetXY="' .. PAD .. ' -10" width="200" height="20" fontSize="13"'
            .. ' color="' .. MUTED .. '" alignment="MiddleLeft" text="On the stage"/>',
    }
    for i = 1, MAX_ON do
        out[#out + 1] = '<Button id="stage_pick_' .. i .. '" rectAlignment="UpperLeft" offsetXY="' .. (PAD + (i - 1) * 50)
            .. ' -32" width="44" height="52" active="false" colors="#ffffff10|#d9b45b55|#d9b45b55|#ffffff10"'
            .. ' onClick="' .. G .. '/stageNotesPick" tooltipPosition="Below">'
            .. '<Image id="stage_pick_' .. i .. '_img" width="40" height="48" preserveAspect="true" raycastTarget="false"/></Button>'
    end
    out[#out + 1] = '<Panel rectAlignment="UpperCenter" offsetXY="0 -88" width="' .. (W - 2 * PAD) .. '" height="1" color="#d9b45b40"/>'
    for _, c in ipairs(SEATS) do out[#out + 1] = seatXml(c) end
    out[#out + 1] = '</Panel>'
    return table.concat(out, "\n")
end

-- What stands on the stage survives a save or a script reload: each piece's
-- GUID with the size and physics it goes back to when it leaves.
function onSave()
    local out = {}
    for _, e in ipairs(onStage) do
        if not e.obj.isDestroyed() then
            out[#out + 1] = { guid = e.obj.getGUID(), scale = { e.scale.x, e.scale.y, e.scale.z },
                drag = e.drag, angular_drag = e.angular_drag }
        end
    end
    return JSON.encode(out)
end

local function restore(saved)
    local ok, list = pcall(JSON.decode, saved or "")
    if not ok or type(list) ~= "table" then return end
    for _, s in ipairs(list) do
        local obj = getObjectFromGUID(s.guid or "")
        if obj and type(s.scale) == "table" then
            local scale = Vector(s.scale[1], s.scale[2], s.scale[3])
            origScale[s.guid] = scale
            onStage[#onStage + 1] = { obj = obj, scale = scale, drag = s.drag or 0.1, angular_drag = s.angular_drag or 0.1 }
            obj.use_gravity = false
        end
    end
end

function onLoad(saved)
    self.addTag("npc_stage")
    restore(saved)
    -- the GUID is part of the callbacks, so a new stage object means a new block
    UiBlock.asset("stage_tab_notes", TAB_ICON)
    UiBlock.install("stage_notes", UI_VERSION .. "_" .. self.getGUID(), notesXml(), refreshAll)
end
