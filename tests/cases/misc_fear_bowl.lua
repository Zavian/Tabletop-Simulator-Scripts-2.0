-- target: 456c88
-- Fear bowl: the GM adds and removes Fear tokens with its buttons; the label counts them.

local function count() return tonumber((self.getName():match("(%d+)%s*$"))) end
local start = count()
ok("bowl shows a count", start ~= nil, self.getName())

local notes = JSON.decode(self.getGMNotes() ~= "" and self.getGMNotes() or "{}") or {}
ok("GM notes name the add and remove bags", notes.add_bag ~= nil and notes.remove_bag ~= nil, self.getGMNotes())

-- Requirement: only the GM can add.
add(nil, "Red")
after(3, function()
    ok("a player cannot add Fear", count() == start, tostring(start) .. " -> " .. tostring(count()))
    -- Requirement: + adds one Fear and the label counts it.
    add(nil, "Black")
    after(4, function()
        ok("GM + adds one Fear", count() == start + 1, tostring(start) .. " -> " .. tostring(count()))
        -- Requirement: - takes one Fear out again.
        remove(nil, "Black")
        after(4, function()
            ok("GM - removes one Fear", count() == start, tostring(start) .. " -> " .. tostring(count()))
        end)
    end)
end)
