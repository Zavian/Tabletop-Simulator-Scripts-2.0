-- Bundled by luabundle {"version":"1.7.0"}
local __bundle_require, __bundle_loaded, __bundle_register, __bundle_modules = (function(superRequire)
	local loadingPlaceholder = {[{}] = true}

	local register
	local modules = {}

	local require
	local loaded = {}

	register = function(name, body)
		if not modules[name] then
			modules[name] = body
		end
	end

	require = function(name)
		local loadedModule = loaded[name]

		if loadedModule then
			if loadedModule == loadingPlaceholder then
				return nil
			end
		else
			if not modules[name] then
				if not superRequire then
					local identifier = type(name) == 'string' and '\"' .. name .. '\"' or tostring(name)
					error('Tried to require ' .. identifier .. ', but no such module has been registered')
				else
					return superRequire(name)
				end
			end

			loaded[name] = loadingPlaceholder
			loadedModule = modules[name](require, loaded, register, modules)
			loaded[name] = loadedModule
		end

		return loadedModule
	end

	return require, loaded, register, modules
end)(require)
__bundle_register("__root", function(require, _LOADED, __bundle_register, __bundle_modules)
--- Credits
-- Daggerheart [Unofficial]
-- Original Author: Marum
-- Workshop Link: https://steamcommunity.com/sharedfiles/filedetails/?id=3181973858

require("src.data.config")
require("src.data.asset_urls")

local utils = require("src.core.utils")
local promise = require("src.core.promise")
local event = require("src.core.events")

local state = nil
local ready = false
local lastAng = -1      -- -1 forces a full resend (set after any UI rebuild)
local sentAttr = {}     -- last attribute string sent per panel id
-- Random phase so every token doesn't re-layout its panel on the same frame.
local frame = math.random(0, 7)
-- Camera yaw is snapped to this many degrees: each panel update re-lays out the whole panel.
local PIVOT_STEP = 5
local seenRot = nil     -- yaw at the previous check; panels re-align once it stops changing
local IM_BOSS = false
local _visible = true

local _myPosition = nil
-- Condition states as last set. TTS 2.0 returns a UI attribute's old value until the next frame,
-- so conditions are tracked here instead of read back from the panel.
local conditions = {}

local data={
    name = "Monster",
    hp = 5,
    maxHp = 5,
    stress = 3,
    maxStress = 3,
    difficulty = 10,
    showing = true,
    height = -1
}

function onUpdate()
    if (ready) then
        frame = frame+1
        if (frame % 8 == 0 or self.isSmoothMoving()) then
            alignPivot()
        end
    end
end

function onPickUp(player_color)
    self.UI.hide("pivot")
end

function onDrop(player_color)
    lastAng = -1
    alignPivot()
    if (data.showing) then
        self.UI.show("pivot")
    end
    _myPosition = self.getPosition()
end

function updateSave()
    utils.updateSave(self, data)
end

-- setAttributes re-lays out the whole panel, so only send values that changed.
local function sendAttr(id, attr, value, force)
    if force or sentAttr[id] ~= value then
        sentAttr[id] = value
        self.UI.setAttributes(id, { [attr] = value })
    end
end

function alignPivot()
    local p = Player["Black"]
    if (p) then
        local pRot = p.getPointerRotation()
        if pRot == nil then return end
        pRot = math.floor(pRot / PIVOT_STEP + 0.5) * PIVOT_STEP
        local force = (lastAng == -1)
        -- Camera still turning: wait until it settles (TTS 2.0 panel re-layout is costly).
        if not force and pRot ~= seenRot then
            seenRot = pRot
            return
        end
        if (pRot ~= lastAng or self.isSmoothMoving()) then
            lastAng = pRot
            local rot = self.getRotation()
            local scale = self.getScale()

            if( not data.height or data.height < 0 ) then
                if (self.hasTag(OBJECT_TAGS.monster_token)) then
                    data.height = 200
                else
                    data.height = 250
                end
            end

            sendAttr("scale", "scale", 1/scale.x.." "..1/scale.z.." "..1/scale.y, force)
            sendAttr("pivot", "rotation", string.format("%.0f %.0f %.0f", -rot.x, -rot.z, rot.y - pRot + 180), force)
            sendAttr("height", "position", "0 0 "..tostring(-data.height), force)
        end
    end
end



function setName(name)
    data.name = name
    self.editInput({index = 0, value = name})
    updateSave()
end

function increaseHP()
    changeHP(1)
    callForAllSelected("changeHP", 1)
end

function decreaseHP()
    changeHP(-1)
    callForAllSelected("changeHP", -1)
end

function Injector_setMaxHP(amount)
    if (data.hp == data.maxHp) then
        data.hp = tonumber(amount)
    end
    data.maxHp = tonumber(amount)
    if (tonumber(data.hp) > tonumber(amount)) then
        data.hp = tonumber(amount)
    end
    changeHP(0)
    rebuildUI()
    updateSave()
end

function Injector_setMaxStress(amount)
    if (data.stress == data.maxStress) then
        data.stress = tonumber(amount)
    end
    data.maxStress = tonumber(amount)
    if (tonumber(data.stress) > tonumber(amount)) then
        data.stress = tonumber(amount)
    end
    changeStress(0)
    rebuildUI()
    updateSave()
end

function changeHP(amount)
    data.hp = tonumber(data.hp)+tonumber(amount)
    if (tonumber(data.hp) <= 0) then
        data.hp = 0
    end
    if (tonumber(data.hp) > tonumber(data.maxHp)) then data.hp = data.maxHp end
    refreshPips("hp", data.hp, data.maxHp)

    if (tonumber(data.hp) < tonumber(data.maxHp)/2) then
        toggleCondition("bloodied", "true")
    else
        toggleCondition("bloodied", "false")
    end

    event.broadcast(
        event.EVENT_NAMES.monster_hp_update, 
        {hp = data.hp, obj_guid = self.getGUID()}
    )

    updateSave()
end

function increaseStress()
    changeStress(1)
    callForAllSelected("changeStress", 1)
end

function decreaseStress()
    changeStress(-1)
    callForAllSelected("changeStress", -1)
end

function changeStress(amount)
    data.stress = data.stress+amount
    if (tonumber(data.stress) <= 0) then
        data.stress = 0
    end
    if (tonumber(data.stress) > tonumber(data.maxStress)) then data.stress = data.maxStress end

    if (tonumber(data.stress) < tonumber(data.maxStress)/2) then
        toggleCondition("stressed", "true")
    else
        toggleCondition("stressed", "false")
    end

    if (tonumber(data.stress) == 0) then
        toggleCondition("stressed", "false")
        toggleCondition("vulnerable", "true")
    end 

    refreshPips("stress", data.stress, data.maxStress)

    event.broadcast(
        event.EVENT_NAMES.monster_stress_update,
        {stress = data.stress, obj_guid = self.getGUID()}
    )

    updateSave()
end

function toggleUI(player_color)
    if (player_color ~= "Black") then
        utils.error("You must be GM to toggle the UI.", player_color)
        return
    end

    if (data.showing) then
        hideUI()
        callForAllSelected("hideUI")
    else
        showUI()
        callForAllSelected("showUI")
    end
end

function hideUI()
    data.showing = false
    self.UI.hide("pivot")
    updateSave()
end

function showUI()
    data.showing = true
    self.UI.show("pivot")
    updateSave()
end

function callForAllSelected(func, param)
    for k, v in pairs(Player["Black"].getSelectedObjects()) do
        if (hasScriptingTags(v) and v ~=self) then
            v.call(func, param)
        end
    end
end

function raiseUI(player_color)
    if (player_color ~= "Black") then
        utils.error("You must be GM to raise the UI.", player_color)
        return
    end

    lastAng = -1
    data.height = data.height + 25
    alignPivot()
    updateSave()
end

function lowerUI(player_color)
    if (player_color ~= "Black") then
        utils.error("You must be GM to lower the UI.", player_color)
        return
    end

    lastAng = -1
    data.height = data.height - 25
    alignPivot()
    updateSave()
end

function barString(full, empty, amount, max)
    return string.rep(full, amount)..string.rep(empty,math.max(0, max-amount))
end

function onload(saved_data)
    if (saved_data ~= "") then
        data = JSON.decode(saved_data)
    end
    -- Conditions and hidden state are saved, so a reload keeps them (hidden monsters stay hidden).
    conditions = data.conditions or {}
    data.conditions = conditions
    _visible = not data.hidden

    local z_pos = 0.7

    local object_type = self.type
    if object_type == "Figurine" then
        self.setTags({OBJECT_TAGS.monster_token})
    else 
        self.setTags({OBJECT_TAGS.boss_token})
        IM_BOSS = true
        z_pos = 0.35
    end
    setupDMUI() 

    self.addTag(OBJECT_TAGS.movement_measurement)
    self.addTag(OBJECT_TAGS.flying)

    if (data.post_reload_action) then
        promise.WaitUntilResting(self, function()
            _debug("Post-reload action on final object: " .. self.getGUID(), "MONSTER_UI")
            self.setLock(false)
            data.post_reload_action = nil
            updateSave() 
        end)
    end

    self.createInput(
        {
            input_function = "name",
            function_owner = self,
            label = "Name",
            alignment = 3,
            position = {x = 0, y = 0.05, z = z_pos},
            rotation = {0, 0, 0},
            width = 2200,
            height = 475,
            font_size = 380,
            validation = 1,
            scale = {0.3, 0.3, 0.3},
            value = data.name
        }
    )

    Wait.time(function()
        lastAng = -1
        alignPivot()
        Global.call("initializeFlying", {guid = self.getGUID()})
        if data.hidden then setVisible({visible = false}) end
    end, 0.75)
end

function _init(params)
    if not params or not params.data then
        utils.error("Error: _init called without complete params")
        return 
    end

    local json = params.data

    -- A fresh spawn starts visible with no conditions, whatever the bag template saved.
    conditions = {}
    data.conditions = conditions
    data.hidden = nil
    _visible = true

    if json.image then
        self.setCustomObject(
            {
                image = params.image,
            }
        )
    end

    data.hp = json.hp
    data.maxHp = json.hp
    data.stress = json.stress
    data.maxStress = json.stress
    data.difficulty = json.difficulty
    data.name = json.name

    local black_name = find_black_name(json.name)
    if black_name then
        data.black_name = black_name
        data.name = name_without_black_name(json.name)
    else
        data.black_name = nil
    end

    data.image = json.image
    data.post_reload_action = true

    self.script_state = JSON.encode(data)
    self.setLock(true)
    self.reload()
end

function name()
    return data.name
end

function find_black_name(name)
    local black_name = name:match("%((.-)%)")
    return black_name
end

function name_without_black_name(name)
    local name_without_black = name:gsub("%b()", "")
    name_without_black = name_without_black:match("^%s*(.-)%s*$")
    return name_without_black
end

-- Icons8 glyphs (https://icons8.com), hosted on upload.zaes.dev; sources in assets/icons (see README).
local ICON_BASE = "https://upload.zaes.dev/i/tts-monster-icons-png/"

local function icon(name, state)
    return ICON_BASE .. "mon-" .. name .. "-" .. state .. ".png"
end

local function conditionIcon(name)
    return ICON_BASE .. "mon-" .. name .. ".png"
end

-- Layout in real units (the container is drawn at scale 1 so text and glyphs rasterize crisp). Compact: badge left, HP over stress right.
local PLATE_WIDTH, STEP_SIZE, STEP_GAP, ROW_GAP = 264, 32, 4, 4
local BADGE_SIZE, BADGE_GAP = 52, 6
local ROWS_WIDTH = PLATE_WIDTH - BADGE_SIZE - BADGE_GAP
local TRACK_WIDTH = ROWS_WIDTH - 2 * (STEP_SIZE + STEP_GAP)
local PIP_GAP, PIP_PAD, PIP_MAX_CELL = 2, 2, 28
-- Up to ICON_MAX pips the row shows icons; past that it shows flat segments with the "current/max" number over them.
local ICON_MAX, SEGMENT_HEIGHT = 6, 22
local NUMBER_COLORS = {hp = "#F87171", stress = "#FBBF24"}
local SEGMENT_EMPTY = "#262833"

local function isNumeric(amount)
    return (tonumber(amount) or 1) > ICON_MAX
end

-- One row at a fixed width; icon pips shrink to fit up to ICON_MAX.
local function pipLayout(amount)
    amount = math.max(1, tonumber(amount) or 1)
    local width = math.floor((TRACK_WIDTH - 2 * PIP_PAD - PIP_GAP * (amount - 1)) / amount * 10) / 10
    local cell = math.min(PIP_MAX_CELL, width)
    return amount, cell, math.max(STEP_SIZE, cell + 2 * PIP_PAD)
end

-- Every pip is a near-black silhouette of the glyph (fills hollow outlines, rims solid ones) under the icon.
local function pipsXml(kind, current, amount)
    local out = {}
    for i = 1, math.max(1, tonumber(amount) or 1) do
        local state = i <= (tonumber(current) or 0) and "filled" or "empty"
        out[#out + 1] = '<Panel><Image image="' .. icon(kind, "filled") .. '" color="#05060A" preserveAspect="true" />'
            .. '<Panel padding="2"><Image id="' .. kind .. '_' .. i .. '" image="' .. icon(kind, state) .. '" preserveAspect="true" /></Panel></Panel>'
    end
    return table.concat(out)
end

-- Segments (ids <kind>_<i>) behind a current/max label (id num_<kind>), so the bar and the exact value both read at a glance.
local function segmentsXml(kind, current, amount)
    local gap = 2
    local width = math.floor((TRACK_WIDTH - 2 * PIP_PAD - gap * (amount - 1)) / amount * 10) / 10
    local out = {}
    for i = 1, amount do
        local color = i <= (tonumber(current) or 0) and NUMBER_COLORS[kind] or SEGMENT_EMPTY
        out[#out + 1] = '<Panel color="#05060A" padding="2"><Image id="' .. kind .. '_' .. i .. '" color="' .. color .. '" /></Panel>'
    end
    return '<Panel preferredWidth="' .. TRACK_WIDTH .. '" preferredHeight="' .. STEP_SIZE .. '" minWidth="' .. TRACK_WIDTH .. '">'
        .. '<GridLayout cellSize="' .. width .. ' ' .. SEGMENT_HEIGHT .. '" spacing="' .. gap .. ' ' .. gap .. '" constraint="FixedColumnCount" constraintCount="' .. amount
        .. '" childAlignment="MiddleCenter" padding="' .. PIP_PAD .. '">' .. table.concat(out) .. '</GridLayout>'
        .. '<Text id="num_' .. kind .. '" fontSize="24" fontStyle="Bold" alignment="MiddleCenter" color="#FFFFFF" outline="#05060A" outlineSize="3 3">'
        .. (tonumber(current) or 0) .. '/' .. amount .. '</Text></Panel>'
end

local function stepButton(id, handler, label)
    return '<Button id="' .. id .. '" onClick="' .. handler .. '" text="' .. label .. '" fontSize="22" fontStyle="Bold" padding="0 0 0 0"'
        .. ' preferredWidth="' .. STEP_SIZE .. '" preferredHeight="' .. STEP_SIZE .. '" minWidth="' .. STEP_SIZE .. '"'
        .. ' color="#2A2D3B" hoverColor="#3C4259" pressColor="#1B1D26" textColor="#F8FAFC" outline="#4B5066" outlineSize="2 2" />'
end

local function barRow(kind, current, amount, decId, decFn, incId, incFn)
    local height, track = STEP_SIZE, segmentsXml(kind, current, amount)
    if not isNumeric(amount) then
        local columns, cell
        columns, cell, height = pipLayout(amount)
        track = '<GridLayout id="small' .. kind .. '" cellSize="' .. cell .. ' ' .. cell .. '" spacing="' .. PIP_GAP .. ' ' .. PIP_GAP .. '"'
            .. ' constraint="FixedColumnCount" constraintCount="' .. columns .. '" childAlignment="MiddleCenter"'
            .. ' preferredWidth="' .. TRACK_WIDTH .. '" preferredHeight="' .. height .. '" minWidth="' .. TRACK_WIDTH .. '" padding="' .. PIP_PAD .. '">'
            .. pipsXml(kind, current, amount) .. '</GridLayout>'
    end
    return '<HorizontalLayout preferredHeight="' .. height .. '" childForceExpandWidth="false" childForceExpandHeight="false" childAlignment="MiddleCenter" spacing="' .. STEP_GAP .. '">'
        .. stepButton(decId, decFn, "-") .. track .. stepButton(incId, incFn, "+")
        .. '</HorizontalLayout>', height
end

-- Condition icons sit in a row on top of the plate; inactive ones collapse, the rest stay centered.
local CONDITION_SIZE, CONDITION_GAP = 44, 4
local CONDITION_ORDER = {"restrained", "vulnerable", "stressed", "bloodied", "hidden"}

local function conditionsRowXml(plateHeight)
    local out = {}
    for _, id in ipairs(CONDITION_ORDER) do
        local gmOnly = id == "hidden" and ' visibility="Black"' or ''
        out[#out + 1] = '<Panel id="' .. id .. '" active="' .. (conditions[id] == "true" and "true" or "false") .. '" preferredWidth="' .. CONDITION_SIZE .. '" preferredHeight="' .. CONDITION_SIZE .. '"' .. gmOnly .. '>'
            .. '<Image image="' .. conditionIcon(id) .. '" color="#05060A" preserveAspect="true" />'
            .. '<Panel padding="3"><Image image="' .. conditionIcon(id) .. '" preserveAspect="true" /></Panel></Panel>'
    end
    return '<HorizontalLayout id="conditions" width="' .. PLATE_WIDTH .. '" height="' .. CONDITION_SIZE .. '" offsetXY="0 ' .. (plateHeight + CONDITION_SIZE / 2 + 6)
        .. '" spacing="' .. CONDITION_GAP .. '" childForceExpandWidth="false" childForceExpandHeight="false" childAlignment="MiddleCenter">'
        .. table.concat(out) .. '</HorizontalLayout>'
end

-- Translucent backdrop behind the bars; only the GM sees them, so it can stay.
local BACKDROP_PAD, BACKDROP_COLOR = 8, "#0B0C12B3"


local function mainXml()
        local hpRow, hpHeight = barRow("hp", data.hp, data.maxHp, "decHPSmall", "decreaseHP", "incHPSmall", "increaseHP")
    local stressRow, stressHeight = barRow("stress", data.stress, data.maxStress, "decStressSmall", "decreaseStress", "incStressSmall", "increaseStress")
    local rowsHeight = hpHeight + stressHeight + ROW_GAP
    local plateHeight = math.max(BADGE_SIZE, rowsHeight)
    local backdropHeight = plateHeight + 2 * BACKDROP_PAD

    return [[
        <Defaults>
            <Button visibility="Black"/>
            <InputField visibility="Black"/>
        </Defaults>
        <Panel id="scale">
            <Panel id="pivot" visibility="Black" active="]] .. tostring(data.showing) .. [[" offsetXY="0 0" scale="1 1 1" rotation="0 0 0">
                <Panel visibility="Black" id="height">
                    <Panel id="container" visibility="Black" offsetXY="0 0" scale="1 1 1" rotation="-45 0 0">
                        <HorizontalLayout id="plate" color="]] .. BACKDROP_COLOR .. [[" padding="]] .. BACKDROP_PAD .. " " .. BACKDROP_PAD .. " " .. BACKDROP_PAD .. " " .. BACKDROP_PAD .. [[" width="]] .. (PLATE_WIDTH + 2 * BACKDROP_PAD) .. [[" height="]] .. backdropHeight .. [[" offsetXY="0 ]] .. (backdropHeight / 2) .. [[" spacing="]] .. BADGE_GAP .. [[" childForceExpandWidth="false" childForceExpandHeight="false" childAlignment="MiddleCenter">
                            <Panel preferredWidth="]] .. BADGE_SIZE .. [[" preferredHeight="]] .. BADGE_SIZE .. [[">
                                <Image image="]] .. icon("armor", "filled") .. [[" color="#0A0B10" preserveAspect="true" />
                                <Image image="]] .. icon("armor", "empty") .. [[" preserveAspect="true" />
                                <Text id="smallDifficulty" color="#F8FAFC" fontSize="26" fontStyle="Bold" alignment="MiddleCenter" offsetXY="0 2">]] .. data.difficulty .. [[</Text>
                            </Panel>
                            <VerticalLayout preferredWidth="]] .. ROWS_WIDTH .. [[" preferredHeight="]] .. rowsHeight .. [[" spacing="]] .. ROW_GAP .. [[" childForceExpandHeight="false" childAlignment="MiddleCenter">
                                ]] .. hpRow .. stressRow .. [[
                            </VerticalLayout>
                        </HorizontalLayout>
                        ]] .. conditionsRowXml(backdropHeight) .. [[
                    </Panel>
                </Panel>
            </Panel>
        </Panel>
    ]]
end

function refreshPips(kind, current, amount)
    local numeric = isNumeric(amount)
    for i = 1, tonumber(amount) or 0 do
        local filled = i <= tonumber(current)
        if numeric then
            self.UI.setAttribute(kind .. "_" .. i, "color", filled and NUMBER_COLORS[kind] or SEGMENT_EMPTY)
        else
            self.UI.setAttribute(kind .. "_" .. i, "image", icon(kind, filled and "filled" or "empty"))
        end
    end
    if numeric then self.UI.setValue("num_" .. kind, tonumber(current) .. "/" .. tonumber(amount)) end
end

-- Max HP / stress changed: the pip grid size changes, so the whole panel is rebuilt.
function rebuildUI()
    -- Active conditions are written into the XML itself: attributes set right after setXml
    -- can land before the new XML applies and be lost.
    self.UI.setXml(mainXml() .. conditionsXml())
    Wait.frames(function()
        lastAng = -1
        alignPivot()
    end, 10)
end


-- The GM-only black name, appended after the bars panel.
function conditionsXml()
    local xml = ""
    if data.black_name then
        local p = 35
        if IM_BOSS then
            p = 15
        end

        xml = xml .. [[
            <Text id="BlackName" scale="1 1 1" fontSize="34" visibility="Black" text="]]..data.black_name..[[" color="Black" position="0 ]].. p ..[[ -50" rotation="90 270 90" fontStyle="Bold" outline="White" outlineSize="1 -1" />
        ]]
    end

    return xml
end

function setupDMUI()
    self.addContextMenuItem("Toggle UI", toggleUI, true)
    self.addContextMenuItem("Raise UI", raiseUI, true)
    self.addContextMenuItem("Lower UI", lowerUI, true)
    self.addContextMenuItem("Set Name", function(player_color)
        if player_color ~= "Black" then
            utils.error("You must be GM to set names.", player_color)
            return
        end
        Player["Black"].showInputDialog("Set Name", data.name,
            function (text, player_color)
                setName(text)
            end
        )
    end, false)
    self.addContextMenuItem("Toggle Condition", function(player_color)
        Player[player_color].showOptionsDialog("Select Condition", 
            {"Select Condition", "restrained", "vulnerable", "stressed", "bloodied", "hidden"},
            1,
            function (text, player_color)
                toggleCondition(text)
            end
        )
    end, false)

    self.addContextMenuItem("[cf00ff]Toggle visibility[-]", toggleVisibilityMenu, true)

    self.UI.setCustomAssets({{
        type=0,
        name="bars",
        url="https://steamusercontent-a.akamaihd.net/ugc/10744411922391955301/63FC0CC8C7BAAF5ED059C3170C5716F67152C8C6/"
    },
    {
        type=0,
        name="full",
        url="https://steamusercontent-a.akamaihd.net/ugc/17575880191213685112/86FE092CB588ED8B9241E28C5F7BC242347A397F/"
    },
    {
        type=0,
        name="cross",
        url="https://steamusercontent-a.akamaihd.net/ugc/2458480429345457547/13A122E49D432AC41893940503983AE71FA6B6DF/"
    }})
    Wait.time(function() 
        ready = true     
        
        local XMLString = mainXml()

        XMLString = XMLString .. conditionsXml()
        self.UI.setXml(XMLString)
        self.setName(data.name)
    end, 0.5)
    Wait.time(function()
        lastAng = -1
        alignPivot()
    end, 0.75)
end

function toggleCondition(conditionName, state)
    local conditionState = state
    if (conditionState == nil) then
        conditionState = conditions[conditionName] == "true" and "false" or "true"
    end

    conditions[conditionName] = conditionState
    data.conditions = conditions
    updateSave()
    self.UI.setAttribute(conditionName, "active", conditionState)
end

function setHiddenCondition()
    toggleCondition("hidden", "true")
end

function clearHiddenCondition()
    toggleCondition("hidden", "false")
end

function hasScriptingTags(obj)
    return utils.hasTagsFromList(obj, {OBJECT_TAGS.monster_token, OBJECT_TAGS.boss_token})
end

function toggleVisibilityMenu(player_color)
    if player_color ~= "Black" then
        return
    end

    -- Every selected monster takes the clicked one's new state, and each one
    -- applies it through its own script so its is_visible() stays truthful.
    local visible = not _visible

    local objs = Player["Black"].getSelectedObjects()
    local includesSelf = false
    for i = 1, #objs do
        if objs[i] == self then includesSelf = true end
    end
    if not includesSelf then
        table.insert(objs, self)
    end

    for i = 1, #objs do
        if hasScriptingTags(objs[i]) then
            objs[i].call("setVisible", {visible = visible})
        end
    end
end

function setVisible(params)
    _visible = params.visible
    data.hidden = not _visible or nil
    updateSave()

    local c = self.getColorTint()
    if not _visible then
        self.setInvisibleTo(utils.hideFromPlayersArray())
        self.setColorTint({r=c.r, g=c.g, b=c.b, a=0.3})
        setHiddenCondition()
    else
        self.setInvisibleTo({})
        self.setColorTint({r=c.r, g=c.g, b=c.b, a=1})
        clearHiddenCondition()
    end
    Global.call("updateFlyingVisibility", {guid = self.getGUID(), visible = _visible})
end

function is_visible()
    return _visible
end
end)
__bundle_register("src.core.events", function(require, _LOADED, __bundle_register, __bundle_modules)
--- @class MonsterData
--- @field name string
--- @field hp string
--- @field ac string
--- @field mov string
--- @field size string
--- @field side string
--- @field image string (optional)

local Events = {}

-- Dictionary for possible events
Events.EVENT_NAMES = {
    parse_monster_data = "parse_monster_data",
    create_json_note = "create_json_note",

    -- in development
    player_hp_update = "player_hp_update",
    monster_hp_update = "monster_hp_update",
    monster_stress_update = "monster_stress_update",
    ruin_update = "ruin_update",
    on_roll = "on_roll",
    create_monster = "create_monster"
}



--- Subscribes to an event.
--- @param eventName string The name of the event.
--- @param func string The callback function name.
--- @overload fun(eventName: "parse_monster_data", func: fun(data: MonsterData))
--- @overload fun(eventName: "create_json_note", func: fun(data: MonsterData))
function Events.subscribe(eventName, func)
    Global.call("event_subscribe", {eventName = eventName, guid = self.getGUID(), functionName = func})
end

--- Broadcasts an event.
--- @param eventName string The name of the event.
--- @param ... any The event data.
--- @overload fun(eventName: "parse_monster_data", data: MonsterData)
--- @overload fun(eventName: "create_json_note", data: MonsterData)
function Events.broadcast(eventName, ...)
    Global.call("event_broadcast", {eventName = eventName, args = {...}})
end

return Events
end)
__bundle_register("src.core.promise", function(require, _LOADED, __bundle_register, __bundle_modules)
Promise = {}

function Promise.WaitUntilResting(obj, callback_function)
    if obj == nil then return end
    Wait.condition(
        callback_function or function() end,
        function() -- Condition function
            return obj.isDestroyed() or obj.resting
        end
    )
end

function Promise.WaitFrames(frames, callback_function)
    Wait.frames(
        callback_function or function() end,
        frames or 1
    )
end

function Promise.WaitTime(time, callback_function)
    Wait.time(
        callback_function or function() end,
        time or 1
    )
end

return Promise
end)
__bundle_register("src.core.utils", function(require, _LOADED, __bundle_register, __bundle_modules)

Utils = {}

require("src.data.config")


function _debug(msg, source)
    if not source then source = "DEBUG" end

    if #Utils.getSeatedPlayers() == 1 then
        print("[BBBBBB](" .. os.date("%H:%M:%S") .. ") [B9EA4F](" .. source .. ")[ffffff] " .. msg)
    end
end

-- Updates the save state of the object with the provided data table
function Utils.updateSave(self, data)
    local saved_data = JSON.encode(data)
    self.script_state = saved_data
end


function Utils.updateGlobalSave(data)
    for k, v in pairs(data) do
        print(k)
        print(v)
        if CONFIG.SAVED_DATA[k] then
            CONFIG.SAVED_DATA[k] = CONFIG.SAVED_DATA[k] .. ";" .. v
        else
            CONFIG.SAVED_DATA[k] = v
        end
    end
    log("Global save updated: " .. JSON.encode(CONFIG.SAVED_DATA))
end

-- Returns the color associated with a player name (case insensitive). Must be defined in CONFIG.playersColors
function Utils.getColorByPlayer(player)
    player = string.lower(player)
    for k, v in pairs(CONFIG.playersColors) do
        if k == player then
            return v
        end
    end
    return nil
end

-- Returns the player name associated with a color. Must be defined in CONFIG.playersColors
function Utils.getPlayerByColor(color)
    for k, v in pairs(CONFIG.playersColors) do
        if v == color then
            return k
        end
    end
    return nil
end

function Utils.hideFromPlayersArray()
    return {
        "White",
        "Brown",
        "Red",
        "Orange",
        "Yellow",
        "Green",
        "Teal",
        "Blue",
        "Purple",
        "Pink",
        "Grey"
    }
end

function Utils.allPlayersArray()
    return {
        "White",
        "Brown",
        "Red",
        "Orange",
        "Yellow",
        "Green",
        "Teal",
        "Blue",
        "Purple",
        "Pink",
        "Grey",
        "Black"
    }
end

function Utils.hideFromAllButPlayer(player)
    local allPlayersArray = Utils.allPlayersArray()
    for i = 1, #allPlayersArray do
        if allPlayersArray[i] == player then
            table.remove(allPlayersArray, i)
        end
    end
    return allPlayersArray
end

-- Pretty prints a table to the console for debugging purposes
function Utils.printTable(t)
    local printTable_cache = {}

    local function sub_printTable(t, indent)
        if (printTable_cache[tostring(t)]) then
            print(indent .. "*" .. tostring(t))
        else
            printTable_cache[tostring(t)] = true
            if (type(t) == "table") then
                for pos, val in pairs(t) do
                    if (type(val) == "table") then
                        print(indent .. "[" .. pos .. "] => " .. tostring(t) .. " {")
                        sub_printTable(val, indent .. string.rep(" ", string.len(pos) + 8))
                        print(indent .. string.rep(" ", string.len(pos) + 6) .. "}")
                    elseif (type(val) == "string") then
                        print(indent .. "[" .. pos .. '] => "' .. val .. '"')
                    else
                        print(indent .. "[" .. pos .. "] => " .. tostring(val))
                    end
                end
            else
                print(indent .. tostring(t))
            end
        end
    end

    if (type(t) == "table") then
        print(tostring(t) .. " {")
        sub_printTable(t, "  ")
        print("}")
    else
        sub_printTable(t, "  ")
    end
end

-- Prints an error message to either the Black player (if seated) or to all players
-- Sends msg to one player; without a usable color, to the first seated player, else to everyone.
local function notify(msg, color, rgb)
    if type(color) ~= "string" then color = Utils.getSeatedPlayers()[1] end
    if color and Player[color] then
        Player[color].broadcast(msg, rgb)
    else
        broadcastToAll(msg, rgb)
    end
end

function Utils.error(msg, color_to_broadcast) notify("✘ " .. msg, color_to_broadcast, CONFIG.palette.red.rgb) end
function Utils.success(msg, color_to_broadcast) notify("✔ " .. msg, color_to_broadcast, CONFIG.palette.green.rgb) end
function Utils.warning(msg, color_to_broadcast) notify("" .. msg, color_to_broadcast, CONFIG.palette.yellow.rgb) end
function Utils.info(msg, color_to_broadcast) notify("🛈 " .. msg, color_to_broadcast, CONFIG.palette.aqua.rgb) end

function Utils.pingObject(player_color, object_guid)
    local obj = getObjectFromGUID(object_guid)
    if not obj or obj.isDestroyed() then
        return
    end

    local obj_pos = obj.getPosition()
    -- Pinging for an empty seat raises a null-reference error in TTS.
    if Player[player_color] and Player[player_color].seated then
        Player[player_color].pingTable(obj_pos)
    end
    Utils.HighlightObject(obj, player_color,5)
end

function Utils.hasTagsFromList(obj, tagList)
    if not obj or obj.isDestroyed() then return false end
    local returner = false

    for _, tag in ipairs(tagList) do
        if obj.hasTag(tag) then
            returner = true
            break
        end
    end
    return returner
end

function Utils.findBlackName(name)
    if name == nil then return nil end

    -- Find text within parentheses
    local black_name = name:match("%((.-)%)")
    return black_name
end

-- Checks if a player color is currently seated at the table
function Utils.isColorSeated(color)
    return Player[color].seated
end

-- Converts a hex color string (e.g. "#RRGGBB" or "#RRGGBBAA") to a TTS color object
function Utils.hexToRgb(hex)
    hex = hex:gsub("#", "")
    if #hex < 8 then
        hex = hex .. "ff"
    end
    return color(
        tonumber("0x" .. hex:sub(1, 2), 16) / 255,
        tonumber("0x" .. hex:sub(3, 4), 16) / 255,
        tonumber("0x" .. hex:sub(5, 6), 16) / 255,
        tonumber("0x" .. hex:sub(7, 8), 16) / 255
    )
end

-- A safe way to check if a player is the host
function Utils.isHost(color)
    local player = getPlayerByColor(color)
    return player and player.host
end


-- Checks if an object with a given GUID still exists in the world
function objExists(guid)
    return getObjectFromGUID(guid) ~= nil
end

function Utils.UI_findElementById(uiTable, id)
    for i, element in ipairs(uiTable) do
        if element.attributes and element.attributes.id == id then
            return element
        end
        if element.children and #element.children > 0 then
            local found = Utils.UI_findElementById(element.children, id)
            if found then
                return found
            end
        end
    end
    return nil
end

-- Finds the first object with a specific tag
-- Returns nil if no object is found
function Utils.getObjectByTag(tag)
    local allObjects = getAllObjects()
    for _, obj in ipairs(allObjects) do
        if obj.hasTag(tag) then
            return obj
        end
    end
    return nil
end

function Utils.getIndexObjectWithinByTag(container, tag)
    local allObjects = container.getObjects()
    for index, obj in ipairs(allObjects) do
        if Utils.searchInArray(obj.tags, tag) then
            return obj.index
        end
    end
    return nil
end

function Utils.searchInArray(array, needle)
    for i = 1, #array do
        if array[i] == needle then
            return i
        end
    end
    return nil
end

-- Finds ALL objects with a specific tag
function Utils.getObjectsByTag(tag)
    local foundObjects = {}
    local allObjects = getAllObjects()
    for _, obj in ipairs(allObjects) do
        if obj.hasTag(tag) then
            table.insert(foundObjects, obj)
        end
    end
    return foundObjects
end

-- Safely retrieves and decodes a JSON string from an object's GM notes/memo
function Utils.getData(object)
    local dataString = object.getGMNotes()
    if dataString and dataString ~= "" then
        local data = JSON.decode(dataString)
        return data
    end
    return {} -- Return an empty table on failure
end

-- Encodes a Lua table to JSON and saves it to an object's GM notes/memo
function Utils.setData(object, dataTable)
    local jsonString = JSON.encode(dataTable)
    object.setGMNotes(jsonString)
end

function Utils.roundVector(vector)
    log(vector)
    for _, v in pairs(vector) do
        vector[_] = math.floor(v)
        log(v, "v")
        log(vector[_], "_")
    end
    return vector
end

-- Encodes a Lua table to JSON to save it in the GM notes, appending it
function Utils.appendData(object, dataTable, dataSubKey)
    local data = Utils.getData(object)

    local target = nil
    if dataSubKey then
        if not data[dataSubKey] then
            data[dataSubKey] = {}
        end
        target = data[dataSubKey]
    else
        target = data
    end

    for k, v in pairs(dataTable) do
        target[k] = v
    end
    Utils.setData(object, data)
end

-- Load XML from self
function Utils.setXML(source_xml_obj, destination_obj)
    
    if not source_xml_obj then source_xml_obj = self end
    if not destination_obj then destination_obj = self end

    local script = source_xml_obj.getLuaScript()
    local xml = script:sub(script:find("StartXML")+8, script:find("StopXML")-1)
    xml = xml:gsub("&", "&amp;")
    destination_obj.UI.setXml(xml)
end

function Utils.HighlightObject(obj, color, duration)
    if not obj or obj.isDestroyed() then return end
    if not color then color = {1,1,0} end
    if not duration then duration = 1 end

    obj.highlightOn(color, duration)
end

-- String split
function Utils.split(inputstr, sep)
    if sep == nil then
        sep = "%s"
    end
    local t={}
    for str in string.gmatch(inputstr, "([^"..sep.."]+)") do
        table.insert(t, str)
    end
    return t
end

function Utils.capitalize(s)
    local result = s:gsub("(%a)(%w*)", function(first, rest)
        return first:upper() .. rest:lower()
    end)
    return result
end

-- Get Seated Players
function Utils.getSeatedPlayers()
    local seated = {}
    for _, color in pairs(CONFIG.colors) do
        if Player[color].seated then
            table.insert(seated, color)
        end
    end
    return seated
end

function Utils.getOnlineCode(link, callback)
    if not Utils.validDomain(link) then
        Utils.error("Invalid domain for link: "..link, "Black")
        callback(nil)
        return
    end
    
    -- Ensure it's a raw link
    if not link:find("https://pastebin.com/raw/") then
        local rawPattern = "^.+/raw/.+$"
        if not link:find(rawPattern) then
            local pageNamePattern = "^.+/(.+)$"
            local _, _, pageName = link:find(pageNamePattern)
            link = "https://pastebin.com/raw/" .. pageName
        end
    end
    
    WebRequest.get(
        link,
        function(request)
            if request.is_error then
                Utils.error(request.error, player_clicker_color, "Black")
                callback(nil)
            else
                local script = request.text
                if script == '{"message":"Document not found."}' then
                    Utils.error("Code not found at the provided link.", "Black")
                    callback(nil)
                else
                    Utils.success("Code successfully retrieved from online source.", "Black")
                    callback(script)
                end
            end
        end
    )
end

function Utils.validDomain(link)
    local domains = { "https://pastebin.com/raw/", "https://pastebin.com/" }


    for i = 1, #domains do
        if link:find(domains[i], 1, true) then
            return true
        end
    end

    return false
end

-- Take something from a bag and use it
function Utils.useFromBag(bag, obj_function, bag_callback_function, object_tag, spawn_table_name, random_offset)
    local targeted_spawn = require("src.modules.target_reticle_context_menu")

    if not bag then return end

    if bag.type == "Infinite" or bag.hasTag(OBJECT_TAGS.infinite_container) then
        local position = Vector(targeted_spawn.getSpawnData("pos", spawn_table_name))

        if random_offset then
            -- Check if we passed a specific Vector/Table (Calculated spacing)
            if type(random_offset) == "table" or type(random_offset) == "userdata" then
                -- Add our specific calculated offset to the target position
                position = position + Vector(random_offset)
            else
                -- Fallback to the old random logic if we just passed 'true'
                -- print(random_offset) -- Optional: comment out debug print
                local offset = math.random(-5, 5)
                position = position + Vector(offset, 0, offset)
            end
        end


        local rotation = Vector(targeted_spawn.getSpawnData("rot", spawn_table_name))
        local obj = bag.takeObject({
            position = position,
            rotation = rotation,
            index = object_tag and Utils.getIndexObjectWithinByTag(bag, object_tag) or nil,
            callback_function = obj_function
        })
        if bag_callback_function then bag_callback_function() end

        return obj
    end

    return nil
end

function Utils.swapObjectInBagByTag(bag, tag_to_replace, new_object, callback_after_clone)
    local object_index = Utils.getIndexObjectWithinByTag(bag, tag_to_replace)
    if object_index then
        bag.removeTag(OBJECT_TAGS.infinite_container)
        local old = bag.takeObject({index = object_index})
        old.destroy()
        local clone = new_object.clone({
            position = bag.getPosition() + Vector(0,3,0),
            sound = false
        })
        if callback_after_clone then
            callback_after_clone(clone)
        end
        bag.putObject(clone)
        bag.addTag(OBJECT_TAGS.infinite_container)
    else
        return false
    end
end

function Utils.replaceObjectInBagByTag(bag, tag_to_replace, callback_after_taking)
    local object_index = Utils.getIndexObjectWithinByTag(bag, tag_to_replace)
    if object_index then
        bag.removeTag(OBJECT_TAGS.infinite_container)

        local obj = bag.takeObject({index = object_index})
        if callback_after_taking then
            callback_after_taking(obj)
        end

        Wait.frames(function()        
            bag.putObject(obj)
            bag.addTag(OBJECT_TAGS.infinite_container)
        end, 50)
        
    else
        return false
    end
end

return Utils
end)
__bundle_register("src.modules.target_reticle_context_menu", function(require, _LOADED, __bundle_register, __bundle_modules)
local utils = require("src.core.utils")

TargetedSpawn = {}

local markerURL = "https://steamusercontent-a.akamaihd.net/ugc/9635652932658209683/73A8026732547DFEC06D5B59074CF1B6FFE0454F/"
local PARAMS = {    
    customObjectParams = {
        image = markerURL,
        type = 2,
        thickness = 0.2,
        merge_distance = 5,
        stackable = false,
    }
}

TargetedSpawn.caller = self
TargetedSpawn.targetMarker = nil

function TargetedSpawn.create(contextText, varName, tagToPull)
    if not varName then varName = "spawnData" end

    -- TargetedSpawn.varName = varName
    TargetedSpawn.targetMarker = nil
    TargetedSpawn.caller = self

    self.addTag(OBJECT_TAGS.targeted_reticle)

    if not contextText then contextText = "Spawning Reticle" end
    TargetedSpawn.caller.addContextMenuItem(contextText, function(player_color) contextMenuFunction(player_color, tagToPull, varName) end)
end

function TargetedSpawn.getSpawnData(t, spawn_table)
    local target = spawn_table and spawn_table or "spawnData"

    local spawnData = utils.getData(TargetedSpawn.caller)[target]

    if t == "pos" then
        if spawnData then
            return spawnData.position
        else
            return TargetedSpawn.caller.getBounds().center + Vector(0,3,0)
        end
    elseif t == "rot" then
        if spawnData then
            return spawnData.rotation
        else 
            return Vector(0,0,0)
        end
    end
end

function contextMenuFunction(player_color, tagToPull, varName)
    local targetMarker = TargetedSpawn.targetMarker
    local caller = TargetedSpawn.caller

    -- Clicking again while a reticle is out cancels it.
    if targetMarker ~= nil and not targetMarker.isDestroyed() then
        destroyObject(targetMarker)
        TargetedSpawn.targetMarker = nil
        utils.error("Cancelled", player_color)
        return
    end

    targetMarker = spawnObject({
        type = "Custom_Token",
        position = caller.getBounds().center + Vector(0,3,0),
        scale = Vector(0.4,0.4,0.4),
        callback_function = function(spawned) 
            spawned.setLock(true)
            Player[player_color].clearSelectedObjects()
        end
    })
    TargetedSpawn.targetMarker = targetMarker
    targetMarker.setName("▶ Place me where you want the object to land. Right click for me to save. Rotation and positions are saved")
    targetMarker.setCustomObject(PARAMS.customObjectParams)

    targetMarker.addContextMenuItem("Test" , function(player_color)
        local indexToPull = nil
        if tagToPull then
            indexToPull = utils.getIndexObjectWithinByTag(caller, tagToPull)
        end

        caller.takeObject({
            position = targetMarker.getBounds().center + Vector(0, 3, 0),
            rotation = targetMarker.getRotation(),
            index = indexToPull or nil
        })
        Player[player_color].clearSelectedObjects()
    end)

    targetMarker.addContextMenuItem("Save", function(player_color)
        local pos = targetMarker.getBounds().center + Vector(0, 3, 0)
        local rot = targetMarker.getRotation()
        utils.appendData(caller,
            {
                [varName] = {
                    position = utils.roundVector(pos),
                    rotation = utils.roundVector(rot)
                }
            }
        )
        destroyObject(targetMarker)
        TargetedSpawn.targetMarker = nil
        utils.success("Spawn data saved in the GM Notes", player_color)
    end)
end

return TargetedSpawn
end)
__bundle_register("src.data.config", function(require, _LOADED, __bundle_register, __bundle_modules)

CONFIG = {
    color = {
        ally = "#66ba6b",
        neutral = "#d5d165",
        player = "#7e7dbb",
        enemy = "#BD5365",
        lair = "#D2D186",
        epic = "#B38CFF"
    },
    players = {
        "Zora",
        "Thommas",
        "Edwin",
        "Gilkan",
        "Marcus",
        "Kottur"
    },
    playersColors = {
        zora = "Red",
        thommas = "Teal",
        edwin = "Blue",
        gilkan = "Green",
        marcus = "White",
        kottur = "Purple"
    },
    colors = {
        "Green", 
        "Purple", 
        "Red", 
        "Blue", 
        "Yellow", 
        "Brown", 
        "White", 
        "Teal", 
        "Orange", 
        "Pink",
        "Black"
    },
    offsets = {
        nr = "-35 255",
        toggle = "0 255"
    },
    insetText = {
        nr = "-35 0",
        toggle = "0 0"
    },
    xt = 5,
    xc = 1,
    timeToken = {
        tToken = "2f363b",
        turnPos = {
            x = 101.87,
            y = 4.00,
            z = -33.55
        },
        turnOffset = 0.77,
        rToken = "0e4e22",
        roundPos = {
            x = 101.65,
            y = 4.00,
            z = -28.57
        },
        roundOffset = 0.38
    },
    static = {
        "Lair",
        "Epic Die"
    },
    textColor = "#f0f0f0ff",
    palette = {
        navy = {
            hex = "#001f3f",
            rgb = { r = 0, g = 0.1216, b = 0.2471 }
        },
        blue = {
            hex = "#0074D9",
            rgb = { r = 0, g = 0.4549, b = 0.851 }
        },
        aqua = {
            hex = "#7FDBFF",
            rgb = { r = 0.498, g = 0.8588, b = 1.0 }
        },
        teal = {
            hex = "#39CCCC",
            rgb = { r = 0.2235, g = 0.8, b = 0.8 }
        },
        purple = {
            hex = "#B10DC9",
            rgb = { r = 0.6941, g = 0.051, b = 0.7882 }
        },
        fuchsia = {
            hex = "#F012BE",
            rgb = { r = 0.9412, g = 0.0706, b = 0.7451 }
        },
        maroon = {
            hex = "#85144b",
            rgb = { r = 0.5216, g = 0.0784, b = 0.2941 }
        },
        red = {
            hex = "#FF4136",
            rgb = { r = 1.0, g = 0.2549, b = 0.2118 }
        },
        orange = {
            hex = "#FF851B",
            rgb = { r = 1.0, g = 0.5216, b = 0.1059 }
        },
        yellow = {
            hex = "#FFDC00",
            rgb = { r = 1.0, g = 0.8627, b = 0 }
        },
        olive = {
            hex = "#3D9970",
            rgb = { r = 0.2392, g = 0.6, b = 0.4392 }
        },
        green = {
            hex = "#2ECC40",
            rgb = { r = 0.1804, g = 0.8, b = 0.251 }
        },
        lime = {
            hex = "#01FF70",
            rgb = { r = 0.0039, g = 1.0, b = 0.4392 }
        },
        black = {
            hex = "#111111",
            rgb = { r = 0.0667, g = 0.0667, b = 0.0667 }
        },
        gray = {
            hex = "#AAAAAA",
            rgb = { r = 0.6667, g = 0.6667, b = 0.6667 }
        },
        silver = {
            hex = "#DDDDDD",
            rgb = { r = 0.8667, g = 0.8667, b = 0.8667 }
        },
        white = {
            hex = "#FFFFFF",
            rgb = { r = 1.0, g = 1.0, b = 1.0 }
        }
    }
}

-- Board mirror version, shared by Global (src/core/board_mirror.lua) and the
-- mirror pin (src/modules/mirror_pin.lua) so a stale script on either side is
-- easy to spot. Bump it with every board mirror change.
BOARD_MIRROR_VERSION = 27

OBJECT_TAGS = {
    npc_commander = "npc_commander",
    clever_notecard = "clever_notecard",
    targeted_reticle = "targeted_reticle",
    json_note_container = "json_note_container",
    monster_token = "monster_token",
    boss_token = "boss_token",
    infinite_container = "infinite_container",
    movement_measurement = "movement_measurement",
    flying = "flying",
    player = "player_token",
    board_mirror_master = "board_mirror_master",
    board_mirror_slave = "board_mirror_slave",
    board_mirror_ghost = "board_mirror_ghost"
}

SAVED_DATA = {
    PLAYER = {
        ["Black"] = {
            autoSnap = false
        },
    }
}
end)
__bundle_register("src.data.asset_urls", function(require, _LOADED, __bundle_register, __bundle_modules)
ASSET_URLS = {
    monster_model_url = "https://steamusercontent-a.akamaihd.net/ugc/940582727530924131/8296EABA1FAA8BDEBAA853B8FD63AFFC94969F5D/",
    boss_token_url = "https://steamusercontent-a.akamaihd.net/ugc/15386339533060476558/91B6859B49AF1ABA1C63BEACB43CE23B40DB7F35/"
}
end)
return __bundle_require("__root")