-- target: tag:monster_token
-- Monster token: HP changes clamp and persist, bloodied follows HP, max HP and the panel rebuild work.

local function saved() return JSON.decode(self.script_state) end
local start = saved()
local hp0, max0 = tonumber(start.hp), tonumber(start.maxHp)
ok("token has saved hp and maxHp", hp0 ~= nil and max0 ~= nil, self.script_state)

changeHP(-1)
ok("changeHP(-1) lowers and saves hp", tonumber(saved().hp) == math.max(hp0 - 1, 0), saved().hp)
changeHP(-999)
ok("hp clamps at 0", tonumber(saved().hp) == 0)
changeHP(999)
ok("hp clamps at max", tonumber(saved().hp) == max0)

Injector_setMaxHP(max0 + 2)
ok("max HP raise is saved", tonumber(saved().maxHp) == max0 + 2, saved().maxHp)
Injector_setMaxHP(max0)
changeHP(hp0 - tonumber(saved().hp))
ok("hp and max restored", tonumber(saved().hp) == hp0 and tonumber(saved().maxHp) == max0)

ok("alignPivot runs", pcall(alignPivot))
ok("alignPivot runs again unchanged", pcall(alignPivot))

-- UI attributes apply a frame later in TTS 2.0, so bloodied is read asynchronously.
after(1.5, function()
    ok("panel XML present after rebuild", #self.UI.getXmlTable() > 0)
    changeHP(-999)
    after(0.5, function()
        ok("bloodied shows below half hp", self.UI.getAttribute("bloodied", "active") == "true", self.UI.getAttribute("bloodied", "active"))
        changeHP(999)
        after(0.5, function()
            ok("bloodied hides at full hp", self.UI.getAttribute("bloodied", "active") ~= "true")
            -- Requirement: a max HP change (panel rebuild) in the same frame keeps active conditions.
            changeHP(-999)
            Injector_setMaxHP(max0)
            after(1, function()
                ok("bloodied survives a same-frame rebuild", self.UI.getAttribute("bloodied", "active") == "true", self.UI.getAttribute("bloodied", "active"))
                changeHP(hp0 - tonumber(saved().hp))
            end)
        end)
    end)
end)
