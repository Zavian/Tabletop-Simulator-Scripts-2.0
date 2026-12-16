-- Cast Book
--
-- Object script for the cast book: a bag (Custom_Model_Bag) with two meshes,
-- closed and open (assets/cast-book). It is always a container, so a card or
-- token dropped on it goes in whether it is open or closed, and opening or
-- closing (a mesh swap and a reload) keeps what is inside.
--
-- Open, the spread shows one entry per page turn: the portrait on the left
-- page; on the right the name, the start of the matching garden note, the
-- table notes written on the piece, and a button that opens the garden on that
-- note. Anyone can turn pages.
--
-- The GM gets a "Cast" tab above the garden's: every entry in the book and
-- every character in the garden, searchable and filterable by whether the
-- garden has them. Clicking one summons it onto the stage (the object tagged
-- "npc_stage"): book entries come out of the book, garden-only characters get
-- a new card made from their picture.

local UiBlock = require("src.core.ui_block")

-- assets/cast-book: make_book.py builds these
local MESH_CLOSED = "https://steamusercontent-a.akamaihd.net/ugc/16159987172366592661/BE550B17DE23E6966AFAD7708F12CB3A26003802/"
local MESH_OPEN = "https://steamusercontent-a.akamaihd.net/ugc/15484563248379384155/A68BFF307C02CD2D700EFD1BDD39B0CF66E4DA2E/"
local ATLAS = "https://steamusercontent-a.akamaihd.net/ugc/15353444611618950966/1E769CE427A980F3BF0B9CDC8CDE4FF9536C9DB8/"
local TITLE = "The Astravian Annals"
local GARDEN = "https://dnd.zaes.dev/garden.json"
local GARDEN_SITE = "https://dnd.zaes.dev"
local SEP = "\n[i]Notes[/i]\n"
local UI_VERSION = "4"
local TAB_ICON = "https://steamusercontent-a.akamaihd.net/ugc/15761898621428210723/7946F964AB64200AA73DB514AFA2E43B33EBBB9B/"
local GM = "Black"
local ROWS = 40         -- rows in the GM list
local EXCERPT = 520     -- characters of the garden note shown on the page
local NOTES_SHOWN = 9   -- table-note lines that fit on the page

-- garden.lua's theme, for the GM tab
local INK, MUTED, GOLD, BG = "#e8e6d9", "#a59f8c", "#d9b45b", "#14161bf2"
-- ink on paper, for the pages
local PAGE_INK, PAGE_MUTED = "#3a2a18", "#7a6142"
-- every seat but the GM's, for what the GM sees as an editable field instead
local PLAYERS = "White|Brown|Red|Orange|Yellow|Green|Teal|Blue|Purple|Pink|Grey"

-- page 0 = the newest entry; order = the pages' GUIDs, oldest first
local state = { open = false, page = 0, order = {} }
local editing = {} -- guid -> true while an edit has it out of the book
local garden = {}       -- lowercased title -> { title, excerpt, image, character }
local gardenList = {}   -- garden characters, in garden order
local query, filter = "", "all"
local rows = {}         -- row index -> entry shown in that GM row

------------------------------------------------------------------------------
-- Entries
------------------------------------------------------------------------------

local function imageOfData(d)
    if d.CustomImage and d.CustomImage.ImageURL then return d.CustomImage.ImageURL end
    for _, deck in pairs(d.CustomDeck or {}) do return deck.FaceURL end
    return ""
end

local function gardenOf(name)
    name = (name or ""):lower()
    return garden[name] or garden[name:match("^([^,]+)") or ""]
end

-- The GM can point an entry at a garden page under another name ("Barl
-- Greymark" is "Lord Greymark"): a `garden: <title>` line in the piece's GM
-- Notes, which only the GM sees and which travels with the piece.
local LINK = "^%s*[Gg]arden:%s*(.-)%s*$"

local function linkOf(gmNotes)
    for line in ((gmNotes or "") .. "\n"):gmatch("([^\n]*)\n") do
        local title = line:match(LINK)
        if title and title ~= "" then return title end
    end
end

local function gardenOfEntry(e)
    return (e.link and garden[e.link:lower()]) or gardenOf(e.name)
end

-- What is in the book, oldest first.
-- The pages follow the book's own order, not the bag's: an edit takes a piece
-- out and puts it back, which moves it to the bag's end, but its page stays.
-- Pieces the order has not seen yet are new, and go after the rest.
local function entries()
    local inBag, bagOrder = {}, {}
    for _, d in ipairs(self.getData().ContainedObjects or {}) do
        inBag[d.GUID] = {
            guid = d.GUID, name = d.Nickname ~= "" and d.Nickname or "Unnamed",
            description = d.Description or "", image = imageOfData(d), link = linkOf(d.GMNotes),
        }
        bagOrder[#bagOrder + 1] = d.GUID
    end
    local out, order = {}, {}
    for _, guid in ipairs(state.order) do
        if inBag[guid] then
            out[#out + 1], order[#order + 1] = inBag[guid], guid
            inBag[guid] = nil
        elseif editing[guid] then
            order[#order + 1] = guid -- out for an edit: keeps its place
        end
    end
    for _, guid in ipairs(bagOrder) do
        if inBag[guid] then out[#out + 1], order[#order + 1] = inBag[guid], guid end
    end
    state.order = order
    return out
end

local function notesOf(description)
    local at = description:find(SEP, 1, true)
    return at and description:sub(at + #SEP) or ""
end

-- Description BBCode ([rrggbb]..[-], [i], [b]) becomes UI rich text.
-- Asides on the page: muted rather than italic (TTS's UI font has no italic
-- face, so italics come out as slanted, smeared regular letters).
local function muted(s)
    return "<color=" .. PAGE_MUTED .. ">" .. s .. "</color>"
end

local function toRich(s)
    return (s:gsub("%[(%x%x%x%x%x%x)%]", function(hex)
        -- seat colours are made for dark UI; on the paper, light ones (White, Yellow) get darkened
        local r, g, b = tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
        local k = math.min(1, 110 / math.max(1, 0.3 * r + 0.59 * g + 0.11 * b))
        return string.format("<color=#%02x%02x%02x>", math.floor(r * k), math.floor(g * k), math.floor(b * k))
    end):gsub("%[%-%]", "</color>"):gsub("%[/?[ib]%]", ""))
end

------------------------------------------------------------------------------
-- Garden data
------------------------------------------------------------------------------

-- Markdown to short plain text, one line per source line: callout markers,
-- images, headings and tables dropped (a callout's own lines are kept, since
-- many character notes are nothing but an infobox), links reduced to their text.
local function excerptOf(raw)
    local kept = {}
    for line in (raw or ""):gmatch("[^\n]+") do
        local t = line:gsub("^[%s>]+", "")
        if t ~= "" and not t:find("^%[!") and not t:find("^#") and not t:find("^|") and not t:find("^!%[") and not t:find("^%-%-%-") then
            kept[#kept + 1] = t
        end
    end
    local s = table.concat(kept, "\n")
    s = s:gsub("%[%[([^%]|]+)|([^%]]+)%]%]", "%2"):gsub("%[%[([^%]]+)%]%]", "%1")
    s = s:gsub("%[([^%]]+)%]%([^)]+%)", "%1"):gsub("\\", "")
    s = s:gsub("%*%*", ""):gsub("__", ""):gsub("~~", ""):gsub("%*", ""):gsub("<[^>]+>", "")
    if #s > EXCERPT then s = s:sub(1, EXCERPT):gsub("%s+%S*$", "") .. "…" end
    return s
end

local function firstImage(raw)
    local path = (raw or ""):match("%]%((/img/[^)%s]+)%)")
    return path and (GARDEN_SITE .. path) or ""
end

local refreshPages, refreshList -- defined below

local function loadGarden()
    WebRequest.get(GARDEN, function(r)
        if r.is_error or (r.response_code or 0) ~= 200 then return end
        local ok, notes = pcall(JSON.decode, r.text)
        if not ok or type(notes) ~= "table" then return end
        garden, gardenList = {}, {}
        for _, n in ipairs(notes) do
            local g = {
                title = n.title, excerpt = excerptOf(n.raw), image = firstImage(n.raw),
                character = (n.url or ""):find("character", 1, true) ~= nil,
            }
            garden[(n.title or ""):lower()] = g
            if g.character then gardenList[#gardenList + 1] = g end
        end
        refreshPages()
        refreshList()
    end)
end

------------------------------------------------------------------------------
-- Open, close, pages
------------------------------------------------------------------------------

local function setOpen(open)
    state.open = open
    self.script_state = JSON.encode(state)
    local mesh = open and MESH_OPEN or MESH_CLOSED
    self.setCustomObject({ mesh = mesh, collider = mesh, diffuse = ATLAS })
    self.reload()
end

function bookOpen() setOpen(true) end
function bookClose() setOpen(false) end

local function current()
    local list = entries()
    if #list == 0 then return nil, 0, 0 end
    local i = state.page == 0 and #list or math.max(1, math.min(state.page, #list))
    return list[i], i, #list
end

function refreshPages()
    if not state.open then return end
    local e, i, n = current()
    local ui = self.UI
    if not e then
        ui.setAttribute("bk_img", "active", "false")
        ui.setAttribute("bk_name", "text", "An empty book")
        ui.setAttribute("bk_name", "visibility", "")
        ui.setAttribute("bk_name_in", "active", "false")
        ui.setAttribute("bk_page", "text", "")
        ui.setAttribute("bk_garden", "text", "Drop a card or token on the book to keep it here.")
        ui.setAttribute("bk_notes", "text", "")
        ui.setAttribute("bk_link", "active", "false")
        ui.setAttribute("bk_add", "active", "false")
        ui.setAttribute("bk_add_hint", "active", "false")
        ui.setAttribute("bk_glink", "active", "false")
        ui.setAttribute("bk_glink_hint", "active", "false")
        return
    end
    ui.setAttribute("bk_glink", "active", "true")
    ui.setAttribute("bk_glink_hint", "active", "true")
    ui.setAttribute("bk_glink_hint", "text", e.link and ("Linked to " .. e.link) or "Link to a garden page")
    ui.setAttribute("bk_add", "active", "true")
    ui.setAttribute("bk_add_hint", "active", "true")
    local g = gardenOfEntry(e)
    local notes = notesOf(e.description)
    ui.setAttribute("bk_img", "image", e.image ~= "" and e.image or (g and g.image or ""))
    ui.setAttribute("bk_img", "active", "true")
    ui.setAttribute("bk_name", "text", e.name)
    ui.setAttribute("bk_name", "visibility", PLAYERS)
    ui.setAttribute("bk_name_in", "text", e.name)
    ui.setAttribute("bk_name_in", "active", "true")
    ui.setAttribute("bk_page", "text", "Page " .. i .. " of " .. n)
    -- the garden's summary under the name, or nothing: no labels on the page
    ui.setAttribute("bk_garden", "text", g and g.excerpt or "")
    -- the newest notes, when there are more than the page holds
    local all = {}
    for line in notes:gmatch("[^\n]+") do all[#all + 1] = line end
    local shown = table.concat(all, "\n", math.max(1, #all - NOTES_SHOWN + 1))
    ui.setAttribute("bk_notes", "text", shown ~= "" and toRich(shown) or muted("No table notes."))
    ui.setAttribute("bk_link", "active", g and "true" or "false")
end

function bookPrev()
    local _, i = current()
    if i > 1 then state.page = i - 1 end
    refreshPages()
end

function bookNext()
    local _, i, n = current()
    state.page = (i < n) and (i + 1) or 0
    refreshPages()
end

function bookGarden(player)
    local e = current()
    local g = e and gardenOfEntry(e)
    if not g then return end
    local ok, opened = pcall(function() return Global.call("gardenOpenTitle", { color = player.color, title = g.title }) end)
    if not (ok and opened) then
        broadcastToColor("The garden isn't available on this table right now.", player.color, { 0.9, 0.7, 0.4 })
    end
end

-- Edits a piece in the book: a contained object can't be changed in place, so
-- it comes out above the book for a frame and goes back in (it then sits
-- last, the newest page, which is the one shown next).
local function editEntry(guid, edit)
    editing[guid] = true
    self.takeObject({
        guid = guid, position = self.getPosition() + Vector(0, 6, 0), smooth = false,
        callback_function = function(o)
            edit(o)
            self.putObject(o)
        end,
    })
end

function bookNoteTyping(_, value)
    self.UI.setAttribute("bk_add_hint", "active", (value or "") == "" and "true" or "false")
end

-- GM only: renames the piece on this page; the page then matches the garden by
-- the new name (unless it is linked).
function bookRename(player, value)
    local e = current()
    if player.color ~= GM or not e then return end
    local name = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or name == e.name then
        self.UI.setAttribute("bk_name_in", "text", e.name)
        return
    end
    editEntry(e.guid, function(o) o.setName(name) end)
end

-- Adds a line to the open entry's notes: the card's own description, so the
-- note travels with it to the stage and back.
function bookAddNote(player, value)
    local text = (value or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]+", " ")
    self.UI.setAttribute("bk_add", "text", "")
    self.UI.setAttribute("bk_add_hint", "active", "true")
    local e = current()
    if text == "" or not e then return end
    -- seat color, lightened like the stage panel's; the page darkens it again for the paper
    local hex = Color.fromString(player.color):lerp(Color(1, 1, 1), 0.35):toHex(false)
    local line = "[" .. hex .. "]" .. (player.steam_name or player.color) .. "[-]: " .. text .. "\n"
    editEntry(e.guid, function(o)
        local d = o.getDescription() or ""
        if not d:find(SEP, 1, true) then d = d .. SEP end
        if d:sub(-1) ~= "\n" then d = d .. "\n" end -- each note on its own line
        o.setDescription(d .. line)
    end)
end

-- A garden title for what the GM typed: exact, else the only title that
-- contains it, else the first character whose title contains it.
local function resolveTitle(typed)
    local q = typed:lower()
    if garden[q] then return garden[q].title end
    local hits, character = {}, nil
    for key, g in pairs(garden) do
        if key:find(q, 1, true) then
            hits[#hits + 1] = g.title
            if g.character and not character then character = g.title end
        end
    end
    return #hits == 1 and hits[1] or character
end

function bookLinkTyping(player, value)
    if player.color ~= GM then return end
    self.UI.setAttribute("bk_glink_hint", "active", (value or "") == "" and "true" or "false")
end

-- GM only. Enter on an empty field removes the link (back to matching by name).
function bookLink(player, value)
    if player.color ~= GM then return end
    local typed = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
    self.UI.setAttribute("bk_glink", "text", "")
    self.UI.setAttribute("bk_glink_hint", "active", "true")
    local e = current()
    if not e then return end
    local title = typed ~= "" and resolveTitle(typed) or nil
    if typed ~= "" and not title then
        broadcastToColor("No garden page matches '" .. typed .. "'.", player.color, { 0.9, 0.7, 0.4 })
        return
    end
    editEntry(e.guid, function(o)
        local kept = {}
        for line in ((o.getGMNotes() or "") .. "\n"):gmatch("([^\n]*)\n") do
            if not line:match(LINK) then kept[#kept + 1] = line end
        end
        while kept[#kept] == "" do kept[#kept] = nil end
        if title then kept[#kept + 1] = "garden: " .. title end
        o.setGMNotes(table.concat(kept, "\n"))
    end)
end

-- Unnamed pieces stay out of the book. Whoever dropped one (else the GM) is
-- asked for a name: a name files it, an empty answer leaves it out. Pieces
-- refused together (a group drop, several off the stage) are asked about one
-- after another. TTS runs a dialog's callback on OK only, so Cancel just ends
-- that batch; its leftovers are forgotten when the next batch starts.
local dropper = {}  -- guid -> color of the last player to drop it
local queue = {}    -- { obj, color, batch }
local pending = {}  -- guid -> the batch it is queued in
local batch, collecting = 0, false

function onObjectDrop(color, obj)
    dropper[obj.getGUID()] = color
end

local function askerOf(obj)
    local c = dropper[obj.getGUID()]
    if c and Player[c] and Player[c].seated then return c end
    if Player[GM].seated then return GM end
end

-- A refused piece left lying on the book goes beside it.
local function setAside(obj)
    local p = self.getPosition()
    if obj.isDestroyed() or (obj.getPosition() - p):magnitude() > 8 then return end
    obj.setPositionSmooth(p - self.getTransformRight() * 10 + Vector(0, 2, 0), false, true)
end

local function askNext()
    if #queue == 0 then return end -- MoonSharp errors on table.remove of an empty table
    local item = table.remove(queue, 1)
    if item.batch ~= batch or item.obj.isDestroyed() then return askNext() end
    local obj = item.obj
    Player[item.color].showInputDialog("A name for this piece in the Annals (leave it empty to keep it out)", "",
        function(text)
            if pending[item.guid] == item.batch then pending[item.guid] = nil end
            local name = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if name ~= "" and not obj.isDestroyed() then
                obj.setName(name)
                self.putObject(obj)
            end
            askNext()
        end)
end

local function named(obj)
    return (obj.getName() or ""):match("%S") ~= nil
end

-- Keeps an unnamed piece out and queues the question about it.
local function askFor(obj)
    local guid = obj.getGUID()
    Wait.frames(function() setAside(obj) end, 1)
    local color = askerOf(obj)
    if not color then return end
    if not collecting then
        collecting = true
        batch = batch + 1
        Wait.frames(function()
            collecting = false
            askNext()
        end, 20)
    end
    if pending[guid] == batch then return end -- already in this batch
    pending[guid] = batch
    queue[#queue + 1] = { obj = obj, guid = guid, color = color, batch = batch }
end

-- Dropped on the book. (putObject skips this filter: scripts use bookFile.)
function filterObjectEnter(obj)
    if named(obj) then return true end
    askFor(obj)
    return false
end

-- For other scripts (the stage): files a piece, asking for a name first when
-- it has none. They come through here because putObject skips the filter.
function bookFile(params)
    local obj = getObjectFromGUID(params.guid or "")
    if not obj or obj.isDestroyed() then return end
    if named(obj) then self.putObject(obj) else askFor(obj) end
end

-- Container events fire before the bag's contents reflect the change, so the
-- pages and the GM list are redrawn a couple of frames later.
local function refreshSoon()
    Wait.frames(function() refreshPages(); refreshList() end, 2)
end

function onObjectEnterContainer(container, obj)
    if container ~= self then return end
    if editing[obj.getGUID()] then
        editing[obj.getGUID()] = nil -- back from an edit: same page
    else
        state.page = 0 -- show what just came in
    end
    refreshSoon()
end

function onObjectLeaveContainer(container)
    if container == self then refreshSoon() end
end

-- The spread, drawn on the open mesh's pages (assets/cast-book: page surface at
-- y = 0.85, each page about 8 x 10 inches; UI units are hundredths of an inch).
local function pagesXml()
    local function text(id, x, y, w, h, size, color, extra)
        return '<Text id="' .. id .. '" position="' .. x .. ' ' .. y .. ' -87" rotation="180 180 0" width="' .. w
            .. '" height="' .. h .. '" fontSize="' .. size .. '" color="' .. color .. '" ' .. (extra or "") .. '/>'
    end
    local function button(label, onClick, x, y, w, id)
        return '<Button ' .. (id and ('id="' .. id .. '" ') or "") .. 'position="' .. x .. ' ' .. y .. ' -87" rotation="180 180 0"'
            .. ' width="' .. w .. '" height="56" fontSize="30" textColor="#f4e9d0"'
            .. ' colors="#4a3420e6|#5e442af2|#2e2012ff|#4a342080" onClick="' .. onClick .. '">' .. label .. '</Button>'
    end
    return table.concat({
        '<Image id="bk_img" position="420 -60 -87" rotation="180 180 0" width="640" height="820" preserveAspect="true" active="false"/>',
        button("‹", "bookPrev", 640, 440, 90),
        button("›", "bookNext", 200, 440, 90),
        text("bk_page", 420, 440, 300, 56, 26, PAGE_MUTED, 'alignment="MiddleCenter"'),
        text("bk_name", -420, -440, 700, 90, 52, PAGE_INK, 'alignment="MiddleLeft"'),
        -- GM only: the name as a field; Enter renames the piece
        '<InputField id="bk_name_in" visibility="' .. GM .. '" position="-420 -440 -87" rotation="180 180 0" width="700" height="90" fontSize="52"'
            .. ' placeholder=" " characterLimit="60" lineType="SingleLine" textColor="' .. PAGE_INK .. '"'
            .. ' colors="#3a2a1806|#3a2a1814|#3a2a181c|#3a2a1806" onSubmit="bookRename" active="false"/>',
        text("bk_garden", -420, -200, 700, 300, 26, PAGE_INK, 'alignment="UpperLeft" verticalOverflow="Truncate"'),
        -- GM only: which garden page this entry shows, when its name differs
        '<InputField id="bk_glink" visibility="' .. GM .. '" position="-250 -370 -87" rotation="180 180 0" width="360" height="44" fontSize="22"'
            .. ' placeholder=" " characterLimit="60" textColor="' .. PAGE_INK .. '"'
            .. ' colors="#3a2a1810|#3a2a1820|#3a2a1828|#3a2a1808" onValueChanged="bookLinkTyping" onSubmit="bookLink" active="false"/>',
        text("bk_glink_hint", -255, -370, 340, 44, 20, PAGE_MUTED, 'visibility="' .. GM .. '" alignment="MiddleRight" raycastTarget="false" active="false"'),
        text("bk_notes_h", -420, -25, 700, 40, 24, PAGE_MUTED, 'text="Table notes" alignment="MiddleLeft"'),
        text("bk_notes", -420, 150, 700, 300, 26, PAGE_INK, 'alignment="UpperLeft" verticalOverflow="Truncate"'),
        '<InputField id="bk_add" position="-420 350 -87" rotation="180 180 0" width="700" height="52" fontSize="24"'
            .. ' placeholder=" " characterLimit="200" textColor="' .. PAGE_INK .. '"'
            .. ' colors="#3a2a1810|#3a2a1820|#3a2a1828|#3a2a1808" onValueChanged="bookNoteTyping" onSubmit="bookAddNote" active="false"/>',
        -- the hint replaces `placeholder`, which TTS draws in a slanted fake italic
        text("bk_add_hint", -410, 350, 680, 52, 24, PAGE_MUTED, 'text="Add a note, then press Enter" alignment="MiddleLeft" raycastTarget="false" active="false"'),
        button("Open in garden", "bookGarden", -540, 440, 300, "bk_link"),
        button("Close", "bookClose", -170, 440, 160),
    }, "\n")
end

------------------------------------------------------------------------------
-- GM tab
------------------------------------------------------------------------------

-- Book entries first, then garden characters the book does not hold.
local function catalog()
    local out, inBook = {}, {}
    for _, e in ipairs(entries()) do
        local g = gardenOfEntry(e)
        inBook[e.name:lower()] = true
        if g then inBook[g.title:lower()] = true end
        out[#out + 1] = { name = e.name, guid = e.guid, garden = g ~= nil }
    end
    for _, g in ipairs(gardenList) do
        if not inBook[g.title:lower()] then out[#out + 1] = { name = g.title, garden = true, fromGarden = g } end
    end
    return out
end

function refreshList()
    local q, n = query:lower(), 0
    rows = {}
    for _, c in ipairs(catalog()) do
        local pass = (filter == "all") or (filter == "in" and c.garden) or (filter == "out" and not c.garden)
        if pass and (q == "" or c.name:lower():find(q, 1, true)) and n < ROWS then
            n = n + 1
            rows[n] = c
            local where = (c.guid and "book" or "") .. (c.guid and c.garden and " · " or "") .. (c.garden and "garden" or "")
            UI.setAttribute("cast_row_" .. n .. "_t", "text", c.name .. "  <color=" .. MUTED .. "><size=12>" .. where .. "</size></color>")
            UI.setAttribute("cast_row_" .. n, "active", "true")
        end
    end
    for i = n + 1, ROWS do UI.setAttribute("cast_row_" .. i, "active", "false") end
    UI.setAttribute("cast_count", "text", n .. (n == 1 and " entry" or " entries"))
    for _, f in ipairs({ "all", "in", "out" }) do
        UI.setAttribute("cast_f_" .. f, "colors", f == filter and "#d9b45b55|#d9b45b77|#d9b45b77|#d9b45b55" or "#ffffff10|#d9b45b40|#d9b45b40|#ffffff10")
    end
end

function castToggle(player)
    if player.color ~= GM then return end
    local on = UI.getAttribute("cast_panel", "active") ~= "true"
    UI.setAttribute("cast_panel", "active", on and "true" or "false")
    if on then
        refreshList()
        pcall(Global.call, "sidebarOpened", { color = player.color, by = self.getGUID() })
    end
end

-- Global's garden closes this window when the GM opens another one.
SIDEBAR_PANEL = true
function sidebarClose(params)
    if params.color == GM then UI.setAttribute("cast_panel", "active", "false") end
end

function castSearch(_, value)
    query = value or ""
    UI.setAttribute("cast_search_hint", "active", query == "" and "true" or "false")
    refreshList()
end
function castFilter(_, _, id) filter = id:match("cast_f_(%a+)"); refreshList() end

local function stage()
    return getObjectsWithTag("npc_stage")[1]
end

local function toStage(obj)
    local s = stage()
    if s then s.call("stagePresent", { guid = obj.getGUID() }) end
end

function castSummon(player, _, id)
    if player.color ~= GM then return end
    local c = rows[tonumber(id:match("(%d+)$"))]
    local s = stage()
    if not c then return end
    if not s then
        broadcastToColor("There's no stage on the table (an object tagged npc_stage).", player.color, { 0.9, 0.7, 0.4 })
        return
    end
    local above = s.getPosition() + Vector(0, 6, 0)
    if c.guid then
        self.takeObject({ guid = c.guid, position = above, smooth = false, callback_function = toStage })
    else
        local g = c.fromGarden
        spawnObject({
            type = "CardCustom", position = above,
            callback_function = function(card)
                card.setName(g.title)
                Wait.frames(function() toStage(card) end, 5)
            end,
        }).setCustomObject({ face = g.image, back = g.image })
    end
end

local function castXml()
    local G, W, H, PAD = self.getGUID(), 340, 600, 16
    local function filterButton(f, label, x)
        return '<Button id="cast_f_' .. f .. '" rectAlignment="UpperLeft" offsetXY="' .. x .. ' -92" width="98" height="30"'
            .. ' colors="#ffffff10|#d9b45b40|#d9b45b40|#ffffff10" onClick="' .. G .. '/castFilter">'
            .. '<Text text="' .. label .. '" fontSize="13" color="' .. INK .. '"/></Button>'
    end
    local out = {
        '<Panel id="cast_tab" visibility="' .. GM .. '" rectAlignment="MiddleRight" offsetXY="0 62" width="46" height="54"'
            .. ' color="' .. BG .. '" outline="#d9b45b88" outlineSize="1 1" onClick="' .. G .. '/castToggle"'
            .. ' tooltip="The cast: everyone in the book and the garden" tooltipPosition="Left">',
        '<Image image="cast_tab_icon" width="30" height="30" raycastTarget="false"/></Panel>',
        '<Panel id="cast_panel" visibility="' .. GM .. '" rectAlignment="MiddleRight" offsetXY="-54 30" width="' .. W .. '" height="' .. H .. '"'
            .. ' color="' .. BG .. '" outline="#d9b45b55" outlineSize="1 1" active="false">',
        '<Text rectAlignment="UpperLeft" offsetXY="' .. PAD .. ' -12" width="200" height="34" fontSize="22"'
            .. ' color="' .. GOLD .. '" alignment="MiddleLeft" text="The cast"/>',
        '<Text id="cast_count" rectAlignment="UpperRight" offsetXY="-' .. PAD .. ' -12" width="120" height="34" fontSize="13"'
            .. ' color="' .. MUTED .. '" alignment="MiddleRight"/>',
        '<InputField rectAlignment="UpperLeft" offsetXY="' .. PAD .. ' -52" width="' .. (W - 2 * PAD) .. '" height="32" fontSize="15"'
            .. ' placeholder=" " characterLimit="40" colors="#ffffff10|#ffffff18|#ffffff20|#ffffff08" textColor="' .. INK .. '"'
            .. ' onValueChanged="' .. G .. '/castSearch"/>',
        -- the hint replaces `placeholder`, which TTS draws in a slanted fake italic
        '<Text id="cast_search_hint" rectAlignment="UpperLeft" offsetXY="' .. (PAD + 10) .. ' -52" width="' .. (W - 2 * PAD - 20) .. '"'
            .. ' height="32" fontSize="15" color="' .. MUTED .. '" alignment="MiddleLeft" raycastTarget="false" text="Search..."/>',
        filterButton("all", "All", PAD), filterButton("in", "In garden", PAD + 104), filterButton("out", "Not in garden", PAD + 208),
        '<Panel rectAlignment="UpperCenter" offsetXY="0 -132" width="' .. (W - 2 * PAD) .. '" height="1" color="#d9b45b40"/>',
        '<VerticalScrollView rectAlignment="UpperCenter" offsetXY="0 -140" width="' .. (W - 2 * PAD) .. '" height="' .. (H - 156) .. '"'
            .. ' color="#00000001" scrollSensitivity="30" horizontalScrollbarVisibility="AutoHide" verticalScrollbarVisibility="AutoHide">',
        '<VerticalLayout height="' .. (ROWS * 34) .. '" spacing="2" childForceExpandHeight="false" childAlignment="UpperLeft">',
    }
    for i = 1, ROWS do
        out[#out + 1] = '<Button id="cast_row_' .. i .. '" preferredHeight="32" active="false"'
            .. ' colors="#00000000|#d974742e|#d974742e|#00000000" onClick="' .. G .. '/castSummon" tooltip="Summon to the stage" tooltipPosition="Left">'
            .. '<Text id="cast_row_' .. i .. '_t" fontSize="15" color="' .. INK .. '" alignment="MiddleLeft" offsetXY="10 0"/></Button>'
    end
    out[#out + 1] = '</VerticalLayout></VerticalScrollView></Panel>'
    return table.concat(out, "\n")
end

------------------------------------------------------------------------------
-- Load
------------------------------------------------------------------------------

function onLoad(saved)
    local ok, s = pcall(JSON.decode, saved or "")
    if ok and type(s) == "table" then
        state.open, state.page = s.open == true, tonumber(s.page) or 0
        state.order = type(s.order) == "table" and s.order or {}
    end
    -- a fresh copy, or one made from an older build: bring the model in line with the state
    local custom = self.getCustomObject()
    if custom.mesh ~= (state.open and MESH_OPEN or MESH_CLOSED) or custom.diffuse ~= ATLAS then
        setOpen(state.open)
        return
    end
    self.addTag("cast_book")
    self.setName(TITLE)
    self.addContextMenuItem(state.open and "Close book" or "Open book", state.open and bookClose or bookOpen)
    if state.open then
        self.UI.setXml(pagesXml())
        Wait.condition(refreshPages, function() return not self.UI.loading end)
    end
    UiBlock.asset("cast_tab_icon", TAB_ICON)
    UiBlock.install("cast_archive", UI_VERSION .. "_" .. self.getGUID(), castXml(), refreshList)
    loadGarden()
end

function onSave()
    return JSON.encode(state)
end
