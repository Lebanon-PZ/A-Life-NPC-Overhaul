-- A-Life NPC Overhaul pre-1.0: BRAIN JOBS BECOME REAL WORK (Joe Nov 27: "NPCs still doing idle animations, not doing
-- something productive, just wasting time").
-- Why: the brain's allocator (ALifeBrainAlloc) hands each stranger at home a job (guard, economy, build, clear, idle),
-- but for strangers that job was only a label (memory.alcpJob / brain.jobs); what they actually do is A-Life's own
-- activity planner (ProjectALife.ActivityPlanner: scavenge, hunt, fish, forage, fetch water, fortify, patrol, haven
-- rest). The two never met, so groups picked "haven_idle" and stood around while the brain thought they were working.
-- Now: A-Life's planner has a per-group bias hook (Planner.score adds ctx.bias[activity], read in A-Life 42.20 source).
-- We fill it from the brain's jobs for that group's people: food jobs push scavenge / forage / water / hunt / fish,
-- build pushes fortify, guard and clear push patrol, and resting at the haven loses weight by how many have work.
-- A-Life still decides (needs, weather, night, health, its own eligibility); nothing is moved raw, nothing spawned.
-- World side (server in MP). Settings: brainWork (on), brainWorkBias (5, A-Life scores are ~1..10).
require "ALifeNPCOverhaul/AA_Side"
pcall(require, "ALifeNPCOverhaul/ALifeBrain")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" then return end
local fn = BR.fn
local TAG = "[ALifeBrainWork]"

BR.defaults({
    brainWork = true,      -- the brain's home jobs steer what A-Life has its people do (no more standing around)
    brainWorkBias = 5,     -- how hard (A-Life's own activity scores run about 1..10)
    brainWorkDefault = true, -- pre-1.0: a group with no brain job yet still leans toward food / supply runs (half weight)
    brainWakeHold = true,  -- pre-1.0: crews A-Life left standing after an encounter ("hold") get told what to do
    brainWakeHoldH = 1,    -- ... after this many game hours standing
    brainWakeTalkTiles = 8, -- ... never while a player is this close (tiles)
})
BR.addRows({
    { "brainWork", "Brain: groups' home jobs become real work (food runs, foraging, patrols, fortifying)" },
    { "brainWorkBias", "Brain: how hard jobs steer what they do", { 2, 5, 8, 12 } },
    { "brainWorkDefault", "Brain: groups with no job yet still go after food and supplies" },
    { "brainWakeHold", "Brain: crews left standing after an encounter get told what to do" },
    { "brainWakeHoldH", "Brain: game hours a crew stands before it's told", { 0.5, 1, 3, 6 } },
    { "brainWakeTalkTiles", "Brain: never while you're this close to them (tiles)", { 4, 8, 15 } },
})

-- brain job -> A-Life activities it pushes (activity ids from A-Life's ActivityCatalog, 42.20)
BR.WORK_PUSH = {
    economy = { "scavenge", "forage", "fetch_water", "hunt", "fish" },
    build = { "fortify" },
    guard = { "patrol_route" },
    clear = { "patrol_route" },
}
BR.WORK_REST = { idle = true, rest = true, lead = true } -- these may rest; everyone else has work

-- uid -> brain job, rebuilt at most every 20 s from the brain's bases
BR.workMap, BR.workMapAt = BR.workMap or {}, -1e12
local function now() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
function BR.workJobs()
    local t = now()
    if t - BR.workMapAt < 20000 then return BR.workMap end
    BR.workMapAt = t
    local map = {}
    if fn(M, "nbScan") then
        local ok, scan = pcall(M.nbScan)
        if ok and type(scan) == "table" and type(scan.crews) == "table" then
            for bid in pairs(scan.crews) do
                local b = BR.base(bid)
                local s = type(b) == "table" and type(b.brain) == "table" and b.brain or nil
                if s and type(s.jobs) == "table" and BR.runs(b) then
                    for uid, job in pairs(s.jobs) do map[tostring(uid)] = job end
                end
            end
        end
    end
    BR.workMap = map
    return map
end

-- the bias for one A-Life group, from its members' brain jobs (pure: testable)
function BR.workBias(uids, jobs, weight)
    local n, counts = 0, {}
    for _, uid in ipairs(uids) do
        local j = jobs[tostring(uid)]
        if j ~= nil then n = n + 1; counts[j] = (counts[j] or 0) + 1 end
    end
    if n == 0 then return nil end
    local bias, working = {}, 0
    for job, list in pairs(BR.WORK_PUSH) do
        local c = counts[job] or 0
        if c > 0 then
            working = working + c
            for _, act in ipairs(list) do bias[act] = (bias[act] or 0) + weight * c / n end
        end
    end
    for job, c in pairs(counts) do if not BR.WORK_REST[job] and BR.WORK_PUSH[job] == nil then working = working + c end end
    if working > 0 then bias.haven_idle = (bias.haven_idle or 0) - weight * working / n end
    return bias
end

local function uidsOf(list)
    local out = {}
    for _, m in ipairs(type(list) == "table" and list or {}) do
        local uid = type(m) == "table" and (m.uid or (type(m.record) == "table" and m.record.uid)) or m
        if uid ~= nil then out[#out + 1] = tostring(uid) end
    end
    return out
end
-- pre-1.0 (Nov 30, Joe: "still idling a lot at start"): a group with no brain job yet (no base of its own, or the
-- brain hasn't thought today) still has the same needs: it leans toward getting food and supplies, at half weight.
BR.WORK_DEFAULT = "economy"
function BR.workBiasOrDefault(uids, jobs, weight)
    local b = BR.workBias(uids, jobs, weight)
    if b ~= nil or not BR.flag("brainWorkDefault") or #uids == 0 then return b end
    local fake = {}
    for _, uid in ipairs(uids) do fake[tostring(uid)] = BR.WORK_DEFAULT end
    return BR.workBias(uids, fake, weight / 2)
end
local function addBias(ctx, members)
    if type(ctx) ~= "table" or not BR.on() or not BR.flag("brainWork") then return ctx end
    local b = BR.workBiasOrDefault(uidsOf(members), BR.workJobs(), BR.num("brainWorkBias"))
    if b == nil then return ctx end
    ctx.bias = type(ctx.bias) == "table" and ctx.bias or {}
    for k, v in pairs(b) do ctx.bias[k] = (tonumber(ctx.bias[k]) or 0) + v end
    BR.workMetrics.biased = BR.workMetrics.biased + 1
    return ctx
end
BR.workMetrics = BR.workMetrics or { biased = 0 }

-- pre-1.0 (Nov 30): HELD CREWS GET TOLD. A-Life 42.20 (ActivityService.leaveEntry): when an encounter ends, a crew
-- moves on only if a stable roll per group beats SwitchChance (70); the rest are stamped "hold" and stand at their
-- spot, and only broken-car crews ever leave a hold (ActivitySwitch, after 10 h). So about a third of the people met
-- early on stood still for good. The brain now tells a held crew what to do after brainWakeHoldH game hours, through
-- A-Life's own leaveEntry (forced plan = the job the brain wants; A-Life's planner still picks among its activities
-- with that push, checks calm, writes the activity). Never while a player is talking-close (brainWakeTalkTiles), never
-- Jeem residents (Jeem runs their shifts).
BR.WAKE_TO = { economy = "scavenge", build = "fortify", guard = "patrol_route", clear = "patrol_route" }
BR.workMetrics.woken = BR.workMetrics.woken or 0
BR.wakeCheckAt = BR.wakeCheckAt or {}
local function playersNear(x, y, tiles)
    if x == nil or y == nil then return false end
    local list = {}
    pcall(function()
        local on = type(getOnlinePlayers) == "function" and getOnlinePlayers() or nil
        if on ~= nil and on:size() > 0 then for i = 0, on:size() - 1 do list[#list + 1] = on:get(i) end end
    end)
    if #list == 0 then pcall(function() for i = 0, 3 do local p = getSpecificPlayer(i); if p ~= nil then list[#list + 1] = p end end end) end
    for _, p in ipairs(list) do
        local near = false
        pcall(function() near = (p:getX() - x) ^ 2 + (p:getY() - y) ^ 2 <= tiles * tiles end)
        if near then return true end
    end
    return false
end
-- the activity to wake a held crew into (pure: testable): its members' most common brain job, else food runs
function BR.wakeTarget(uids, jobs)
    local counts, best, bestN = {}, nil, 0
    for _, uid in ipairs(uids) do
        local j = jobs[tostring(uid)]
        if j ~= nil and BR.WAKE_TO[j] ~= nil then
            counts[j] = (counts[j] or 0) + 1
            if counts[j] > bestN then best, bestN = j, counts[j] end
        end
    end
    return BR.WAKE_TO[best or BR.WORK_DEFAULT]
end
-- should this held crew be woken now? (pure apart from the player check)
function BR.wakeDue(members, hours)
    local lead = type(members) == "table" and members[1] or nil
    local mem = type(lead) == "table" and type(lead.memory) == "table" and lead.memory or nil
    if mem == nil or mem.activityId ~= "hold" then return false end
    for _, r in ipairs(members) do
        if type(r) == "table" and type(r.memory) == "table" and type(r.memory.jimmyResident) == "table" then return false end
    end
    local hold = mem.activityHold
    local since = type(hold) == "table" and tonumber(hold.since) or nil
    if since == nil or hours - since < BR.num("brainWakeHoldH") then return false end
    local at = type(lead.worldPosition) == "table" and lead.worldPosition or nil
    if at ~= nil and playersNear(tonumber(at.x), tonumber(at.y), BR.num("brainWakeTalkTiles")) then return false end
    return true
end
function BR.wakeHeld(S, id, hours)
    if not BR.on() or not BR.flag("brainWork") or not BR.flag("brainWakeHold") then return 0 end
    local group = type(S.state) == "table" and type(S.state.groups) == "table" and S.state.groups[id] or nil
    if group == nil or not fn(S, "membersOf") or not fn(S, "leaveEntry") then return 0 end
    local t = now()
    if t - (BR.wakeCheckAt[id] or -1e12) < 30000 then return 0 end -- (each group looked at every 30 s at most)
    BR.wakeCheckAt[id] = t
    local members = S.membersOf(group)
    if #members == 0 or not BR.wakeDue(members, hours) then return 0 end
    if fn(S, "calm") and not S.calm(members) then return 0 end
    local to = BR.wakeTarget(uidsOf(members), BR.workJobs())
    local held = { id = "hold", seq = members[1].memory.activitySeq }
    local moved = S.leaveEntry(id, members, held, { to = to })
    if moved == 1 then
        BR.workMetrics.woken = BR.workMetrics.woken + 1
        BR.log("held crew " .. tostring(id) .. " told to get moving: " .. tostring(to))
    end
    return moved
end

-- One flag per hook (loaded context, off-screen context, held-crew wake): a hook that isn't ready yet is tried again,
-- one that is in is never touched again (K.wrap also refuses to wrap twice). A line is logged when each goes in.
BR.workHooks = BR.workHooks or {}
BR.workTries = BR.workTries or 0
function BR.workInstall()
    local PA = BR.PA()
    local S, P = PA.ActivityService, PA.ActivityPlanner
    local H = BR.workHooks
    BR.workTries = BR.workTries + 1
    local function done(key, label, ok)
        if ok == true and not H[key] then H[key] = true; print(TAG .. " " .. label .. " hooked on try " .. BR.workTries) end
        return H[key] == true
    end
    local a = H.loaded or done("loaded", "loaded-context work bias", K.wrap(S, "loadedContext", "BrainWorkLoaded", function(orig) return function(id, members, ...)
        return addBias(orig(id, members, ...), members)
    end end))
    local b = H.off or done("off", "off-screen work bias", K.wrap(P, "offlineContext", "BrainWorkOffline", function(orig) return function(squad, ...)
        return addBias(orig(squad, ...), type(squad) == "table" and squad.members or nil)
    end end))
    local c = H.wake or done("wake", "held-crew wake", K.wrap(S, "serviceGroup", "BrainWorkWake", function(orig) return function(id, now, ...)
        local h = 0
        pcall(function() h = getGameTime():getWorldAgeHours() end)
        local ok, moved = pcall(BR.wakeHeld, S, id, tonumber(h) or 0)
        if ok and moved == 1 then return 1 end
        return orig(id, now, ...)
    end end))
    return a == true, b == true, c == true
end
function BR.workAllHooked() local H = BR.workHooks; return H.loaded == true and H.off == true and H.wake == true end

local Events = ALifeSide.hooks("world", "ALifeBrainWork")
-- try at load, at OnGameStart (the proxy turns it into OnServerStarted on a dedicated server), then once a game minute
-- up to 10 times, then the retry handler removes itself. At most 10 cheap checks over the first 10 game minutes.
pcall(BR.workInstall)
if type(Events) == "table" and Events.EveryOneMinute and not BR.workAllHooked() then
    local retries = 0
    local function retry()
        retries = retries + 1
        if not BR.workAllHooked() then pcall(BR.workInstall) end
        if BR.workAllHooked() or retries >= 10 then
            if not BR.workAllHooked() then
                local H = BR.workHooks
                local missing = {}
                for _, k in ipairs({ "loaded", "off", "wake" }) do if not H[k] then missing[#missing + 1] = k end end
                print(TAG .. " gave up hooking after " .. retries .. " tries: " .. table.concat(missing, ", "))
            end
            Events.EveryOneMinute.Remove(retry)
        end
    end
    Events.EveryOneMinute.Add(retry)
end
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        local okI, a, b, c = pcall(BR.workInstall)
        print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": brain jobs steer A-Life's activities (loaded "
            .. tostring(okI and a) .. ", off screen " .. tostring(okI and b) .. ", held crews woken " .. tostring(okI and c) .. " after "
            .. tostring(BR.num("brainWakeHoldH")) .. " h, weight " .. tostring(BR.num("brainWorkBias")) .. ")")
    end)
end
return BR
