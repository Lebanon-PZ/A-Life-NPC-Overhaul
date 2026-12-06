-- A-Life NPC Overhaul pre-1.0: BRAIN 5, STRONG AGAINST THE DEAD (docs/PLAN-BRAIN-5.md). Groups judge their strength
-- against the world they live in, not only against each other.
--   W1 the world: the sandbox's zombie lore (count, speed, cognition, strength / toughness, hearing / sight,
--      transmission, day / night speed) read once into danger factors and one combined danger number (soft powers:
--      Insane sprinters land about 3x Normal shamblers, not 10x).
--   W2 two strengths: nbStrength stays strength against people; BR.strDead(b) is strength against the dead (people with
--      diminishing returns, watch shifts, melee counts fully, guns less as noise draws more, walls worth more against
--      fast dead and less against smart ones, the hurt count less). sit.margin = strDead / local danger: under
--      dwMarginLow survive / secure lifted and grow / trade lowered; under dwMarginBad no dominate / revenge / expand;
--      dominate also needs dwDominateMargin. Your camp too (Joe Dec 5).
--   W3 every trip has a cost: BR.tripCost (expected people lost: road tiles x danger x the hours the dead are fast,
--      fewer per head in a bigger party, less by car). Raids weigh gain minus cost; trade runs take more people or go
--      less (deals and markets still go); scouts don't walk into near-certain death; with the dead fast only at night
--      (or only by day) runs wait for the safe hours.
--   W4 real losses on the road (Joe Dec 5: on by default): an off-screen leg rolls real deaths from the same cost,
--      halfway, once (only people nobody can see: nbKill refuses anyone loaded). News and grief follow the death.
--   W6 learn from pain: lost to the dead vs what the world led them to expect (trips, horde hits, loaded deaths);
--      a harsher world than the sandbox says makes them careful, luck makes them bolder; fades over dwLearnDays.
--   W7 beliefs about places: coarse cells (dwCell tiles) of "danger here" from their own trips, the dead seen near home,
--      horde hits, and friendly neighbours' gossip. Feeds local danger and trip cost; words only for the AI.
-- World side (server in MP). Nothing new on the network. Every number a setting (fileKeys at load). Off switch
-- brainWorld = Brain 3 behaviour as before. Sandbox keys verified in vanilla B42 Lua + EN Sandbox.json; Random speed
-- split verified in IsoZombie (42.21 jar): sprinter percentage, the rest half fast shamblers, half shamblers.
require "ALifeNPCOverhaul/AA_Side"

----------------------------------------------------------------------------------------------------------------
-- W1 (pure, no brain needed: ALifeZedOdds reads it too)
----------------------------------------------------------------------------------------------------------------
ALifeDeadWorld = ALifeDeadWorld or {}
local DW = ALifeDeadWorld
DW.POP_NORMAL = 0.65
DW.SPEED = { [1] = 2.0, [2] = 1.4, [3] = 1.0 }                       -- 4 = Random: sprinter share, rest half / half
DW.SMART = { [1] = 1.3, [2] = 1.1, [3] = 1.0, [4] = (1.3 + 1.1 + 1.0) / 3 }
DW.STRONG = { [1] = 1.25, [2] = 1.0, [3] = 0.85, [4] = (1.25 + 1.0 + 0.85) / 3 }
DW.TOUGH = { [1] = 1.25, [2] = 1.0, [3] = 0.8, [4] = (1.25 + 1.0 + 0.8) / 3 }
DW.SENSE = { [1] = 1.2, [2] = 1.0, [3] = 0.85, [4] = (1.2 + 1.0 + 0.85) / 3, [5] = (1.0 + 0.85) / 2 }
DW.BITE = { [1] = 1.0, [2] = 0.95, [3] = 1.0, [4] = 0.7 }
DW.WHEN_WORDS = { [1] = "always", [2] = "night", [3] = "day" }
DW.SET_DEFAULTS = { dwNightStart = 21, dwNightEnd = 6, dwSlow = 85 }
local function lore(sv, k)
    local v = nil
    pcall(function() v = tonumber(sv.ZombieLore[k]) end)
    return v
end
function DW.setting(k)
    local M = ALifeLLMTalk
    local v = nil
    if type(M) == "table" and type(M.settings) == "table" then v = tonumber(M.settings[k]) end
    if v == nil then v = DW.SET_DEFAULTS[k] end
    return v
end
-- raw factors from the sandbox (sv = SandboxVars; missing = Normal)
function DW.read(sv)
    sv = sv or SandboxVars
    local w = { many = 1, fast = 1, smart = 1, hard = 1, sharp = 1, bite = 1, when = 1 }
    local pop = nil
    pcall(function() pop = tonumber(sv.ZombieConfig.PopulationMultiplier) end)
    if pop ~= nil then w.many = math.max(0, pop / DW.POP_NORMAL) end
    local sp = lore(sv, "Speed")
    if sp == 4 then
        local pct = math.max(0, math.min(100, lore(sv, "SprinterPercentage") or 0)) / 100
        w.fast = pct * DW.SPEED[1] + (1 - pct) * (DW.SPEED[2] + DW.SPEED[3]) / 2
    elseif sp ~= nil and DW.SPEED[sp] then w.fast = DW.SPEED[sp] end
    w.smart = DW.SMART[lore(sv, "Cognition") or 3] or 1
    w.hard = (DW.STRONG[lore(sv, "Strength") or 2] or 1) * (DW.TOUGH[lore(sv, "Toughness") or 2] or 1)
    w.sharp = (DW.SENSE[lore(sv, "Hearing") or 2] or 1) * (DW.SENSE[lore(sv, "Sight") or 2] or 1)
    w.bite = DW.BITE[lore(sv, "Transmission") or 1] or 1
    local ao = lore(sv, "ActiveOnly")
    if ao == 2 or ao == 3 then w.when = ao end
    return w
end
function DW.hourNow()
    local hr = nil
    pcall(function() hr = tonumber(getGameTime():getHour()) end)
    return hr or 12
end
function DW.isNight(hr)
    local a, b = DW.setting("dwNightStart"), DW.setting("dwNightEnd")
    hr = (tonumber(hr) or 12) % 24
    if a > b then return hr >= a or hr < b end
    return hr >= a and hr < b
end
-- are the dead at their full speed at this hour? (vanilla: the inactive ones don't sprint, IsoZombie)
function DW.activeAt(hr, when)
    when = when or DW.read().when
    if when == 2 then return DW.isNight(hr) end
    if when == 3 then return not DW.isNight(hr) end
    return true
end
-- their speed factor at an hour: full while active, a shamble (dwSlow percent of Normal) otherwise
function DW.fastAt(hr, w)
    w = w or DW.read()
    if DW.activeAt(hr, w.when) then return w.fast end
    return math.min(w.fast, DW.setting("dwSlow") / 100)
end
function DW.fastNow() return DW.fastAt(DW.hourNow()) end
-- share of the hours [startHr, startHr + len) the dead are active (whole hours, at most two days looked at)
function DW.activeShare(startHr, len, when)
    if when == nil or when == 1 then return 1 end
    len = math.max(1, math.min(48, math.ceil(tonumber(len) or 1)))
    local n = 0
    for i = 0, len - 1 do if DW.activeAt((math.floor(tonumber(startHr) or 12) + i) % 24, when) then n = n + 1 end end
    return n / len
end

----------------------------------------------------------------------------------------------------------------
-- the brain side
----------------------------------------------------------------------------------------------------------------
require "ALifeNPCOverhaul/ALifeBrainManagers"
pcall(require, "ALifeNPCOverhaul/ALifeBrainCommand")
pcall(require, "ALifeNPCOverhaul/ALifeBrainDead")
pcall(require, "ALifeNPCOverhaul/ALifeBrainWar")
pcall(require, "ALifeNPCOverhaul/ALifeBrainWords")
pcall(require, "ALifeNPCOverhaul/ALifeBrainYou")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" then return end
local fn, hours, clamp, roll, d2 = BR.fn, BR.hours, BR.clamp, BR.roll, BR.d2
local TAG = "[ALifeBrainWorld]"
local function T() return ALifeTrade end
local function r2(v) return math.floor((tonumber(v) or 0) * 100 + 0.5) / 100 end
local function day(h) return math.floor(h / 24) end

BR.defaults({
    brainWorld = true,      -- groups weigh their strength against the dead and the cost of every trip
    dwMany = 100,           -- percent: how much the zombie count weighs (100 = as the sandbox says)
    dwFast = 100,           -- percent: how much zombie speed weighs
    dwSmart = 100,          -- percent: how much zombie cognition weighs
    dwHard = 100,           -- percent: how much zombie strength / toughness weighs
    dwSharp = 100,          -- percent: how much zombie hearing / sight weighs
    dwCap = 4,              -- the most the dead can count for, x Normal shamblers
    dwNeed = 2,             -- strength it takes to hold a place on a Normal world (about two healthy people)
    dwWatchN = 4,           -- people enough for watch shifts (a bump in strength against the dead)
    dwDominateMargin = 150, -- percent: margin against the dead before they go out to dominate others
    dwMarginLow = 100,      -- percent: under this they're stretched thin (safety first)
    dwMarginBad = 60,       -- percent: under this, no wars, revenge or outposts
    dwTrip = 100,           -- percent: how dangerous the roads are (expected losses on a trip)
    dwTripMin = 2,          -- per thousand: the least a trip costs per person per 1000 tiles (Low pop still costs)
    dwLifeWorth = 2,        -- what a life is worth against loot when they weigh a raid (gain points per person)
    dwEscortAt = 4,         -- percent chance a traveller dies: from here trade runs take one more person
    dwScoutMax = 25,        -- percent chance a lone scout dies: past this nobody's sent
    dwDayWait = true,       -- dead fast only at night (or by day): runs wait for the safe hours
    dwNightStart = 21,      -- the hour night starts (for the day / night zombie speed setting)
    dwNightEnd = 6,         -- the hour night ends
    dwSlow = 85,            -- percent: how fast the inactive dead are, against Normal shamblers
    dwRoadLoss = true,      -- off-screen trips lose real people to the dead (Joe Dec 5: on)
    dwRoadLossYou = false,  -- ... your own people on your caravans / camp runs too
    dwRoadLossCut = 100,    -- percent: how deadly the road is off screen
    dwLearn = true,         -- groups learn how hard the world really is from what they lose
    dwLearnDays = 21,       -- days until what they learned fades
    dwPlaces = true,        -- groups remember (and hear about) where the dead are thick
    dwPlaceDays = 14,       -- days a place's name lasts
    dwCell = 300,           -- tiles per place
})
BR.addRows({
    { "brainWorld", "Brain 5: groups weigh their strength against the dead and what every trip costs" },
    { "dwMany", "Brain 5: how much the zombie count weighs (percent)", { 0, 50, 100, 150 } },
    { "dwFast", "Brain 5: how much zombie speed weighs (percent)", { 0, 50, 100, 150 } },
    { "dwSmart", "Brain 5: how much zombie cognition weighs (percent)", { 0, 50, 100, 150 } },
    { "dwHard", "Brain 5: how much zombie strength and toughness weigh (percent)", { 0, 50, 100, 150 } },
    { "dwSharp", "Brain 5: how much zombie hearing and sight weigh (percent)", { 0, 50, 100, 150 } },
    { "dwCap", "Brain 5: the most the dead can count for (x Normal shamblers)", { 2, 3, 4, 6 } },
    { "dwNeed", "Brain 5: strength it takes to hold a place on a Normal world", { 1, 2, 3 } },
    { "dwWatchN", "Brain 5: people enough for watch shifts", { 3, 4, 6 } },
    { "dwDominateMargin", "Brain 5: margin against the dead before going to war on others (percent)", { 100, 150, 200 } },
    { "dwMarginLow", "Brain 5: margin under which a group is stretched thin (percent)", { 75, 100, 125 } },
    { "dwMarginBad", "Brain 5: margin under which no wars, revenge or outposts (percent)", { 40, 60, 80 } },
    { "dwTrip", "Brain 5: how dangerous the roads are (percent)", { 50, 100, 150, 200 } },
    { "dwTripMin", "Brain 5: least a trip costs (per thousand per person per 1000 tiles)", { 0, 2, 5, 10 } },
    { "dwLifeWorth", "Brain 5: what a life is worth against loot when weighing a raid", { 1, 2, 4 } },
    { "dwEscortAt", "Brain 5: chance a traveller dies before trade runs take one more (percent)", { 2, 4, 8 } },
    { "dwScoutMax", "Brain 5: chance a lone scout dies before nobody is sent (percent)", { 15, 25, 40 } },
    { "dwDayWait", "Brain 5: with the dead fast only at night (or day) runs wait for the safe hours" },
    { "dwNightStart", "Brain 5: hour night starts (day / night zombie speed)", { 19, 20, 21, 22 } },
    { "dwNightEnd", "Brain 5: hour night ends", { 5, 6, 7 } },
    { "dwSlow", "Brain 5: how fast the inactive dead are (percent of Normal shamblers)", { 70, 85, 100 } },
    { "dwRoadLoss", "Brain 5: off-screen trips lose real people to the dead" },
    { "dwRoadLossYou", "Brain 5: ... your own people on the road too" },
    { "dwRoadLossCut", "Brain 5: how deadly the road is off screen (percent)", { 25, 50, 100, 150 } },
    { "dwLearn", "Brain 5: groups learn how hard the world really is from their losses" },
    { "dwLearnDays", "Brain 5: days until what they learned fades", { 7, 21, 60 } },
    { "dwPlaces", "Brain 5: groups remember and hear about where the dead are thick" },
    { "dwPlaceDays", "Brain 5: days a place's name lasts", { 7, 14, 30 } },
    { "dwCell", "Brain 5: size of a place (tiles)", { 200, 300, 500 } },
})
BR.deadWorldStats = BR.deadWorldStats or { roadRolls = 0, roadDead = 0, raidsDropped = 0, escorts = 0, skipped = 0, scoutsHeld = 0, waited = 0, gossip = 0, learnedDead = 0 }
local WS = BR.deadWorldStats
local function on() return BR.on() and BR.flag("brainWorld") end
local function isYou(b) return type(b) == "table" and (b.isCamp == true or b.id == "you") end
local function scale(f, key) return math.max(0.05, 1 + ((tonumber(f) or 1) - 1) * BR.num(key) / 100) end

-- W1: the world, settings applied. fastOverride = a speed factor for a window (trips); nil = the day's average
function BR.world(fastOverride)
    local w = DW.read()
    local many = scale(w.many, "dwMany")
    local share = DW.activeShare(0, 24, w.when)
    local fastAvg = share * w.fast + (1 - share) * math.min(w.fast, BR.num("dwSlow") / 100)
    local fast = scale(fastOverride or fastAvg, "dwFast")
    local smart, hard, sharp = scale(w.smart, "dwSmart"), scale(w.hard, "dwHard"), scale(w.sharp, "dwSharp")
    local danger = (many ^ 0.5) * (fast ^ 0.8) * (smart ^ 0.5) * (hard ^ 0.7) * (sharp ^ 0.5) * w.bite
    danger = clamp(danger, 0.05, math.max(0.5, BR.num("dwCap")))
    return { many = many, fast = fast, fastFull = w.fast, smart = smart, hard = hard, sharp = sharp, bite = w.bite, when = w.when, danger = danger, raw = w }
end
function BR.worldLine()
    local w = BR.world()
    return "dead x" .. r2(w.danger) .. " (pop " .. r2(w.raw.many) .. ", fast " .. r2(w.raw.fast) .. ", smart " .. r2(w.raw.smart) .. ", active " .. tostring(DW.WHEN_WORDS[w.when]) .. ")"
end

----------------------------------------------------------------------------------------------------------------
-- W7: places (coarse cells per group, bounded)
----------------------------------------------------------------------------------------------------------------
local PLACE_MAX = 12
function BR.cellOf(x, y)
    local c = math.max(50, BR.num("dwCell"))
    return math.floor((tonumber(x) or 0) / c) .. ":" .. math.floor((tonumber(y) or 0) / c)
end
local function places(b) local s = BR.of(b); if type(s.places) ~= "table" then s.places = {} end; return s.places end
-- what they believe about a spot right now (1 = nothing special); faded by age
function BR.placeAt(b, x, y, h)
    if not BR.flag("dwPlaces") or type(b) ~= "table" or type(b.brain) ~= "table" or type(b.brain.places) ~= "table" then return 1 end
    local p = b.brain.places[BR.cellOf(x, y)]
    if type(p) ~= "table" then return 1 end
    local life = math.max(1, BR.num("dwPlaceDays") * 24)
    local f = math.max(0, 1 - ((h or hours()) - (tonumber(p.h) or 0)) / life)
    return 1 + ((tonumber(p.v) or 1) - 1) * f
end
function BR.placeNote(b, x, y, v, h, src)
    if not BR.flag("dwPlaces") or type(b) ~= "table" or not tonumber(x) then return end
    local pl = places(b)
    local key = BR.cellOf(x, y)
    pl[key] = { v = clamp(v, 0.5, 3), h = h, src = src, x = math.floor(x), y = math.floor(y) }
    local n, oldK, oldH = 0, nil, 1e18
    for k, p in pairs(pl) do
        n = n + 1
        if type(p) ~= "table" then pl[k] = nil elseif (tonumber(p.h) or 0) < oldH then oldK, oldH = k, tonumber(p.h) or 0 end
    end
    if n > PLACE_MAX and oldK ~= nil then pl[oldK] = nil end
end
-- the line between two spots, looked at in three places
function BR.placesAlong(b, x0, y0, x1, y1, h)
    if not (tonumber(x0) and tonumber(x1)) then return 1 end
    local t = 0
    for _, f in ipairs({ 0.25, 0.5, 0.75 }) do t = t + BR.placeAt(b, x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, h) end
    return t / 3
end
-- friendly neighbours trade what they know (once a day, newer word wins half way)
function BR.placeGossip(b, h)
    if not BR.flag("dwPlaces") or not fn(M, "nbActive") or not tonumber(b.x) then return end
    local reach = ((M.nbCfg and M.nbCfg.gossipTiles) or 900)
    local mine = places(b)
    for _, o in ipairs(M.nbActive()) do
        if o.id ~= b.id and tonumber(o.x) and type(o.brain) == "table" and type(o.brain.places) == "table" and d2(o.x, o.y, b.x, b.y) <= reach * reach then
            local st = BR.tieState(BR.tie(b, o))
            if st == "allied" or st == "friendly" then
                for k, p in pairs(o.brain.places) do
                    local my = mine[k]
                    if type(p) == "table" and (type(my) ~= "table" or (tonumber(p.h) or 0) > (tonumber(my.h) or 0) + 1) then
                        local cur = BR.placeAt(b, p.x, p.y, h)
                        BR.placeNote(b, p.x, p.y, cur + ((tonumber(p.v) or 1) - cur) * 0.5, tonumber(p.h) or h, "heard")
                        WS.gossip = WS.gossip + 1
                    end
                end
            end
        end
    end
end
local DIRS = { "east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east" }
-- words for the AI: the worst place they know of (never numbers)
function BR.placeWords(b, h)
    if not BR.flag("dwPlaces") or type(b) ~= "table" or type(b.brain) ~= "table" or type(b.brain.places) ~= "table" or not tonumber(b.x) then return nil end
    local worst, wv = nil, 1.8
    for _, p in pairs(b.brain.places) do
        if type(p) == "table" and tonumber(p.x) then local v = BR.placeAt(b, p.x, p.y, h); if v >= wv then worst, wv = p, v end end
    end
    if worst == nil then return nil end
    local dx, dy = worst.x - b.x, worst.y - b.y
    if dx * dx + dy * dy < (BR.num("dwCell") * 0.75) ^ 2 then return "the dead are thick right around their place" end
    -- the octant by slopes (no atan2 needed; y grows south in PZ). tan 22.5 = 0.414, tan 67.5 = 2.414
    local ax, ay = math.abs(dx), math.abs(dy)
    local i
    if ay <= ax * 0.414 then i = dx >= 0 and 1 or 5
    elseif ay >= ax * 2.414 then i = dy >= 0 and 3 or 7
    elseif dx >= 0 then i = dy >= 0 and 2 or 8
    else i = dy >= 0 and 4 or 6 end
    return "they say it's crawling with the dead to the " .. DIRS[i]
end

----------------------------------------------------------------------------------------------------------------
-- W6: learning (observed losses to the dead vs what the world led them to expect)
----------------------------------------------------------------------------------------------------------------
local function learnDecay(s, h)
    local last = tonumber(s.dlH)
    s.dlH = h
    if last == nil or h <= last then return end
    local f = math.exp(-(h - last) / math.max(24, BR.num("dwLearnDays") * 24))
    s.dlObs = (tonumber(s.dlObs) or 0) * f
    s.dlExp = (tonumber(s.dlExp) or 0) * f
end
function BR.deadLearnAdd(b, observed, expected, h)
    if type(b) ~= "table" then return end
    local s = BR.of(b)
    h = h or hours()
    learnDecay(s, h)
    s.dlObs = (tonumber(s.dlObs) or 0) + (tonumber(observed) or 0)
    s.dlExp = (tonumber(s.dlExp) or 0) + (tonumber(expected) or 0)
    if (tonumber(observed) or 0) > 0 then WS.learnedDead = WS.learnedDead + observed end
end
-- 0.5 .. 2 (1 = the world is as they expected). Prior of one life each way so a single death doesn't panic them
function BR.deadLearned(b, h)
    if not BR.flag("dwLearn") or type(b) ~= "table" or type(b.brain) ~= "table" then return 1 end
    local s = b.brain
    if tonumber(s.dlH) == nil then return 1 end
    local f = math.exp(-math.max(0, (h or hours()) - s.dlH) / math.max(24, BR.num("dwLearnDays") * 24))
    local obs, exp = (tonumber(s.dlObs) or 0) * f, (tonumber(s.dlExp) or 0) * f
    return clamp((obs + 1) / (exp + 1), 0.5, 2)
end
-- what a day at home should cost them in lives (off-screen hordes: chance x overrun share x victims)
function BR.homeExpectDay(b, h)
    local cfg = M.nbCfg or {}
    local chance = (tonumber(cfg.attackPerDay) or 0.05) * (b.town and 1.4 or 1)
    if fn(M, "nbHordeMul") then local ok, mul = pcall(M.nbHordeMul, b, "chance", h); if ok and tonumber(mul) then chance = chance * mul end end
    local n = math.max(1, tonumber(b.crewN) or 1)
    return chance * 0.15 * (1 + math.floor(n / 3))
end

----------------------------------------------------------------------------------------------------------------
-- W2: strength against the dead, local danger, margin
----------------------------------------------------------------------------------------------------------------
function BR.strDead(b, w)
    local n = tonumber(b and b.crewN) or 0
    if n <= 0 or (b.status ~= nil and b.status ~= "active") then return 0 end
    w = w or BR.world()
    local g = type(b.goods) == "table" and b.goods or {}
    local eff = n <= 4 and n or (4 + 2 * (math.sqrt(n - 3) - 1))
    if n >= BR.num("dwWatchN") then eff = eff * 1.15 end
    -- the hurt (the allocator's "rest" list) count less
    local s = type(b.brain) == "table" and b.brain or {}
    local rest = 0
    for _, j in pairs(type(s.jobs) == "table" and s.jobs or {}) do if j == "rest" then rest = rest + 1 end end
    eff = eff * (1 - 0.6 * math.min(1, rest / n))
    local melee = math.min(1, (tonumber(g.tools) or 0) / n)
    local armed = math.min(n, tonumber(g.ammo) or 0) / n
    local gunW = clamp(0.5 / math.sqrt(math.max(0.25, w.sharp * w.many)), 0.1, 0.5) -- shots draw the dead
    local dug = (({ squat = 0, camp = 0.2, fortified = 0.5 })[b.stage] or 0) * math.sqrt(w.fast) / w.smart
    local fed = math.min(1, ((tonumber(b.food) or 0) / n) / 3)
    local spirit = 0.7 + 0.3 * (tonumber(b.morale) or 50) / 100
    return eff * (1 + 0.3 * melee) * (1 + gunW * armed) * (1 + dug) * (0.7 + 0.3 * fed) * spirit
end
function BR.localDanger(b, h, sit, w)
    w = w or BR.world()
    local dead = type(sit) == "table" and tonumber(sit.dead) or (fn(BR, "deadScore") and BR.deadScore(b, h) or 0)
    local town = (b.town == true and w.many >= 1.5) and 1.2 or 1
    return w.danger * (1 + 0.5 * dead) * town * BR.placeAt(b, b.x, b.y, h) * BR.deadLearned(b, h)
end
function BR.margin(b, h, sit, w)
    w = w or BR.world()
    return BR.strDead(b, w) / math.max(0.05, BR.num("dwNeed") * BR.localDanger(b, h, sit, w))
end
function BR.marginWord(m, danger)
    if m == nil then return nil end
    if m < BR.num("dwMarginBad") / 100 then return "barely holding on against the dead" end
    if m < BR.num("dwMarginLow") / 100 then return "stretched thin against the dead" end
    if (tonumber(danger) or 1) >= 1.5 and m >= BR.num("dwDominateMargin") / 100 then return "holding their own against the dead" end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- W3: what a trip costs (expected people lost)
----------------------------------------------------------------------------------------------------------------
BR.TRIP_KIND = { war = 0.8, help = 0.8, scout = 0.9, envoy = 1, trade = 1 }
-- opts = { startHr, hoursLong, drive, x0, y0, x1, y1, h }; returns expected lost, chance per person
function BR.tripCost(b, tiles, n, kind, opts)
    opts = opts or {}
    n = math.max(1, math.floor(tonumber(n) or 1))
    tiles = math.max(0, tonumber(tiles) or 0)
    local w0 = DW.read()
    local startHr = tonumber(opts.startHr) or DW.hourNow()
    local len = tonumber(opts.hoursLong) or math.max(1, tiles / 60)
    local share = DW.activeShare(startHr, len, w0.when)
    local fastT = share * w0.fast + (1 - share) * math.min(w0.fast, BR.num("dwSlow") / 100)
    local w = BR.world(fastT)
    local h = opts.h or hours()
    local local_ = BR.deadLearned(b, h)
    if tonumber(opts.x0) then local_ = local_ * BR.placesAlong(b, opts.x0, opts.y0, opts.x1, opts.y1, h) end
    local k = tiles / 1000
    local per = 0.01 * k * (w.danger ^ 2) * local_ * (opts.drive and 0.3 or 1) * (BR.TRIP_KIND[kind or "trade"] or 1) / (n ^ 0.85) -- a bigger party: each one much safer
    per = math.max(per, BR.num("dwTripMin") / 1000 * k) * BR.num("dwTrip") / 100
    per = math.min(0.9, per)
    return per * n, per
end
-- a trip from b to a place: tiles, hours, drive (Caravans' own road math)
local function tripOf(b, x1, y1)
    local x0, y0 = b.x, b.y
    if fn(T(), "placeXY") then local ok, a, c = pcall(T().placeXY, b.id); if ok and tonumber(a) then x0, y0 = a, c end end
    if not (tonumber(x0) and tonumber(x1)) then return nil end
    local th, tiles, mode = nil, nil, nil
    if fn(M, "travelH") then local ok, a, c, d = pcall(M.travelH, x0, y0, x1, y1, b); if ok then th, tiles, mode = a, c, d end end
    if tiles == nil then tiles = math.sqrt(d2(x0, y0, x1, y1)) * 1.3; th = tiles / 60 end
    return { tiles = tiles, th = th or 1, drive = mode == "drive", x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
end
BR.tripOf = tripOf
-- there and back to a known group (its believed spot)
function BR.tripCostTo(b, id, n, kind, h)
    local k = BR.belief and BR.belief(b, id, h) or nil
    local o = BR.base(id)
    local x, y = (k and tonumber(k.x)) or (o and o.x), (k and tonumber(k.y)) or (o and o.y)
    if not tonumber(x) then return 0, 0 end
    local tr = tripOf(b, x, y)
    if tr == nil then return 0, 0 end
    return BR.tripCost(b, tr.tiles * 2, n, kind, { hoursLong = tr.th * 2, drive = tr.drive, x0 = tr.x0, y0 = tr.y0, x1 = tr.x1, y1 = tr.y1, h = h })
end
-- would waiting for the safe hours make the trip much cheaper? (dwDayWait, Night / Day setting only)
function BR.tripWait(b, th, drive, kind, hr)
    if not BR.flag("dwDayWait") then return false end
    local w = DW.read()
    hr = hr or DW.hourNow()
    if w.when == 1 or not DW.activeAt(hr, w.when) then return false end
    local later = hr
    for i = 1, 24 do if not DW.activeAt((hr + i) % 24, w.when) then later = (hr + i) % 24; break end end
    local _, now = BR.tripCost(b, 1000, 1, kind, { startHr = hr, hoursLong = th, drive = drive })
    local _, wait = BR.tripCost(b, 1000, 1, kind, { startHr = later, hoursLong = th, drive = drive })
    return now > wait * 1.3
end
-- whole hours to wait before setting out (0 = now)
function BR.safeIn(b, th, drive, kind, hr)
    hr = hr or DW.hourNow()
    for i = 0, 23 do if not BR.tripWait(b, th, drive, kind, (hr + i) % 24) then return i end end
    return 0
end

-- a trade run's call: "wait" (safe hours), "skip" (not today), or "go" with how many people (one more on a deadly
-- road). Deals and markets never skip. tr = tripOf(...)
function BR.runPlan(b, tr, n, deal, h)
    local _, per = BR.tripCost(b, tr.tiles * 2, n, "trade", { hoursLong = tr.th * 2, drive = tr.drive, x0 = tr.x0, y0 = tr.y0, x1 = tr.x1, y1 = tr.y1, h = h })
    if not deal and BR.tripWait(b, tr.th, tr.drive, "trade") then WS.waited = WS.waited + 1; return "wait", n end
    if not deal and roll(tostring(b.id) .. "#tripskip#" .. day(h)) < math.min(0.5, per * 3) then WS.skipped = WS.skipped + 1; return "skip", n end
    if per * 100 >= BR.num("dwEscortAt") then WS.escorts = WS.escorts + 1; return "go", n + 1 end
    return "go", n
end

----------------------------------------------------------------------------------------------------------------
-- W4: real losses on the road (off screen, halfway, once a leg)
----------------------------------------------------------------------------------------------------------------
local function shellOf(uid) local sh = nil; pcall(function() sh = BR.PA().Talk.shellFor(tostring(uid)) end); return sh end
local SKIP_STATE = { wait = true, siege = true, ambushed = true, done = true }
function BR.roadRoll(run, h)
    if type(run) ~= "table" or SKIP_STATE[run.state] or not tonumber(run.leave) or not tonumber(run.arrive) then return 0 end
    if run.dRolled == run.leave then return 0 end
    if h < run.leave + (run.arrive - run.leave) * 0.5 then return 0 end
    run.dRolled = run.leave
    if not on() or not BR.flag("dwRoadLoss") then return 0 end
    if run.from == "you" and not BR.flag("dwRoadLossYou") then return 0 end
    for _, uid in ipairs(run.crew or {}) do if shellOf(uid) then return 0 end end -- someone can be seen: what happens happens
    local b = run.from == "you" and (fn(BR, "youRec") and BR.youRec() or nil) or BR.base(run.from)
    if type(b) ~= "table" or #(run.crew or {}) == 0 then return 0 end
    local tiles, th, drive = nil, run.arrive - run.leave, false
    if fn(M, "travelH") and tonumber(run.x0) then local ok, a, c, d = pcall(M.travelH, run.x0, run.y0, run.x1, run.y1, b); if ok then tiles, drive = c, d == "drive" end end
    if tiles == nil then tiles = math.sqrt(d2(run.x0 or 0, run.y0 or 0, run.x1 or 0, run.y1 or 0)) * 1.3 end
    local startHr = (DW.hourNow() - math.floor(h - run.leave)) % 24
    local kind = run.kind == "war" and "war" or (run.kind == "help" and "help" or (run.kind == "scout" and "scout" or (run.kind == "envoy" and "envoy" or "trade")))
    local n = #run.crew
    local exp, per = BR.tripCost(b, tiles, n, kind, { startHr = startHr, hoursLong = th, drive = drive, x0 = run.x0, y0 = run.y0, x1 = run.x1, y1 = run.y1, h = h })
    local cut = BR.num("dwRoadLossCut") / 100
    per = math.min(0.6, per * cut)
    WS.roadRolls = WS.roadRolls + 1
    local hits = 0
    for _, uid in ipairs(run.crew) do if roll(tostring(run.id) .. "#dead#" .. tostring(run.leave) .. "#" .. tostring(uid)) < per then hits = hits + 1 end end
    local mx, my = (run.x0 + run.x1) / 2, (run.y0 + run.y1) / 2
    local dead = {}
    if hits > 0 and fn(BR, "casualties") then dead = BR.casualties(run.crew, hits, "killed by the dead on the road", h) end
    if #dead > 0 and fn(BR, "dropCrew") then BR.dropCrew(run, dead) end
    if not isYou(b) then
        BR.deadLearnAdd(b, #dead, exp * cut, h)
        local cur = BR.placeAt(b, mx, my, h)
        if #dead > 0 then BR.placeNote(b, mx, my, cur * 1.4 + 0.2, h, "lost")
        elseif cur > 1 then BR.placeNote(b, mx, my, cur + (1 - cur) * 0.15, h, "passed") end
    end
    if #dead > 0 then
        WS.roadDead = WS.roadDead + #dead
        local to = run.legs and run.legs[run.leg] and run.legs[run.leg].to or run.target
        local toName = to == "you" and "your place" or ((BR.base(to) or {}).name or "the road")
        local names = {}
        for _, uid in ipairs(dead) do
            local nm = nil
            if fn(M, "qolName") then local ok, v = pcall(M.qolName, uid); if ok then nm = v end end
            names[#names + 1] = tostring(nm or "one of them")
        end
        local text = table.concat(names, ", ") .. " of " .. tostring(b.name) .. " " .. (#dead > 1 and "were" or "was") .. " killed by the dead on the way " .. (run.state == "home" and "home from " or "to ") .. tostring(toName)
        if not isYou(b) then BR.event(b, text, "death") end
        if run.from == "you" and fn(BR, "campLetter") then pcall(BR.campLetter, text, true) end
        if fn(M, "outNews") then pcall(M.outNews, "death", text, mx, my) end
        if not isYou(b) and fn(BR, "interrupt") then BR.interrupt(b, "lost") end
    end
    return #dead
end

----------------------------------------------------------------------------------------------------------------
-- the daily bookkeeping (a manager: no bids, once a day per group)
----------------------------------------------------------------------------------------------------------------
function BR.worldDay(b, sit, h, s)
    if not on() or s.wDay == day(h) then return end
    s.wDay = day(h)
    if not isYou(b) then
        BR.deadLearnAdd(b, 0, BR.homeExpectDay(b, h), h)
        pcall(BR.placeGossip, b, h)
        -- the dead seen around home (BrainDead's count while loaded) name the home cell
        local seen, seenH = tonumber(s.deadSeen) or 0, tonumber(s.deadSeenH) or -1e9
        if h - seenH < 24 and tonumber(b.x) then
            local cur = BR.placeAt(b, b.x, b.y, h)
            BR.placeNote(b, b.x, b.y, cur * 0.7 + clamp(0.7 + seen / 30, 0.5, 3) * 0.3, h, "seen")
        end
    end
end

----------------------------------------------------------------------------------------------------------------
-- wiring
----------------------------------------------------------------------------------------------------------------
local function wrapTool(id, flag, make)
    local t = BR.tools and BR.tools[id] or nil
    if type(t) ~= "table" or type(t.start) ~= "function" then return false end
    if t[flag] then return true end
    t[flag] = true
    t.start = make(t.start)
    return true
end
local function install()
    -- the situation: strength against the dead, margin, and raids weighed against the road
    K.wrap(BR, "situation", "BrainWorldSit", function(orig) return function(b, h, ...)
        local sit = orig(b, h, ...)
        if type(sit) ~= "table" or not on() or type(b) ~= "table" then return sit end
        local w = BR.world()
        sit.strDead = BR.strDead(b, w)
        sit.danger = BR.localDanger(b, h, sit, w)
        sit.margin = sit.strDead / math.max(0.05, BR.num("dwNeed") * sit.danger)
        local s = BR.of(b)
        s.wMargin, s.wDanger, s.wStrDead = sit.margin, sit.danger, sit.strDead
        -- prey: gain minus what the trip costs in lives
        local keep, best = {}, 0
        for _, p in ipairs(sit.prey or {}) do
            local lost = BR.tripCostTo(b, p.id, 3, "war", h)
            p.cost = lost * BR.num("dwLifeWorth")
            p.gain = (tonumber(p.gain) or 0) - p.cost
            if p.gain > 0 then keep[#keep + 1] = p; if p.sure and p.gain > best then best = p.gain end
            else WS.raidsDropped = WS.raidsDropped + 1 end
        end
        table.sort(keep, function(a, c) if a.gain ~= c.gain then return a.gain > c.gain end return tostring(a.id) < tostring(c.id) end)
        sit.prey = keep
        sit.opportunity = best
        return sit
    end end)
    -- stances: the margin lifts safety, damps growth; under the bad line no wars / revenge / outposts
    K.wrap(BR, "scoreStances", "BrainWorldStances", function(orig) return function(b, sit, h, ...)
        local sc, disc = orig(b, sit, h, ...)
        local m = type(sit) == "table" and tonumber(sit.margin) or nil
        if type(sc) ~= "table" or m == nil or not on() then return sc, disc end
        local low, bad = BR.num("dwMarginLow") / 100, BR.num("dwMarginBad") / 100
        if m < low then
            local k = clamp((low - m) / math.max(0.01, low), 0, 1)
            sc.secure = (sc.secure or 0) + 0.4 * k
            sc.survive = math.max(sc.survive or 0, m < bad and (0.3 + 0.5 * k) or 0)
            sc.grow = (sc.grow or 0) * (1 - 0.3 * k)
            sc.trade = (sc.trade or 0) * (1 - 0.3 * k)
        end
        if m < bad then sc.dominate, sc.revenge, sc.expand = 0, 0, 0 end
        if m < BR.num("dwDominateMargin") / 100 then sc.dominate = 0 end
        sc.grow = math.max(sc.grow or 0, 0.05)
        return sc, disc
    end end)
    -- revenge marches weigh the road too (no loot to weigh: the grudge is the gain)
    K.wrap(BR, "warTarget", "BrainWorldWar", function(orig) return function(b, sit, h, s, ...)
        local t = orig(b, sit, h, s, ...)
        if type(t) ~= "table" or t.scout or not on() or type(t.k) ~= "table" then return t end
        local lost = BR.tripCostTo(b, t.id, 3, "war", h)
        local want = 1 + (fn(BR, "grudgeV") and BR.grudgeV(b, t.id, h) or 0) / 40
        if lost * BR.num("dwLifeWorth") > want then WS.raidsDropped = WS.raidsDropped + 1; return nil end
        return t
    end end)
    -- the old paper raids (war parties off): not while the dead have them beat
    if fn(M, "dirRaid") then
        K.wrap(M, "dirRaid", "BrainWorldPaperRaid", function(orig) return function(b, h, far, ...)
            if on() and type(b) == "table" and type(b.brain) == "table" and tonumber(b.brain.wMargin) and b.brain.wMargin < BR.num("dwMarginBad") / 100 then
                local mood = fn(M, "nbMood") and select(1, M.nbMood(b)) or "steady"
                if mood ~= "desperate" then WS.raidsDropped = WS.raidsDropped + 1; return nil end
            end
            return orig(b, h, far, ...)
        end end)
    end
    -- scouts: nobody's sent where a lone scout would most likely die (your camp's orders stand)
    wrapTool("scoutRun", "_worldWrapped", function(start) return function(b, people, target, ...)
        if on() and not isYou(b) and type(target) == "table" and target.to ~= nil then
            local _, per = BR.tripCostTo(b, target.to, 1, "scout", hours())
            if per * 100 > BR.num("dwScoutMax") then WS.scoutsHeld = WS.scoutsHeld + 1; BR.of(b).scoutH = hours(); return false end
        end
        return start(b, people, target, ...)
    end end)
    -- war parties, scouts, envoys: wait for the safe hours (not help: friends in a fight can't wait)
    K.wrap(BR, "launch", "BrainWorldLaunch", function(orig) return function(b, kind, to, people, h, opts, ...)
        if on() and type(b) == "table" and not isYou(b) and kind ~= "help" and fn(T(), "placeXY") then
            local ok, x, y = pcall(T().placeXY, to)
            local tr = ok and tonumber(x) and tripOf(b, x, y) or nil
            if tr and BR.tripWait(b, tr.th, tr.drive, kind) then WS.waited = WS.waited + 1; return nil, "wait_day" end
        end
        return orig(b, kind, to, people, h, opts, ...)
    end end)
    local t = T()
    if type(t) == "table" then
        -- trade runs: one more person on a deadly road, fewer runs (deals still go), the safe hours
        K.wrap(t, "startRun", "BrainWorldRuns", function(orig) return function(b, legs, h, opts, ...)
            opts = opts or {}
            if on() and type(b) == "table" and not isYou(b) and b.id ~= "you" and opts.owner == nil and type(legs) == "table" and type(legs[1]) == "table" and fn(t, "placeXY") then
                local ok, x, y = pcall(t.placeXY, legs[1].to)
                local tr = ok and tonumber(x) and tripOf(b, x, y) or nil
                if tr then
                    local n = math.max(1, math.floor(tonumber(opts.crewN) or t.num("runCrew")))
                    local act, n2 = BR.runPlan(b, tr, n, opts.kind == "deal" or opts.deal ~= nil, h)
                    if act == "wait" then return nil, "wait_day" end
                    if act == "skip" then return nil, "road_dead" end
                    if n2 > n then opts.crewN = n2 end
                end
            end
            return orig(b, legs, h, opts, ...)
        end end)
        -- W3: a leg done in the fast hours: they stay where they are (the other group's place) till the safe hours,
        -- then set out on the next leg (off screen only; your own people and help runs go when they go)
        K.wrap(t, "legDone", "BrainWorldStay", function(orig) return function(run, h, ...)
            local before = type(run) == "table" and run.leave or nil
            local r = orig(run, h, ...)
            if type(run) == "table" and (run.state == "out" or run.state == "home") and tonumber(run.leave) and run.leave ~= before and math.abs(run.leave - h) < 0.01
                    and on() and run.from ~= "you" and run.kind ~= "help" then
                local b = BR.base(run.from)
                local seen = false
                for _, uid in ipairs(run.crew or {}) do if shellOf(uid) then seen = true end end
                local th = (tonumber(run.arrive) or h) - run.leave
                if b and not seen and th > 0 then
                    local wait = BR.safeIn(b, th, false, run.kind == "war" and "war" or "trade")
                    if wait > 0 then run.leave, run.arrive = run.leave + wait, run.arrive + wait; run.stayedDay = true; WS.waited = WS.waited + 1 end
                end
            end
            return r
        end end)
        -- W4: the road kills off screen
        K.wrap(t, "runStep", "BrainWorldRoad", function(orig) return function(run, h, ...)
            pcall(BR.roadRoll, run, h)
            return orig(run, h, ...)
        end end)
    end
    -- W6 / W7: what the dead did at home (horde hits: the dead on the base's cell; overrun deaths are learned)
    K.wrap(M, "nbAttack", "BrainWorldAttack", function(orig) return function(b, haven, crew, home, h, kind, ...)
        local res, dead = orig(b, haven, crew, home, h, kind, ...)
        if on() and type(b) == "table" and type(b.lastAttack) == "table" and b.lastAttack.kind == "horde" then
            local n = type(dead) == "table" and #dead or 0
            if n > 0 then BR.deadLearnAdd(b, n, 0, h) end
            if tonumber(b.x) then
                local cur = BR.placeAt(b, b.x, b.y, h)
                local up = ({ repelled = 1.05, damaged = 1.2, overrun = 1.4, overrun_held = 1.4 })[tostring(res)] or 1.05
                BR.placeNote(b, b.x, b.y, cur * up, h, "horde")
            end
        end
        return res, dead
    end end)
    -- W6: a member killed by the dead while loaded
    if fn(M, "nbOnDeath") then
        K.wrap(M, "nbOnDeath", "BrainWorldDeath", function(orig) return function(body, uid, killer, ...)
            local b = nil
            if on() and fn(M, "nbOfMember") then local ok, v = pcall(M.nbOfMember, uid); if ok then b = v end end
            local r = orig(body, uid, killer, ...)
            if type(b) == "table" and killer ~= nil then
                local byDead = false
                pcall(function()
                    if instanceof(killer, "IsoZombie") then
                        byDead = true
                        local Perc = BR.PA().Perception
                        if fn(Perc, "activeActorForShell") and Perc.activeActorForShell(killer) ~= nil then byDead = false end -- an A-Life person
                    end
                end)
                if byDead then BR.deadLearnAdd(b, 1, 0, hours()) end
            end
            return r
        end end)
    end
    -- W8: the debug line (brainDebug), once a day per group
    K.wrap(BR, "think", "BrainWorldDebug", function(orig) return function(b, h, why, ...)
        local st = orig(b, h, why, ...)
        if BR.setting("brainDebug") == true and on() and type(b) == "table" and why == "day" then
            local s = BR.of(b)
            print(TAG .. " " .. tostring(b.name) .. ": str vs people " .. r2(BR.str(b)) .. ", vs dead " .. r2(s.wStrDead) .. ", danger " .. r2(s.wDanger)
                .. ", margin " .. r2(s.wMargin) .. ", " .. tostring(st) .. " (" .. tostring(BR.marginWord(tonumber(s.wMargin), s.wDanger) or "the dead are no worse than usual") .. ")")
        end
        return st
    end end)
    -- words: the AI's picture of them
    K.wrap(BR, "why", "BrainWorldWhy", function(orig) return function(b, h, ...)
        local w = orig(b, h, ...)
        if w and on() and type(b) == "table" and type(b.brain) == "table" then
            local mw = BR.marginWord(tonumber(b.brain.wMargin), b.brain.wDanger)
            if mw then w = w .. "; " .. mw end
            local pw = BR.placeWords(b, h or hours())
            if pw then w = w .. "; " .. pw end
        end
        return w
    end end)
    -- the daily bookkeeping rides the managers (your camp's list too)
    local have = false
    for _, mg in ipairs(BR.managers or {}) do if mg.name == "world" then have = true end end
    if not have and type(BR.managers) == "table" then BR.managers[#BR.managers + 1] = { name = "world", f = BR.worldDay } end
    if type(BR.YOU_MANAGERS) == "table" then BR.YOU_MANAGERS.world = true end
    return true
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainWorld")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": " .. (on() and "on" or "off") .. ", " .. BR.worldLine()
                .. ", road losses " .. (BR.flag("dwRoadLoss") and "on" or "off") .. ", learning " .. (BR.flag("dwLearn") and "on" or "off") .. ", places " .. (BR.flag("dwPlaces") and "on" or "off"))
        end)
    end
end
