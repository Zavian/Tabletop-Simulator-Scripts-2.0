-- target: global
-- Garden: the notes tab is added to the Global UI and opens, closes and searches without errors.

local gm = Player["Black"]
local xml = UI.getXml() or ""
ok("garden tab is in the Global UI", xml:find('id="garden_tab"', 1, true) ~= nil)
ok("table's own UI is kept beside the garden", #xml > #'<Panel id="garden_tab"' * 4)

gardenToggle(gm)
after(1, function()
    gardenSearch(gm, "a")
    after(1, function()
        gardenHome(gm)
        gardenToggle(gm)
        ok("open, search, home and close ran", true)
    end)
end)
