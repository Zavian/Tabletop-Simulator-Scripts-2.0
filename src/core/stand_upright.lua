-- Stand upright: keeps minis from falling over, also on the slopes of a 3D map.
--
-- One tag, `stand_upright`, on either
--   * a map: every token tagged `movement_measurement` stands upright on it, or
--   * a piece: it stands upright wherever it is put down.
--
-- The piece's rotation is frozen while it stands and free again while it is carried or turned.
-- A piece that was laid down on its side is left alone.
require("src.data.config")

local StandUpright = {}

-- How far up (or down, face down) a piece has to point to count as standing: about 37 degrees.
local STANDING = 0.8
local MAX_DROP = 50

-- Pieces this module froze, so it never frees one that another script holds still.
local frozen = {}

local function setFrozen(piece, on)
    local body = piece.getComponent("Rigidbody")
    if not body then return end
    body.set("freezeRotation", on)
    frozen[piece.getGUID()] = on or nil
end

local function isOverTaggedMap(piece)
    local hits = Physics.cast({
        origin = piece.getPosition() + Vector(0, 1, 0),
        direction = { 0, -1, 0 },
        type = 1,
        max_distance = MAX_DROP
    })
    for _, hit in ipairs(hits) do
        local below = hit.hit_object
        if below and below ~= piece and below.hasTag(OBJECT_TAGS.stand_upright) then return true end
    end
    return false
end

function StandUpright.apply(piece)
    if piece == nil or piece.isDestroyed() or piece.held_by_color then return end
    if not piece.hasTag(OBJECT_TAGS.stand_upright)
        and not (piece.hasTag(OBJECT_TAGS.movement_measurement) and isOverTaggedMap(piece)) then return end

    local up = piece.getTransformUp().y
    if math.abs(up) < STANDING then return end
    setFrozen(piece, true)
    -- A locked piece was put at its angle on purpose.
    if not piece.getLock() then
        piece.setRotation({ 0, piece.getRotation().y, up < 0 and 180 or 0 })
    end
end

function StandUpright.release(piece)
    if frozen[piece.getGUID()] then setFrozen(piece, false) end
end

-- Frozen, a piece would stop short of the angle it is turned or flipped to.
function StandUpright.onRotate(piece)
    if not frozen[piece.getGUID()] then return end
    setFrozen(piece, false)
    Wait.frames(function()
        Wait.condition(function() StandUpright.apply(piece) end, function()
            return piece.isDestroyed() or not piece.isSmoothMoving()
        end)
    end, 1)
end

-- Hooks a Global function: runs whatever was already defined under that name,
-- then the handler. Same as in board_mirror.lua.
local function hook(name, handler)
    local previous = _G[name]
    _G[name] = function(...)
        local result = nil
        if previous then result = previous(...) end
        handler(...)
        return result
    end
end

-- Called once from the bottom of main.lua, after its own handlers are defined.
function StandUpright.attach()
    -- Not saved with the table, so everything standing is frozen again on load.
    hook("onLoad", function()
        for _, piece in ipairs(getAllObjects()) do StandUpright.apply(piece) end
    end)
    hook("onObjectPickUp", function(_, piece) StandUpright.release(piece) end)
    hook("onObjectDrop", function(_, piece) StandUpright.apply(piece) end)
    hook("onObjectRotate", function(piece) StandUpright.onRotate(piece) end)
    -- Tokens that arrive without being dropped: NPC Commander, copy and paste, a reloaded token.
    hook("onObjectSpawn", function(piece)
        Wait.condition(function()
            -- TTS sets up the piece's physics in this frame and would undo the freeze.
            Wait.frames(function() StandUpright.apply(piece) end, 2)
        end, function()
            return piece.isDestroyed() or not (piece.spawning or piece.loading_custom)
        end)
    end)
    hook("onObjectDestroy", function(piece) frozen[piece.getGUID()] = nil end)
end

return StandUpright
