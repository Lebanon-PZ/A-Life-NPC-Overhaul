-- A-Life NPC Overhaul pre-1.0: BUILDING PREFERENCES (docs/PLAN-BUILDING-PREFS.md, Joe's picks Dec 5 2026).
-- NPC groups pick buildings that fit who they are. Traders take a store, warbands a police station or gun store,
-- farmers a barn, the faithful a church, medics a clinic, slavers (dark content only) a prison.
--   B1 weights: every group leans a little toward every kind of place (faction name, leader and crew personas and
--      backgrounds, later its trade and creed). Nobody is forced into one kind: a plain group leans weakly everywhere
--      and still picks a house.
--   B2 fit: matching rooms (the game's own room names, meta grid: works on unloaded cells and vanilla-named map mods)
--      add points to the house score (founding, nomads). A strong leaning beats the town penalty. The building also
--      nudges the weekly trade pick (+bpTradeNudge).
--   B3 far moves: a settled group that heard of a much better fitting place walks there by road (the nomad road,
--      real travel time), at most once every bpMoveDays, never near a player, never onto a player's base.
--   B4 big sites: prisons, malls, big stations. They claim one wing (a block of real rooms up to bpWingArea tiles) as
--      their haven; the rest of the building is theirs too (no other group moves in). Moving in = clearing the dead
--      inside, a real fight off screen: people can die, a bad clearing sends them running.
--   B5 rivals: two groups after one place. Warbands / raiders fight for it (a grudge the brain turns into real war
--      parties); others take the next best and hold a grudge.
--   B6 player marks: tag a building market / stronghold / farm / church / clinic / school / workshop (map mods with odd
--      room names). Admin or the player whose claim it is (client menu: ALifeBuildPrefsMenu.lua).
-- Cues: base names from the place ("the Red Gigamart"), the base's history, world chronicle + radio when a group
-- takes a place. Your own camp gets no perks (Joe: NPC groups only).
-- World side (server in MP). Nothing spawns: the perks are behaviour on top of what is really in the building.
-- Unverified on 42.21 in game: map room names per building type (checked against vanilla Distributions.lua keys);
-- whether A-Life's haven life copes with a wing haven inside a huge building (a wing is under our own maxArea).
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("world", "ALifeBuildPrefs")
require "ALifeLLMTalk/ALifeLLMTalk_Main"
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local M = ALifeLLMTalk
local K = ALifeCampKit
if type(M) ~= "table" or type(K) ~= "table" then return end

ALifeBuildPrefs = ALifeBuildPrefs or {}
local BP = ALifeBuildPrefs
local TAG = "[ALifeBuildPrefs]"
local fn, clamp, d2, hash = K.fn, K.clamp, K.d2, K.hash
local function hours() return K.hours() end
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function log(msg) if M.log then M.log("buildprefs: " .. tostring(msg)) end end
local function event(b, text, kind) if fn(M, "nbEvent") then pcall(M.nbEvent, b, text, kind or "place") end end

----------------------------------------------------------------------------------------------------------------
-- settings (rule 2: fileKeys at LOAD)
----------------------------------------------------------------------------------------------------------------
BP.DEFAULTS = {
    bpOn = true,            -- groups pick buildings that fit who they are
    bpStrength = 100,       -- percent: how much the fit counts (0 = off)
    bpTraders = true, bpSlavers = true, bpWarband = true, bpFarmers = true, bpCrafters = true, bpFaithful = true,
    bpOpen = true, bpMedics = true,
    bpRoomCap = 3,          -- matching rooms counted per kind of place
    bpPoints = 15,          -- points per matching room at a full leaning (a house scores about 40 with rooms, size, country)
    bpTradeNudge = 2,       -- the building pushes the weekly trade pick this much
    bpTravel = true,        -- settled groups move to a much better fitting place by road
    bpTravelMax = 1500,     -- tiles: the farthest they look and walk
    bpMoveDays = 14,        -- days between moves (founding counts as one)
    bpMinCrew = 3,          -- people it takes to move for a better place
    bpMinMorale = 45,       -- morale it takes to pack up and go
    bpBetter = 10,          -- points a far place must beat home by (after its distance)
    bpRescanDays = 3,       -- days between looks around for a better place
    bpProbesPerPass = 6,    -- map look-ups per pass (one group per pass, every ten minutes)
    bpBig = true,           -- big sites (prison, mall, big station): claim a wing
    bpBigMaxArea = 4000,    -- tiles: the biggest building a group takes a wing of
    bpBigMinCrew = 6,       -- people it takes to go for a big site
    bpWingArea = 500,       -- tiles: the most a wing covers (under the base size cap)
    bpClearing = true,      -- moving into a big site means clearing the dead inside (people can die)
    bpClearDeadly = 100,    -- percent: how deadly clearing is
    bpClearTiles = 60,      -- tiles of building per dead inside (Normal population)
    bpClearRetreat = 50,    -- percent of the group lost before they give the place up
    bpRivals = true,        -- groups after the same place: warbands fight, others settle for less and hold a grudge
    bpMarks = true,         -- players can mark a building (market, stronghold, farm ...) for map mods
    bpNews = true,          -- word (chronicle, radio) when a group takes a place
}
BP.ROWS = {
    { "bpOn", "Places: groups pick buildings that fit who they are (traders a store, warbands a police station ...)" },
    { "bpStrength", "Places: how much the fit counts (percent)", { 0, 50, 100, 150, 200 } },
    { "bpTraders", "Places: traders pull to stores and gas stations" },
    { "bpSlavers", "Places: slavers pull to prisons and police cells (dark content only)" },
    { "bpWarband", "Places: warbands pull to police stations, gun stores, army posts" },
    { "bpFarmers", "Places: farmers pull to barns, farms, greenhouses" },
    { "bpCrafters", "Places: crafters pull to warehouses, mechanics, factories" },
    { "bpFaithful", "Places: the faithful pull to churches" },
    { "bpOpen", "Places: open groups pull to schools and motels" },
    { "bpMedics", "Places: medics pull to clinics, pharmacies, hospitals" },
    { "bpRoomCap", "Places: matching rooms counted per kind of place", { 1, 2, 3, 5 } },
    { "bpPoints", "Places: points per matching room", { 8, 12, 15, 20 } },
    { "bpTradeNudge", "Places: how much the building pushes a group's trade", { 0, 1, 2, 4 } },
    { "bpTravel", "Places: settled groups move by road to a much better fitting place" },
    { "bpTravelMax", "Places: farthest a group moves for a better place (tiles)", { 500, 1000, 1500, 2500 } },
    { "bpMoveDays", "Places: days between moves", { 7, 14, 30 } },
    { "bpMinCrew", "Places: people it takes to move for a better place", { 2, 3, 5 } },
    { "bpMinMorale", "Places: morale it takes to move", { 30, 45, 60 } },
    { "bpBetter", "Places: how much better a far place must be", { 5, 10, 20, 35 } },
    { "bpRescanDays", "Places: days between looks around for a better place", { 1, 3, 7 } },
    { "bpProbesPerPass", "Places: map look-ups per pass (performance)", { 3, 6, 12 } },
    { "bpBig", "Places: big sites (prison, mall, big station): groups claim a wing" },
    { "bpBigMaxArea", "Places: biggest building a group takes a wing of (tiles)", { 2000, 4000, 8000 } },
    { "bpBigMinCrew", "Places: people it takes to go for a big site", { 4, 6, 8 } },
    { "bpWingArea", "Places: most a wing covers (tiles)", { 300, 500, 600 } },
    { "bpClearing", "Places: moving into a big site means clearing the dead inside (people can die)" },
    { "bpClearDeadly", "Places: how deadly clearing is (percent)", { 50, 100, 150 } },
    { "bpClearTiles", "Places: tiles of building per dead inside", { 30, 60, 120 } },
    { "bpClearRetreat", "Places: share of a group lost before they give up the place (percent)", { 30, 50, 75 } },
    { "bpRivals", "Places: groups after the same place fight (warbands) or settle for less with a grudge" },
    { "bpMarks", "Places: players can mark a building as market, stronghold, farm ... (admin or your own claim)" },
    { "bpNews", "Places: word on the radio and in the chronicle when a group takes a place" },
}
K.reg(BP.DEFAULTS, BP.ROWS, "Groups, trade and the world")
local function set(k) return K.set(BP.DEFAULTS, k) end
local function num(k) return K.num(BP.DEFAULTS, k) end
local function flag(k) return set(k) ~= false end
function BP.on() return flag("bpOn") and num("bpStrength") > 0 and M.settings.npcBases ~= false end

BP.stats = BP.stats or { weights = 0, fits = 0, scans = 0, probes = 0, wants = 0, moves = 0, big = 0, clears = 0, clearDead = 0,
    retreats = 0, rivalsFight = 0, rivalsYield = 0, marks = 0 }
local S = BP.stats

----------------------------------------------------------------------------------------------------------------
-- the table: kinds of place, the room words that make one (vanilla Distributions.lua room keys, substring match)
----------------------------------------------------------------------------------------------------------------
BP.PULLS = { "traders", "slavers", "warband", "farmers", "crafters", "faithful", "open", "medics" }
BP.KEY = { traders = "bpTraders", slavers = "bpSlavers", warband = "bpWarband", farmers = "bpFarmers", crafters = "bpCrafters",
    faithful = "bpFaithful", open = "bpOpen", medics = "bpMedics" }
BP.ROOMS = {
    traders = { "grocery", "gigamart", "generalstore", "conveniencestore", "cornerstore", "departmentstore", "gasstore", "grocerstand", "liquorstore" },
    slavers = { "prison", "policelocker" },
    warband = { "police", "gunstore", "army", "security" },
    farmers = { "barn", "farm", "greenhouse", "gardenstore" },
    crafters = { "warehouse", "mechanic", "factory", "toolstore", "masonry" },
    faithful = { "church" },
    open = { "classroom", "school", "motel" },
    medics = { "medical", "hospital", "pharmacy", "medicine" },
}
BP.WHY = { traders = "a store to trade from", slavers = "cells to hold people", warband = "a place built for guns",
    farmers = "land and barns to work", crafters = "a workshop", faithful = "a church", open = "room for newcomers", medics = "a clinic" }
BP.PLACE = { traders = "store", slavers = "prison", warband = "station", farmers = "farm", crafters = "workshop", faithful = "church",
    open = "school", medics = "clinic" }
-- B6 marks: the word a player picks -> the kind of place
BP.MARKS = { market = "traders", stronghold = "warband", farm = "farmers", workshop = "crafters", church = "faithful",
    school = "open", clinic = "medics", prison = "slavers" }
BP.MARK_ORDER = { "market", "stronghold", "farm", "workshop", "church", "school", "clinic", "prison" }
-- base names (cues): appended to the base namer's table, specific first
BP.FEATURES = { { "prison", "Prison" }, { "gigamart", "Gigamart" }, { "gunstore", "Gun Shop" }, { "hospital", "Hospital" },
    { "pharmacy", "Pharmacy" }, { "army", "Army Post" }, { "factory", "Factory" }, { "mechanic", "Garage" } }

local function pullOn(p)
    if not flag(BP.KEY[p]) then return false end
    if p == "slavers" and M.settings.darkContent ~= true then return false end
    return true
end
-- room name lists -> matching rooms per kind
function BP.roomCounts(names)
    local c = {}
    for _, p in ipairs(BP.PULLS) do c[p] = 0 end
    for _, n in ipairs(names or {}) do
        n = string.lower(tostring(n))
        for _, p in ipairs(BP.PULLS) do
            for _, w in ipairs(BP.ROOMS[p]) do if string.find(n, w, 1, true) then c[p] = c[p] + 1; break end end
        end
    end
    return c
end

----------------------------------------------------------------------------------------------------------------
-- B1 weights
----------------------------------------------------------------------------------------------------------------
BP.FAC = { -- faction id words: a group-wide lean
    { "trader", "traders", 0.6 }, { "merchant", "traders", 0.6 }, { "caravan", "traders", 0.4 },
    { "raider", "warband", 0.6 }, { "bandit", "warband", 0.6 }, { "gang", "warband", 0.5 }, { "biker", "warband", 0.4 },
    { "raider", "slavers", 0.3 }, { "gang", "slavers", 0.3 },
    { "army", "warband", 0.4 }, { "military", "warband", 0.4 }, { "police", "warband", 0.3 },
    { "cult", "faithful", 0.6 }, { "church", "faithful", 0.6 }, { "faith", "faithful", 0.5 }, { "pilgrim", "faithful", 0.4 },
    { "farm", "farmers", 0.5 }, { "ranch", "farmers", 0.5 }, { "medic", "medics", 0.5 }, { "doctor", "medics", 0.5 },
}
-- persona backgrounds (our PersonaData keys) not covered by the camp role tables
BP.BG = {
    traders = { clerk = 1, salesman = 1, trucker = 0.6, smuggler = 0.8, bootlegger = 0.6, conman = 0.3 },
    faithful = { pastor = 1, churchlady = 1, chaplain = 1 },
    open = { teacher = 1, student = 0.5, homemaker = 0.3 },
    slavers = { debtcollector = 0.6, tollboss = 0.8, shotcaller = 0.5, mobster = 0.5, gangbanger = 0.4 },
}
BP.CREED = { raiders = { warband = 0.4, slavers = 0.2 }, faithful = { faithful = 0.5 }, traders = { traders = 0.5 }, open = { open = 0.4 } }
local function parts(uid)
    local p = nil
    if fn(M, "partsOf") then pcall(function() p = M.partsOf(tostring(uid)) end) end
    if type(p) ~= "table" then return nil, nil end
    local core = type(p.core) == "table" and (p.core.key or p.core.k) or nil
    local bg = type(p.bg) == "table" and (p.bg.key or p.bg.k) or nil
    return core and tostring(core) or nil, bg and tostring(bg) or nil
end
local function personInto(raw, uid, mul)
    local core, bg = parts(uid)
    local P = type(M.dirPersona) == "table" and M.dirPersona or {}
    if core then
        if P.FAITHISH and P.FAITHISH[core] then raw.faithful = raw.faithful + mul end
        if P.KINDISH and P.KINDISH[core] then raw.open = raw.open + 0.7 * mul; raw.medics = raw.medics + 0.2 * mul end
        if P.HARDISH and P.HARDISH[core] then raw.warband = raw.warband + 0.8 * mul; raw.slavers = raw.slavers + 0.5 * mul end
        if P.LEADERISH and P.LEADERISH[core] then raw.warband = raw.warband + 0.3 * mul end
    end
    if bg then
        local R = type(M.cpRoleBg) == "table" and M.cpRoleBg or {}
        raw.farmers = raw.farmers + ((R.farmer or {})[bg] or 0) * mul
        raw.crafters = raw.crafters + ((R.builder or {})[bg] or 0) * mul
        raw.warband = raw.warband + 0.6 * ((R.guard or {})[bg] or 0) * mul
        raw.medics = raw.medics + ((R.medic or {})[bg] or 0) * mul
        for p, t in pairs(BP.BG) do raw[p] = raw[p] + (t[bg] or 0) * mul end
    end
end
-- uids: people (A-Life uids; nil entries = unseen squad members, counted but faceless). opts: faction, leader, trade, creed
function BP.weights(uids, opts)
    opts = opts or {}
    local raw, flat = {}, {}
    for _, p in ipairs(BP.PULLS) do raw[p], flat[p] = 0, 0 end
    local n = 0
    for _, uid in ipairs(uids or {}) do
        n = n + 1
        if uid ~= nil and uid ~= false then personInto(raw, uid, 1) end
    end
    if opts.leader ~= nil then personInto(raw, opts.leader, 1); n = n + 1 end -- the leader counts twice
    n = math.max(1, n + (tonumber(opts.extraN) or 0))
    local fac = string.lower(tostring(opts.faction or ""))
    if fac ~= "" then for _, f in ipairs(BP.FAC) do if string.find(fac, f[1], 1, true) then flat[f[2]] = math.max(flat[f[2]], f[3]) end end end
    if opts.trade and flat[opts.trade] ~= nil then flat[opts.trade] = flat[opts.trade] + 0.5 end
    local cr = opts.creed and BP.CREED[opts.creed] or nil
    if cr then for p, v in pairs(cr) do flat[p] = flat[p] + v end end
    local w = {}
    for _, p in ipairs(BP.PULLS) do
        local v = pullOn(p) and clamp(flat[p] + raw[p] / n, 0, 1) or 0
        if v > 0 then w[p] = math.floor(v * 100 + 0.5) / 100 end
    end
    S.weights = S.weights + 1
    return w
end
-- A-Life member records (founding)
function BP.weightsOf(members, factionId)
    local uids, extra = {}, 0
    for _, r in ipairs(members or {}) do
        if type(r) == "table" and not r.virtual and r.uid ~= nil then uids[#uids + 1] = tostring(r.uid) else extra = extra + 1 end
    end
    local fac = factionId
    if fac == nil and type(members) == "table" and type(members[1]) == "table" then fac = members[1].factionId end
    return BP.weights(uids, { faction = fac, extraN = extra })
end
-- a base: roster + leader + faction + trade + creed (refreshed weekly)
function BP.weightsOfBase(b)
    if type(b) ~= "table" then return {} end
    local uids, extra = {}, 0
    for _, e in pairs(type(b.roster) == "table" and b.roster or {}) do
        if type(e) == "table" and e.u then uids[#uids + 1] = tostring(e.u) else extra = extra + 1 end
    end
    table.sort(uids)
    local d = type(b.dir) == "table" and b.dir or {}
    return BP.weights(uids, { faction = b.faction, leader = b.leader, trade = b.trade, creed = d.creed, extraN = extra })
end
function BP.weightsFor(b)
    if type(b) ~= "table" then return {} end
    if type(b.bpW) ~= "table" then b.bpW = BP.weightsOfBase(b) end
    return b.bpW
end

----------------------------------------------------------------------------------------------------------------
-- B2 fit
----------------------------------------------------------------------------------------------------------------
-- B6 marks: building key ("x1:y1") -> mark word
function BP.marks()
    local st = fn(M, "bucket") and M.bucket("bpMarks") or nil
    if type(st) ~= "table" then BP._marks = BP._marks or {}; return BP._marks end
    return st
end
function BP.markOf(key)
    if not flag("bpMarks") or key == nil then return nil end
    local m = BP.marks()[tostring(key)]
    return (type(m) == "string" and BP.MARKS[m]) and m or nil
end
-- points for a building (room names) and a leaning; also the kind that pulled most and its why word
function BP.fit(names, w, key)
    if not BP.on() or type(w) ~= "table" then return 0, nil, nil end
    local c = BP.roomCounts(names)
    local mark = BP.markOf(key)
    if mark then c[BP.MARKS[mark]] = math.max(c[BP.MARKS[mark]] or 0, num("bpRoomCap")) end
    local cap, per = num("bpRoomCap"), num("bpPoints") * num("bpStrength") / 100
    local pts, best, bv = 0, nil, 0
    for _, p in ipairs(BP.PULLS) do
        local wt = tonumber(w[p]) or 0
        if wt > 0 and (c[p] or 0) > 0 then
            local v = wt * math.min(cap, c[p]) * per
            pts = pts + v
            if v > bv then best, bv = p, v end
        end
    end
    S.fits = S.fits + 1
    return math.floor(pts + 0.5), best and BP.WHY[best] or nil, best
end

----------------------------------------------------------------------------------------------------------------
-- B4 big sites: one wing of real rooms (RoomDef getX/getY/getX2/getY2/getName/getArea: 42.21 jar, javap)
----------------------------------------------------------------------------------------------------------------
local function roomBoxes(def)
    local out = {}
    pcall(function()
        local rooms = def:getRooms()
        for i = 0, math.min(rooms:size(), 80) - 1 do
            pcall(function()
                local r = rooms:get(i)
                local x1, y1, x2, y2 = tonumber(r:getX()), tonumber(r:getY()), tonumber(r:getX2()), tonumber(r:getY2())
                if x1 and y1 and x2 and y2 and x2 > x1 and y2 > y1 then
                    out[#out + 1] = { x1 = x1, y1 = y1, x2 = x2 - 1, y2 = y2 - 1, n = string.lower(tostring(r:getName() or "")) }
                end
            end)
        end
    end)
    return out
end
BP.roomBoxesHook = nil -- harness
-- bounds of a block of rooms, at most bpWingArea tiles, grown from the room that fits the leaning best
function BP.wing(def, pull, maxArea)
    local boxes = BP.roomBoxesHook and BP.roomBoxesHook(def) or roomBoxes(def)
    if #boxes == 0 then return nil end
    maxArea = maxArea or num("bpWingArea")
    local words = pull and BP.ROOMS[pull] or {}
    local seed, sa = nil, -1
    for i, r in ipairs(boxes) do
        local a = (r.x2 - r.x1 + 1) * (r.y2 - r.y1 + 1)
        local hit = false
        for _, w in ipairs(words) do if string.find(r.n, w, 1, true) then hit = true; break end end
        local s = (hit and 100000 or 0) + math.min(a, maxArea) - i * 0.001
        if a <= maxArea and s > sa then seed, sa = r, s end
    end
    if seed == nil then return nil end
    local box = { x1 = seed.x1, y1 = seed.y1, x2 = seed.x2, y2 = seed.y2 }
    local cx, cy = (box.x1 + box.x2) / 2, (box.y1 + box.y2) / 2
    local rest = {}
    for _, r in ipairs(boxes) do if r ~= seed then rest[#rest + 1] = r end end
    table.sort(rest, function(a, b)
        local da, db = d2((a.x1 + a.x2) / 2, (a.y1 + a.y2) / 2, cx, cy), d2((b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2, cx, cy)
        if da ~= db then return da < db end
        return a.x1 * 100000 + a.y1 < b.x1 * 100000 + b.y1
    end)
    for _, r in ipairs(rest) do
        local nb = { x1 = math.min(box.x1, r.x1), y1 = math.min(box.y1, r.y1), x2 = math.max(box.x2, r.x2), y2 = math.max(box.y2, r.y2) }
        if (nb.x2 - nb.x1 + 1) * (nb.y2 - nb.y1 + 1) <= maxArea then box = nb end
    end
    return box
end
-- a building over the base size cap: may this group take a wing of it?
function BP.bigOk(area, crewN, fitPts)
    local cap = (M.nbCfg and M.nbCfg.maxArea) or 600
    if not BP.on() or not flag("bpBig") or area <= cap or area > num("bpBigMaxArea") then return false end
    return (tonumber(crewN) or 0) >= num("bpBigMinCrew") and (tonumber(fitPts) or 0) > 0
end
-- B2 + B4 hook for the house scorer (ALifeLLMTalk_Bases nbHouseScore): points to add and a why word. A big building
-- the group may take a wing of gets its "wrong size" (-100) back and is marked for BP.finish.
function BP.scoreAdd(c, st, crewN, w)
    if not BP.on() or type(c) ~= "table" or type(st) ~= "table" then return 0, nil end
    local fit, why, pull = BP.fit(st.roomNames, w, c.key)
    c.pull = pull
    local cap = (M.nbCfg and M.nbCfg.maxArea) or 600
    if (tonumber(st.area) or 0) > cap then
        if c.big then return fit + 100, why end
        if not BP.bigOk(st.area, crewN, fit) then return 0, nil end
        local def = c.def or (fn(M, "nbDefAt") and M.nbDefAt(c.center.x, c.center.y)) or nil
        local wg = def and BP.wing(def, pull) or nil
        if wg == nil then return 0, nil end
        c.big, c.wing = true, wg
        c.full = { x1 = c.bounds.x1, y1 = c.bounds.y1, x2 = c.bounds.x2, y2 = c.bounds.y2 }
        return fit + 100, why and (why .. ", one wing of a big place") or "one wing of a big place"
    end
    return fit, why
end
-- the chosen candidate: a big site becomes its wing (haven bounds), the whole building kept in c.full
function BP.finish(c)
    if type(c) ~= "table" or not c.big or type(c.wing) ~= "table" or c.finished then return c end
    c.bounds = { x1 = c.wing.x1, y1 = c.wing.y1, x2 = c.wing.x2, y2 = c.wing.y2 }
    c.center = { x = (c.wing.x1 + c.wing.x2) / 2, y = (c.wing.y1 + c.wing.y2) / 2 }
    c.finished = true
    return c
end
-- every active base's whole building (wing havens hold the rest of it too)
function BP.heldBy(bounds, exceptId)
    for _, o in ipairs(fn(M, "nbActive") and M.nbActive() or {}) do
        local f = type(o.bpFull) == "table" and o.bpFull or nil
        if f and o.id ~= exceptId and bounds and f.x1 <= bounds.x2 and f.x2 >= bounds.x1 and f.y1 <= bounds.y2 and f.y2 >= bounds.y1 then return o end
    end
    return nil
end
-- the dead inside: a real fight (off screen, only people nobody can see can die). Returns lost, retreat
function BP.clear(b, members, area, h)
    if not flag("bpClearing") then return 0, false end
    local many, danger = 1, 1
    if type(ALifeDeadWorld) == "table" and fn(ALifeDeadWorld, "read") then
        local ok, w = pcall(ALifeDeadWorld.read)
        if ok and type(w) == "table" then many = tonumber(w.many) or 1 end
    end
    local BR = ALifeBrain
    if type(BR) == "table" and fn(BR, "world") then
        local ok, w = pcall(BR.world)
        if ok and type(w) == "table" and tonumber(w.danger) then danger = tonumber(w.danger) end
    end
    local zeds = math.floor((tonumber(area) or 0) / math.max(10, num("bpClearTiles")) * many + 0.5)
    local n = #members
    if zeds <= 0 or n == 0 then return 0, false end
    -- each person's chance to die: the dead per head, how dangerous the dead are, the setting (at most 60%)
    local p = clamp(zeds / (n * 10) * danger * 0.15 * num("bpClearDeadly") / 100, 0, 0.6)
    local lost = 0
    for i, r in ipairs(members) do
        if K.rnd() < p and fn(M, "nbKill") then
            local ok, dead = pcall(M.nbKill, r, "clearing " .. tostring(b and b.name or "a building"))
            if ok and dead == true then
                lost = lost + 1
                if b and fn(M, "nbNoteDeath") and fn(M, "nbRosterKey") then pcall(M.nbNoteDeath, b, M.nbRosterKey(r), nil, h) end
            end
        end
    end
    S.clears, S.clearDead = S.clears + 1, S.clearDead + lost
    local retreat = lost * 100 >= num("bpClearRetreat") * n
    return lost, retreat, zeds
end

----------------------------------------------------------------------------------------------------------------
-- news + cues
----------------------------------------------------------------------------------------------------------------
function BP.news(b, text, ids)
    if not flag("bpNews") or type(b) ~= "table" then return end
    local BR = ALifeBrain
    if type(BR) == "table" and fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = "place", text = text, x = b.x, y = b.y, ids = ids or { b.id } }) end
end
function BP.placeWord(b)
    local p = type(b) == "table" and b.bpPull or nil
    return p and BP.PLACE[p] or nil
end

----------------------------------------------------------------------------------------------------------------
-- B3 + B5: a better place far away, and who gets it
----------------------------------------------------------------------------------------------------------------
local function warlike(o)
    if type(o) ~= "table" then return false end
    return o.trade == "warband" or o.trade == "slavers" or (type(o.dir) == "table" and o.dir.creed == "raiders")
end
local function playerNear(x, y, r)
    if type(ALifeSide) == "table" and ALifeSide.mpServer() then return ALifeSide.nearest(x, y, r) ~= nil end
    local p = ALifeSide.you and ALifeSide.you() or nil
    local px, py = nil, nil
    if p ~= nil then pcall(function() px, py = p:getX(), p:getY() end) end
    return px ~= nil and py ~= nil and d2(px, py, x, y) <= r * r
end
-- rings of look-ups (each a box of rooms BP.BOX tiles around the point): rings and points spaced so the boxes overlap,
-- so a store anywhere within bpTravelMax is found (about 180 look-ups out to 1500 tiles, a few per pass)
BP.BOX = 120
BP.RING = 200
function BP.probes(b)
    if type(BP._probes) == "table" and BP._probes.id == b.id and BP._probes.x == b.x and BP._probes.y == b.y and BP._probes.max == num("bpTravelMax") then return BP._probes.list end
    local out = {}
    local max = num("bpTravelMax")
    local rot = (hash(tostring(b.id)) % 100) / 100
    local dist = BP.BOX
    while dist <= max do
        local n = math.max(8, math.ceil(2 * math.pi * dist / (BP.BOX * 1.8)))
        do
            for a = 0, n - 1 do
                local ang = (a + rot) * 2 * math.pi / n
                out[#out + 1] = { x = math.floor(b.x + math.cos(ang) * dist), y = math.floor(b.y + math.sin(ang) * dist), d = dist }
            end
        end
        dist = dist + BP.RING
    end
    BP._probes = { id = b.id, x = b.x, y = b.y, max = max, list = out }
    return out
end
local function defBoundsOf(def)
    local bb = nil
    pcall(function()
        local x1, y1, x2, y2 = tonumber(def:getX()), tonumber(def:getY()), tonumber(def:getX2()), tonumber(def:getY2())
        if x1 and y1 and x2 and y2 then bb = { x1 = math.floor(x1), y1 = math.floor(y1), x2 = math.floor(x2) - 1, y2 = math.floor(y2) - 1 } end
    end)
    return bb
end
-- score of the place the group lives in now (same scoring as founding)
function BP.homeScore(b, h)
    if type(b.bounds) ~= "table" or not fn(M, "nbHouseScore") then return 0 end
    local bb = type(b.bpFull) == "table" and b.bpFull or b.bounds
    local c = { key = bb.x1 .. ":" .. bb.y1, bounds = bb, center = { x = (bb.x1 + bb.x2) / 2, y = (bb.y1 + bb.y2) / 2 } }
    c.def = fn(M, "nbDefAt") and M.nbDefAt(c.center.x, c.center.y) or nil
    local crewN = math.max(1, tonumber(b.crewN) or 1)
    if type(b.bpFull) == "table" then crewN = math.max(crewN, num("bpBigMinCrew")) end -- they already hold it
    local ok, s = pcall(M.nbHouseScore, c, c.center, crewN, h, false, BP.weightsFor(b))
    return ok and tonumber(s) or 0
end
-- one pass of the search for a group: a few map look-ups, the best fitting place kept
function BP.scanStep(b, h)
    local sc = type(b.bpScan) == "table" and b.bpScan or nil
    if sc == nil then
        if h - (tonumber(b.bpScanH) or -1e9) < num("bpRescanDays") * 24 then return nil end
        sc = { i = 0, h = h, home = BP.homeScore(b, h) }
        b.bpScan = sc
        S.scans = S.scans + 1
    end
    local probes = BP.probes(b)
    local w = BP.weightsFor(b)
    local crewN = math.max(1, tonumber(b.crewN) or 1)
    for _ = 1, math.max(1, num("bpProbesPerPass")) do
        sc.i = sc.i + 1
        local pr = probes[sc.i]
        if pr == nil then break end
        S.probes = S.probes + 1
        local defs = fn(M, "sbBuildingsNear") and M.sbBuildingsNear(pr.x, pr.y, BP.BOX) or {}
        local seen = {}
        for _, def in ipairs(defs) do
            local bb = defBoundsOf(def)
            local key = bb and (bb.x1 .. ":" .. bb.y1) or nil
            if key and not seen[key] and not (type(b.bpNo) == "table" and (tonumber(b.bpNo[key]) or -1e9) > h) then
                seen[key] = true
                local c = { key = key, def = def, bounds = bb, center = { x = (bb.x1 + bb.x2) / 2, y = (bb.y1 + bb.y2) / 2 } }
                local st = fn(M, "nbStatic") and M.nbStatic(c) or nil
                local fit = st and BP.fit(st.roomNames, w, key) or 0
                if fit > 0 and not BP.heldBy(bb, b.id) then
                    -- distance from home, not from the probe (they walk it)
                    local ok, s, why = pcall(M.nbHouseScore, c, { x = b.x, y = b.y }, crewN, h, false, w)
                    if ok and tonumber(s) then
                        -- the house scorer takes a point per 4 tiles; far moves weigh distance much less
                        local dist = math.sqrt(d2(c.center.x, c.center.y, b.x, b.y))
                        s = s + math.floor(dist / 4) - math.floor(dist / 100)
                        if sc.best == nil or s > sc.best.s then
                            BP.finish(c)
                            sc.best = { key = key, s = s, why = why, bounds = c.bounds, center = c.center, fit = fit, big = c.big, full = c.full, pull = c.pull }
                        end
                    end
                end
            end
        end
    end
    if sc.i < #probes then return nil end
    -- done: a want when it's clearly better than home
    b.bpScan, b.bpScanH = nil, h
    local best = sc.best
    if best and best.s >= (tonumber(sc.home) or 0) + num("bpBetter") then
        b.bpWant = { key = best.key, s = best.s, home = sc.home, bounds = best.bounds, center = best.center, fit = best.fit,
            pull = best.pull, big = best.big, wing = best.wing, full = best.full, h = h }
        S.wants = S.wants + 1
        log(tostring(b.name) .. " wants " .. best.key .. " (" .. tostring(best.s) .. " vs home " .. tostring(sc.home) .. ")")
    else
        b.bpWant = nil
    end
    return b.bpWant
end
-- B5: someone else is after the same place (holding it, on the road to it, or wanting it)
-- the strongest claim first: holding it, then on the road to it, then only wanting it
function BP.rival(b, want)
    local active = fn(M, "nbActive") and M.nbActive() or {}
    for _, how in ipairs({ "holds", "road", "wants" }) do
        for _, o in ipairs(active) do
            if o.id ~= b.id then
                if how == "holds" then
                    local ob = type(o.bpFull) == "table" and o.bpFull or o.bounds
                    if type(ob) == "table" and want.bounds and ob.x1 <= want.bounds.x2 and ob.x2 >= want.bounds.x1 and ob.y1 <= want.bounds.y2 and ob.y2 >= want.bounds.y1 then
                        return o, how
                    end
                elseif how == "road" then
                    local od = type(o.road) == "table" and o.road.dest or nil
                    if type(od) == "table" and od.bpKey == want.key then return o, how end
                elseif type(o.bpWant) == "table" and o.bpWant.key == want.key then
                    return o, how
                end
            end
        end
    end
    return nil
end
local function strength(o) return fn(M, "nbStrength") and (tonumber((select(2, pcall(M.nbStrength, o)))) or 0) or 0 end
-- returns true when b may go
function BP.contest(b, want, h)
    if not flag("bpRivals") then
        local o, how = BP.rival(b, want)
        return o == nil or how == "wants"
    end
    local o, how = BP.rival(b, want)
    if o == nil then return true end
    local place = want.pull and BP.PLACE[want.pull] or "place"
    local BR = ALifeBrain
    local brainOn = type(BR) == "table" and fn(BR, "on") and BR.on() and fn(BR, "grudge")
    if warlike(b) and (how == "holds" or how == "road" or strength(b) <= strength(o)) then
        -- a fight over it: a grudge the brain turns into real war parties (revenge), not a dice roll here
        if brainOn then
            pcall(BR.grudge, b, o.id, 45, "they hold the " .. place .. " we want", nil, h)
            if fn(BR, "interrupt") then pcall(BR.interrupt, b, "prize", { a = o.id }) end
        end
        if fn(M, "dirBumpTie") then pcall(M.dirBumpTie, b, o, -20, "prize") end
        if not b.bpFought or b.bpFought ~= o.id then
            event(b, "They want the " .. place .. " " .. tostring(o.name) .. " " .. (how == "holds" and "holds" or "are after") .. ", and they'll fight for it", "place")
            BP.news(b, tostring(b.name) .. " and " .. tostring(o.name) .. " are fighting over a " .. place, { b.id, o.id })
            b.bpFought = o.id
            S.rivalsFight = S.rivalsFight + 1
        end
        return how == "wants" and strength(b) > strength(o)
    end
    if how == "wants" and strength(b) > strength(o) then return true end
    -- they settle for less, and remember who got in the way
    b.bpNo = type(b.bpNo) == "table" and b.bpNo or {}
    b.bpNo[want.key] = h + num("bpMoveDays") * 24
    for k, u in pairs(b.bpNo) do if (tonumber(u) or 0) < h then b.bpNo[k] = nil end end
    b.bpWant = nil
    if fn(M, "dirBumpTie") then pcall(M.dirBumpTie, b, o, -10, "prize") end
    if brainOn then pcall(BR.grudge, b, o.id, 15, "they got the " .. place .. " first", nil, h) end
    event(b, tostring(o.name) .. " got to the " .. place .. " they wanted first. They let it go, for now", "place")
    S.rivalsYield = S.rivalsYield + 1
    return false
end
-- B3: pack up and go (the nomad road)
function BP.tryMove(b, h)
    local want = b.bpWant
    if type(want) ~= "table" or not flag("bpTravel") then return false end
    if b.road or b.airport or b.outpostOf or b.isCamp or b.id == "you" then return false end
    if (tonumber(b.crewN) or 0) < num("bpMinCrew") or (tonumber(b.morale) or 0) < num("bpMinMorale") then return false end
    local last = tonumber(b.bpMovedH) or tonumber(b.founded) or 0
    if h - last < num("bpMoveDays") * 24 then return false end
    if want.big and (tonumber(b.crewN) or 0) < num("bpBigMinCrew") then return false end
    local far = (M.nbCfg and M.nbCfg.farTiles) or 150
    if playerNear(b.x, b.y, far) or playerNear(want.center.x, want.center.y, far) then return false end
    local c = { key = want.key, bounds = want.bounds, center = want.center }
    if fn(M, "nbExcluded") then
        local ok, why = pcall(M.nbExcluded, c, h)
        if ok and why then b.bpWant = nil; return false end
    end
    if not BP.contest(b, want, h) then return false end
    local dist = math.sqrt(d2(b.x, b.y, want.center.x, want.center.y))
    local per = (M.nmCfg and M.nmCfg.tilesPerDay) or 250
    local travelH = dist / per * 24
    if fn(M, "travelH") then
        local ok, th, tiles = pcall(M.travelH, b.x, b.y, want.center.x, want.center.y, b)
        if ok and tonumber(th) then travelH = th * 24 / ((M.nmCfg and M.nmCfg.hoursOnTheMove) or 10); dist = tonumber(tiles) or dist end
    end
    local why = want.pull and BP.WHY[want.pull] or "a better place"
    local dest = { x = want.center.x, y = want.center.y, key = want.key, bpKey = want.key, bounds = want.bounds, center = want.center,
        why = { why }, bpPull = want.pull, big = want.big, wing = want.wing, full = want.full }
    b.road = { dest = dest, leftH = h, at = h + travelH, dist = math.floor(dist), bpWhy = why }
    if fn(M, "lvSend") and fn(M, "nbScan") then
        pcall(function()
            for _, r in ipairs(M.nbScan(true).crews[b.id] or {}) do
                if r.lifecycle ~= "dead" and not r.virtual then M.lvSend(r.uid, { tx = want.center.x, ty = want.center.y, untilH = b.road.at, tag = "bp_move" }) end
            end
        end)
    end
    b.bpWant, b.bpMovedH = nil, h
    S.moves = S.moves + 1
    event(b, "They packed up and took to the road for " .. why .. " (" .. math.floor(dist) .. " tiles)", "road")
    log(tostring(b.name) .. " moves for " .. why .. ", " .. math.floor(dist) .. " tiles, " .. math.floor(travelH) .. " h")
    return true
end
-- one group per pass (every ten minutes): refresh its weights weekly, look around, maybe go
BP.cursor = 0
function BP.tick()
    if not BP.on() or not fn(M, "nbActive") then return end
    local list = M.nbActive()
    if #list == 0 then return end
    BP.cursor = (BP.cursor % #list) + 1
    local b = list[BP.cursor]
    if type(b) ~= "table" or b.road or b.airport or b.outpostOf or b.isCamp then return end
    local h = hours()
    if h - (tonumber(b.bpWH) or -1e9) >= 168 then b.bpW, b.bpWH = BP.weightsOfBase(b), h end
    if not flag("bpTravel") then return end
    if b.bpWant == nil then BP.scanStep(b, h) end
    if b.bpWant then BP.tryMove(b, h) end
end

----------------------------------------------------------------------------------------------------------------
-- B6 marks (server side of the command; the menu is client/ALifeNPCOverhaul/ALifeBuildPrefsMenu.lua)
----------------------------------------------------------------------------------------------------------------
local function isAdmin(player)
    if not (type(ALifeSide) == "table" and ALifeSide.mpServer()) then return true end -- single player: your world
    local a = nil
    pcall(function() a = player:getAccessLevel() end)
    a = a ~= nil and string.lower(tostring(a)) or "none"
    return a ~= "none" and a ~= ""
end
local function ownClaim(player, bb)
    if not fn(M, "playerBase") then return false end
    local ok, pb = pcall(M.playerBase, player)
    return ok and type(pb) == "table" and tonumber(pb.x1) and pb.x1 <= bb.x2 and pb.x2 >= bb.x1 and pb.y1 <= bb.y2 and pb.y2 >= bb.y1
end
-- args = { x, y, mark } (mark "" = clear). Returns ok, words
function BP.setMark(player, args)
    if not flag("bpMarks") then return false, "marks are off" end
    if type(args) ~= "table" or not tonumber(args.x) or not tonumber(args.y) then return false, "bad" end
    local mark = tostring(args.mark or "")
    if mark ~= "" and BP.MARKS[mark] == nil then return false, "bad" end
    local def = fn(M, "nbDefAt") and M.nbDefAt(tonumber(args.x), tonumber(args.y)) or nil
    local bb = def and defBoundsOf(def) or nil
    if bb == nil then return false, "no building here" end
    if not (isAdmin(player) or ownClaim(player, bb)) then return false, "only an admin or the player whose claim it is" end
    local key = bb.x1 .. ":" .. bb.y1
    BP.marks()[key] = mark ~= "" and mark or nil
    if type(M.nbScore) == "table" then M.nbScore[key] = nil end
    S.marks = S.marks + 1
    return true, mark ~= "" and ("marked as " .. mark) or "mark cleared"
end
local Cmd = ALifeCmd
if type(Cmd) ~= "table" then pcall(require, "ALifeNPCOverhaul/ALifeCmd"); Cmd = ALifeCmd end
if type(Cmd) == "table" and fn(Cmd, "onServer") then
    Cmd.onServer("bpMark", function(player, args)
        local ok, words = BP.setMark(player, args)
        if fn(Cmd, "reply") then pcall(Cmd.reply, player, "bpMarkDone", { ok = ok == true, words = tostring(words or "") }) end
    end)
end

----------------------------------------------------------------------------------------------------------------
-- wraps (never replace; marked so a reload never double-wraps)
----------------------------------------------------------------------------------------------------------------
function BP.install()
    if type(M.nbCreate) ~= "function" or type(M.nbExcluded) ~= "function" then return false end
    -- names from the place
    if type(M.nbFeatures) == "table" and not BP._features then
        BP._features = true
        for i = #BP.FEATURES, 1, -1 do table.insert(M.nbFeatures, 1, BP.FEATURES[i]) end
    end
    -- the rest of a wing's building is theirs: nobody else moves in
    K.wrap(M, "nbExcluded", "BPExcluded", function(orig) return function(c, h, ...)
        local why = orig(c, h, ...)
        if why == nil and BP.on() and type(c) == "table" and type(c.bounds) == "table" and BP.heldBy(c.bounds, nil) then return "held" end
        return why
    end end)
    -- founding / moving in: weights, the place's kind, a wing, clearing, news
    K.wrap(M, "nbCreate", "BPCreate", function(orig) return function(gid, members, c, h, whyText, ...)
        local haven, b = orig(gid, members, c, h, whyText, ...)
        if type(b) ~= "table" or not BP.on() then return haven, b end
        b.bpW, b.bpWH = BP.weightsOf(members), h
        b.bpMovedH = h
        if type(c) == "table" then
            b.bpPull = c.pull or c.bpPull
            if c.big and type(c.full) == "table" then
                b.bpFull = { x1 = c.full.x1, y1 = c.full.y1, x2 = c.full.x2, y2 = c.full.y2 }
                S.big = S.big + 1
                local area = (c.full.x2 - c.full.x1 + 1) * (c.full.y2 - c.full.y1 + 1)
                local live = {}
                for _, r in ipairs(members or {}) do if type(r) == "table" then live[#live + 1] = r end end
                local lost, retreat, zeds = BP.clear(b, live, area, h)
                local place = BP.PLACE[b.bpPull or ""] or "building"
                if (tonumber(zeds) or 0) > 0 then
                    event(b, "They cleared the dead out of the " .. place .. (lost > 0 and (" and lost " .. lost .. (lost == 1 and " of their own" or " people")) or " without losing anyone"), "place")
                end
                if retreat then
                    S.retreats = S.retreats + 1
                    BP.news(b, tostring(b.name) .. " tried to take a " .. place .. " from the dead and were driven out")
                    if fn(M, "nbAbandon") then pcall(M.nbAbandon, b, "overrun") end
                    return haven, b
                end
            end
            if b.bpPull and b.status == "active" then
                BP.news(b, tostring(b.name) .. " hold the " .. tostring(BP.PLACE[b.bpPull] or "place") .. " now")
            end
        end
        return haven, b
    end end)
    -- the building nudges the weekly trade (farm rooms already do for farmers)
    K.wrap(M, "dirTradeScores", "BPTrade", function(orig) return function(b, crew, ...)
        local sc = orig(b, crew, ...)
        if type(sc) ~= "table" or not BP.on() or type(b) ~= "table" then return sc end
        if type(b.bpRooms) ~= "table" then
            local def = fn(M, "nbDefAt") and tonumber(b.x) and M.nbDefAt(b.x, b.y) or nil
            local names = def and fn(M, "nbDefRooms") and M.nbDefRooms(def) or {}
            local key = nil
            local bb = def and defBoundsOf(def) or nil
            if bb then key = bb.x1 .. ":" .. bb.y1 end
            local cnt = BP.roomCounts(names)
            local mk = BP.markOf(key)
            if mk then cnt[BP.MARKS[mk]] = math.max(cnt[BP.MARKS[mk]] or 0, 1) end
            b.bpRooms = {}
            for _, p in ipairs(BP.PULLS) do if (cnt[p] or 0) > 0 then b.bpRooms[p] = cnt[p] end end
        end
        local nudge = num("bpTradeNudge")
        for _, p in ipairs({ "traders", "crafters", "warband" }) do
            if sc[p] ~= nil and (b.bpRooms[p] or 0) > 0 and pullOn(p) then sc[p] = sc[p] + nudge end
        end
        return sc
    end end)
    -- the weekly pick: weights follow the group's trade and creed
    K.wrap(M, "dirSpecialize", "BPWeekly", function(orig) return function(b, crew, ...)
        local r = orig(b, crew, ...)
        if type(b) == "table" and BP.on() then b.bpW, b.bpWH = BP.weightsOfBase(b), hours() end
        return r
    end end)
    return true
end

if not BP.install() and type(Events) == "table" and Events.OnGameStart then Events.OnGameStart.Add(function() BP.install() end) end
if type(Events) == "table" then
    if Events.OnGameStart then
        Events.OnGameStart.Add(function()
            BP.install()
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": " .. (BP.on() and "on" or "off") .. ", travel "
                .. (flag("bpTravel") and "on" or "off") .. ", big sites " .. (flag("bpBig") and "on" or "off") .. ", marks " .. (flag("bpMarks") and "on" or "off"))
        end)
    end
    if Events.EveryTenMinutes then
        local f = function() local ok, err = pcall(BP.tick); if not ok then print(TAG .. " tick error: " .. tostring(err)) end end
        if ALifeHealth and fn(ALifeHealth, "wrap") then f = ALifeHealth.wrap("BuildPrefs", f) or f end
        Events.EveryTenMinutes.Add(f)
    end
end
function BP.perf()
    return "buildprefs: weights " .. S.weights .. ", fits " .. S.fits .. ", scans " .. S.scans .. ", probes " .. S.probes .. ", wants " .. S.wants
        .. ", moves " .. S.moves .. ", big " .. S.big .. ", clears " .. S.clears .. " (dead " .. S.clearDead .. ", retreats " .. S.retreats
        .. "), rivals fight " .. S.rivalsFight .. " yield " .. S.rivalsYield .. ", marks " .. S.marks
end
