-- Mod Profiler 1.0.0 (Lebanon). Standalone: needs no other mod.
-- What it measures, per mod (the folder under /mods/ of the function's file: getFilenameOfClosure =
-- Prototype.filename in the 42.21 jar):
--   handlers   every Lua event handler (Events.X.Add), timed
--   UI         render / prerender / update of every class made with ISBaseObject:derive after this file (vanilla's
--              client UI, every mod's windows, timed actions' update), outermost call only (no double count)
--   hitches    a frame longer than the limit: how long, how much was Lua, the 3 slowest calls in it, and the scene
--              (zombies and moving objects loaded, game speed, in a car, where). Big ones go to a report file.
--   history    5 s windows (5 minutes), 1 minute buckets (24 hours), a CSV line a minute in Zomboid/Lua
--   storms     a handler called many times in one frame
--   clock      what each EveryOneMinute / EveryTenMinutes / EveryHours / EveryDays firing costs, by mod
--   network    sendClientCommand / sendServerCommand (out) and OnClientCommand / OnServerCommand (in) by module,
--              ModData.transmit / OnReceiveGlobalModData by key: calls and an estimated size
--   compare    two spans (A and B) side by side per mod
-- Load order (42.21 jar, LuaManager.LoadDirBase): vanilla's files first, then every mod's files merged and sorted by
-- their path inside the mod, case-insensitive. "!!" sorts before every normal name, so this file loads before any
-- other mod's Lua. Vanilla's own event handlers are added before it and are not timed (vanilla's client UI is, since
-- shared loads before client).
-- Clock: getTimestampMs (whole ms, nothing finer is exposed). Over many calls the average is fair.
-- Settings come from Options > Mods (client) and ride on the ask to the server in multiplayer.
ModProfilerCore = ModProfilerCore or {}
local P = ModProfilerCore
P.VERSION = "1.0.0"
P.MOD = "ModProfilerLB"     -- network module name
P.WIN_MS = 5000
P.HIST = 60                 -- 5 s windows kept (5 minutes)
P.LONG = 1440               -- 1 minute buckets kept (24 hours)
P.HITCHES = 200
P.MAX_GAP = 10000           -- a gap longer than this is a load / alt-tab, not a hitch
P.cfg = P.cfg or { hitchMs = 100, csv = true, reportMs = 250, stormCalls = 100, ui = true, net = true }
P.stats = P.stats or {}
P.byFn = P.byFn or setmetatable({}, { __mode = "k" })
P.wrapped = P.wrapped or setmetatable({}, { __mode = "k" })
P.hist, P.long, P.hitches = P.hist or {}, P.long or {}, P.hitches or {}
P.events = P.events or 0
P.paused = false
P.fLua, P.fTop = 0, {}
P.frameNo, P.framesTotal = 0, 0
P.uiDepth = 0
P.CLOCK = { EveryOneMinute = true, EveryTenMinutes = true, EveryHours = true, EveryDays = true }
P.clock, P.clockCur = P.clock or {}, {}
P.net, P.netW = P.net or {}, {}
P.netTotal = P.netTotal or { out = 0, inn = 0 }
P.marks = P.marks or {}
local now = function() return getTimestampMs() end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
local function unix() local t = 0; pcall(function() t = getTimestamp() end); return tonumber(t) or 0 end

function P.modOf(path)
    path = string.gsub(tostring(path or ""), "\\", "/")
    local m = string.match(path, "/mods/([^/]+)/")
    if m then return m end
    if string.find(path, "media/lua", 1, true) then return "vanilla" end
    return "?"
end
local function short(path)
    path = string.gsub(tostring(path or ""), "\\", "/")
    return string.match(path, "([^/]+)$") or path
end
local function newStat(ev, f, name)
    local file, line = "?", 0
    pcall(function() file = getFilenameOfClosure(f) or "?" end)
    pcall(function() line = getFirstLineOfClosure(f) or 0 end)
    local s = { ev = ev, file = name or short(file), line = tonumber(line) or 0, mod = P.modOf(file), calls = 0, ms = 0, max = 0,
        wCalls = 0, wMs = 0, lastMs = 0, lastCalls = 0, windows = 0, fFrame = -1, fN = 0, maxPF = 0, clock = P.CLOCK[ev] == true }
    -- a mod that times its own handlers through one wrapper can name them (A-Life NPC Overhaul: ALifeHealth.labelOf)
    local HL = ALifeHealth
    if name == nil and type(HL) == "table" and type(HL.labelOf) == "table" and HL.labelOf[f] then s.file = tostring(HL.labelOf[f]); s.line = 0 end
    P.stats[#P.stats + 1] = s
    return s
end
-- the 3 slowest calls of this frame
local function frameNote(s, dt)
    P.fLua = P.fLua + dt
    local t = P.fTop
    if #t < 3 then t[#t + 1] = { s = s, ms = dt }
    else
        local lo, li = t[1].ms, 1
        for i = 2, 3 do if t[i].ms < lo then lo, li = t[i].ms, i end end
        if dt > lo then t[li] = { s = s, ms = dt } end
    end
end
-- one call done: counters, the frame, storms, the clock
local function record(s, dt)
    s.calls, s.wCalls = s.calls + 1, s.wCalls + 1
    if s.fFrame ~= P.frameNo then s.fFrame, s.fN = P.frameNo, 0 end
    s.fN = s.fN + 1
    if s.fN > s.maxPF then s.maxPF = s.fN end
    if dt > 0 then
        s.ms, s.wMs = s.ms + dt, s.wMs + dt
        if dt > s.max then s.max = dt end
        frameNote(s, dt)
    end
    if s.clock then
        local c = P.clockCur[s.ev]
        if c == nil then c = { ms = 0, parts = {} }; P.clockCur[s.ev] = c end
        c.ms = c.ms + dt
        c.parts[s.mod] = (c.parts[s.mod] or 0) + dt
    end
end
function P.wrap(ev, f)
    local w = P.wrapped[f]
    if w then return w end
    local s = P.byFn[f] or newStat(ev, f)
    P.byFn[f] = s
    w = function(...)
        if P.paused then return f(...) end
        local t0 = now()
        local a, b, c, d = f(...)
        record(s, now() - t0)
        return a, b, c, d
    end
    P.wrapped[f] = w
    return w
end

----------------------------------------------------------------------------------------------------------------
-- UI cost: classes made with ISBaseObject:derive get a __newindex that wraps render / prerender / update
----------------------------------------------------------------------------------------------------------------
P.UI_NAMES = { render = true, prerender = true, update = true }
function P.wrapUI(className, method, f)
    if P.wrapped[f] then return P.wrapped[f] end
    local s = newStat("UI " .. method, f, nil)
    s.file = tostring(className) .. ":" .. method .. "  (" .. tostring(s.file) .. ")"
    P.byFn[f] = s
    local w = function(...)
        if P.paused or not P.cfg.ui or P.uiDepth > 0 then return f(...) end -- outermost only: a super call is counted in its caller
        P.uiDepth = 1
        local t0 = now()
        local a, b, c, d = f(...)
        P.uiDepth = 0
        record(s, now() - t0)
        return a, b, c, d
    end
    P.wrapped[f] = w
    return w
end
local function uiNewIndex(t, k, v)
    if type(v) == "function" and P.UI_NAMES[k] then
        local cls = rawget(t, "Type")
        if cls ~= nil then v = P.wrapUI(cls, k, v) end -- a class (instances have no own Type)
    end
    rawset(t, k, v)
end
function P.installUI()
    if P.uiInstalled or type(ISBaseObject) ~= "table" or type(ISBaseObject.derive) ~= "function" then return false end
    P.uiInstalled = true
    -- its direct children (ISUIElement, ISBaseTimedAction...) take their metatable from ISBaseObject itself
    if rawget(ISBaseObject, "__newindex") == nil then rawset(ISBaseObject, "__newindex", uiNewIndex) end
    local derive = ISBaseObject.derive
    ISBaseObject.derive = function(self, typ)
        local o = derive(self, typ)
        if type(o) == "table" then rawset(o, "__newindex", uiNewIndex) end
        return o
    end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- network: out (send*Command, ModData.transmit) and in (OnServerCommand, OnClientCommand, OnReceiveGlobalModData)
----------------------------------------------------------------------------------------------------------------
-- estimated bytes of a value (strings + 4, numbers 8, booleans 1, table keys too); capped walk
function P.sizeOf(v, budget)
    budget = budget or { n = 5000 }
    local t = type(v)
    if t == "string" then return #v + 4 end
    if t == "number" then return 8 end
    if t == "boolean" then return 1 end
    if t ~= "table" then return 0 end
    local sz = 2
    for k, x in pairs(v) do
        budget.n = budget.n - 1
        if budget.n <= 0 then break end
        sz = sz + P.sizeOf(k, budget) + P.sizeOf(x, budget)
    end
    return sz
end
local function netAdd(name, dir, bytes)
    if not P.cfg.net or P.paused then return end
    name = tostring(name or "?")
    local e = P.netW[name]
    if e == nil then e = { oc = 0, ob = 0, ic = 0, ib = 0 }; P.netW[name] = e end
    if dir == "out" then e.oc, e.ob = e.oc + 1, e.ob + bytes; P.netTotal.out = P.netTotal.out + bytes
    else e.ic, e.ib = e.ic + 1, e.ib + bytes; P.netTotal.inn = P.netTotal.inn + bytes end
end
function P.installNet()
    if P.netInstalled then return end
    P.netInstalled = true
    -- both forms (42.21 jar): (module, command, args) and (player, module, command, args)
    local function wrapSend(name)
        local orig = _G[name]
        if type(orig) ~= "function" then return end
        _G[name] = function(a, b, c, d)
            if type(a) == "string" then netAdd(a, "out", P.sizeOf(c) + #a + #tostring(b or ""))
            else netAdd(b, "out", P.sizeOf(d) + #tostring(b or "") + #tostring(c or "")) end
            return orig(a, b, c, d)
        end
    end
    wrapSend("sendClientCommand")
    wrapSend("sendServerCommand")
    if type(ModData) == "table" and type(ModData.transmit) == "function" then
        local tr = ModData.transmit
        ModData.transmit = function(key, ...)
            local t = nil
            pcall(function() t = ModData.get(key) end)
            netAdd("ModData:" .. tostring(key), "out", P.sizeOf(t, { n = 20000 }))
            return tr(key, ...)
        end
    end
end
local function netInServer(module, command, args) netAdd(module, "in", P.sizeOf(args) + #tostring(module or "") + #tostring(command or "")) end
local function netInClient(module, command, player, args) netAdd(module, "in", P.sizeOf(args) + #tostring(module or "") + #tostring(command or "")) end
local function netInModData(key, data) netAdd("ModData:" .. tostring(key), "in", P.sizeOf(data, { n = 20000 })) end

----------------------------------------------------------------------------------------------------------------
-- frames, windows, minutes (one OnTick of our own, added unwrapped)
----------------------------------------------------------------------------------------------------------------
local function newAcc() return { total = 0, parts = {}, frames = 0, worst = 0, hitches = 0, ms = 0, netOut = 0, netIn = 0 } end
P.wAcc, P.mAcc = P.wAcc or newAcc(), P.mAcc or newAcc()
local function label(s) return tostring(s.file) .. ((s.line or 0) > 0 and (":" .. s.line) or "") end
-- the scene when a hitch hits (unverified fields are pcall'd one by one)
function P.context()
    local c = {}
    pcall(function() c.z = getCell():getZombieList():size() end)
    pcall(function() c.o = getCell():getObjectList():size() end)
    pcall(function() c.speed = getGameSpeed() end)
    pcall(function()
        local p = getSpecificPlayer(0)
        if p ~= nil then
            c.car = p:getVehicle() ~= nil
            c.x, c.y = math.floor(p:getX()), math.floor(p:getY())
        end
    end)
    return c
end
function P.hitch(t, gap)
    local paused = false
    pcall(function() paused = isGamePaused() == true end)
    local top = {}
    table.sort(P.fTop, function(a, b) return a.ms > b.ms end)
    for _, e in ipairs(P.fTop) do top[#top + 1] = { mod = e.s.mod, where = label(e.s), ev = e.s.ev, ms = e.ms } end
    local h = { t = t, unix = unix(), h = hours(), gap = gap, lua = P.fLua, top = top, paused = paused, ctx = P.context() }
    P.hitches[#P.hitches + 1] = h
    while #P.hitches > P.HITCHES do table.remove(P.hitches, 1) end
    P.wAcc.hitches = P.wAcc.hitches + 1
    P.nHitches = (P.nHitches or 0) + 1
    if gap >= (tonumber(P.cfg.reportMs) or 250) then P.reportHitch(h) end
    return h
end
-- one block per big hitch in Zomboid/Lua/ModProfilerLB_hitches.txt (testers send it)
function P.hitchText(h)
    local c = h.ctx or {}
    local out = { "== hitch " .. tostring(h.unix) .. " game hour " .. tostring(math.floor((h.h or 0) * 100 + 0.5) / 100) .. ": " .. math.floor(h.gap) .. " ms frame, Lua "
        .. math.floor(h.lua) .. " ms" .. (h.paused and ", paused" or "") }
    out[#out + 1] = "   scene: zombies " .. tostring(c.z or "?") .. ", moving objects " .. tostring(c.o or "?") .. ", game speed " .. tostring(c.speed or "?")
        .. (c.car and ", in a car" or "") .. (c.x and (", at " .. c.x .. "," .. c.y) or "")
    for _, e in ipairs(h.top or {}) do out[#out + 1] = "   " .. math.floor(e.ms) .. " ms  " .. tostring(e.mod) .. "  " .. tostring(e.ev) .. "  " .. tostring(e.where) end
    return out
end
function P.reportHitch(h)
    local w = P.writer(P.FILE_HITCHES, true)
    if w == nil then return false end
    pcall(function() for _, l in ipairs(P.hitchText(h)) do w:write(l .. "\r\n") end end)
    pcall(function() w:close() end)
    return true
end
-- the whole picture in one file (button): mods loaded, top cost, every hitch kept
function P.writeReport()
    local ok = false
    local w = P.writer(P.FILE_REPORT, false)
    if w == nil then return false end
    pcall(function()
        local s = P.snapshot(30, 5)
        w:write("Mod Profiler " .. P.VERSION .. " report, unix " .. unix() .. ", game hour " .. tostring(math.floor(hours() * 100) / 100) .. "\r\n")
        w:write("Lua now " .. math.floor(s.total) .. " ms / 5 s, avg " .. math.floor(s.avg) .. ", fps " .. math.floor(s.fps) .. ", worst frame " .. math.floor(s.worst) .. " ms, hitches " .. tostring(s.nHitches) .. "\r\n\r\nMODS (avg ms / 5 s, worst call, calls / 5 s)\r\n")
        for _, m in ipairs(s.mods) do
            w:write("  " .. math.floor(m.avg * 10) / 10 .. "  " .. math.floor(m.max) .. " ms  " .. math.floor(m.calls) .. "  " .. m.mod .. "\r\n")
            for _, hh in ipairs(m.h) do w:write("      " .. math.floor(hh.avg * 10) / 10 .. "  " .. math.floor(hh.max) .. " ms  " .. tostring(hh.ev) .. "  " .. tostring(hh.file) .. ((hh.line or 0) > 0 and (":" .. hh.line) or "") .. "\r\n") end
        end
        w:write("\r\nSTORMS (most calls in one frame)\r\n")
        for _, st in ipairs(s.storms) do w:write("  " .. st.maxPF .. "x  " .. st.mod .. "  " .. st.ev .. "  " .. st.file .. "\r\n") end
        w:write("\r\nCLOCK EVENTS (per firing)\r\n")
        for _, c in ipairs(s.clock) do w:write("  " .. c.ev .. ": " .. c.n .. " firings, avg " .. math.floor(c.avg * 10) / 10 .. " ms, worst " .. math.floor(c.max) .. " ms\r\n") end
        w:write("\r\nNETWORK (per minute: out calls, out KB, in calls, in KB)\r\n")
        for _, n in ipairs(s.net) do w:write("  " .. n.name .. ": " .. math.floor(n.oc) .. ", " .. math.floor(n.ob / 102.4) / 10 .. ", " .. math.floor(n.ic) .. ", " .. math.floor(n.ib / 102.4) / 10 .. "\r\n") end
        w:write("\r\nHITCHES (newest first)\r\n")
        for _, h in ipairs(s.hitches) do for _, l in ipairs(P.hitchText(h)) do w:write(l .. "\r\n") end end
        w:write("\r\nMODS ENABLED\r\n")
        pcall(function() local l = getActivatedMods(); for i = 0, l:size() - 1 do w:write("  " .. tostring(l:get(i)) .. "\r\n") end end)
        ok = true
    end)
    pcall(function() w:close() end)
    return ok
end
function P.roll(t)
    local span = t - (P.lastRoll or t)
    P.lastRoll = t
    local parts, total = {}, 0
    for _, s in ipairs(P.stats) do
        if s.wMs > 0 then parts[s.mod] = (parts[s.mod] or 0) + s.wMs; total = total + s.wMs end
        s.lastMs, s.lastCalls = s.wMs, s.wCalls
        s.wMs, s.wCalls = 0, 0
        s.windows = s.windows + 1
    end
    -- network window -> per-name running totals
    local nOut, nIn = 0, 0
    for name, e in pairs(P.netW) do
        local n = P.net[name]
        if n == nil then n = { oc = 0, ob = 0, ic = 0, ib = 0, loc = 0, lob = 0, lic = 0, lib = 0 }; P.net[name] = n end
        n.oc, n.ob, n.ic, n.ib = n.oc + e.oc, n.ob + e.ob, n.ic + e.ic, n.ib + e.ib
        n.loc, n.lob, n.lic, n.lib = e.oc, e.ob, e.ic, e.ib
        nOut, nIn = nOut + e.ob, nIn + e.ib
    end
    for name, n in pairs(P.net) do if P.netW[name] == nil then n.loc, n.lob, n.lic, n.lib = 0, 0, 0, 0 end end
    P.netW = {}
    P.netWindows = (P.netWindows or 0) + 1
    local a = P.wAcc
    local fps = span > 0 and a.frames * 1000 / span or 0
    P.hist[#P.hist + 1] = { total = total, parts = parts, fps = fps, worst = a.worst, hitches = a.hitches, netOut = nOut, netIn = nIn }
    while #P.hist > P.HIST do table.remove(P.hist, 1) end
    local m = P.mAcc
    m.total, m.frames, m.hitches, m.ms, m.netOut, m.netIn = m.total + total, m.frames + a.frames, m.hitches + a.hitches, m.ms + span, m.netOut + nOut, m.netIn + nIn
    if a.worst > m.worst then m.worst = a.worst end
    for k, v in pairs(parts) do m.parts[k] = (m.parts[k] or 0) + v end
    P.wAcc = newAcc()
end
local function topParts(parts, n)
    local rows = {}
    for k, v in pairs(parts) do rows[#rows + 1] = { k = k, v = v } end
    table.sort(rows, function(a, b) return a.v > b.v end)
    local out = {}
    for i = 1, math.min(n, #rows) do out[rows[i].k] = rows[i].v end
    return out, rows
end
function P.minute(t)
    P.lastMin = t
    local m = P.mAcc
    if m.ms <= 0 then P.mAcc = newAcc(); return end
    local parts, rows = topParts(m.parts, 6)
    local e = { total = m.total, parts = parts, fps = m.frames * 1000 / m.ms, worst = m.worst, hitches = m.hitches, h = hours(), netOut = m.netOut, netIn = m.netIn }
    P.long[#P.long + 1] = e
    while #P.long > P.LONG do table.remove(P.long, 1) end
    P.mAcc = newAcc()
    if P.cfg.csv then P.csvLine(e, rows) end
end
-- 42.21 jar: getFileWriter returns nil unless the extension is ini / cfg / txt / log / json (LuaManager
-- ALLOWED_FILE_EXTENSIONS), so the CSV lives in a .txt. Names carry "LB" so another profiler's files never clash.
P.FILE_HISTORY, P.FILE_HITCHES, P.FILE_REPORT = "ModProfilerLB_history.txt", "ModProfilerLB_hitches.txt", "ModProfilerLB_report.txt"
local function writer(name, append)
    local w = nil
    pcall(function() w = getFileWriter(name, true, append) end)
    return w
end
P.writer = writer
function P.csvLine(e, rows)
    local w = writer(P.FILE_HISTORY, true)
    if w == nil then return false end
    pcall(function()
        if not P.csvStarted then
            P.csvStarted = true
            w:write("# session start " .. tostring(unix()) .. " (unix s); columns: unix s, game hour, Lua ms per minute, fps, worst frame ms, hitches, net out bytes, net in bytes, top mods ms\r\n")
        end
        local top = {}
        for i = 1, math.min(5, #rows) do top[#top + 1] = rows[i].k .. "=" .. math.floor(rows[i].v) end
        w:write(tostring(unix()) .. "," .. tostring(math.floor((e.h or 0) * 100 + 0.5) / 100) .. "," .. math.floor(e.total) .. "," .. math.floor(e.fps + 0.5) .. ","
            .. math.floor(e.worst) .. "," .. tostring(e.hitches) .. "," .. math.floor(e.netOut or 0) .. "," .. math.floor(e.netIn or 0) .. "," .. table.concat(top, ";") .. "\r\n")
    end)
    pcall(function() w:close() end)
    return true
end
-- the clock events that fired last frame: one firing each
local function clockFlush()
    for ev, c in pairs(P.clockCur) do
        local k = P.clock[ev]
        if k == nil then k = { ev = ev, n = 0, ms = 0, max = 0, worst = nil, last = 0 }; P.clock[ev] = k end
        k.n, k.ms, k.last = k.n + 1, k.ms + c.ms, c.ms
        if c.ms >= k.max then k.max = c.ms; k.worst = { ms = c.ms, parts = c.parts, h = hours() } end
    end
    P.clockCur = {}
end
function P.tick()
    local t = now()
    P.uiDepth = 0 -- a render that errored never leaves timing off
    for _ in pairs(P.clockCur) do clockFlush(); break end
    if P.lastFrame ~= nil then
        local gap = t - P.lastFrame
        local a = P.wAcc
        a.frames = a.frames + 1
        P.framesTotal = P.framesTotal + 1
        if gap < P.MAX_GAP then
            if gap > a.worst then a.worst = gap end
            if not P.paused and gap >= (tonumber(P.cfg.hitchMs) or 100) then P.hitch(t, gap) end
        end
    end
    P.lastFrame = t
    P.frameNo = P.frameNo + 1
    P.fLua, P.fTop = 0, {}
    if P.lastRoll == nil then P.lastRoll = t end
    if P.lastMin == nil then P.lastMin = t end
    if t - P.lastRoll >= P.WIN_MS then P.roll(t) end
    if t - P.lastMin >= 60000 then P.minute(t) end
end

----------------------------------------------------------------------------------------------------------------
-- compare: two spans of cumulative counters
----------------------------------------------------------------------------------------------------------------
function P.counters()
    local mods = {}
    for _, s in ipairs(P.stats) do mods[s.mod] = (mods[s.mod] or 0) + s.ms end
    return { t = now(), mods = mods, frames = P.framesTotal, hitches = P.nHitches or 0, netOut = P.netTotal.out, netIn = P.netTotal.inn }
end
function P.mark(name, what)
    if name ~= "A" and name ~= "B" then return false end
    if what == "start" then P.marks[name] = { c0 = P.counters() }
    elseif what == "stop" and P.marks[name] then P.marks[name].c1 = P.counters()
    elseif what == "clear" then P.marks[name] = nil end
    return true
end
-- per mod: ms per 5 s in each span; fps, hitches per minute, net KB per minute
function P.compare()
    local out = { spans = {}, mods = {} }
    local seen = {}
    for _, name in ipairs({ "A", "B" }) do
        local m = P.marks[name]
        if m then
            local c1 = m.c1 or P.counters()
            local dt = math.max(1, c1.t - m.c0.t)
            local sp = { name = name, secs = dt / 1000, live = m.c1 == nil, fps = (c1.frames - m.c0.frames) * 1000 / dt,
                hitchMin = (c1.hitches - m.c0.hitches) * 60000 / dt, netKBmin = ((c1.netOut - m.c0.netOut) + (c1.netIn - m.c0.netIn)) * 60000 / dt / 1024, mods = {} }
            local tot = 0
            for mod, ms in pairs(c1.mods) do
                local v = (ms - (m.c0.mods[mod] or 0)) * P.WIN_MS / dt
                if v > 0 then sp.mods[mod] = v; tot = tot + v; seen[mod] = true end
            end
            sp.total = tot
            out.spans[name] = sp
        end
    end
    for mod in pairs(seen) do
        local a = out.spans.A and out.spans.A.mods[mod] or 0
        local b = out.spans.B and out.spans.B.mods[mod] or 0
        out.mods[#out.mods + 1] = { mod = mod, a = a, b = b, d = b - a }
    end
    table.sort(out.mods, function(x, y) return math.max(x.a, x.b) > math.max(y.a, y.b) end)
    return out
end

----------------------------------------------------------------------------------------------------------------
-- install: swap Add / Remove on every event table; our own handlers go in unwrapped
----------------------------------------------------------------------------------------------------------------
function P.install()
    if P.installed or type(Events) ~= "table" then return 0 end
    P.installed = true
    local n = 0
    for name, ev in pairs(Events) do
        if type(ev) == "table" and type(ev.Add) == "function" and not ev.__mprof then
            local add, rem = ev.Add, ev.Remove
            local evName = tostring(name)
            ev.Add = function(f, ...)
                if type(f) ~= "function" then return add(f, ...) end
                P.events = P.events + 1
                return add(P.wrap(evName, f), ...)
            end
            if type(rem) == "function" then
                ev.Remove = function(f, ...)
                    local w = P.wrapped[f]
                    if w then pcall(rem, w, ...) end
                    return rem(f, ...)
                end
            end
            ev.__mprof = true
            ev.__mprofAdd = add
            n = n + 1
            if evName == "OnTick" then add(P.tick) end
            if evName == "OnServerCommand" then add(netInServer) end
            if evName == "OnClientCommand" then add(netInClient) end
            if evName == "OnReceiveGlobalModData" then add(netInModData) end
        end
    end
    P.nEvents = n
    return n
end

----------------------------------------------------------------------------------------------------------------
-- snapshot (for the window; plain data) and the network form (lines of text)
----------------------------------------------------------------------------------------------------------------
function P.snapshot(nMods, nH)
    local s = { handlers = #P.stats, events = P.events, paused = P.paused, mods = {}, hist = {}, long = {}, hitches = {}, evs = {}, storms = {}, clock = {}, net = {}, nHitches = P.nHitches or 0 }
    local byMod, byEv, total, avg = {}, {}, 0, 0
    for _, st in ipairs(P.stats) do
        if st.calls > 0 then
            local w = math.max(1, st.windows)
            local row = { ev = st.ev, file = st.file, line = st.line, last = st.lastMs, avg = st.ms / w, max = st.max, calls = st.calls / w }
            local m = byMod[st.mod]
            if m == nil then m = { mod = st.mod, last = 0, avg = 0, max = 0, calls = 0, h = {} }; byMod[st.mod] = m end
            m.last, m.avg, m.calls = m.last + row.last, m.avg + row.avg, m.calls + row.calls
            if row.max > m.max then m.max = row.max end
            m.h[#m.h + 1] = row
            local e = byEv[st.ev]
            if e == nil then e = { ev = st.ev, avg = 0, calls = 0, max = 0, n = 0 }; byEv[st.ev] = e end
            e.avg, e.calls, e.n = e.avg + row.avg, e.calls + row.calls, e.n + 1
            if row.max > e.max then e.max = row.max end
            total, avg = total + row.last, avg + row.avg
            if st.maxPF >= (tonumber(P.cfg.stormCalls) or 100) then s.storms[#s.storms + 1] = { mod = st.mod, ev = st.ev, file = label(st), maxPF = st.maxPF } end
        end
    end
    local list = {}
    for _, m in pairs(byMod) do
        table.sort(m.h, function(a, b) if a.avg ~= b.avg then return a.avg > b.avg end return tostring(a.file) < tostring(b.file) end)
        while #m.h > (nH or 8) do table.remove(m.h) end
        list[#list + 1] = m
    end
    table.sort(list, function(a, b) if a.avg ~= b.avg then return a.avg > b.avg end return a.mod < b.mod end)
    for i = 1, math.min(#list, nMods or 20) do s.mods[#s.mods + 1] = list[i] end
    for _, e in pairs(byEv) do s.evs[#s.evs + 1] = e end
    table.sort(s.evs, function(a, b) return a.avg > b.avg end)
    table.sort(s.storms, function(a, b) return a.maxPF > b.maxPF end)
    while #s.storms > 15 do table.remove(s.storms) end
    for _, k in pairs(P.clock) do
        local parts = {}
        for mod, v in pairs(k.worst and k.worst.parts or {}) do parts[mod] = v end
        s.clock[#s.clock + 1] = { ev = k.ev, n = k.n, avg = k.ms / math.max(1, k.n), max = k.max, last = k.last, worstH = k.worst and k.worst.h or 0, parts = parts }
    end
    table.sort(s.clock, function(a, b) return a.max > b.max end)
    local wins = math.max(1, P.netWindows or 0)
    for name, n in pairs(P.net) do
        -- per minute (12 windows a minute)
        s.net[#s.net + 1] = { name = name, oc = n.oc / wins * 12, ob = n.ob / wins * 12, ic = n.ic / wins * 12, ib = n.ib / wins * 12, lob = n.lob * 12, lib = n.lib * 12 }
    end
    table.sort(s.net, function(a, b) return (a.ob + a.ib) > (b.ob + b.ib) end)
    while #s.net > 20 do table.remove(s.net) end
    for _, h in ipairs(P.hist) do s.hist[#s.hist + 1] = h end
    for _, h in ipairs(P.long) do s.long[#s.long + 1] = h end
    for i = #P.hitches, math.max(1, #P.hitches - 49), -1 do s.hitches[#s.hitches + 1] = P.hitches[i] end
    s.nMods, s.total, s.avg = #list, total, avg
    local last = P.hist[#P.hist]
    s.fps, s.worst = last and last.fps or 0, last and last.worst or 0
    s.hitchMin = 0
    for _, h in ipairs(P.hitches) do if now() - h.t <= 60000 then s.hitchMin = s.hitchMin + 1 end end
    s.nowMs = now()
    s.ui = P.uiInstalled == true and P.cfg.ui
    return s
end
function P.reset()
    for _, s in ipairs(P.stats) do s.calls, s.ms, s.max, s.wCalls, s.wMs, s.lastMs, s.lastCalls, s.windows, s.maxPF = 0, 0, 0, 0, 0, 0, 0, 0, 0 end
    P.hist, P.long, P.hitches, P.nHitches = {}, {}, {}, 0
    P.wAcc, P.mAcc = newAcc(), newAcc()
    P.clock, P.clockCur = {}, {}
    P.net, P.netW, P.netWindows = {}, {}, 0
end

local function n1(x) return tostring(math.floor((tonumber(x) or 0) * 10 + 0.5) / 10) end
local function clean(s) return (string.gsub(tostring(s or ""), "[|;,=~]", "_")) end
local function partsStr(parts)
    local o = {}
    for k, v in pairs(parts or {}) do if v > 0 then o[#o + 1] = clean(k) .. "=" .. n1(v) end end
    return table.concat(o, ";")
end
-- downsample a list to at most n points (averages, keeps the worst frame and all hitches)
function P.squeeze(list, n)
    if #list <= n then return list end
    local out, per = {}, math.ceil(#list / n)
    for i = 1, #list, per do
        local e = { total = 0, parts = {}, fps = 0, worst = 0, hitches = 0, k = 0 }
        for j = i, math.min(#list, i + per - 1) do
            local x = list[j]
            e.total, e.fps, e.hitches, e.k = e.total + x.total, e.fps + (x.fps or 0), e.hitches + (x.hitches or 0), e.k + 1
            if (x.worst or 0) > e.worst then e.worst = x.worst end
            for k, v in pairs(x.parts or {}) do e.parts[k] = (e.parts[k] or 0) + v end
        end
        e.total = e.total / e.k
        for k, v in pairs(e.parts) do e.parts[k] = v / e.k end
        e.fps = e.fps / e.k
        out[#out + 1] = e
    end
    return out
end
-- S header, M mod, H handler (of the M above), W 5 s window, L minute bucket, X hitch, E event, Y storm, C clock, N net
function P.encode(s)
    local out = { "S|" .. tostring(s.handlers) .. "|" .. tostring(s.events) .. "|" .. (s.paused and 1 or 0) .. "|" .. tostring(s.nMods or 0) .. "|" .. n1(s.fps) .. "|" .. n1(s.worst) .. "|" .. tostring(s.hitchMin or 0) .. "|" .. tostring(s.nHitches or 0) .. "|" .. (s.ui and 1 or 0) }
    for _, m in ipairs(s.mods) do
        out[#out + 1] = "M|" .. clean(m.mod) .. "|" .. n1(m.last) .. "|" .. n1(m.avg) .. "|" .. math.floor(m.max) .. "|" .. n1(m.calls)
        for _, h in ipairs(m.h) do out[#out + 1] = "H|" .. clean(h.ev) .. "|" .. clean(h.file) .. "|" .. tostring(h.line) .. "|" .. n1(h.last) .. "|" .. n1(h.avg) .. "|" .. math.floor(h.max) .. "|" .. n1(h.calls) end
    end
    for _, h in ipairs(s.hist) do out[#out + 1] = "W|" .. n1(h.total) .. "|" .. n1(h.fps) .. "|" .. math.floor(h.worst or 0) .. "|" .. tostring(h.hitches or 0) .. "|" .. partsStr(h.parts) end
    for _, h in ipairs(P.squeeze(s.long, 120)) do out[#out + 1] = "L|" .. n1(h.total) .. "|" .. n1(h.fps) .. "|" .. math.floor(h.worst or 0) .. "|" .. tostring(h.hitches or 0) .. "|" .. partsStr(h.parts) end
    for i = 1, math.min(30, #s.hitches) do
        local h = s.hitches[i]
        local top = {}
        for _, e in ipairs(h.top or {}) do top[#top + 1] = clean(e.mod) .. "~" .. clean(e.where) .. "~" .. clean(e.ev) .. "~" .. math.floor(e.ms) end
        local c = h.ctx or {}
        out[#out + 1] = "X|" .. math.floor((s.nowMs or 0) - h.t) .. "|" .. math.floor(h.gap) .. "|" .. math.floor(h.lua) .. "|" .. (h.paused and 1 or 0) .. "|" .. n1(h.h) .. "|" .. table.concat(top, ";")
            .. "|" .. tostring(c.z or "") .. "~" .. tostring(c.o or "") .. "~" .. tostring(c.speed or "") .. "~" .. (c.car and 1 or 0) .. "~" .. tostring(c.x or "") .. "~" .. tostring(c.y or "")
    end
    for i = 1, math.min(20, #s.evs) do local e = s.evs[i]; out[#out + 1] = "E|" .. clean(e.ev) .. "|" .. n1(e.avg) .. "|" .. n1(e.calls) .. "|" .. math.floor(e.max) .. "|" .. e.n end
    for _, y in ipairs(s.storms) do out[#out + 1] = "Y|" .. clean(y.mod) .. "|" .. clean(y.ev) .. "|" .. clean(y.file) .. "|" .. y.maxPF end
    for _, c in ipairs(s.clock) do out[#out + 1] = "C|" .. clean(c.ev) .. "|" .. c.n .. "|" .. n1(c.avg) .. "|" .. math.floor(c.max) .. "|" .. n1(c.worstH) .. "|" .. partsStr(c.parts) end
    for _, n in ipairs(s.net) do out[#out + 1] = "N|" .. clean(n.name) .. "|" .. n1(n.oc) .. "|" .. math.floor(n.ob) .. "|" .. n1(n.ic) .. "|" .. math.floor(n.ib) .. "|" .. math.floor(n.lob) .. "|" .. math.floor(n.lib) end
    return out
end
local function fields(l) local o = {}; for piece in string.gmatch(l .. "|", "(.-)%|") do o[#o + 1] = piece end; return o end
local function parts(str) local o = {}; for k, v in string.gmatch(str or "", "([^;=]+)=([^;]+)") do o[k] = tonumber(v) or 0 end; return o end
function P.decode(lines, nowMs)
    local s = { mods = {}, hist = {}, long = {}, hitches = {}, evs = {}, storms = {}, clock = {}, net = {}, total = 0, avg = 0 }
    nowMs = nowMs or now()
    local cur = nil
    for _, l in ipairs(lines or {}) do
        local f = fields(tostring(l))
        local k = f[1]
        if k == "S" then
            s.handlers, s.events, s.paused, s.nMods = tonumber(f[2]) or 0, tonumber(f[3]) or 0, f[4] == "1", tonumber(f[5]) or 0
            s.fps, s.worst, s.hitchMin, s.nHitches, s.ui = tonumber(f[6]) or 0, tonumber(f[7]) or 0, tonumber(f[8]) or 0, tonumber(f[9]) or 0, f[10] == "1"
        elseif k == "M" then
            cur = { mod = f[2], last = tonumber(f[3]) or 0, avg = tonumber(f[4]) or 0, max = tonumber(f[5]) or 0, calls = tonumber(f[6]) or 0, h = {} }
            s.mods[#s.mods + 1] = cur
            s.total, s.avg = s.total + cur.last, s.avg + cur.avg
        elseif k == "H" and cur then
            cur.h[#cur.h + 1] = { ev = f[2], file = f[3], line = tonumber(f[4]) or 0, last = tonumber(f[5]) or 0, avg = tonumber(f[6]) or 0, max = tonumber(f[7]) or 0, calls = tonumber(f[8]) or 0 }
        elseif k == "W" or k == "L" then
            local e = { total = tonumber(f[2]) or 0, fps = tonumber(f[3]) or 0, worst = tonumber(f[4]) or 0, hitches = tonumber(f[5]) or 0, parts = parts(f[6]) }
            if k == "W" then s.hist[#s.hist + 1] = e else s.long[#s.long + 1] = e end
        elseif k == "X" then
            local top = {}
            for e in string.gmatch(f[7] or "", "[^;]+") do
                local a, b, c, d = string.match(e, "^([^~]*)~([^~]*)~([^~]*)~([^~]*)$")
                if a then top[#top + 1] = { mod = a, where = b, ev = c, ms = tonumber(d) or 0 } end
            end
            local z, o, sp, car, x, y = string.match(f[8] or "", "^([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)$")
            s.hitches[#s.hitches + 1] = { t = nowMs - (tonumber(f[2]) or 0), gap = tonumber(f[3]) or 0, lua = tonumber(f[4]) or 0, paused = f[5] == "1", h = tonumber(f[6]) or 0, top = top,
                ctx = { z = tonumber(z), o = tonumber(o), speed = tonumber(sp), car = car == "1", x = tonumber(x), y = tonumber(y) } }
        elseif k == "E" then
            s.evs[#s.evs + 1] = { ev = f[2], avg = tonumber(f[3]) or 0, calls = tonumber(f[4]) or 0, max = tonumber(f[5]) or 0, n = tonumber(f[6]) or 0 }
        elseif k == "Y" then
            s.storms[#s.storms + 1] = { mod = f[2], ev = f[3], file = f[4], maxPF = tonumber(f[5]) or 0 }
        elseif k == "C" then
            s.clock[#s.clock + 1] = { ev = f[2], n = tonumber(f[3]) or 0, avg = tonumber(f[4]) or 0, max = tonumber(f[5]) or 0, worstH = tonumber(f[6]) or 0, parts = parts(f[7]) }
        elseif k == "N" then
            s.net[#s.net + 1] = { name = f[2], oc = tonumber(f[3]) or 0, ob = tonumber(f[4]) or 0, ic = tonumber(f[5]) or 0, ib = tonumber(f[6]) or 0, lob = tonumber(f[7]) or 0, lib = tonumber(f[8]) or 0 }
        end
    end
    s.nowMs = nowMs
    return s
end

----------------------------------------------------------------------------------------------------------------
-- multiplayer: an admin's client asks, the server answers with its own numbers
----------------------------------------------------------------------------------------------------------------
function P.isAdmin(player)
    if player == nil then return false end
    -- one admin rule for the whole pack when the overhaul is loaded (looked up at call time: this file loads first)
    if type(ALifeSide) == "table" and type(ALifeSide.isAdmin) == "function" then
        local okA, yesA = pcall(ALifeSide.isAdmin, player)
        if okA then return yesA == true end
    end
    -- standalone: only the access level "admin" counts, as in Jeem and A-Life; the role answers only if the level can't be read
    local ok2, lvl = pcall(function() return player:getAccessLevel() end)
    if ok2 and type(lvl) == "string" then return string.lower(lvl) == "admin" end
    local ok, yes = pcall(function() return player:getRole():hasAdminPower() end)
    return ok and yes == true
end
-- one report file write per admin per 30 s (the report command writes a file each time)
P.REPORT_COOLDOWN_MS = 30000
P.reportAt = {}
local function reportAllowed(player)
    local key = nil
    pcall(function() key = player:getUsername() end)
    key = tostring(key or "?")
    local now = type(getTimestampMs) == "function" and getTimestampMs() or (os.time() * 1000)
    local last = P.reportAt[key]
    if last ~= nil and now >= last and now - last < P.REPORT_COOLDOWN_MS then return false end
    P.reportAt[key] = now
    return true
end
P.SETTINGS = { hitchMs = { 20, 2000 }, reportMs = { 50, 5000 }, stormCalls = { 10, 100000 } }
function P.applySettings(args)
    if type(args) ~= "table" then return end
    for k, r in pairs(P.SETTINGS) do if tonumber(args[k]) then P.cfg[k] = math.max(r[1], math.min(r[2], tonumber(args[k]))) end end
    for _, k in ipairs({ "csv", "ui", "net" }) do if args[k] ~= nil then P.cfg[k] = args[k] == true end end
end
function P.onClientCommand(module, command, player, args)
    if module ~= P.MOD then return end
    if not P.isAdmin(player) then pcall(sendServerCommand, player, P.MOD, "denied", {}); return end
    P.applySettings(args)
    if command == "reset" then P.reset() elseif command == "pause" then P.paused = not P.paused
    elseif command == "report" then if reportAllowed(player) then P.writeReport() end end
    local lines = P.encode(P.snapshot(14, 6))
    local t = {}
    for i, l in ipairs(lines) do t[i] = l end
    pcall(sendServerCommand, player, P.MOD, "snap", { lines = t, n = #lines })
end

P.on = true
P.installNet()      -- before any other mod's file captures send*Command
local n = P.install()
local uiOk = P.installUI()
if type(Events) == "table" and Events.OnClientCommand and type(Events.OnClientCommand.__mprofAdd) == "function" then
    Events.OnClientCommand.__mprofAdd(P.onClientCommand) -- ours, unwrapped
end
print("[ModProfiler] ready v" .. P.VERSION .. ": " .. tostring(n) .. " events watched, UI timing " .. (uiOk and "on" or "not available")
    .. ", network meter on; every mod loaded after this file is timed (vanilla's own event handlers are not)")
return P
