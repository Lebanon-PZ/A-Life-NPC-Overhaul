-- A-Life NPC Overhaul pre-1.0: FOOD ALL THE WAY (docs/PLAN-STEWARD.md H7). World side.
-- What already runs stays as it is: Jeem's pantry eats what's closest to spoiling first, the Cook cooks what's turning
-- first, haul & sort puts fresh food in the fridges first, Jeem's quartermaster takes rotten food to the compost bin.
-- The Steward closes the gaps:
--   * COMPOST: rotten food in the stores and no compost bin marked: a vanilla composter at the base becomes the compost
--     store (Jeem's own "compost" kind); none there: a composter plan (vanilla Composter) in the far corner of the grounds.
--   * A COOK: food turning in the stores (stewardStaleCook items) and nobody cooking: the best cook among those without
--     a role is put on it (the Cook role; they may say no).
-- Not built: drying or canning food (vanilla's drying racks dry leather and herbs; canning is a player recipe).
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardFood")
require "ALifeNPCOverhaul/ALifeSteward"
require "ALifeNPCOverhaul/ALifeStewardLayout"
require "ALifeNPCOverhaul/ALifeGhostBuild"
local ST, LA, G = ALifeSteward, ALifeStewardLayout, ALifeGhostBuild
local K = ALifeCampKit
if type(ST) ~= "table" or type(LA) ~= "table" then return end
ALifeStewardFood = ALifeStewardFood or {}
local SD = ALifeStewardFood
local TAG = "[ALifeStewardFood]"
SD.VERSION = ALifeSide.MOD_VERSION
SD.DEFAULTS = {
    stewardFood = true,     -- compost bin and a cook when food is turning
    stewardStaleCook = 5,   -- food items turning in the stores before they put someone on cooking
}
K.reg(SD.DEFAULTS, {
    { "stewardFood", "Steward: sees to a compost bin, and a cook when food is turning" },
    { "stewardStaleCook", "Steward: food items turning before they put someone on cooking", { 2, 5, 10 } },
}, "Your camp and base")
local function set(k) return K.set(SD.DEFAULTS, k) end
local function num(k) return K.num(SD.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
local function JB() local j = ProjectALifeJimmy; return type(j) == "table" and type(j.BaseAreas) == "table" and j.BaseAreas or nil end
SD.stats = SD.stats or { compostMarked = 0, compostPlanned = 0, cooks = 0 }

function SD.cooks(player)
    local n = 0
    for _, uid in ipairs(ST.people(player)) do if K.roleOf(uid) == "cook" then n = n + 1 end end
    return n
end
-- a vanilla composter on the base's squares: { x, y, z } or nil
function SD.findComposter(base)
    local B = JB()
    local box = ST.box(base)
    if box == nil or not fn(B, "composterAt") then return nil end
    local main = LA.mainArea(base) or box
    local mx, my = math.floor((main.x1 + main.x2) / 2), math.floor((main.y1 + main.y2) / 2)
    for x = math.max(box.x1, mx - 40), math.min(box.x2, mx + 40) do
        for y = math.max(box.y1, my - 40), math.min(box.y2, my + 40) do
            if ST.sq(x, y, 0) ~= nil then
                local ok, yes = pcall(B.composterAt, x, y, 0)
                if ok and yes == true then return { x = x, y = y, z = 0 } end
            end
        end
    end
    return nil
end
-- a free outdoor tile near a spot
function SD.freeOutside(base, near)
    local box = ST.box(base)
    if box == nil or near == nil then return nil end
    local best, bd = nil, nil
    for x = math.max(box.x1 + 1, near.x - 6), math.min(box.x2 - 1, near.x + 6) do
        for y = math.max(box.y1 + 1, near.y - 6), math.min(box.y2 - 1, near.y + 6) do
            local sq = ST.sq(x, y, 0)
            if sq and G.at(x, y, 0) == nil and not LA.isPrivate(x, y, 0) then
                local ok = false
                pcall(function()
                    local floor, n = sq:getFloor(), 0
                    local objs = sq:getObjects()
                    for i = 0, objs:size() - 1 do if objs:get(i) ~= floor then n = n + 1 end end
                    ok = n == 0 and sq:isOutside()
                end)
                local dd = K.d2(x, y, near.x, near.y)
                if ok and (bd == nil or dd < bd) then best, bd = { x = x, y = y, z = 0 }, dd end
            end
        end
    end
    return best
end
function SD.compost(ctx)
    if #ST.storesOf(ctx.base, "compost") > 0 then return nil end
    local f = ctx.data
    f.food = type(f.food) == "table" and f.food or {}
    local row = f.food[ctx.base.id]
    if type(row) ~= "table" then row = {}; f.food[ctx.base.id] = row end
    local c = SD.findComposter(ctx.base)
    if c then
        if LA.mark(ctx.player, ctx.base, c.x, c.y, c.z, "compost") then
            SD.stats.compostMarked = SD.stats.compostMarked + 1
            return "The rotten food goes in the compost bin from now on."
        end
        return nil
    end
    if row.plan and G.byId(row.plan) ~= nil then return nil end
    row.plan = nil
    local SS = ALifeStewardStorage
    if type(SS) == "table" and fn(SS, "canBuild") then
        ST.watch({ "Base.Plank", "Base.Nails" })
        if not (G.FALLBACK.Composter or G.costOf("Composter")) then return nil end
        local ok, miss = SS.canBuild("e:Composter", ctx.L, SS.bestBuilder(ctx.player))
        if not ok then return miss and ("The rotten food needs a compost bin, but we're short of " .. string.lower(G.itemWord(miss)) .. ".") or "The rotten food needs a compost bin, and nobody here can build one." end
        if not SS.ensureType("e:Composter") then return nil end
    end
    local spot = SD.freeOutside(ctx.base, LA.farCorner(ctx.base))
    if spot == nil then return nil end
    local plan = G.placeAs(ctx.uid, { type = "e:Composter", x = spot.x, y = spot.y, z = 0, nSprite = 1 }, ST.box(ctx.base))
    if plan == nil then return nil end
    row.plan = plan.id
    row.at = spot
    SD.stats.compostPlanned = SD.stats.compostPlanned + 1
    return "Planned a compost bin out back for the rotten food."
end
-- once the composter plan is built: it's the compost store
function SD.check(player)
    local base = ST.base(player)
    local f = ST.data().food
    local row = base and type(f) == "table" and f[base.id] or nil
    if type(row) ~= "table" or row.plan == nil or G.byId(row.plan) ~= nil then return end
    local at = row.at
    row.plan = nil
    if at and ST.sq(at.x, at.y, 0) ~= nil then
        local B = JB()
        local ok, yes = pcall(B.composterAt, at.x, at.y, 0)
        if ok and yes == true and LA.mark(player, base, at.x, at.y, 0, "compost") then ST.report("The compost bin is up and in use.") end
    end
end
function SD.cook(ctx)
    if SD.cooks(ctx.player) > 0 then return nil end
    local M = K.M()
    local locks = fn(ALifeWork, "data") and ALifeWork.data().lock or {}
    local best, bs = nil, nil
    for _, uid in ipairs(ST.people(ctx.player)) do
        if uid ~= ctx.uid and K.roleOf(uid) == "general" and locks[uid] == nil then
            local f = 1
            if M and fn(M, "cpFit") then local ok, v = pcall(M.cpFit, uid, "cook"); if ok and tonumber(v) then f = tonumber(v) end end
            if bs == nil or f > bs then best, bs = uid, f end
        end
    end
    if best == nil then return "Food's turning and nobody's free to cook it." end
    local ok, took = false, false
    if fn(ALifeWork, "give") then local okc, r = pcall(ALifeWork.give, best, "cook", ctx.player); ok, took = okc, okc and r == true
    elseif M and fn(M, "cpSetRole") then local okc, _, t = pcall(M.cpSetRole, best, "cook", ctx.player); ok, took = okc, okc and t ~= false end
    if not (ok and took) then return K.first(best) .. " won't cook, and the food's turning." end
    SD.stats.cooks = SD.stats.cooks + 1
    pcall(ST.gave, best, "cook")
    return "Food was turning, so " .. K.first(best) .. " cooks now."
end
ST.addProject({ id = "compost", label = "A compost bin", setting = "stewardFood", cue = "food",
    need = function(ctx)
        if (ctx.L.rotten or 0) <= 0 or #ST.storesOf(ctx.base, "compost") > 0 then return 0 end
        local f = ctx.data.food
        local row = type(f) == "table" and f[ctx.base.id] or nil
        if type(row) == "table" and row.plan and G.byId(row.plan) ~= nil then return 0 end
        return 1
    end,
    run = function(ctx) return SD.compost(ctx) end })
ST.addProject({ id = "cook", label = "Someone to cook", setting = "stewardFood", cue = "food",
    need = function(ctx)
        if (ctx.L.stale or 0) < num("stewardStaleCook") or SD.cooks(ctx.player) > 0 then return 0 end
        return 2
    end,
    run = function(ctx) return SD.cook(ctx) end })
K.hourly(TAG, function(p) if ST.on() and set("stewardFood") ~= false then pcall(SD.check, p) end end)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        log("ready v" .. SD.VERSION .. ": compost and cooking (" .. (set("stewardFood") ~= false and "on" or "off") .. ")")
    end)
end
return SD
