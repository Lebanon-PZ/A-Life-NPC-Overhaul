-- A-Life NPC Overhaul pre-1.0: WINTER + UPKEEP (docs/PLAN-STEWARD.md H9). World side.
--   * FIREWOOD: days of fire fuel in the stores (the ledger: everything vanilla tags as fire fuel, by weight) against a
--     target by month (stewardWoodDaysWarm, stewardWoodDaysCold in the cold months). Short and nobody on wood: the best
--     person without a role goes on Jeem's woodcutter job (needs a woodlot, the layout picks one), else on branches.
--   * THE GENERATOR: a generator at the base under stewardFuelPct full (vanilla getFuelPercentage) and no petrol in the
--     stores: said ("we need petrol for the generator"). Fetching it is your siphon order (petrol comes from cars).
--   * WARM CLOTHES: from the month before the cold months, fewer clothes in the Clothing store than people: said.
-- Hours of generator fuel are not counted (the burn rate per hour is unverified on 42.21): a fill level is.
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardWinter")
require "ALifeNPCOverhaul/ALifeSteward"
local ST = ALifeSteward
local K = ALifeCampKit
if type(ST) ~= "table" then return end
ALifeStewardWinter = ALifeStewardWinter or {}
local SWN = ALifeStewardWinter
local TAG = "[ALifeStewardWinter]"
SWN.VERSION = ALifeSide.MOD_VERSION
SWN.DEFAULTS = {
    stewardWinter = true,       -- firewood, the generator, warm clothes
    stewardWoodDaysWarm = 14,   -- days of fire fuel they keep in the warm months
    stewardWoodDaysCold = 45,   -- days of fire fuel they keep in the cold months
    stewardColdFrom = 11,       -- first cold month (1-12)
    stewardColdTo = 3,          -- last cold month
    stewardFuelPct = 25,        -- generator fill (percent) below which they ask for petrol
}
K.reg(SWN.DEFAULTS, {
    { "stewardWinter", "Steward: keeps firewood in, watches the generator and warm clothes" },
    { "stewardWoodDaysWarm", "Steward: days of firewood kept in the warm months", { 7, 14, 30 } },
    { "stewardWoodDaysCold", "Steward: days of firewood kept in the cold months", { 20, 45, 90 } },
    { "stewardColdFrom", "Steward: first cold month (1-12)", { 10, 11, 12 } },
    { "stewardColdTo", "Steward: last cold month (1-12)", { 2, 3, 4 } },
    { "stewardFuelPct", "Steward: generator fill (percent) before they ask for petrol", { 10, 25, 50 } },
}, "Your camp and base")
local function set(k) return K.set(SWN.DEFAULTS, k) end
local function num(k) return K.num(SWN.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
SWN.stats = SWN.stats or { woodGiven = 0, fuelSaid = 0, clothesSaid = 0 }
function SWN.month() local m = nil; pcall(function() m = getGameTime():getMonth() + 1 end); return tonumber(m) or 1 end
local function inRange(m, a, b) if a <= b then return m >= a and m <= b end; return m >= a or m <= b end
function SWN.cold(m) return inRange(m or SWN.month(), num("stewardColdFrom"), num("stewardColdTo")) end
function SWN.woodTarget() return SWN.cold() and num("stewardWoodDaysCold") or num("stewardWoodDaysWarm") end

-- the ledger: cold or not, the generator's fill, clothes in store
function SWN.reader(L, base, player)
    if set("stewardWinter") == false or base == nil then return end
    L.cold = SWN.cold()
    L.woodTarget = SWN.woodTarget()
    local d = ST.data()
    d.gen = type(d.gen) == "table" and d.gen or {}
    local box = ST.box(base)
    if box and ST.sq(math.floor((box.x1 + box.x2) / 2), math.floor((box.y1 + box.y2) / 2), 0) ~= nil then
        local found = nil
        local cx, cy = math.floor((box.x1 + box.x2) / 2), math.floor((box.y1 + box.y2) / 2)
        for x = math.max(box.x1, cx - 40), math.min(box.x2, cx + 40) do
            for y = math.max(box.y1, cy - 40), math.min(box.y2, cy + 40) do
                local sq = ST.sq(x, y, 0)
                if sq then
                    pcall(function()
                        local objs = sq:getObjects()
                        for i = 0, objs:size() - 1 do
                            local o = objs:get(i)
                            if instanceof(o, "IsoGenerator") then found = { pct = tonumber(o:getFuelPercentage()) or 0 } end
                        end
                    end)
                end
                if found then break end
            end
            if found then break end
        end
        d.gen[base.id] = found or false
    end
    local g = d.gen[base.id]
    if type(g) == "table" then L.genPct = g.pct end
    -- clothes in the Clothing store (Jeem's own count)
    local J = ProjectALifeJimmy
    local S = J and J.Residents and J.Residents.stores or nil
    if fn(S, "readings") then
        local ok, rows = pcall(S.readings, base)
        if ok and type(rows) == "table" then
            for _, r in ipairs(rows) do if r.k == "clothing" then L.clothes = tonumber(r.n) end end
        end
    end
end
ST.addReader(SWN.reader)

-- people on wood work now (Jeem woodcutter / branches through the Work tab's list)
function SWN.onWood(player)
    local n = 0
    for _, uid in ipairs(ST.people(player)) do
        local cur = fn(ALifeWork, "current") and ALifeWork.current(uid) or nil
        if cur == "j_woodcutter" or cur == "j_branches" then n = n + 1 end
    end
    return n
end
function SWN.wood(ctx)
    local W = ALifeWork
    if not fn(W, "give") then return nil end
    local locks = fn(W, "data") and W.data().lock or {}
    local M = K.M()
    local cands = {}
    for _, uid in ipairs(ST.people(ctx.player)) do
        if uid ~= ctx.uid and K.roleOf(uid) == "general" and locks[uid] == nil then
            local cur = fn(W, "current") and W.current(uid) or "general"
            if cur == "general" then
                local f = 1
                if M and fn(M, "cpFit") then local ok, v = pcall(M.cpFit, uid, "builder"); if ok and tonumber(v) then f = tonumber(v) end end
                cands[#cands + 1] = { uid = uid, f = f }
            end
        end
    end
    table.sort(cands, function(a, b) if a.f ~= b.f then return a.f > b.f end return a.uid < b.uid end)
    for _, c in ipairs(cands) do
        for _, job in ipairs({ "j_woodcutter", "j_branches" }) do
            local ok, done = pcall(W.give, c.uid, job, ctx.player)
            if ok and done == true then
                SWN.stats.woodGiven = SWN.stats.woodGiven + 1
                pcall(ST.gave, c.uid, job)
                return K.first(c.uid) .. (job == "j_woodcutter" and " is cutting firewood now." or " is gathering branches for the fire now.") .. (ctx.L.cold and " Winter's no time to run out." or "")
            end
        end
    end
    return "We're low on firewood and nobody's free to cut any."
end
ST.addProject({ id = "firewood", label = "Firewood", setting = "stewardWinter", cue = "wood",
    need = function(ctx)
        local L = ctx.L
        if (L.woodDays or 0) >= (L.woodTarget or SWN.woodTarget()) then return 0 end
        if SWN.onWood(ctx.player) > 0 then return 0 end
        if L.cold and (L.woodDays or 0) < 3 then return 3 end
        return L.cold and 2 or 1
    end,
    run = function(ctx) return SWN.wood(ctx) end })
ST.addProject({ id = "generator", label = "Petrol for the generator", setting = "stewardWinter", cue = "fuel",
    need = function(ctx)
        local L = ctx.L
        if L.genPct == nil or L.genPct >= num("stewardFuelPct") or (L.petrol or 0) >= 5 then return 0 end
        local row = ctx.data.genSaid
        if row == K.day() then return 0 end
        return 1
    end,
    run = function(ctx)
        ctx.data.genSaid = K.day()
        SWN.stats.fuelSaid = SWN.stats.fuelSaid + 1
        return "The generator's running low and there's no petrol in the stores. Someone needs to siphon a car."
    end })
ST.addProject({ id = "clothes", label = "Warm clothes", setting = "stewardWinter", cue = "clothes",
    need = function(ctx)
        local L = ctx.L
        local m = SWN.month()
        local soon = SWN.cold(m) or SWN.cold((m % 12) + 1)
        if not soon or L.clothes == nil or L.clothes >= (L.people or 1) then return 0 end
        if ctx.data.clothesSaid and K.day() - ctx.data.clothesSaid < 7 then return 0 end
        return 1
    end,
    run = function(ctx)
        ctx.data.clothesSaid = K.day()
        SWN.stats.clothesSaid = SWN.stats.clothesSaid + 1
        return "The cold's coming and there aren't enough warm clothes to go round."
    end })
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        log("ready v" .. SWN.VERSION .. ": winter and upkeep (" .. (set("stewardWinter") ~= false and "on" or "off") .. ", cold months " .. num("stewardColdFrom") .. "-" .. num("stewardColdTo") .. ")")
    end)
end
return SWN
