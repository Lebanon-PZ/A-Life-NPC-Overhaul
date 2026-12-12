-- Journal 2, step 1 (docs/PLAN-UI-JOURNAL-2.md): ONE ACTIVITY LOG. What the camp's systems really did, with game
-- time, so the Journal can show "it works". A line only when a thing really happened (never "trying to").
-- A.add(campKey, uid, kind, text): ring per camp (activityLen) + per person (activityPerson). campKey nil = "you".
-- Fed by wrapping places that already know they did something (no new scans, no OnTick):
--   ALifeSteward.report (every Steward project), M.cpLog (camp day log), M.elAdd (event log), ALifeCampKit K.logAdd
--   (settlement), M.histAdd (a person's history: per person; work/party also to the camp), ALifeChronicle.add,
--   ALifeExpeditions hauls, ALifeTrade.tradeWithYou, M.partyCommand (your quick orders), ALifeBrain.youReport (what
--   your camp's brain decided), ALifeWork.give (a job changed hands).
-- Saved in our world ModData bucket "activity" (K.bucket): an MP client reads the camp copy the server shares.
local Events = ALifeSide.hooks("world", "ALifeActivity")
require "ALifeNPCOverhaul/ALifeCampKit"
local K = ALifeCampKit
ALifeActivity = ALifeActivity or {}
local A = ALifeActivity
local TAG = "[ALifeActivity]"
A.VERSION = ALifeSide.MOD_VERSION
A.DEFAULTS = {
    activityLog = true,     -- keep the activity log the Journal shows
    activityLen = 60,       -- lines kept per camp
    activityPerson = 8,     -- lines kept per person
}
K.reg(A.DEFAULTS, {
    { "activityLog", "Journal: keep a log of what the camp really did" },
    { "activityLen", "Journal: activity lines kept per camp", { 30, 60, 120 } },
    { "activityPerson", "Journal: activity lines kept per person", { 4, 8, 16 } },
}, "Journal")
local function set(k) return K.set(A.DEFAULTS, k) end
local function num(k) return K.num(A.DEFAULTS, k) end
local fn = K.fn
A.stats = A.stats or { added = 0, dupes = 0, fed = {} }
A.PEOPLE_MAX = 60 -- people with their own ring (oldest touched dropped first)

function A.on() return set("activityLog") ~= false end
function A.data()
    local b = K.bucket("activity")
    b.camps = type(b.camps) == "table" and b.camps or {}
    b.people = type(b.people) == "table" and b.people or {}
    return b
end
local function clip(s, n) s = tostring(s or ""); if #s > n then s = string.sub(s, 1, n - 3) .. "..." end; return s end
local function push(list, row, cap)
    for i = #list, math.max(1, #list - 5), -1 do
        local o = list[i]
        if o.t == row.t and o.u == row.u and row.h - (tonumber(o.h) or -1e9) < 1 then return false end -- same line within the hour
    end
    list[#list + 1] = row
    while #list > cap do table.remove(list, 1) end
    return true
end
-- campOnly: true = not into the person's ring; personOnly: true = not into the camp ring
function A.add(campKey, uid, kind, text, opts)
    if not A.on() or text == nil or text == "" then return false end
    if ALifeSide.mpClient() then return false end -- the world (server / SP) writes; clients read the shared copy
    opts = opts or {}
    local d = A.data()
    local row = { h = K.hours(), k = tostring(kind or "other"), t = clip(text, 200), u = uid ~= nil and tostring(uid) or nil }
    local any = false
    if not opts.personOnly then
        local key = tostring(campKey or "you")
        d.camps[key] = type(d.camps[key]) == "table" and d.camps[key] or {}
        if push(d.camps[key], row, math.max(5, num("activityLen"))) then any = true end
    end
    if row.u and not opts.campOnly then
        local p = d.people[row.u]
        if type(p) ~= "table" then
            p = {}
            d.people[row.u] = p
            A.trimPeople(d)
        end
        local copy = { h = row.h, k = row.k, t = row.t }
        if push(p, copy, math.max(2, num("activityPerson"))) then any = true end
    end
    if any then A.stats.added = A.stats.added + 1 else A.stats.dupes = A.stats.dupes + 1 end
    return any
end
-- keep the per-person table bounded (no next(): count with pairs)
function A.trimPeople(d)
    local n, oldestK, oldestH = 0, nil, 1e12
    for k, list in pairs(d.people) do
        n = n + 1
        local last = type(list) == "table" and list[#list] or nil
        local h = last and tonumber(last.h) or -1
        if h < oldestH then oldestK, oldestH = k, h end
    end
    if n > A.PEOPLE_MAX and oldestK ~= nil then d.people[oldestK] = nil end
end

-- reads (newest first). kinds: optional set { work = true, ... }; since: game hours
function A.rows(campKey, n, kinds, since)
    local list = A.data().camps[tostring(campKey or "you")]
    local out = {}
    if type(list) ~= "table" then return out end
    n = tonumber(n) or 1e9
    for i = #list, 1, -1 do
        local r = list[i]
        if since and (tonumber(r.h) or 0) < since then break end
        if kinds == nil or kinds[r.k] then out[#out + 1] = r end
        if #out >= n then break end
    end
    return out
end
function A.of(uid, n)
    local list = A.data().people[tostring(uid)]
    local out = {}
    if type(list) ~= "table" then return out end
    for i = #list, math.max(1, #list - (tonumber(n) or 1e9) + 1), -1 do out[#out + 1] = list[i] end
    return out
end
-- "just now", "an hour ago", "earlier today", "yesterday", "3 days ago": rough game time, never a clock
function A.ago(h)
    local d = K.hours() - (tonumber(h) or K.hours())
    if d < 0.5 then return "just now" end
    if d < 1.5 then return "an hour ago" end
    if d < 12 then return "earlier today" end
    if d < 36 then return "yesterday" end
    if d < 24 * 7 then return math.floor(d / 24 + 0.5) .. " days ago" end
    return "a while back"
end
-- is anything happening right now (a line in the last hours)?
function A.busy(campKey, kinds, withinH)
    local r = A.rows(campKey, 1, kinds, K.hours() - (tonumber(withinH) or 2))
    return #r > 0, r[1]
end

-- ------------------------------------------------------------------------------------------------- the feeds
-- kind words: camp, build, farm, run, trade, order, people, fight, law, world, other
local function steward()
    return K.wrap(ALifeSteward, "report", "act:steward", function(orig)
        return function(line, ...)
            local r = orig(line, ...)
            local uid = nil
            if fn(ALifeSteward, "who") then pcall(function() uid = ALifeSteward.who(K.player()) end) end
            A.add(nil, uid, "camp", line, { campOnly = true })
            return r
        end
    end)
end
local CPKIND = { build = "build", farm = "farm", fight = "fight", trade = "trade" }
local function cpLog(M)
    return K.wrap(M, "cpLog", "act:cpLog", function(orig)
        return function(kind, text, ...)
            local r = orig(kind, text, ...)
            A.add(nil, nil, CPKIND[tostring(kind)] or "camp", text)
            return r
        end
    end)
end
local function elAdd(M)
    return K.wrap(M, "elAdd", "act:elAdd", function(orig)
        return function(kind, text, h, ...)
            local r = orig(kind, text, h, ...)
            if M.settings == nil or M.settings.eventLog ~= false then A.add(nil, nil, "world", text) end
            return r
        end
    end)
end
local HISTCAMP = { work = true, party = true }
local function histAdd(M)
    return K.wrap(M, "histAdd", "act:histAdd", function(orig)
        return function(uid, kind, text, opts, ...)
            local r = orig(uid, kind, text, opts, ...)
            if r ~= nil and uid ~= nil and kind ~= "met" and kind ~= "talk" then
                A.add(nil, uid, kind == "work" and "build" or "people", text, { personOnly = not HISTCAMP[tostring(kind)] })
            end
            return r
        end
    end)
end
local function settlement()
    local S = ALifeSettlement
    if type(S) ~= "table" then return false end
    return K.wrap(S, "logAdd", "act:logAdd", function(orig)
        return function(kind, who, text, ...)
            local r = orig(kind, who, text, ...)
            if r then A.add(nil, who, "camp", text, { campOnly = true }) end
            return r
        end
    end)
end
local function chronicle()
    return K.wrap(ALifeChronicle, "add", "act:chron", function(orig)
        return function(ev, ...)
            local a, b = orig(ev, ...)
            if a ~= nil and type(ev) == "table" and ev.what then
                local who = ev.who
                A.add(nil, (type(who) == "string" and string.find(who, "^%d") and who) or nil, "world", ev.what, { campOnly = true })
            end
            return a, b
        end
    end)
end
function A.onHaul(m, haul)
    local n = type(haul) == "table" and #haul or 0
    A.add(nil, nil, "run", n > 0 and ("A scavenge run came home with " .. (n == 1 and "one thing" or n < 6 and "a few things" or "a good haul") .. ".")
        or "A scavenge run came home empty-handed.")
end
local function hauls()
    local E = ALifeExpeditions
    if type(E) ~= "table" then return false end
    E.hauls = E.hauls or {}
    for _, f in ipairs(E.hauls) do if f == A.onHaul then return true end end
    table.insert(E.hauls, A.onHaul)
    return true
end
local function trade()
    return K.wrap(ALifeTrade, "tradeWithYou", "act:trade", function(orig)
        return function(run, leg, h, ...)
            local gave, got, why = orig(run, leg, h, ...)
            if gave ~= nil and why == nil and type(run) == "table" then
                local name = nil
                if fn(ALifeTrade, "base") then pcall(function() local b = ALifeTrade.base(run.from); name = b and b.name end) end
                A.add(nil, type(run.crew) == "table" and run.crew[1] or nil, "trade", "Traders" .. (name and (" from " .. tostring(name)) or "") .. " swapped goods at your post.")
            end
            return gave, got, why
        end
    end)
end
local ORDERW = { follow = "to follow you", hold = "to hold here", guard = "to stand guard", stay = "to stay put" }
local function orders(M)
    return K.wrap(M, "partyCommand", "act:order", function(orig)
        return function(uid, cmd, player, ...)
            local r = orig(uid, cmd, player, ...)
            if uid ~= nil and ORDERW[tostring(cmd)] then
                A.add(nil, uid, "order", K.first(uid) .. " was told " .. ORDERW[tostring(cmd)] .. ".")
            end
            return r
        end
    end)
end

-- your camp's brain says what it decided (One Brain / lieutenants)
local function brain()
    return K.wrap(ALifeBrain, "youReport", "act:brain", function(orig)
        return function(text, kind, bad, ...)
            local r = orig(text, kind, bad, ...)
            if text ~= nil and text ~= "" then
                local line = text
                if fn(ALifeBrain, "youWords") then pcall(function() line = ALifeBrain.youWords(text) end) end
                A.add(nil, nil, (kind == "war" and "fight") or "camp", line, { campOnly = true })
            end
            return r
        end
    end)
end
-- a job changed hands (Work tab, the camp's own pass)
local function work()
    local W = ALifeWork
    if type(W) ~= "table" then return false end
    return K.wrap(W, "give", "act:work", function(orig)
        return function(uid, id, player, ...)
            local before = fn(W, "current") and W.current(uid) or nil
            local r = orig(uid, id, player, ...)
            local after = fn(W, "current") and W.current(uid) or nil
            if r ~= false and after ~= nil and after ~= before then
                local label = tostring(after)
                if fn(W, "works") then for _, w in ipairs(W.works()) do if w.id == after then label = tostring(w.label) end end end
                A.add(nil, uid, "camp", K.first(uid) .. " now works as " .. string.lower(label) .. ".")
            end
            return r
        end
    end)
end

function A.install()
    local M = K.M()
    local fed = {}
    local function try(name, f, ...) local ok, y = pcall(f, ...); if ok and y then fed[#fed + 1] = name end end
    if M then
        try("cpLog", cpLog, M); try("elAdd", elAdd, M); try("histAdd", histAdd, M); try("orders", orders, M)
    end
    try("steward", steward); try("settlement", settlement); try("chronicle", chronicle); try("hauls", hauls); try("trade", trade)
    try("brain", brain); try("work", work)
    A.stats.fed = fed
    return #fed
end
function A.ready()
    local n = A.install()
    print(TAG .. " ready v" .. A.VERSION .. ": activity log " .. (A.on() and "on" or "off") .. ", " .. n .. " feeds (" .. table.concat(A.stats.fed, ", ") .. ")")
end
if type(Events) == "table" then
    if Events.OnGameStart then Events.OnGameStart.Add(A.ready) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(A.ready) end
end
return A
