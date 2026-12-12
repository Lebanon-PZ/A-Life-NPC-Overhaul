-- A-Life NPC Overhaul pre-1.0: FARMING FROM SCRATCH + WATER (docs/PLAN-STEWARD.md H4 + H5). World side.
-- The Steward picks a vegetable patch and the camp's people dig it and sow it; Jeem's farmer (or ours) tends it after.
--   * THE PATCH: diggable ground (vanilla's own rule, ISFarmingMenu.canDigHereSquare: ground floor, free, "dirt" by
--     ISShovelGroundCursor.GetDirtGravelSand, no grave, no plant) inside the grounds (where Jeem's farmer tends),
--     outdoors, one piece, near the house. Size: stewardPlotPerHead tiles a mouth, never more than the seed on hand.
--   * DIGGING: a camp job (Farmer first, else anyone without a role): they walk to the tile and dig for real time
--     (stewardPlowSec with a shovel or trowel in the stores, twice that by hand, as vanilla's ISPlowAction), making
--     vanilla's digging noise (addSound radius 10), then vanilla's SFarmingSystem:plow(square) makes the furrow.
--     Only on a loaded square with no player within 10 tiles (Jeem's Fa.near: no pop-in); unloaded = waits.
--   * SOWING: the worker takes ONE real seed out of the store (vanilla sows one seed a furrow, ISSeedActionNew), walks
--     to the furrow and sows it (vanilla's SPlantGlobalObject:seed with their farming know-how). With growing seasons
--     on, only crops in their sow month (prop.sowMonth). Not the same crop on a tile twice running.
--   * WATER (H5): water in the stores, plus rain barrels and the like at the base (vanilla getFluidAmount). Short, or
--     no barrel at all: a rain collector plan (vanilla RainCollector) outside near the patch. No water spot marked for
--     our farmer: the Steward marks the first barrel. (Bucket runs to a river: not built, the river finder is unverified.)
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardFarm")
require "ALifeNPCOverhaul/ALifeSteward"
require "ALifeNPCOverhaul/ALifeStewardLayout"
require "ALifeNPCOverhaul/ALifeGhostBuild"
local ST, LA, G = ALifeSteward, ALifeStewardLayout, ALifeGhostBuild
local K = ALifeCampKit
if type(ST) ~= "table" or type(LA) ~= "table" then return end
ALifeStewardFarm = ALifeStewardFarm or {}
local SF = ALifeStewardFarm
local TAG = "[ALifeStewardFarm]"
SF.VERSION = ALifeSide.MOD_VERSION
SF.DEFAULTS = {
    stewardFarm = true,       -- the Steward picks a patch; the camp digs and sows it
    stewardPlotPerHead = 6,   -- patch tiles for each person at camp
    stewardPlotMax = 40,      -- biggest patch
    stewardPlowSec = 6,       -- real seconds to dig a furrow with a shovel (twice that by hand)
    stewardSowSec = 3,        -- real seconds to sow one
    stewardWater = true,      -- the Steward sees to water (rain collectors, the farm's water spot)
    stewardWaterDays = 5,     -- days of water (stores + barrels) below which they plan another rain collector
}
K.reg(SF.DEFAULTS, {
    { "stewardFarm", "Steward: picks a vegetable patch, the camp digs and sows it" },
    { "stewardPlotPerHead", "Steward: patch tiles for each person at camp", { 3, 6, 10 } },
    { "stewardPlotMax", "Steward: biggest patch (tiles)", { 20, 40, 80 } },
    { "stewardPlowSec", "Steward: seconds to dig a furrow with a shovel", { 3, 6, 10 } },
    { "stewardSowSec", "Steward: seconds to sow a furrow", { 2, 3, 6 } },
    { "stewardWater", "Steward: sees to water (rain collectors, the farm's water spot)" },
    { "stewardWaterDays", "Steward: days of water before they plan another rain collector", { 2, 5, 10 } },
}, "Your camp and base")
local function set(k) return K.set(SF.DEFAULTS, k) end
local function num(k) return K.num(SF.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
SF.stats = SF.stats or { plots = 0, plowed = 0, sown = 0, seedsTaken = 0, collectors = 0, waterMarked = 0, blocked = 0 }
local function sys() local S = SFarmingSystem; return type(S) == "table" and S.instance or nil end
local function plantAt(x, y, z) local s = sys(); if s == nil then return nil end; local p = nil; pcall(function() p = s:getLuaObjectAt(x, y, z or 0) end); return p end

function SF.data(baseId)
    local d = ST.data()
    d.farm = type(d.farm) == "table" and d.farm or {}
    local f = d.farm[baseId]
    if type(f) ~= "table" then f = { tiles = {}, last = {} }; d.farm[baseId] = f end
    f.tiles = type(f.tiles) == "table" and f.tiles or {}
    f.last = type(f.last) == "table" and f.last or {}
    return f
end
-- growing seasons on (vanilla sandbox PlantGrowingSeasons)
function SF.seasons()
    local v = nil
    pcall(function() v = getSandboxOptions():getOptionByName("PlantGrowingSeasons"):getValue() end)
    return v == true
end
function SF.month() local m = nil; pcall(function() m = getGameTime():getMonth() + 1 end); return tonumber(m) or 1 end
-- may this crop go in now? (prop.sowMonth with seasons on, as SPlantGlobalObject:isSowMonth)
function SF.sowable(crop)
    if not SF.seasons() then return true end
    local p = nil
    pcall(function() p = farming_vegetableconf.props[crop] end)
    if type(p) ~= "table" or type(p.sowMonth) ~= "table" then return false end
    local m = SF.month()
    for _, v in ipairs(p.sowMonth) do if v == m then return true end end
    return false
end
-- vanilla's dig rule (ISFarmingMenu.canDigHereSquare), server side
function SF.diggable(sq)
    if sq == nil then return false end
    local ok = false
    pcall(function()
        if sq:getZ() ~= 0 then return end
        if sq.hasGrave and sq:hasGrave() then return end
        if not sq:isOutside() then return end
        if sq.isFree and not sq:isFree(false) then return end
        if plantAt(sq:getX(), sq:getY(), 0) ~= nil then return end
        ok = ISShovelGroundCursor.GetDirtGravelSand(sq) == "dirt"
    end)
    return ok
end
-- crops we have loose seed for and may sow now: { { crop, n } } most seed first
function SF.crops(L)
    local out = {}
    for crop, n in pairs(type(L) == "table" and L.seeds or {}) do
        if (tonumber(n) or 0) > 0 and SF.sowable(crop) then out[#out + 1] = { crop = crop, n = n } end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.crop < b.crop end)
    return out
end
function SF.target(ctx, seeds)
    local want = math.min(num("stewardPlotMax"), math.max(4, ctx.L.people * num("stewardPlotPerHead")))
    if ctx.nature and ctx.nature.cautious then want = want + 4 end
    return math.min(want, seeds)
end
-- one piece of diggable ground near the house, n tiles (breadth-first from the closest diggable tile)
function SF.pickPlot(base, n)
    local box = ST.box(base)
    if box == nil or n <= 0 then return {} end
    local main = LA.mainArea(base) or box
    local mx, my = math.floor((main.x1 + main.x2) / 2), math.floor((main.y1 + main.y2) / 2)
    local start, sd = nil, nil
    for x = box.x1 + 1, box.x2 - 1 do
        for y = box.y1 + 1, box.y2 - 1 do
            if not (x >= main.x1 - 1 and x <= main.x2 + 1 and y >= main.y1 - 1 and y <= main.y2 + 1) then
                local dd = K.d2(x, y, mx, my)
                if (sd == nil or dd < sd) and SF.diggable(ST.sq(x, y, 0)) then start, sd = { x = x, y = y }, dd end
            end
        end
    end
    if start == nil then return {} end
    local out, seen, q, qi = {}, {}, { start }, 1
    seen[start.x .. "," .. start.y] = true
    while qi <= #q and #out < n do
        local t = q[qi]; qi = qi + 1
        out[#out + 1] = t
        for _, dxy in ipairs({ { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }) do
            local x, y = t.x + dxy[1], t.y + dxy[2]
            local k = x .. "," .. y
            if not seen[k] and x > box.x1 and x < box.x2 and y > box.y1 and y < box.y2 then
                seen[k] = true
                if SF.diggable(ST.sq(x, y, 0)) then q[#q + 1] = { x = x, y = y } end
            end
        end
    end
    return out
end
-- tiles waiting for a hand (to dig or to sow), and furrows free again (harvested / dead / gone) on loaded squares
function SF.open(f)
    local n, free = 0, 0
    for _, t in ipairs(f.tiles) do
        if t.state == "plow" or t.state == "sow" then n = n + 1
        elseif t.state == "done" and ST.sq(t.x, t.y, 0) ~= nil then
            local p = plantAt(t.x, t.y, 0)
            if p == nil or p.state == "harvested" or p.state == "destroyed" or (p.isAlive and not p:isAlive()) then free = free + 1 end
        end
    end
    return n, free
end
-- give the tiles crops, spread by the seed on hand, never the same crop twice running on a tile
function SF.assign(f, tiles, crops)
    local left = {}
    for _, c in ipairs(crops) do left[c.crop] = c.n end
    local i, n = 0, 0
    for _, t in ipairs(tiles) do
        local key = t.x .. "," .. t.y
        local pick = nil
        for k = 1, #crops do
            local c = crops[((i + k - 1) % #crops) + 1].crop
            if (left[c] or 0) > 0 and f.last[key] ~= c then pick = c; break end
        end
        if pick == nil then for _, c in ipairs(crops) do if (left[c.crop] or 0) > 0 then pick = c.crop; break end end end
        if pick == nil then break end
        left[pick] = left[pick] - 1
        t.crop = pick
        i = i + 1
        n = n + 1
    end
    return n
end
function SF.run(ctx)
    local f = SF.data(ctx.base.id)
    local crops = SF.crops(ctx.L)
    if #crops == 0 then return nil end
    local seeds = 0
    for _, c in ipairs(crops) do seeds = seeds + c.n end
    local _, free = SF.open(f)
    local word = nil
    if free > 0 then
        -- the old patch again: re-dig what's harvested or dead
        local tiles = {}
        for _, t in ipairs(f.tiles) do
            if t.state == "done" and ST.sq(t.x, t.y, 0) ~= nil then
                local p = plantAt(t.x, t.y, 0)
                if p == nil or p.state == "harvested" or p.state == "destroyed" or (p.isAlive and not p:isAlive()) then
                    t.state = (p ~= nil and p.state == "plow") and "sow" or "plow"
                    tiles[#tiles + 1] = t
                end
            end
        end
        SF.assign(f, tiles, crops)
        word = "The old patch gets dug over and sown again."
    else
        local want = SF.target(ctx, seeds) - #f.tiles
        if want <= 0 then return nil end
        local tiles = SF.pickPlot(ctx.base, want)
        if #tiles == 0 then return nil end
        for _, t in ipairs(tiles) do f.tiles[#f.tiles + 1] = { x = t.x, y = t.y, state = "plow" } end
        local fresh = {}
        for i = #f.tiles - #tiles + 1, #f.tiles do fresh[#fresh + 1] = f.tiles[i] end
        SF.assign(f, fresh, crops)
        SF.stats.plots = SF.stats.plots + 1
        word = "Picked a spot for a vegetable patch; it gets dug and sown with what seed we've got."
    end
    if not (ctx.L.tools or {}).wateringcan then word = word .. " We could do with a watering can." end
    return word
end
ST.addProject({ id = "farm", label = "Dig and sow a patch", setting = "stewardFarm", cue = "food",
    need = function(ctx)
        if #SF.crops(ctx.L) == 0 then return 0 end
        local f = SF.data(ctx.base.id)
        local open, free = SF.open(f)
        if open > 0 then return 0 end
        local seeds = 0
        for _, c in ipairs(SF.crops(ctx.L)) do seeds = seeds + c.n end
        if free == 0 and #f.tiles >= SF.target(ctx, seeds) then return 0 end
        return (ctx.L.foodDays or 99) < ctx.look and 2 or 1
    end,
    run = function(ctx) return SF.run(ctx) end })

----------------------------------------------------------------------------------------------------------------
-- the camp job: dig, then sow (one seed from the store)
----------------------------------------------------------------------------------------------------------------
local function workerOk(uid)
    local r = K.roleOf(uid)
    if r == "farmer" then return true end
    if r ~= "general" then return false end
    local M = K.M()
    if M and fn(M, "cpWithRole") then
        local ok, list = pcall(M.cpWithRole, "farmer", K.player())
        if ok and type(list) == "table" and #list > 0 then return false end -- the Farmer does it
    end
    return true
end
-- a store container holding a seed of this crop (loaded), or nil
function SF.seedSource(base, crop)
    local want = nil
    for item, c in pairs(ST.seedMap()) do if c == crop then want = item end end
    if want == nil then return nil end
    for _, st in ipairs(ST.storesOf(base)) do
        local list = ST.tileContainers(st.x, st.y, st.z)
        for _, inv in ipairs(list or {}) do
            local found = nil
            pcall(function()
                local items = inv:getItems()
                for i = 0, items:size() - 1 do if items:get(i):getFullType() == want then found = items:get(i); break end end
            end)
            if found then return { x = st.x, y = st.y, z = st.z, inv = inv, item = found } end
        end
    end
    return nil
end
local function toolMul(base)
    local L = ST.data().ledger
    return (type(L) == "table" and (L.tools or {}).shovel) and 1 or 2
end
SF.claims = SF.claims or {}
function SF.pick(uid, shell, player, b, now)
    if not ST.on() or set("stewardFarm") == false or ST.dial() <= 0 or sys() == nil then return nil end
    if not workerOk(uid) then return nil end
    local base = ST.base(player)
    if base == nil then return nil end
    local f = SF.data(base.id)
    for _, t in ipairs(f.tiles) do
        local key = t.x .. "," .. t.y
        local claim = SF.claims[key]
        if (t.state == "plow" or t.state == "sow") and (claim == nil or claim == uid) and ST.sq(t.x, t.y, 0) ~= nil then
            if ST.playerNear(t.x, t.y, 10) then SF.stats.blocked = SF.stats.blocked + 1
            elseif t.state == "plow" then
                SF.claims[key] = uid
                return { key = "sfarm:" .. key, tile = t, step = "dig", anim = "search_low", mul = toolMul(base) }
            elseif t.crop then
                local src = SF.seedSource(base, t.crop)
                if src then
                    SF.claims[key] = uid
                    return { key = "sfarm:" .. key, tile = t, step = "take", src = { x = src.x, y = src.y, z = src.z }, anim = "search_mid" }
                end
            end
        end
    end
    return nil
end
function SF.release(j)
    if j and j.tile then local key = j.tile.x .. "," .. j.tile.y; SF.claims[key] = nil end
end
function SF.skill(uid)
    local M = K.M()
    local f = 1
    if M and fn(M, "cpFit") then local ok, v = pcall(M.cpFit, uid, "farmer"); if ok and tonumber(v) then f = tonumber(v) end end
    return math.max(0, math.min(8, math.floor((f - 0.3) / 1.3 * 8 + 0.5)))
end
function SF.runJob(j, uid, shell, player)
    local t = j.tile
    local base = ST.base(player)
    if t == nil or base == nil then return "fail" end
    if j.step == "dig" then
        local sq = ST.sq(t.x, t.y, 0)
        if sq == nil or not SF.diggable(sq) then t.state = "bad"; SF.release(j); return "fail" end
        local s = sys()
        local ok = pcall(function() s:plow(sq) end)
        if not ok then SF.release(j); return "fail" end
        pcall(function() addSound(shell, t.x, t.y, 0, 10, 1) end)
        t.state = "sow"
        SF.stats.plowed = SF.stats.plowed + 1
        SF.release(j)
        return "done"
    elseif j.step == "take" then
        local src = SF.seedSource(base, t.crop)
        if src == nil then SF.release(j); return "fail" end
        local took = pcall(function() src.inv:Remove(src.item) end)
        if not took then SF.release(j); return "fail" end
        pcall(function() sendRemoveItemFromContainer(src.inv, src.item) end)
        SF.stats.seedsTaken = SF.stats.seedsTaken + 1
        j.seed = t.crop
        j.step = "sow"
        return "next"
    elseif j.step == "sow" then
        local p = plantAt(t.x, t.y, 0)
        if p == nil or p.state ~= "plow" then t.state = "plow"; SF.release(j); return "fail" end
        local ok = pcall(function() p:seed(j.seed, SF.skill(uid)) end)
        if not ok then SF.release(j); return "fail" end
        local f = SF.data(base.id)
        f.last[t.x .. "," .. t.y] = j.seed
        t.state = "done"
        SF.stats.sown = SF.stats.sown + 1
        SF.release(j)
        return "done"
    end
    return "fail"
end
SF.JOB = { kind = "stewardFarm", order = 6,
    pick = function(...) return SF.pick(...) end,
    spot = function(j) if j.step == "take" then return j.src end; return { x = j.tile.x, y = j.tile.y, z = 0 } end,
    ms = function(j)
        if j.step == "dig" then return math.max(1, num("stewardPlowSec")) * 1000 * (j.mul or 1) end
        if j.step == "take" then return 1500 end
        return math.max(1, num("stewardSowSec")) * 1000
    end,
    run = function(j, uid, shell, player) return SF.runJob(j, uid, shell, player) end,
    release = function(j) SF.release(j) end }

----------------------------------------------------------------------------------------------------------------
-- H5 water: barrels at the base (the ledger counts them), a collector plan when short, the farm's water spot
----------------------------------------------------------------------------------------------------------------
-- objects holding water around the base's buildings: { { x, y, z, amt } }
function SF.waterObjects(base)
    local box = ST.box(base)
    if box == nil then return {} end
    local main = LA.mainArea(base) or box
    local mx, my = math.floor((main.x1 + main.x2) / 2), math.floor((main.y1 + main.y2) / 2)
    local r = { x1 = math.max(box.x1, mx - 40), y1 = math.max(box.y1, my - 40), x2 = math.min(box.x2, mx + 40), y2 = math.min(box.y2, my + 40) }
    local out = {}
    for x = r.x1, r.x2 do
        for y = r.y1, r.y2 do
            local sq = ST.sq(x, y, 0)
            if sq then
                pcall(function()
                    local objs = sq:getObjects()
                    for i = 0, objs:size() - 1 do
                        local o = objs:get(i)
                        local cap = 0
                        pcall(function() cap = tonumber(o:getFluidCapacity()) or 0 end)
                        if cap > 0 and o:getContainer() == nil then
                            local a = 0
                            pcall(function() a = tonumber(o:getFluidAmount()) or 0 end)
                            out[#out + 1] = { x = x, y = y, z = 0, amt = a, cap = cap }
                        end
                    end
                end)
            end
        end
    end
    return out
end
-- the ledger: barrels' water on top of the stores' (kept per base: unloaded = the last count)
function SF.reader(L, base, player)
    if set("stewardWater") == false or base == nil then return end
    local d = ST.data()
    d.barrels = type(d.barrels) == "table" and d.barrels or {}
    local box = ST.box(base)
    local loaded = box and ST.sq(math.floor((box.x1 + box.x2) / 2), math.floor((box.y1 + box.y2) / 2), 0) ~= nil
    if loaded then
        local list = SF.waterObjects(base)
        local amt = 0
        for _, w in ipairs(list) do amt = amt + w.amt end
        d.barrels[base.id] = { n = #list, amt = amt, first = list[1] and { x = list[1].x, y = list[1].y, z = 0 } or nil }
    end
    local b = d.barrels[base.id]
    if type(b) == "table" then
        L.barrels = b.n
        L.water = (L.water or 0) + (tonumber(b.amt) or 0)
        L.waterDays = L.water / math.max(0.1, ST.num("stewardWaterPerDay") * math.max(1, L.people or 1))
    end
end
ST.addReader(SF.reader)
-- a free outdoor tile near the patch (else near the house) for a collector
function SF.collectorSpot(base)
    local f = SF.data(base.id)
    local box = ST.box(base)
    local near = f.tiles[1] or nil
    local main = LA.mainArea(base) or box
    local cx, cy = near and near.x or math.floor((main.x1 + main.x2) / 2), near and near.y or main.y2 + 2
    local best, bd = nil, nil
    for x = math.max(box.x1 + 1, cx - 8), math.min(box.x2 - 1, cx + 8) do
        for y = math.max(box.y1 + 1, cy - 8), math.min(box.y2 - 1, cy + 8) do
            local sq = ST.sq(x, y, 0)
            local onPlot = false
            for _, t in ipairs(f.tiles) do if t.x == x and t.y == y then onPlot = true end end
            if sq and not onPlot and G.at(x, y, 0) == nil then
                local ok = false
                pcall(function()
                    local n = 0
                    local floor = sq:getFloor()
                    local objs = sq:getObjects()
                    for i = 0, objs:size() - 1 do if objs:get(i) ~= floor then n = n + 1 end end
                    ok = n == 0 and sq:isOutside()
                end)
                if ok then
                    local dd = K.d2(x, y, cx, cy)
                    if bd == nil or dd < bd then best, bd = { x = x, y = y, z = 0 }, dd end
                end
            end
        end
    end
    return best
end
function SF.water(ctx)
    local d = ctx.data
    local M = K.M()
    local b = type(d.barrels) == "table" and d.barrels[ctx.base.id] or nil
    -- our farmer's water spot: the first barrel, if you marked none
    if M and fn(M, "cpFarmData") and type(b) == "table" and b.first and M.cpFarmData().water == nil then
        M.cpFarmData().water = { x = b.first.x, y = b.first.y, z = 0 }
        LA.marks(ctx.base.id).water = true
        SF.stats.waterMarked = SF.stats.waterMarked + 1
        ST.report("The farm waters from the rain barrel now.")
    end
    -- a collector plan (one at a time)
    local f = SF.data(ctx.base.id)
    if f.collector and G.byId(f.collector) ~= nil then return nil end
    f.collector = nil
    if type(ALifeStewardStorage) == "table" and fn(ALifeStewardStorage, "canBuild") then
        ST.watch({ "Base.Plank", "Base.Nails", "Base.Garbagebag" })
        local ok, miss = ALifeStewardStorage.canBuild("e:RainCollector", ctx.L, ALifeStewardStorage.bestBuilder(ctx.player))
        if not ok then
            return miss and ("We need to catch rain water, but we're short of " .. string.lower(G.itemWord(miss)) .. ".") or nil
        end
        if not ALifeStewardStorage.ensureType("e:RainCollector") then return nil end
    end
    local spot = SF.collectorSpot(ctx.base)
    if spot == nil then return nil end
    local plan = G.placeAs(ctx.uid, { type = "e:RainCollector", x = spot.x, y = spot.y, z = 0, nSprite = 1 }, ST.box(ctx.base))
    if plan == nil then return nil end
    f.collector = plan.id
    SF.stats.collectors = SF.stats.collectors + 1
    return "Planned a rain collector by the patch."
end
ST.addProject({ id = "water", label = "See to water", setting = "stewardWater", cue = "water",
    need = function(ctx)
        local L = ctx.L
        local M = K.M()
        local b = type(ctx.data.barrels) == "table" and ctx.data.barrels[ctx.base.id] or nil
        local noSpot = M and fn(M, "cpFarmData") and M.cpFarmData().water == nil and type(b) == "table" and b.first ~= nil
        if noSpot then return 1 end
        if (L.barrels or 0) == 0 then return 1 end
        if (L.waterDays or 99) < num("stewardWaterDays") then return (L.waterDays or 0) < 1 and 3 or 2 end
        return 0
    end,
    run = function(ctx) return SF.water(ctx) end })

function SF.install()
    if not SF._job then SF._job = K.addJob(SF.JOB) end
    return SF._job == true
end
pcall(SF.install)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        pcall(SF.install)
        log("ready v" .. SF.VERSION .. ": farming from scratch (" .. (set("stewardFarm") ~= false and "on" or "off") .. "), water (" .. (set("stewardWater") ~= false and "on" or "off")
            .. "), farming system " .. (sys() and "found" or "not here")
            .. ", dirt check: " .. (type(ISShovelGroundCursor) == "table" and type(ISShovelGroundCursor.GetDirtGravelSand) == "function" and "cursor" or "missing (no plots)"))
    end)
end
return SF
