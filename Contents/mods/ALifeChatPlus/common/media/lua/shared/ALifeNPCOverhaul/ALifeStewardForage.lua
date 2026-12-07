-- A-Life NPC Overhaul pre-1.0: REAL FORAGING (docs/PLAN-STEWARD.md H10, Joe's pick 4). World side.
-- Jeem's branches / twigs / stones jobs made things out of hours alone. Now what the hours make depends on the real
-- ground round the base, by vanilla's own foraging table (forageSystem.forageDefinitions: TreeBranch, Twigs, Stone,
-- their chance by zone type): the best ground within stewardForageTiles of the base (map zones: forest, deep forest,
-- vegetation, farmland, town ...) sets how much of a batch is really found, full at stewardForageFull. No ground that
-- gives it = nothing (and it's said once). What wasn't found is gone; a part-find carries over to the next batch.
-- Fallen branches already lying about are picked up by haul & sort first (loose loot in the haul area).
-- Where: Jeem's job pile, just before it goes into the materials store (Manage.flushPile, called through the table;
-- the hours and batches themselves are Jeem's locals). Every Jeem base, not just yours: nothing from nothing anywhere.
-- Not done: the worker walking out to that ground (Jeem's job station places them); the ground is what limits it.
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardForage")
if ALifeCampKit == nil then require "ALifeNPCOverhaul/ALifeCampKit" end
local K = ALifeCampKit
ALifeStewardForage = ALifeStewardForage or {}
local FO = ALifeStewardForage
local TAG = "[ALifeStewardForage]"
FO.VERSION = ALifeSide.MOD_VERSION
FO.DEFAULTS = {
    stewardForage = true,    -- branches / twigs / stones jobs find only what the ground round the base gives
    stewardForageTiles = 60, -- how far out they forage (tiles)
    stewardForageFull = 15,  -- vanilla zone chance at which a batch is found in full
}
K.reg(FO.DEFAULTS, {
    { "stewardForage", "Real foraging: branches, twigs and stones jobs find only what the ground near the base gives" },
    { "stewardForageTiles", "Real foraging: how far out they forage (tiles)", { 30, 60, 100 } },
    { "stewardForageFull", "Real foraging: vanilla zone chance for a full find", { 5, 15, 25 } },
}, "Your camp and base")
local function set(k) return K.set(FO.DEFAULTS, k) end
local function num(k) return K.num(FO.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
FO.stats = FO.stats or { batches = 0, kept = 0, lost = 0, dry = 0 }
-- output -> vanilla forage definition name
FO.OUT = { ["Base.TreeBranch2"] = "TreeBranch", ["Base.Twigs"] = "Twigs", ["Base.Stone2"] = "Stone" }
FO.WORD = { ["Base.TreeBranch2"] = "branches", ["Base.Twigs"] = "twigs", ["Base.Stone2"] = "stones" }
-- 42.21 shared/Foraging/Categories (Firewood.lua, Stones.lua), read Dec 6: only if the game's own table can't be read
FO.FALLBACK = {
    TreeBranch = { DeepForest = 15, Forest = 15, OrganicForest = 20, BirchForest = 15, PRForest = 12, PHForest = 12, Vegitation = 10, FarmLand = 10, TrailerPark = 5, TownZone = 5, ForagingNav = 5 },
    Twigs = { Forest = 20, OrganicForest = 20, BirchForest = 20, PRForest = 20, PHForest = 20, DeepForest = 20, Vegitation = 20, FarmLand = 15, TrailerPark = 10 },
    Stone = { BirchForest = 5, PHForest = 5, PRForest = 5, DeepForest = 5, FarmLand = 5, ForagingNav = 5, Forest = 5, OrganicForest = 5, TownZone = 5, TrailerPark = 5 },
}
function FO.zonesOf(name)
    local z = nil
    pcall(function() local d = forageSystem.forageDefinitions[name]; if type(d) == "table" and type(d.zones) == "table" then z = d.zones end end)
    return z or FO.FALLBACK[name] or {}
end
function FO.zoneTypes(x, y)
    if type(ALifeWalls) == "table" and fn(ALifeWalls, "zoneTypes") then return ALifeWalls.zoneTypes(x, y) end
    local list = {}
    pcall(function()
        local zones = getWorld():getMetaGrid():getZonesAt(math.floor(x), math.floor(y), 0)
        for i = 0, zones:size() - 1 do list[#list + 1] = tostring(zones:get(i):getType()) end
    end)
    return list
end
-- the best vanilla chance for this output on the ground round the base (cached per base a game day)
FO.cache = FO.cache or {}
function FO.centre(base)
    local J = ProjectALifeJimmy
    local B = J and J.BaseAreas
    local x1, y1, x2, y2 = nil, nil, nil, nil
    if B and fn(B, "areasOf") then
        for _, a in ipairs(B.areasOf(base.id) or {}) do
            x1 = x1 and math.min(x1, a.x1) or a.x1; y1 = y1 and math.min(y1, a.y1) or a.y1
            x2 = x2 and math.max(x2, a.x2) or a.x2; y2 = y2 and math.max(y2, a.y2) or a.y2
        end
    end
    if x1 == nil then return nil end
    return math.floor((x1 + x2) / 2), math.floor((y1 + y2) / 2)
end
function FO.best(base, output)
    local name = FO.OUT[output]
    if name == nil then return nil end
    local day = K.day()
    local key = tostring(base.id) .. ":" .. output
    local c = FO.cache[key]
    if c and c.day == day then return c.w end
    local cx, cy = FO.centre(base)
    if cx == nil then return nil end
    local zones = FO.zonesOf(name)
    local R = math.max(10, num("stewardForageTiles"))
    local best = 0
    for x = cx - R, cx + R, 10 do
        for y = cy - R, cy + R, 10 do
            if K.d2(x, y, cx, cy) <= R * R then
                for _, t in ipairs(FO.zoneTypes(x, y)) do
                    local w = tonumber(zones[t]) or 0
                    if w > best then best = w end
                end
            end
        end
    end
    FO.cache[key] = { day = day, w = best }
    return best
end
-- the pile before it goes in: what the ground gives (part-finds carried over)
function FO.gate(base)
    if set("stewardForage") == false or type(base) ~= "table" or type(base.jobPile) ~= "table" then return 0 end
    local pile = base.jobPile
    base.stewardForageGated = type(base.stewardForageGated) == "table" and base.stewardForageGated or {}
    local gated = base.stewardForageGated
    local lost = 0
    for out in pairs(FO.OUT) do
        local had = math.min(tonumber(gated[out]) or 0, tonumber(pile[out]) or 0) -- (already through the gate, still waiting)
        local n = (tonumber(pile[out]) or 0) - had
        if n > 0 then
            local w = FO.best(base, out)
            if w ~= nil then
                FO.stats.batches = FO.stats.batches + 1
                local share = math.min(1, w / math.max(1, num("stewardForageFull")))
                base.stewardForageBank = type(base.stewardForageBank) == "table" and base.stewardForageBank or {}
                local f = (tonumber(base.stewardForageBank[out]) or 0) + n * share
                local keep = math.floor(f)
                base.stewardForageBank[out] = f - keep
                pile[out] = (had + keep) > 0 and (had + keep) or nil
                gated[out] = had + keep
                FO.stats.kept = FO.stats.kept + keep
                lost = lost + (n - keep)
                if w <= 0 then
                    FO.stats.dry = FO.stats.dry + 1
                    base.stewardForageSaid = type(base.stewardForageSaid) == "table" and base.stewardForageSaid or {}
                    if not base.stewardForageSaid[out] then
                        base.stewardForageSaid[out] = true
                        K.letter("There's no ground near " .. tostring(base.name or "the base") .. " that gives " .. FO.WORD[out] .. ". Whoever's on that job is wasting their time.", 200, 180, 140)
                    end
                end
            end
        end
    end
    FO.stats.lost = FO.stats.lost + lost
    return lost
end
function FO.install()
    local J = ProjectALifeJimmy
    local Mg = type(J) == "table" and type(J.Residents) == "table" and J.Residents.manage or nil
    if type(Mg) ~= "table" or not fn(Mg, "flushPile") then return false end
    return K.wrap(Mg, "flushPile", "steward:forage", function(orig)
        return function(base, containers, ...)
            pcall(FO.gate, base)
            local r = orig(base, containers, ...)
            -- what went into the store is no longer waiting
            if type(base) == "table" and type(base.stewardForageGated) == "table" and type(base.jobPile) == "table" then
                for out in pairs(FO.OUT) do if base.jobPile[out] == nil then base.stewardForageGated[out] = nil end end
            end
            return r
        end
    end)
end
pcall(FO.install)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        local ok, yes = pcall(FO.install)
        log("ready v" .. FO.VERSION .. ": real foraging (" .. (set("stewardForage") ~= false and "on" or "off") .. ", Jeem pile " .. ((ok and yes) and "hooked" or "not found") .. ")")
    end)
end
return FO
