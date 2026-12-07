-- A-Life NPC Overhaul pre-1.0: STORAGE GROWS (docs/PLAN-STEWARD.md H3, Joe's add). World side.
-- A kind of store packed past stewardStoreFull, or a kind that matters with no store at all: the Steward plans a new
-- container (a ghost build plan, the same queue you place yours in; the camp's builders build it from real materials).
--   * WHAT: by the job and by what the camp can build (recipe skill, materials in the stores): weapons, ammo and meds
--     get a small metal locker when the camp can weld one, else a wooden crate; food, tools, clothes and materials get
--     a wooden crate, a metal crate when there's sheet metal and no planks. Free-standing ones only (shelves need a
--     wall, and their wall rule needs the build cursor). Nothing the camp can build: they say what they need instead.
--   * WHERE: a free floor tile in that store's room (a room that fits the kind when there is none), not next to a door,
--     against the room's edge when it can. Never on a tile you planned or built on.
--   * THEN: once built, the new container is marked as that kind's store (the layout's own mark: your marks still win).
--   * LIMIT: stewardStoreMax containers of a kind the Steward builds, one plan of a kind at a time, stops when there's
--     no free floor left.
-- Unverified (left out): carrying fridges / shelves home from derelict houses (an NPC moving a moveable).
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardStorage")
require "ALifeNPCOverhaul/ALifeSteward"
require "ALifeNPCOverhaul/ALifeStewardLayout"
require "ALifeNPCOverhaul/ALifeGhostBuild"
local ST, LA, G = ALifeSteward, ALifeStewardLayout, ALifeGhostBuild
local K = ALifeCampKit
if type(ST) ~= "table" or type(LA) ~= "table" or type(G) ~= "table" then return end
ALifeStewardStorage = ALifeStewardStorage or {}
local SS = ALifeStewardStorage
local TAG = "[ALifeStewardStorage]"
SS.VERSION = ALifeSide.MOD_VERSION
SS.DEFAULTS = {
    stewardStorage = true,  -- the Steward plans new storage when a store fills up
    stewardStoreFull = 85,  -- how full (percent) a kind of store gets before they plan another
    stewardStoreMax = 6,    -- most containers of one kind the Steward builds
}
K.reg(SS.DEFAULTS, {
    { "stewardStorage", "Steward: plans new storage (crates, lockers) when a store fills up" },
    { "stewardStoreFull", "Steward: how full a store gets before they plan another (percent)", { 70, 85, 95 } },
    { "stewardStoreMax", "Steward: most containers of one kind they build", { 2, 4, 6, 10 } },
}, "Your camp and base")
local function set(k) return K.set(SS.DEFAULTS, k) end
local function num(k) return K.num(SS.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
SS.stats = SS.stats or { planned = 0, built = 0, short = 0, noRoom = 0 }

-- what to build for a kind, best first (G type ids: vanilla build entities)
SS.BUILD = {
    weapons = { "e:Metal_LockerSmall_Lvl1", "e:Wood_Crate_Lvl1" }, ammo = { "e:Metal_LockerSmall_Lvl1", "e:Wood_Crate_Lvl1" },
    medical = { "e:Metal_LockerSmall_Lvl1", "e:Wood_Crate_Lvl1" },
    food = { "e:Wood_Crate_Lvl1", "e:Metal_Crate_Lvl1" }, tools = { "e:Wood_Crate_Lvl1", "e:Metal_Crate_Lvl1" },
    clothing = { "e:Wood_Crate_Lvl1", "e:Metal_Crate_Lvl1" }, materials = { "e:Wood_Crate_Lvl1", "e:Metal_Crate_Lvl1" },
}
SS.ROOM_FOR = { food = { "kitchen", "pantry" }, tools = { "garage", "shed", "workshop" }, materials = { "garage", "storage", "shed" },
    medical = { "bathroom", "medical" }, clothing = { "bedroom", "closet" }, weapons = { "garage", "storage" }, ammo = { "garage", "storage" } }
SS.MUST = { food = true, materials = true, tools = true, medical = true } -- a camp with none of these gets one
SS.WORD = { weapons = "weapons", ammo = "ammo", medical = "medicine", food = "food", tools = "tools", clothing = "clothes", materials = "materials" }
-- every item type those recipes take: counted in the ledger
function SS.watchAll()
    for _, list in pairs(SS.BUILD) do
        for _, id in ipairs(list) do
            local name = string.sub(id, 3)
            local c = G.costOf(name)
            for _, e in ipairs(c and c.items or {}) do ST.watch(e.types) end
            for _, t in ipairs(c and c.tools or {}) do ST.watch(t) end
        end
    end
end

-- the build type for a vanilla entity: the catalog's (G.loadCatalog), else one stage from the 42.21 recipe we keep
-- (G.FALLBACK) so a plan can still be made before the catalog has loaded (or where it can't: no build menu here)
function SS.ensureType(id)
    if G.typeOf(id) ~= nil then return true end
    local name = string.sub(id, 3)
    if G.FALLBACK[name] == nil then return false end
    return G.register({ id = id, label = string.gsub(name, "_", " "), word = string.lower(string.gsub(name, "_Lvl%d", "")), cat = "Furniture",
        stages = { name }, entity = true })
end
-- can the camp build this (skill of its best builder, every material in the stores)? true | false, what's short
function SS.canBuild(id, L, skill)
    local c = G.costOf(string.sub(id, 3))
    if c == nil or c.unsupported then return false, nil end
    if c.skill and (tonumber(c.skill[2]) or 0) > (skill or 0) then return false, nil end
    local items = type(L) == "table" and L.items or {}
    for _, e in ipairs(c.items or {}) do
        local have = 0
        for _, t in ipairs(e.types) do have = have + (tonumber(items[t]) or 0) end
        local need = e.uses and 1 or e.n
        if have < need then return false, e.types[1] end
    end
    for _, tl in ipairs(c.tools or {}) do
        local have = false
        for _, t in ipairs(tl) do if (tonumber(items[t]) or 0) > 0 then have = true end end
        if not have and not (L.tools or {}).hammer then return false, tl[1] end
    end
    return true
end
function SS.bestBuilder(player)
    local best = 0
    for _, uid in ipairs(ST.people(player)) do
        if type(ALifeGhost) == "table" and fn(ALifeGhost, "skillOf") then
            local ok, s = pcall(ALifeGhost.skillOf, uid)
            if ok and tonumber(s) and s > best then best = s end
        end
    end
    return best
end

-- a free floor tile in a room (or a rectangle) for a new container
local function isDoor(o)
    local yes = false
    pcall(function() yes = instanceof(o, "IsoDoor") end)
    if not yes then pcall(function() yes = o:getProperties():Is(IsoFlagType.DoorWallN) or o:getProperties():Is(IsoFlagType.DoorWallW) end) end
    return yes == true
end
-- anything on the square besides its floor (a fridge, a wall, a bush): not free
local function objCount(sq)
    local n = 0
    pcall(function()
        local floor = sq:getFloor()
        local objs = sq:getObjects()
        for i = 0, objs:size() - 1 do if objs:get(i) ~= floor then n = n + 1 end end
    end)
    return n
end
local function doorNear(x, y, z)
    for _, dxy in ipairs({ { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local s = ST.sq(x + dxy[1], y + dxy[2], z)
        if s then
            local hit = false
            pcall(function() local objs = s:getObjects(); for i = 0, objs:size() - 1 do if isDoor(objs:get(i)) then hit = true end end end)
            if hit then return true end
        end
    end
    return false
end
function SS.freeTile(r, z)
    local best, bs = nil, nil
    for x = r.x1, r.x2 do
        for y = r.y1, r.y2 do
            local sq = ST.sq(x, y, z)
            if sq and objCount(sq) == 0 and G.at(x, y, z) == nil and not doorNear(x, y, z) and not LA.isPrivate(x, y, z) then
                local free = true
                pcall(function() if sq.isFree then free = sq:isFree(false) ~= false end end)
                if free then
                    local edge = (x == r.x1 or x == r.x2 or y == r.y1 or y == r.y2) and 0 or 1
                    local s = edge * 1000 + (x - r.x1) * 31 + (y - r.y1)
                    if bs == nil or s < bs then best, bs = { x = x, y = y, z = z }, s end
                end
            end
        end
    end
    return best
end
-- where the new container for kind goes: the room of a store of that kind, else a room that fits, else the main house
function SS.spot(base, kind)
    for _, st in ipairs(ST.storesOf(base, kind)) do
        local sq = ST.sq(st.x, st.y, st.z)
        local r = sq and LA.roomBox(sq) or nil
        if r then local t = SS.freeTile(r, r.z or 0); if t then return t end end
    end
    local main = LA.mainArea(base)
    if main then
        -- a room that fits the kind, inside the main house
        local seen = {}
        for x = main.x1, main.x2 do
            for y = main.y1, main.y2 do
                local sq = ST.sq(x, y, 0)
                local name = sq and LA.roomName(sq) or nil
                if name and not seen[name] then
                    for _, want in ipairs(SS.ROOM_FOR[kind] or {}) do
                        if string.find(name, want, 1, true) then
                            seen[name] = true
                            local r = LA.roomBox(sq)
                            local t = r and SS.freeTile(r, 0) or nil
                            if t then return t end
                        end
                    end
                end
            end
        end
        return SS.freeTile(main, 0)
    end
    return nil
end

-- the kinds that want more room: { kind = score }
function SS.wants(ctx)
    local out = {}
    local L = ctx.L
    local full = num("stewardStoreFull")
    for kind in pairs(SS.BUILD) do
        local st = L.stores[kind]
        if st and (st.pct or 0) >= full then out[kind] = 2
        elseif st == nil and SS.MUST[kind] then out[kind] = 1 end
    end
    return out
end
local function built(ctx, kind)
    local d = ctx.data
    d.storage = type(d.storage) == "table" and d.storage or {}
    local row = d.storage[ctx.base.id]
    if type(row) ~= "table" then row = { built = {}, plans = {} }; d.storage[ctx.base.id] = row end
    row.built = type(row.built) == "table" and row.built or {}
    row.plans = type(row.plans) == "table" and row.plans or {}
    return row
end
-- plan one container for the neediest kind. Returns a report line or nil.
function SS.run(ctx)
    local wants = SS.wants(ctx)
    local row = built(ctx, nil)
    local order = {}
    for kind, s in pairs(wants) do order[#order + 1] = { k = kind, s = s } end
    table.sort(order, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.k < b.k end)
    local skill = SS.bestBuilder(ctx.player)
    local box = ST.box(ctx.base)
    local short = nil
    for _, o in ipairs(order) do
        local kind = o.k
        local planned = false
        for _, p in pairs(row.plans) do if p.kind == kind then planned = true end end
        if not planned and (tonumber(row.built[kind]) or 0) < num("stewardStoreMax") then
            local pick = nil
            for _, id in ipairs(SS.BUILD[kind]) do
                local ok, miss = SS.canBuild(id, ctx.L, skill)
                if ok and SS.ensureType(id) then pick = id; break end
                if miss then short = miss end -- (the plainest one last: what it lacks is what they ask for)
            end
            if pick then
                local t = SS.spot(ctx.base, kind)
                if t == nil then
                    SS.stats.noRoom = SS.stats.noRoom + 1
                else
                    local plan, why = G.placeAs(ctx.uid, { type = pick, x = t.x, y = t.y, z = t.z, nSprite = 1 }, box)
                    if plan then
                        row.plans[plan.id] = { kind = kind, x = t.x, y = t.y, z = t.z, type = pick }
                        SS.stats.planned = SS.stats.planned + 1
                        local what = string.find(pick, "Locker", 1, true) and "a locker" or (string.find(pick, "Metal", 1, true) and "a metal crate" or "a crate")
                        return "Planned " .. what .. " for the " .. SS.WORD[kind] .. ", the old one's packed."
                    end
                end
            end
        end
    end
    if short then
        SS.stats.short = SS.stats.short + 1
        return "We need more room for the stores, but nothing to build it with (" .. string.lower(G.itemWord(short)) .. ")."
    end
    return nil
end
-- built plans: their container becomes that kind's store (a plan you cancelled is just forgotten)
function SS.check(player)
    local base = ST.base(player)
    if base == nil then return 0 end
    local d = ST.data()
    local row = type(d.storage) == "table" and d.storage[base.id] or nil
    if type(row) ~= "table" or type(row.plans) ~= "table" then return 0 end
    local n = 0
    for id, p in pairs(row.plans) do
        if G.byId(id) == nil then
            local sq = ST.sq(p.x, p.y, p.z)
            if sq ~= nil then
                local hasC = false
                pcall(function() local objs = sq:getObjects(); for i = 0, objs:size() - 1 do if objs:get(i):getContainer() ~= nil then hasC = true end end end)
                if hasC and LA.mark(player, base, p.x, p.y, p.z, p.kind) then
                    row.built[p.kind] = (tonumber(row.built[p.kind]) or 0) + 1
                    SS.stats.built = SS.stats.built + 1
                    n = n + 1
                    ST.report("The new " .. SS.WORD[p.kind] .. " store is built and in use.")
                end
                row.plans[id] = nil
            end
        end
    end
    return n
end

ST.addProject({ id = "storage", label = "Build more storage", setting = "stewardStorage", cue = "storage",
    need = function(ctx)
        local best = 0
        for _, s in pairs(SS.wants(ctx)) do if s > best then best = s end end
        return best
    end,
    run = function(ctx) return SS.run(ctx) end })
K.hourly(TAG, function(p) if ST.on() and set("stewardStorage") ~= false then pcall(SS.check, p) end end)

pcall(SS.watchAll)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        pcall(SS.watchAll)
        log("ready v" .. SS.VERSION .. ": storage grows (" .. (set("stewardStorage") ~= false and "on" or "off") .. ", plans at " .. num("stewardStoreFull") .. " full)")
    end)
end
return SS
