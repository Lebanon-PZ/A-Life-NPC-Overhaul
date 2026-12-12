-- A-Life NPC Overhaul pre-1.0 (Dec 7 live test, entry 16): A-Life outposts only by real people.
-- A-Life's OutpostDirector (42.20) rolls a site near a player every 20-30 game minutes, stamps a ready-made layout
-- (roadblock, field base, held house...) in batches out of sight, then SPAWNS a fresh garrison for a faction
-- (WorldPressure.spawn, "admin_spawn ... mode=guard"), later task squads, refills and avengers too. Nobody walked
-- there, nobody built it (Joe's log: police_roadblock_s at West Point, 3 new KSP SRT guards). Hard rule 1.
-- Now (setting realOutposts, on):
--   * a site is proposed only for a real group of ours that is ready to found an outpost (M.opReady + the brain's
--     "outpost" gate) and whose base is within realOutpostReach tiles of where A-Life looks; the site takes that
--     group's faction. No such group: no site ("no_real_group").
--   * once placed, 2-3 of the group's own people are sent to hold it (M.opSend: a real outpost group, a real share of
--     the stash; A-Life's own haven walk takes them there). If nobody can go, the site is dropped.
--   * the layout goes up only while at least one of them is on site, realOutpostPace pieces per builder per game hour
--     (A-Life: up to 100 pieces a pass).
--   * A-Life never spawns people for any outpost (garrison, task squads, refills, avengers). Admin tools still can.
--   * realOutpostRuins (on): when a site's time runs out, what was built stays standing (A-Life tears it down).
-- Arrivals (A-Life filling the world back up to its population) are untouched: that is A-Life's spawner, not here.
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeRealOutposts")
require "ALifeLLMTalk/ALifeLLMTalk_Main"
require "ALifeNPCOverhaul/ALifeSettleLog" -- settlement Fix 1: [ALifeSettle] gate lines (no play change)

ALifeRealOutposts = ALifeRealOutposts or {}
local R = ALifeRealOutposts
local TAG = "[ALifeRealOutposts]"
R.metrics = R.metrics or { noGroup = 0, founded = 0, noCrew = 0, held = 0, built = 0, refused = 0, ruins = 0 }
R.bank = R.bank or {}
R.told = R.told or {}

local M = ALifeLLMTalk
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function log(msg) print(TAG .. " " .. tostring(msg)) end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end

R.DEFAULTS = { realOutposts = true, realOutpostReach = 400, realOutpostPace = 6, realOutpostRuins = true }
R.ROWS = {
    { "realOutposts", "A-Life outposts only by real groups: their own people walk there, build it and hold it (no made-up guards)" },
    { "realOutpostReach", "... a group founds one this far from its base at most (tiles)", { 200, 400, 600 } },
    { "realOutpostPace", "... pieces each builder puts up per game hour", { 3, 6, 12, 24 } },
    { "realOutpostRuins", "When an A-Life outpost's time is up, what was built stays standing" },
}
function R.settings()
    if type(M) ~= "table" or type(M.settings) ~= "table" then return end
    for k, v in pairs(R.DEFAULTS) do if M.settings[k] == nil then M.settings[k] = v end end
    if type(M.fileKeys) == "table" then
        local have = {}
        for _, k in ipairs(M.fileKeys) do have[k] = true end
        for k in pairs(R.DEFAULTS) do if not have[k] then M.fileKeys[#M.fileKeys + 1] = k end end
    end
    if type(M.settingRows) == "table" then
        local have = {}
        for _, r in ipairs(M.settingRows) do have[r[1]] = true end
        for _, r in ipairs(R.ROWS) do if not have[r[1]] then M.settingRows[#M.settingRows + 1] = r end end
    end
    if type(M.settingCatOf) == "table" then for _, r in ipairs(R.ROWS) do M.settingCatOf[r[1]] = "Groups, trade and the world" end end
end
R.settings() -- at load: keys must be known before the settings file is read

function R.get(key)
    local v = nil
    if type(M) == "table" and type(M.settings) == "table" then v = M.settings[key] end -- no a-and-b-or-c: false must stay false
    if v == nil then v = R.DEFAULTS[key] end
    return v
end
function R.on() return R.get("realOutposts") ~= false end

----------------------------------------------------------------------------------------------------------------
-- who can found one: a real group, ready (opReady), let by the brain, base close enough to where A-Life looks
----------------------------------------------------------------------------------------------------------------
local function xyOf(p)
    if type(p) ~= "table" and type(p) ~= "userdata" then return nil end
    if type(p.x) == "number" and type(p.y) == "number" then return p.x, p.y end
    local x, y = nil, nil
    pcall(function() x, y = p:getX(), p:getY() end)
    return tonumber(x), tonumber(y)
end
function R.founderNear(x, y, h)
    if x == nil or not fn(M, "nbActive") or not fn(M, "opReady") then return nil end
    local reach = tonumber(R.get("realOutpostReach")) or 400
    local best, bd = nil, reach * reach
    for _, b in ipairs(M.nbActive() or {}) do
        if type(b) == "table" and tonumber(b.x) and tonumber(b.y) and b.faction ~= nil then
            local d = (b.x - x) ^ 2 + (b.y - y) ^ 2
            if d <= bd then
                local ok, ready = pcall(M.opReady, b, h)
                local gate = true
                if ok and ready and type(ALifeBrain) == "table" and fn(ALifeBrain, "gateOpen") then
                    local okG, g = pcall(ALifeBrain.gateOpen, "outpost", b); gate = okG and g ~= false
                end
                if ok and ready and gate then best, bd = b, d end
            end
        end
    end
    return best
end

-- the people of a real-crew site who are on it now (alive, within the bounds + 6)
function R.onSite(site)
    if type(site) ~= "table" or type(site.alnoCrew) ~= "table" then return 0 end
    local reg, bo = PA().ActorRegistry, site.bounds or {}
    local n = 0
    for _, uid in ipairs(site.alnoCrew) do
        local r = fn(reg, "read") and reg.read(tostring(uid)) or nil
        local p = type(r) == "table" and r.lifecycle ~= "dead" and r.worldPosition or nil
        if type(p) == "table" and tonumber(p.x) and tonumber(p.y) and tonumber(bo.x1) then
            if p.x >= bo.x1 - 6 and p.x <= (tonumber(bo.x2) or bo.x1) + 6 and p.y >= bo.y1 - 6 and p.y <= (tonumber(bo.y2) or bo.y1) + 6 then n = n + 1 end
        end
    end
    return n
end

----------------------------------------------------------------------------------------------------------------
-- the wraps
----------------------------------------------------------------------------------------------------------------
function R.wrapPropose(D)
    if D._alnoReal or not fn(D, "proposeOpen") or not fn(D, "proposeFinish") then return D._alnoReal == true end
    D._alnoReal = true
    local open = D.proposeOpen
    D.proposeOpen = function(h, forced, ...)
        local job, why = open(h, forced, ...)
        if job == nil or forced ~= nil or not R.on() then return job, why end
        local x, y = xyOf(job.picked) -- A-Life's players(): { x, y, z, player }
        if x == nil and type(job.picked) == "table" then x, y = xyOf(job.picked.player) end
        local b = R.founderNear(x, y, tonumber(h) or hours())
        if b == nil then
            R.metrics.noGroup = R.metrics.noGroup + 1
            -- settlement Fix 1: say why (counting runs at most once a game hour, inside ALifeSettle.noRealGroup)
            if type(ALifeSettle) == "table" and fn(ALifeSettle, "noRealGroup") and ALifeSettle.on() then
                pcall(ALifeSettle.noRealGroup, x, y, tonumber(h) or hours(), tonumber(R.get("realOutpostReach")) or 400)
            end
            return nil, "no_real_group"
        end
        job.forceFaction, job.alnoFounder = b.faction, b.id
        return job, why
    end
    local finish = D.proposeFinish
    D.proposeFinish = function(job, candidate, h, ...)
        local site, why = finish(job, candidate, h, ...)
        if type(site) ~= "table" or type(job) ~= "table" or job.alnoFounder == nil then return site, why end
        local st = fn(M, "nbStore") and M.nbStore() or nil
        local b = st and st.byId and st.byId[job.alnoFounder] or nil
        local what = "outpost"
        pcall(function() local p = PA().OutpostPresets.get(site.presetId); if p and p.label then what = string.lower(p.label) end end)
        local c = { key = "outpost-site:" .. tostring(site.id), bounds = site.bounds, center = { x = site.x, y = site.y }, why = { what } }
        local o, go = nil, nil
        if b ~= nil and fn(M, "opSend") then
            local ok, a, g = pcall(M.opSend, b, { c = c, what = what }, h)
            if ok then o, go = a, g else log("send failed: " .. tostring(a)) end
        end
        local Reg = PA().OutpostRegistry
        if type(o) ~= "table" or type(go) ~= "table" or #go == 0 then
            R.metrics.noCrew = R.metrics.noCrew + 1
            pcall(function() PA().WorldPressure.release(site.pressureTicket, h) end)
            pcall(Reg.expire, site.id, site.revision, h, "no_real_crew")
            return nil, "no_real_crew"
        end
        local uids = {}
        for i, r in ipairs(go) do uids[i] = tostring(r.uid) end
        local fresh = site
        pcall(function()
            fresh = Reg.update(site.id, site.revision, function(s) s.alnoCrew, s.alnoGroup = uids, o.id end) or site
        end)
        if fresh.alnoCrew == nil then fresh.alnoCrew, fresh.alnoGroup = uids, o.id end
        R.metrics.founded = R.metrics.founded + 1
        log(tostring(b.name) .. " sent " .. #uids .. " to build and hold a " .. what .. " (" .. tostring(site.id) .. ")")
        return fresh, why
    end
    return true
end

-- the layout goes up only while their people are there, at their pace
function R.wrapBuilder(B)
    if B._alnoReal or not fn(B, "execute") then return B._alnoReal == true end
    B._alnoReal = true
    local exec = B.execute
    B.execute = function(sheet, site, roll, budget, hold, ...)
        if type(site) ~= "table" or type(site.alnoCrew) ~= "table" or not R.on() then return exec(sheet, site, roll, budget, hold, ...) end
        local h = hours()
        local bank = R.bank[site.id] or { at = h, pieces = 0 }
        R.bank[site.id] = bank
        local n = R.onSite(site)
        local dt = math.max(0, math.min(24, h - (tonumber(bank.at) or h)))
        bank.at = h
        if n <= 0 then R.metrics.held = R.metrics.held + 1; return true, 0, false end
        bank.pieces = math.min(tonumber(budget) or 100, bank.pieces + dt * n * (tonumber(R.get("realOutpostPace")) or 6))
        local can = math.floor(bank.pieces)
        if can < 1 then return true, 0, false end
        local ok, placed, done = exec(sheet, site, roll, can, hold, ...)
        bank.pieces = math.max(0, bank.pieces - math.max(tonumber(placed) or 0, ok and 1 or 0))
        if ok then R.metrics.built = R.metrics.built + (tonumber(placed) or 0) end
        if done == true then R.bank[site.id] = nil end
        return ok, placed, done
    end
    return true
end

-- no people made up for outposts: garrison waves, task squads, refills, avengers
function R.isOutpostSpawn(args)
    if type(args) ~= "table" then return false end
    if args.outpostId ~= nil or args.outpostSquadId ~= nil then return true end
    return string.sub(tostring(args.requestId or ""), 1, 7) == "outpost"
end
function R.wrapSpawn(Pz)
    if Pz._alnoReal or not fn(Pz, "spawn") then return Pz._alnoReal == true end
    Pz._alnoReal = true
    local spawn = Pz.spawn
    Pz.spawn = function(service, player, args, h, options, admin, ...)
        if R.on() and R.isOutpostSpawn(args) and admin ~= true and args.adminPick ~= true
                and not (type(options) == "table" and options.census == false) then
            R.metrics.refused = R.metrics.refused + 1
            local key = tostring(args.outpostId or args.requestId)
            local now = hours()
            if (R.told[key] or -1e9) < now - 24 then
                R.told[key] = now
                log("no made-up people for outpost " .. key .. " (only real groups hold outposts)")
            end
            return false
        end
        return spawn(service, player, args, h, options, admin, ...)
    end
    return true
end

-- what was built stays when the site's time is up
function R.wrapTeardown(D)
    if D._alnoRuins or not fn(D, "drainRow") then return D._alnoRuins == true end
    D._alnoRuins = true
    local drain = D.drainRow
    D.drainRow = function(prop, siteId, limits, ...)
        if R.get("realOutpostRuins") ~= false then R.metrics.ruins = R.metrics.ruins + 1; return "gone", 0 end
        return drain(prop, siteId, limits, ...)
    end
    return true
end

function R.install()
    R.settings()
    local pa = PA()
    local n = 0
    if type(pa.OutpostDirector) == "table" then
        if R.wrapPropose(pa.OutpostDirector) then n = n + 1 end
        if R.wrapTeardown(pa.OutpostDirector) then n = n + 1 end
    end
    if type(pa.OutpostBuilder) == "table" and R.wrapBuilder(pa.OutpostBuilder) then n = n + 1 end
    if type(pa.WorldPressure) == "table" and R.wrapSpawn(pa.WorldPressure) then n = n + 1 end
    log("ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": " .. n .. "/4 hooks (founding, building, no made-up guards, ruins); "
        .. (R.on() and "real groups only" or "off: A-Life's own outposts"))
    return n
end
if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(R.install) end) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(function() pcall(R.install) end) end
end
