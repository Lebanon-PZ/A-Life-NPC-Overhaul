-- A-Life NPC Overhaul: WINTER, order W1 (docs/specs/WINTER-SPEC.md). Season-aware foraging in three places, every number
-- a setting. Nothing here runs per tick or per frame. Food is never made: this only scales yields that already exist.
--   1. NPC bases off screen    M.nbStep reads ALifeWinter.baseMul(season) instead of a hard-coded table
--   2. A-Life live camp forage ProjectALife.CampLife.forageScale is wrapped (times the season percent)
--   3. Jeem resident stores    R.stores.foragePerDay = the value Jeem shipped with x the season percent (once a game day)
-- Winter is harsher than before by default (25 percent, was 45). winterForage off = today's hard-coded numbers exactly.
-- Later orders (W2 build-up, W3-W5 hunger ladder) add to this file.
-- Server / single player only (ALifeSide "world"). Log tag [ALifeWinter]; state is in memory, nothing is saved.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeBrain"
local Events = ALifeSide.hooks("world", "ALifeWinter")
local BR = ALifeBrain
local M = type(BR) == "table" and BR.M or nil
if type(BR) ~= "table" or type(M) ~= "table" then return end

ALifeWinter = ALifeWinter or {}
local W = ALifeWinter
local TAG = "[ALifeWinter]"
W.VERSION = ALifeSide.MOD_VERSION

BR.defaults({
    winterForage = true,       -- master switch: season-aware foraging (off = the old hard-coded numbers)
    forageSpringPct = 95,      -- forage in spring, percent of normal
    forageSummerPct = 115,     -- summer
    forageAutumnPct = 105,     -- autumn
    forageWinterPct = 25,      -- winter (harsh; the old game was 45)
    winterCampForage = true,   -- the season also applies to A-Life's live camp foraging
    winterJeemForage = true,   -- the season also applies to Jeem's resident stores
    winterDebug = false,       -- dev: print every winter line, and the test helpers work
})
BR.addRows({
    { "winterForage", "Winter: foraging follows the season (off = the old fixed numbers)" },
    { "forageSpringPct", "Winter: spring forage, percent of normal", { 50, 75, 95, 120 } },
    { "forageSummerPct", "Winter: summer forage, percent of normal", { 80, 100, 115, 150 } },
    { "forageAutumnPct", "Winter: autumn forage, percent of normal", { 60, 85, 105, 130 } },
    { "forageWinterPct", "Winter: winter forage, percent of normal (the old game was 45)", { 10, 25, 45, 70, 100 } },
    { "winterCampForage", "Winter: the season also applies to live camp foraging (A-Life)" },
    { "winterJeemForage", "Winter: the season also applies to resident stores (Jeem)" },
    { "winterDebug", "Winter: print every winter line (and enable the test helpers)" },
})

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function hours() return BR.hours() end
local function debugOn() return BR.setting("winterDebug") == true end
local function log(msg) print(TAG .. " " .. tostring(msg)) end

-- today's numbers (what winterForage off gives, and the fallback if a setting is unreadable)
W.OLD = { spring = 95, summer = 115, autumn = 105, winter = 45 }
W.KEYS = { spring = "forageSpringPct", summer = "forageSummerPct", autumn = "forageAutumnPct", winter = "forageWinterPct" }
W.stats = W.stats or { baseCalls = 0, campCalls = 0, jeemWrites = 0, days = 0 }
W.hooks = W.hooks or { camp = false, jeem = false }

----------------------------------------------------------------------------------------------------------------
-- season + percent. Cached per game day (and per override): a call in a busy loop is a compare and a table read.
----------------------------------------------------------------------------------------------------------------
local cache = { day = -1, ov = false, season = "summer", on = true, pct = {} }
local function refresh()
    local ov = M.nbSeasonOverride
    local day = math.floor(hours() / 24)
    if cache.day == day and cache.ov == (ov or false) then return cache end
    cache.day, cache.ov = day, (ov or false)
    cache.season = type(M.nbSeason) == "function" and M.nbSeason() or "summer"
    cache.on = BR.flag("winterForage")
    for s, k in pairs(W.KEYS) do
        local v = tonumber(BR.setting(k))
        if v == nil or v ~= v then v = W.OLD[s] end
        cache.pct[s] = math.max(0, math.min(200, v))
    end
    return cache
end
-- the settings can change mid-day (Settings window): drop the cache, the next call reads them again
function W.dirty() cache.day = -1 end
function W.season() return refresh().season end
-- percent of normal forage for a season (nil season = now). winterForage off: today's numbers.
function W.foragePct(season)
    local c = refresh()
    season = season or c.season
    if not c.on then return W.OLD[season] or 100 end
    local v = c.pct[season]
    if v == nil then v = W.OLD[season] or 100 end
    return v
end
-- the multiplier M.nbStep uses (percent / 100); called once per base step
function W.baseMul(season)
    W.stats.baseCalls = W.stats.baseCalls + 1
    return W.foragePct(season) / 100
end
-- game days to the next 1 December (0 on 1 December itself; used by W2)
function W.daysToWinter()
    if tonumber(W.daysToWinterOverride) ~= nil then return tonumber(W.daysToWinterOverride) end
    local mo, d = nil, nil
    pcall(function() local t = getGameTime(); mo, d = tonumber(t:getMonth()), tonumber(t:getDay()) end)
    if mo == nil or d == nil then return 0 end
    -- getMonth: 0 = January ... 11 = December; getDay: 0-based day of the month
    if mo == 11 then return 0 end
    local len = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    local left = (len[mo + 1] or 30) - d - 1
    for m = mo + 1, 10 do left = left + len[m + 1] end
    return left + 1
end

----------------------------------------------------------------------------------------------------------------
-- hook 2: A-Life live camp foraging. Camp.forageScale is called through the table (Camp.forageScale()), so a wrap holds.
-- Call rate: A-Life's own, once per forage attempt per NPC. Cost: one multiply on a cached number.
----------------------------------------------------------------------------------------------------------------
local function campTable() return type(ProjectALife) == "table" and ProjectALife.CampLife or nil end
function W.installCamp()
    if W.hooks.camp then return true end
    local C = campTable()
    if not fn(C, "forageScale") then return false end
    local orig = C.forageScale
    C.forageScale = function(...)
        local v = orig(...)
        if type(v) ~= "number" then return v end
        W.stats.campCalls = W.stats.campCalls + 1
        if BR.flag("winterForage") and BR.flag("winterCampForage") then return v * W.foragePct() / 100 end
        return v
    end
    W.hooks.camp = true
    return true
end

----------------------------------------------------------------------------------------------------------------
-- hook 3: Jeem resident stores. foragePerDay is set from the value Jeem shipped with (read once), never from the
-- current value, so it can't shrink day by day. Call rate: once per game day (and once at install).
----------------------------------------------------------------------------------------------------------------
local function jeemStores()
    local j = type(ProjectALifeJimmy) == "table" and ProjectALifeJimmy or nil
    local R = j and j.Residents
    local St = R and R.stores
    return type(St) == "table" and St or nil
end
function W.installJeem()
    local St = jeemStores()
    if St == nil or tonumber(St.foragePerDay) == nil then return false end
    if W.jeemBase == nil then W.jeemBase = tonumber(St.foragePerDay) end
    W.hooks.jeem = true
    return true
end
function W.applyJeem()
    local St = jeemStores()
    if St == nil or W.jeemBase == nil then return false end
    local want = W.jeemBase
    if BR.flag("winterForage") and BR.flag("winterJeemForage") then want = W.jeemBase * W.foragePct() / 100 end
    if St.foragePerDay ~= want then St.foragePerDay = want; W.stats.jeemWrites = W.stats.jeemWrites + 1 end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- the daily hook (server / single player): refresh the cache, write Jeem's value, one log line when the season changes
----------------------------------------------------------------------------------------------------------------
function W.daily()
    W.dirty()
    local c = refresh()
    W.stats.days = W.stats.days + 1
    pcall(W.installCamp)
    if not W.hooks.jeem then pcall(W.installJeem) end
    pcall(W.applyJeem)
    if W.lastSeason ~= c.season then
        W.lastSeason = c.season
        log("season " .. c.season .. ", forage " .. W.foragePct() .. "%" .. (c.on and "" or " (old fixed numbers)"))
    elseif debugOn() then
        log("day " .. c.day .. " " .. c.season .. " forage " .. W.foragePct() .. "%")
    end
end

function W.install()
    pcall(W.installCamp)
    pcall(W.installJeem)
    return (W.hooks.camp and 1 or 0) + (W.hooks.jeem and 1 or 0)
end

----------------------------------------------------------------------------------------------------------------
-- test helpers (winterDebug on only; W1 tests 1 to 4). Console: ALifeWinter.stepBase(id, 24)
----------------------------------------------------------------------------------------------------------------
function W.stepBase(id, hrs)
    if not debugOn() then return "winterDebug is off" end
    local b = M.nbOf(id)
    if b == nil then return "no such base" end
    W.dirty()
    local before = tonumber(b.food) or 0
    b.simH = (tonumber(b.simH) or hours()) - (tonumber(hrs) or 24) -- the base thinks that much time has passed
    pcall(M.nbSimBase, b, hours(), nil, true)
    local after = tonumber(b.food) or 0
    log("stepBase " .. tostring(id) .. " " .. tostring(hrs) .. "h food " .. before .. " -> " .. after .. " (rations " .. tostring(b.rations) .. ")")
    return after - before
end
-- removes abstract rations only; never adds food or items
function W.drain(id, days)
    if not debugOn() then return "winterDebug is off" end
    local b = M.nbOf(id)
    if b == nil then return "no such base" end
    b.rations = math.max(0, (tonumber(b.rations) or 0) - (tonumber(days) or 0) * math.max(1, tonumber(b.crewN) or 1))
    return b.rations
end
function W.report()
    local c = refresh()
    local out = { "season " .. c.season .. (M.nbSeasonOverride and " (override)" or "") .. ", winterForage " .. (c.on and "on" or "off") }
    for _, s in ipairs({ "spring", "summer", "autumn", "winter" }) do out[#out + 1] = s .. " " .. W.foragePct(s) .. "%" end
    out[#out + 1] = "camp hook " .. tostring(W.hooks.camp) .. " (live scale now " .. tostring(fn(campTable(), "forageScale") and campTable().forageScale() or "-") .. ")"
    local St = jeemStores()
    out[#out + 1] = "jeem hook " .. tostring(W.hooks.jeem) .. " (base " .. tostring(W.jeemBase) .. ", now " .. tostring(St and St.foragePerDay) .. ")"
    out[#out + 1] = "counts: base steps " .. W.stats.baseCalls .. ", camp calls " .. W.stats.campCalls .. ", jeem writes " .. W.stats.jeemWrites .. ", days " .. W.stats.days
    log("report: " .. table.concat(out, "; "))
    return table.concat(out, "; ")
end

----------------------------------------------------------------------------------------------------------------
-- install: at load, at game start (OnServerStarted on a dedicated server, via the hooks proxy), and a few retries
-- while A-Life / Jeem are still loading (a game minute apart, 10 tries at most, then the handler removes itself)
----------------------------------------------------------------------------------------------------------------
pcall(W.install)
if type(Events) == "table" then
    if Events.OnGameStart then
        Events.OnGameStart.Add(function()
            local n = W.install()
            pcall(W.daily)
            log("ready v" .. tostring(W.VERSION) .. ": winter forage (" .. n .. "/2 hooks on A-Life camp forage and Jeem stores, " .. (BR.flag("winterForage") and "on" or "off") .. ")")
        end)
    end
    if Events.EveryDays then Events.EveryDays.Add(function() pcall(W.daily) end) end
    if Events.EveryOneMinute and not (W.hooks.camp and W.hooks.jeem) then
        local tries = 0
        local function retry()
            tries = tries + 1
            if not (W.hooks.camp and W.hooks.jeem) then W.install() end
            if (W.hooks.camp and W.hooks.jeem) or tries >= 10 then
                if not (W.hooks.camp and W.hooks.jeem) then
                    log("gave up hooking after " .. tries .. " tries: " .. (W.hooks.camp and "" or "camp ") .. (W.hooks.jeem and "" or "jeem"))
                end
                Events.EveryOneMinute.Remove(retry)
            end
        end
        Events.EveryOneMinute.Add(retry)
    end
end
return W
