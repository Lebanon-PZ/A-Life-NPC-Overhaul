-- A-Life NPC Overhaul pre-1.0 (settlement Fix 1): say which gate failed. Nothing about play changes.
-- Every founding, recruit and outpost check prints one line to console.txt:
--   [ALifeSettle] <gate> <key> OK|FAIL <text>
-- OK lines always print. A FAIL line prints only when that gate+key's failing text changes, or once per game day,
-- unless the setting settleDebug is on (then every time). The last line per gate+key is kept in memory only
-- (never ModData), at most A.MAX keys. Turn it all off with the setting settleLog (sandbox ALifeChatPlus.SettleLog).
-- ALifeSettle.report(): one line per active base plus a cap line. Debug Lua console (single player), and once per
-- game day on the world side while settleLog is on.
-- Call rates (Joe's rule): say() is a table lookup + one compare when a FAIL repeats; the founding pass and the
-- outpost-site lines run their counting at most once a game hour; recruit lines once per base per game day;
-- the report once per game day. Nothing here runs per tick.
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeSettleLog")
require "ALifeLLMTalk/ALifeLLMTalk_Main"

ALifeSettle = ALifeSettle or {}
local A = ALifeSettle
local TAG = "[ALifeSettle]"
A.MAX = 500
A.last = A.last or {}   -- gate .. "|" .. key -> { s = what is compared, d = game day printed }
A.n = A.n or 0
A.marks = A.marks or {} -- "at most once a game hour" marks (a few fixed names)

local function T() return type(ALifeLLMTalk) == "table" and ALifeLLMTalk or nil end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
local function r1(x) x = tonumber(x) or 0; return tostring(math.floor(x * 10 + 0.5) / 10) end
A.r1 = r1

----------------------------------------------------------------------------------------------------------------
-- settings: settleLog (on while testing), settleDebug (off); rows for the in-game settings window
----------------------------------------------------------------------------------------------------------------
A.DEFAULTS = { settleLog = true, settleDebug = false }
A.ROWS = {
    { "settleLog", "Settlement log: print in console.txt why groups do or don't settle, take people in or send outposts ([ALifeSettle])" },
    { "settleDebug", "... print every failed check, not only when it changes (noisy, for testing)" },
}
function A.settings()
    local M = T()
    if M == nil or type(M.settings) ~= "table" then return end
    for k, v in pairs(A.DEFAULTS) do if M.settings[k] == nil then M.settings[k] = v end end
    if type(M.fileKeys) == "table" then
        local have = {}
        for _, k in ipairs(M.fileKeys) do have[k] = true end
        for k in pairs(A.DEFAULTS) do if not have[k] then M.fileKeys[#M.fileKeys + 1] = k end end
    end
    if type(M.settingRows) == "table" then
        local have = {}
        for _, r in ipairs(M.settingRows) do have[r[1]] = true end
        for _, r in ipairs(A.ROWS) do if not have[r[1]] then M.settingRows[#M.settingRows + 1] = r end end
    end
    if type(M.settingCatOf) == "table" then for _, r in ipairs(A.ROWS) do M.settingCatOf[r[1]] = "Groups, trade and the world" end end
end
pcall(A.settings) -- at load: keys must be known before the settings file is read

function A.get(key)
    local M, v = T(), nil
    if M ~= nil and type(M.settings) == "table" then v = M.settings[key] end -- no a-and-b-or-c: false must stay false
    if v == nil then v = A.DEFAULTS[key] end
    return v
end
function A.on() return A.get("settleLog") ~= false end
function A.debug() return A.get("settleDebug") == true end

-- true at most once a game hour (or every `every` hours) for this name
function A.once(name, h, every)
    h = tonumber(h) or hours()
    local last = A.marks[name]
    if last ~= nil and h - last < (tonumber(every) or 1) and h >= last then return false end
    A.marks[name] = h
    return true
end

----------------------------------------------------------------------------------------------------------------
-- the one line. sig (optional): what counts as "the text changed" (e.g. "age" while a group's age ticks up)
----------------------------------------------------------------------------------------------------------------
-- would a line with this sig print now? (lets a caller skip building an expensive text for a repeat FAIL)
function A.would(gate, key, ok, sig)
    if not A.on() then return false end
    if ok or A.debug() then return true end
    local was = A.last[tostring(gate) .. "|" .. tostring(key)]
    return not (was ~= nil and was.s == "FAIL " .. tostring(sig) and was.d == math.floor(hours() / 24))
end
function A.say(gate, key, ok, text, sig)
    if not A.on() then return false end
    local okP, printed = pcall(function()
        gate, key = tostring(gate), tostring(key)
        local line = TAG .. " " .. gate .. " " .. key .. " " .. (ok and "OK" or "FAIL") .. " " .. tostring(text or "")
        local k = gate .. "|" .. key
        local s = (ok and "OK " or "FAIL ") .. tostring(sig or text or "")
        local day = math.floor(hours() / 24)
        local was = A.last[k]
        if not ok and not A.debug() and was ~= nil and was.s == s and was.d == day then return false end
        if was == nil then
            if A.n >= A.MAX then A.last, A.n = {}, 0 end -- bounded: start over (a repeat FAIL prints once more)
            A.n = A.n + 1
        end
        A.last[k] = { s = s, d = day }
        print(line)
        return true
    end)
    return okP and printed == true
end

----------------------------------------------------------------------------------------------------------------
-- counts shared by the founding lines and the report
----------------------------------------------------------------------------------------------------------------
function A.capInfo()
    local M = T()
    local out = { bases = 0, seeded = 0, outposts = 0, cap = 0, capOurs = 0, capALife = "-" }
    if M == nil then return out end
    local list = fn(M, "nbActive") and M.nbActive() or {}
    out.bases = #list
    out.counted = fn(M, "nbCapCount") and (M.nbCapCount()) or #list
    for _, b in ipairs(list) do
        if b.seeded then out.seeded = out.seeded + 1 end
        if b.outpostOf then out.outposts = out.outposts + 1 end
    end
    out.capOurs = tonumber(M.settings.npcBasesMax) or 6
    local hv = PA().Havens
    if fn(hv, "option") then
        local ok, a = pcall(hv.option, "activitiesMaxBases", type(hv.settings) == "table" and hv.settings.maxBases or 6)
        if ok and tonumber(a) then out.capALife = tonumber(a) end
    end
    out.cap = fn(M, "nbCap") and M.nbCap() or out.capOurs
    return out
end
local function capText(c)
    local counted = c.counted or c.bases
    local t = "bases=" .. counted .. "/" .. c.cap .. " seeded=" .. c.seeded
    if counted ~= c.bases then t = t .. " outposts=" .. (c.bases - counted) .. " (not counted)" else t = t .. " outposts=" .. c.outposts end
    return t
end
A.capText = capText

-- once a game hour, from M.nbFoundTick (before its cap check)
function A.foundPass(scan, st, h, day)
    local M = T()
    if M == nil or not A.on() or not A.once("found pass", h, 1) then return end
    local c = A.capInfo()
    local groups, eligible, old, tried = 0, 0, 0, 0
    for _, gid in ipairs(type(scan) == "table" and scan.order or {}) do
        local g = scan.groups[gid]
        if g then
            groups = groups + 1
            local gk = g.key or gid -- Fix 2: stable group key
            if st.tried[gk] == day then tried = tried + 1 end
            local ok = true
            for _, r in ipairs(g.members) do if not M.nbEligible(r) then ok = false; break end end
            if ok then
                eligible = eligible + 1
                local age = fn(M, "stGroupAge") and M.stGroupAge(g.members, h) or (h - (tonumber(st.seen[gid]) or h))
                if age >= M.nbCfg.minAgeH then old = old + 1 end
            end
        end
    end
    A.say("found", "pass", true, capText(c) .. " capOurs=" .. c.capOurs .. " capALife=" .. tostring(c.capALife)
        .. " groups=" .. groups .. " eligible=" .. eligible .. " oldEnough=" .. old .. " triedToday=" .. tried)
end

-- the early return in M.nbFoundTick (every founding pass while full; prints on change / once a day)
function A.foundCap()
    if not A.on() then return end
    A.say("found", "cap", false, capText(A.capInfo()))
end

-- once per base per game day, from M.nbStep just before its recruit check
function A.recruitCheck(b, crew, per, scan, h)
    local M = T()
    if M == nil or not A.on() then return end
    local cfg = M.nbCfg
    local day = math.floor(h / 24)
    local crewN = #(crew or {})
    local inRange, total, nearest = 0, 0, nil
    for _, g in ipairs(type(scan) == "table" and scan.loners or {}) do
        local r = g.members and g.members[1] or nil
        local wp = r and r.worldPosition or nil
        if type(wp) == "table" and tonumber(wp.x) and tonumber(wp.y) then
            total = total + 1
            local d = math.sqrt((wp.x - b.x) ^ 2 + (wp.y - b.y) ^ 2)
            if d <= cfg.recruitTiles then inRange = inRange + 1 end
            if nearest == nil or d < nearest then nearest = d end
        end
    end
    local mor = tonumber(b.morale) or 0
    local ok = mor >= cfg.recruitMorale and per >= 2 and crewN < cfg.memberCap and b.recruitDay ~= day
    local text = "crew=" .. crewN .. "/" .. cfg.memberCap .. " morale=" .. math.floor(mor) .. "/" .. cfg.recruitMorale
        .. " food=" .. r1(per) .. "/2 loners=" .. inRange .. " inRange/" .. total .. " natural nearest="
        .. (nearest and (math.floor(nearest + 0.5) .. " tiles") or "none")
    if b.recruitDay == day then text = text .. " (checked today)" end
    A.say("recruit", tostring(b.name) .. " (" .. tostring(b.id) .. ")", ok, (ok and "check passes " or "") .. text)
end

-- A-Life's outpost director found no real group (at most once a game hour)
function A.noRealGroup(x, y, h, reach)
    local M = T()
    if M == nil or not A.on() or not A.once("outpost site", h, 1) then return end
    reach = tonumber(reach) or 400
    local best, bd = nil, nil
    if x ~= nil and fn(M, "nbActive") then
        for _, b in ipairs(M.nbActive() or {}) do
            if type(b) == "table" and tonumber(b.x) and tonumber(b.y) then
                local d = math.sqrt((b.x - x) ^ 2 + (b.y - y) ^ 2)
                if bd == nil or d < bd then best, bd = b, d end
            end
        end
    end
    local ready = "-"
    if best ~= nil then
        if best.faction == nil then ready = "no_faction"
        elseif fn(M, "opReady") then
            local ok, r, why = pcall(M.opReady, best, h)
            if ok and r then
                ready = "yes"
                if type(ALifeBrain) == "table" and fn(ALifeBrain, "gateOpen") then
                    local okG, g = pcall(ALifeBrain.gateOpen, "outpost", best)
                    if not (okG and g ~= false) then ready = "brain_closed" end
                end
            elseif ok then ready = tostring(why or "no") end
        end
    end
    A.say("outpost", "site", false, "no_real_group at " .. (x and (math.floor(x) .. "," .. math.floor(tonumber(y) or 0)) or "?")
        .. " reach=" .. reach .. " nearest=" .. (best and (tostring(best.name) .. " " .. math.floor(bd + 0.5) .. " tiles") or "none")
        .. " ready=" .. ready, "no_real_group")
end

----------------------------------------------------------------------------------------------------------------
-- the report: one line per active base, then the cap
----------------------------------------------------------------------------------------------------------------
function A.kindOf(b)
    if b.outpostOf then return "outpost" end
    if b.seeded or b.by == "seed" then return "seed" end
    if b.by == "alife" then return "alife" end
    return "talk"
end
function A.report(h)
    local M = T()
    if M == nil or not fn(M, "nbActive") then print(TAG .. " report: bases not loaded"); return 0 end
    h = tonumber(h) or hours()
    local scan = fn(M, "nbScan") and M.nbScan() or nil -- 20 s cache; once a day / on demand
    local list = M.nbActive()
    for _, b in ipairs(list) do
        pcall(function()
            local crewN = tonumber(b.crewN) or 0
            local real = 0
            for _, r in ipairs(scan and scan.crews and scan.crews[b.id] or {}) do if r.lifecycle ~= "dead" and not r.virtual then real = real + 1 end end
            local op = "-"
            if fn(M, "opReady") then
                local ok, r, why = pcall(M.opReady, b, h)
                op = ok and (r and "ready" or tostring(why or "no")) or "error"
            end
            print(TAG .. " report " .. tostring(b.name) .. " (" .. tostring(b.id) .. ") kind=" .. A.kindOf(b) .. " crew=" .. crewN
                .. " real=" .. real .. " morale=" .. math.floor(tonumber(b.morale) or 0) .. " food=" .. r1((tonumber(b.food) or 0) / math.max(1, crewN))
                .. "/head stage=" .. tostring(b.stage) .. " outpost=" .. op)
        end)
    end
    local c = A.capInfo()
    print(TAG .. " report cap " .. capText(c) .. " capOurs=" .. c.capOurs .. " capALife=" .. tostring(c.capALife))
    if fn(M, "stReport") then print(TAG .. " report " .. M.stReport()) end -- Fix 2
    return #list
end

if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(A.settings) end) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(function() pcall(A.settings) end) end
    if Events.EveryDays ~= nil then Events.EveryDays.Add(function() if A.on() then pcall(A.report) end end) end
end
