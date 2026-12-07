-- A-Life NPC Overhaul pre-1.0: ADMIN PANEL (world side). Real-world testing of late-game systems.
-- The all-mods profiler is its own mod (Contents/mods/LebanonModProfiler, "Mod Profiler"); here only our handlers
-- (ALifeHealth) show, as text in the World tab ("prof" view) and in the saved profile file.
-- Who: single player only with -debug; multiplayer only admins (ALifeSide.isAdmin). The server checks every ask.
-- Every force button runs the real code path (the brain's own split / war party / crime + trial / exile, A-Life's
-- markDead for a succession, the towel recruit, A-Life memory writes). Nothing is spawned; no fake state.
-- Admin paths skip odds, gaps and "only off screen" checks on purpose (docs memory: admin commands never refuse).
-- Network: ALifeCmd "admAsk" { what, g, page } -> "admView" { what, g, page, pages, lines };
--          ALifeCmd "admDo" { act, g } -> "admDone" { ok, text }. Lines are plain strings (<= 300 chars), 36 a page.
-- Client window: client/ALifeNPCOverhaul/ALifeAdminUI.lua.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeCmd"
local Events, ALifeHealth = ALifeSide.hooks("legacy", "ALifeAdmin")
ALifeAdmin = ALifeAdmin or {}
local A = ALifeAdmin
A.VERSION = ALifeSide.MOD_VERSION
A.TAG = "[ALifeAdmin]"
A.PAGE = 36
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function M() return ALifeLLMTalk end
local function BR() return ALifeBrain end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
local function f1(x) return tostring(math.floor((tonumber(x) or 0) * 10 + 0.5) / 10) end
local function cut(s) s = tostring(s or ""); if #s > 295 then s = string.sub(s, 1, 292) .. "..." end; return s end

-- settings (rule 2: key at LOAD into fileKeys)
do
    local m = M()
    if type(m) == "table" and type(m.settings) == "table" then
        if m.settings.adminPanel == nil then m.settings.adminPanel = true end
        m.fileKeys = m.fileKeys or {}
        local have = false
        for _, k in ipairs(m.fileKeys) do if k == "adminPanel" then have = true end end
        if not have then m.fileKeys[#m.fileKeys + 1] = "adminPanel" end
        if type(m.settingRows) == "table" then
            local row = false
            for _, r in ipairs(m.settingRows) do if type(r) == "table" and r[1] == "adminPanel" then row = true end end
            if not row then m.settingRows[#m.settingRows + 1] = { "adminPanel", "Admin panel (single player with -debug, multiplayer admins only)" } end
            if type(m.settingCatOf) == "table" then m.settingCatOf.adminPanel = "Fixes, safety and debug" end
        end
    end
end

----------------------------------------------------------------------------------------------------------------
-- who may use it
----------------------------------------------------------------------------------------------------------------
function A.debugOn()
    local d = false
    pcall(function() d = getDebug() == true end)
    if not d then pcall(function() d = isDebugEnabled() == true end) end
    return d
end
function A.on()
    local m = M()
    return not (type(m) == "table" and type(m.settings) == "table" and m.settings.adminPanel == false)
end
-- SP: -debug. MP (either side): an admin. The server always asks again.
function A.allowed(player)
    if not A.on() then return false end
    if ALifeSide.sp() then return A.debugOn() end
    return ALifeSide.isAdmin(player) == true
end

----------------------------------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------------------------------
function A.groups()
    local m = M()
    if not fn(m, "nbActive") then return {} end
    local ok, list = pcall(m.nbActive)
    return ok and type(list) == "table" and list or {}
end
function A.group(id)
    local m = M()
    if id == nil or not fn(m, "nbOf") then return nil end
    local ok, b = pcall(m.nbOf, id)
    return ok and type(b) == "table" and b or nil
end
local function isYou(b) return type(b) == "table" and (b.isCamp == true or b.id == "you") end
local function d2(a, b) return ((tonumber(a.x) or 0) - (tonumber(b.x) or 0)) ^ 2 + ((tonumber(a.y) or 0) - (tonumber(b.y) or 0)) ^ 2 end
-- the nearest other living NPC group (never your camp)
function A.nearestOther(b)
    local best, bd = nil, 1e18
    for _, o in ipairs(A.groups()) do
        if o ~= b and o.id ~= b.id and not isYou(o) and tonumber(o.x) then
            local d = d2(b, o)
            if d < bd then best, bd = o, d end
        end
    end
    return best
end
local function nameOf(uid)
    local K = ALifeCampKit
    if fn(K, "first") then local ok, n = pcall(K.first, uid); if ok and n then return tostring(n) end end
    return tostring(uid)
end
local function rec(uid) local r = nil; pcall(function() r = ProjectALife.ActorRegistry.read(tostring(uid)) end); return r end
local function shellOf(uid) local s = nil; pcall(function() s = ProjectALife.Talk.shellFor(tostring(uid)) end); return s end
local function count(t) local n = 0; for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end; return n end
-- the group's people, dormant first (the brain only moves people nobody is watching)
local function people(b)
    local br = BR()
    if not fn(br, "people") then return {} end
    local ok, list = pcall(br.people, b)
    list = ok and type(list) == "table" and list or {}
    local out = {}
    for _, p in ipairs(list) do if not p.away and p.dormant then out[#out + 1] = p end end
    for _, p in ipairs(list) do if not p.away and not p.dormant then out[#out + 1] = p end end
    return out
end
local function ties(b)
    local war, ally = {}, {}
    local d = type(b.dir) == "table" and type(b.dir.ties) == "table" and b.dir.ties or {}
    local br = BR()
    for id, v in pairs(d) do
        local st = fn(br, "tieState") and br.tieState(tonumber(v) or 0) or "neutral"
        local o = A.group(id)
        local n = o and o.name or tostring(id)
        if st == "war" then war[#war + 1] = n elseif st == "ally" or st == "allied" then ally[#ally + 1] = n end
    end
    return war, ally
end

----------------------------------------------------------------------------------------------------------------
-- views (lists of plain lines)
----------------------------------------------------------------------------------------------------------------
A.views = {}
-- every group, one line each
A.views.groups = function()
    local out = {}
    local br = BR()
    local h = hours()
    out[#out + 1] = "Day " .. math.floor(h / 24) .. " (hour " .. f1(h) .. "), " .. #A.groups() .. " active groups"
    for _, b in ipairs(A.groups()) do
        local s = type(b.brain) == "table" and b.brain or {}
        local tenets = {}
        if fn(br, "topTenets") then local ok, t = pcall(br.topTenets, b, 3); if ok and type(t) == "table" then tenets = t end end
        local war = ties(b)
        local open = 0
        if type(s.law) == "table" and type(s.law.cases) == "table" then for _, c in ipairs(s.law.cases) do if c.v == nil then open = open + 1 end end end
        local foodD = fn(br, "foodDays") and br.foodDays(b) or 0
        local line = "[" .. tostring(b.id) .. "] " .. tostring(b.name) .. (isYou(b) and " (YOU)" or "") .. " | crew " .. tostring(b.crewN or 0)
            .. " | lead " .. tostring(b.leaderName or "-") .. " | " .. tostring(type(b.dir) == "table" and b.dir.creed or "?")
            .. " | " .. tostring(s.stance or "no stance") .. (type(s.plan) == "table" and (", plan " .. tostring(s.plan.key)) or "")
            .. " | food " .. f1(foodD) .. "d, morale " .. tostring(math.floor(tonumber(b.morale) or 50))
            .. (#tenets > 0 and (" | " .. table.concat(tenets, ",")) or "")
            .. (#war > 0 and (" | WAR " .. table.concat(war, ",")) or "")
            .. (open > 0 and (" | " .. open .. " open case") or "")
            .. (b.kinOf and (" | split from " .. tostring(b.kinOf)) or "")
        out[#out + 1] = cut(line)
    end
    return out
end
-- one group in depth
A.views.group = function(g)
    local b = A.group(g)
    if b == nil then return { "No group " .. tostring(g) } end
    local br = BR()
    local out = {}
    local h = hours()
    out[#out + 1] = cut(tostring(b.name) .. " [" .. tostring(b.id) .. "] at " .. tostring(b.x) .. "," .. tostring(b.y) .. ", status " .. tostring(b.status)
        .. ", crew " .. tostring(b.crewN) .. " (max " .. tostring(b.maxCrewN) .. "), rations " .. f1(b.rations))
    if fn(br, "debugLine") then out[#out + 1] = cut("brain: " .. tostring(br.debugLine(b))) end
    local s = type(b.brain) == "table" and b.brain or {}
    local sc = {}
    for _, k in ipairs(br and br.STANCES or {}) do sc[#sc + 1] = k .. " " .. f1((s.scores or {})[k]) end
    if #sc > 0 then out[#out + 1] = cut("scores: " .. table.concat(sc, ", ")) end
    local war, ally = ties(b)
    out[#out + 1] = cut("war: " .. (#war > 0 and table.concat(war, ", ") or "none") .. " | allies: " .. (#ally > 0 and table.concat(ally, ", ") or "none"))
    -- ideas
    if fn(br, "ideasOf") then
        local ok, I = pcall(br.ideasOf, b)
        if ok and type(I) == "table" and type(I.s) == "table" then
            local rows = {}
            for t, v in pairs(I.s) do rows[#rows + 1] = { t = t, v = tonumber(v) or 0 } end
            table.sort(rows, function(x, y) return x.v > y.v end)
            local parts = {}
            for i = 1, math.min(6, #rows) do parts[#parts + 1] = rows[i].t .. " " .. f1(rows[i].v) .. (I.held and I.held[rows[i].t] and "*" or "") end
            out[#out + 1] = cut("ideas (* held): " .. table.concat(parts, ", "))
        end
    end
    -- grudges
    for g2, e in pairs(type(s.grudges) == "table" and s.grudges or {}) do
        local v = fn(br, "grudgeV") and br.grudgeV(b, g2, h) or (type(e) == "table" and e.v) or 0
        out[#out + 1] = cut("grudge " .. tostring(g2) .. " " .. f1(v) .. " (" .. tostring(type(e) == "table" and e.why or "") .. ")")
    end
    -- law
    if type(s.law) == "table" then
        for _, c in ipairs(type(s.law.cases) == "table" and s.law.cases or {}) do
            out[#out + 1] = cut("case " .. tostring(c.id) .. ": " .. tostring(c.k) .. " by " .. tostring(c.whoN) .. (c.v and (" -> " .. tostring(c.v)) or " (open)"))
        end
        local n = type(s.law.log) == "table" and #s.law.log or 0
        if n > 0 then out[#out + 1] = "law log: " .. n .. " verdicts" end
    end
    -- runs out
    local T = ALifeTrade
    if fn(T, "runsOf") then
        local ok, runs = pcall(T.runsOf, b.id)
        for _, r in ipairs(ok and type(runs) == "table" and runs or {}) do
            out[#out + 1] = cut("run " .. tostring(r.id) .. ": " .. tostring(r.kind) .. (r.goal and ("/" .. tostring(r.goal)) or "") .. " -> " .. tostring(r.target)
                .. ", " .. tostring(r.state) .. ", " .. #(r.crew or {}) .. " people, arrives in " .. f1((tonumber(r.arrive) or h) - h) .. " h")
        end
    end
    -- people
    local br2 = BR()
    if fn(br2, "people") then
        local ok, list = pcall(br2.people, b)
        for _, p in ipairs(ok and type(list) == "table" and list or {}) do
            out[#out + 1] = cut("  " .. nameOf(p.uid) .. " (" .. tostring(p.uid) .. ")" .. (p.leader and " LEADER" or "")
                .. (p.loaded and " loaded" or (p.dormant and " dormant" or "")) .. (p.away and (" away:" .. tostring(p.away)) or "")
                .. (p.job0 and (" job:" .. tostring(p.job0)) or "") .. (p.hurt and " hurt" or ""))
        end
    end
    return out
end
-- the whole world's counters
A.views.world = function()
    local out = {}
    local br = BR()
    local m = M()
    local function kv(title, t)
        if type(t) ~= "table" then return end
        local parts = {}
        local keys = {}
        for k in pairs(t) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do local v = t[k]; if type(v) == "number" then parts[#parts + 1] = tostring(k) .. " " .. f1(v) end end
        out[#out + 1] = cut(title .. ": " .. table.concat(parts, ", "))
    end
    out[#out + 1] = "Day " .. math.floor(hours() / 24) .. ", " .. #A.groups() .. " active groups, side " .. (ALifeSide.sp() and "single player" or (ALifeSide.server() and "server" or "client"))
    if fn(br, "perf") then out[#out + 1] = cut(br.perf()) end
    if br then
        kv("splits", br.splitStats); kv("law", br.lawStats); kv("ideas spread", br.spreadStats)
    end
    if type(m) == "table" then kv("bases", m.nbStats); kv("caravans", m.cvStats) end
    local T = ALifeTrade
    if fn(T, "store") then
        local ok, st = pcall(T.store)
        if ok and type(st) == "table" and type(st.runs) == "table" then
            local by = {}
            for _, r in pairs(st.runs) do local k = tostring(type(r) == "table" and r.kind or "?"); by[k] = (by[k] or 0) + 1 end
            kv("runs out", by)
        end
    end
    if fn(br, "lawStore") then
        local ok, L = pcall(br.lawStore)
        if ok and type(L) == "table" then out[#out + 1] = "exiles known " .. count(L.exiles) .. ", stolen piles " .. count(L.piles) end
    end
    if fn(br, "worldStore") then
        local ok, W = pcall(br.worldStore)
        if ok and type(W) == "table" then
            local n = 0
            for _, v in pairs(W) do if type(v) == "table" then n = n + count(v) end end
            out[#out + 1] = "world chronicle entries " .. n
        end
    end
    if type(ALifeCmd) == "table" then kv("ALifeCmd", ALifeCmd.metrics) end
    if type(ALifeRemote) == "table" then kv("ALifeRemote", ALifeRemote.metrics) end
    out[#out + 1] = (type(ModProfilerCore) == "table") and "Mod Profiler is on: open it for every mod's cost, hitches and history." or "Every mod's cost, hitches and history: enable the Mod Profiler mod (same Workshop item)."
    for _, l in ipairs(A.profLines(ALifeSide.server() and "our handlers, server" or "our handlers")) do out[#out + 1] = l end
    return out
end
-- the profiler: every timed handler on this side (ALifeHealth)
function A.profLines(side)
    local out = {}
    local HL = ALifeHealth
    if not fn(HL, "rows") then return { "ALifeHealth not here" } end
    local rows = HL.rows()
    local total, n = 0, 0
    for _, r in ipairs(rows) do if not string.find(r.label, ":", 1, true) then total = total + r.ms5; n = n + 1 end end
    out[#out + 1] = (side or "here") .. ": " .. f1(total) .. " ms per 5 s over " .. n .. " handlers (rows with ':' are parts, not added)"
    out[#out + 1] = "  ms/5s   calls/5s  last ms  last n   max ms  handler"
    for i = 1, math.min(#rows, 60) do
        local r = rows[i]
        out[#out + 1] = string.format("  %-7s %-9s %-8s %-8s %-7s %s", f1(r.ms5), f1(r.calls5), f1(r.lastMs), tostring(r.lastCalls), tostring(math.floor(r.max)), tostring(r.label))
    end
    local spikes = {}
    for _, r in ipairs(rows) do spikes[#spikes + 1] = r end
    table.sort(spikes, function(a, b) return a.max > b.max end)
    local parts = {}
    for i = 1, math.min(8, #spikes) do parts[#parts + 1] = spikes[i].label .. " " .. math.floor(spikes[i].max) end
    out[#out + 1] = cut("worst single calls (ms): " .. table.concat(parts, ", "))
    for _, o in ipairs(HL.offs or {}) do out[#out + 1] = cut("OFF at hour " .. f1(o.at) .. ": " .. tostring(o.feature) .. " - " .. tostring(o.why)) end
    if type(ALifeTick) == "table" and type(ALifeTick.list) == "table" then out[#out + 1] = "background tick handlers: " .. #ALifeTick.list end
    return out
end
A.views.prof = function() return A.profLines(ALifeSide.server() and "server" or "this game") end-- how big our save tables are (nodes = tables + values; walk capped)
A.CAP = 200000
local function nodes(t, seen, acc)
    if acc.n > A.CAP then return end
    if seen[t] then return end
    seen[t] = true
    for _, v in pairs(t) do
        acc.n = acc.n + 1
        if type(v) == "table" then nodes(v, seen, acc) end
        if acc.n > A.CAP then return end
    end
end
A.views.data = function()
    local out = {}
    local names = {}
    pcall(function()
        local list = ModData.getTableNames()
        for i = 0, list:size() - 1 do
            local k = tostring(list:get(i))
            if string.find(k, "ALife", 1, true) then names[#names + 1] = k end
        end
    end)
    local rows = {}
    for _, k in ipairs(names) do
        local t = nil
        pcall(function() t = ModData.get(k) end)
        if type(t) == "table" then
            local acc = { n = 0 }
            nodes(t, {}, acc)
            rows[#rows + 1] = { k = k, n = acc.n }
        end
    end
    table.sort(rows, function(a, b) return a.n > b.n end)
    local total = 0
    for _, r in ipairs(rows) do total = total + r.n end
    out[#out + 1] = "global ModData (ours): " .. #rows .. " tables, " .. total .. " nodes" .. (#names == 0 and " (ModData.getTableNames not readable)" or "")
    for _, r in ipairs(rows) do out[#out + 1] = string.format("  %-8s %s", tostring(r.n) .. (r.n > A.CAP and "+" or ""), r.k) end
    return out
end

----------------------------------------------------------------------------------------------------------------
-- actions (each returns ok, text)
----------------------------------------------------------------------------------------------------------------
A.acts = {}
local function needGroup(g)
    if g == nil or g == "" then return nil, "no group picked (click a group line first)" end
    local b = A.group(g)
    if b == nil then return nil, "no group " .. tostring(g) .. " (gone? refresh)" end
    if b.status ~= "active" then return nil, tostring(b.name) .. " is not active" end
    return b
end
-- think now: today's thinking and the managers run again for one group (or all)
local function thinkOne(b, h)
    local br, m = BR(), M()
    local s = fn(br, "of") and br.of(b) or nil
    if s == nil then return false end
    s.thinkDay, s.urgent, s.mgrH, s.dirty = nil, true, nil, true
    if fn(m, "nbSimBase") then
        m.nbScanCache = nil
        local ok = pcall(m.nbSimBase, b, h, nil, true)
        if ok then return true end
    end
    if fn(br, "think") then pcall(br.think, b, h, "admin") end
    if fn(br, "manage") then pcall(br.manage, b, h, true) end
    return true
end
A.acts.think = function(player, a)
    local h = hours()
    if a.g ~= nil and a.g ~= "" then
        local b, why = needGroup(a.g)
        if b == nil then return false, why end
        thinkOne(b, h)
        return true, tostring(b.name) .. " thought again: " .. tostring(fn(BR(), "debugLine") and BR().debugLine(b) or "")
    end
    local n = 0
    for _, b in ipairs(A.groups()) do if thinkOne(b, h) then n = n + 1 end end
    return true, n .. " groups thought again (rolls are per game day: the same day gives the same dice)"
end
A.acts.split = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    if isYou(b) then return false, "your camp never splits (by design)" end
    local br = BR()
    if not (fn(br, "splitWho") and fn(br, "splitDo")) then return false, "Brain 4 splits not loaded" end
    local rival, go = br.splitWho(b)
    if rival == nil then return false, "nobody would follow a rival (too few people, or all think like the leader)" end
    local o = br.splitDo(b, rival, go, { k = "admin", w = "they'd had enough" }, hours())
    if o == nil then return false, "split failed (no free house found nearby, see console)" end
    return true, nameOf(rival.uid) .. " and " .. #go .. " left " .. tostring(b.name) .. " -> " .. tostring(o.name) .. " [" .. tostring(o.id) .. "]"
end
A.acts.war = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    if not fn(br, "call") then return false, "brain not loaded" end
    if not (fn(br, "flag") and br.flag("warParties")) then return false, "war parties are off in the settings" end
    local o = A.nearestOther(b)
    if o == nil then return false, "no other group to raid" end
    local uids = {}
    for _, p in ipairs(people(b)) do if not p.leader and #uids < 4 then uids[#uids + 1] = p.uid end end
    if #uids < 2 then return false, "fewer than 2 free people at home" end
    local ok, res = br.call("warParty", b, uids, { to = o.id, goal = "raid" })
    if not ok then return false, "war party refused: " .. tostring(res) end
    return true, tostring(b.name) .. " sent " .. #uids .. " to raid " .. tostring(o.name)
end
A.acts.trade = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    local o = A.nearestOther(b)
    if o == nil then return false, "no other group to trade with" end
    if not fn(br, "call") then return false, "brain not loaded" end
    local ok = br.call("tradeRun", b, {}, { to = o.id, give = "food", want = "meds" })
    return ok == true, ok == true and (tostring(b.name) .. " started a trade run to " .. tostring(o.name)) or "no real run started (done on paper, or nothing to give: see console)"
end
A.acts.crime = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    if not (fn(br, "lawCrime") and fn(br, "lawTry")) then return false, "Brain 6 law not loaded" end
    local c = br.lawCrime(b, hours())
    if c == nil then return false, "no crime possible (under 3 at home, or nothing to take)" end
    local v = br.lawTry(b, c, hours())
    return true, tostring(c.whoN) .. ": " .. (fn(br, "crimeWords") and br.crimeWords(c) or tostring(c.k)) .. " -> accused " .. tostring(c.accN or c.whoN) .. ", verdict " .. tostring(v)
end
A.acts.exile = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    if not fn(br, "lawExile") then return false, "Brain 6 law not loaded" end
    for _, p in ipairs(people(b)) do
        if not p.leader and p.dormant then
            local ok = br.lawExile(b, p.uid, nil, hours())
            if ok then
                if fn(br, "event") then br.event(b, nameOf(p.uid) .. " was thrown out", "law") end
                return true, nameOf(p.uid) .. " was thrown out of " .. tostring(b.name)
            end
        end
    end
    return false, "nobody could be thrown out (only someone off screen, not the leader)"
end
A.acts.succession = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local m = M()
    if b.leader == nil then return false, "they have no leader on record" end
    local r = rec(b.leader)
    if r == nil then return false, "leader record not found" end
    if shellOf(b.leader) ~= nil then return false, tostring(b.leaderName) .. " is on screen: walk away first (A-Life only marks the unseen dead)" end
    if not fn(m, "nbKill") then return false, "nbKill missing" end
    local old = b.leaderName
    local ok, dead = pcall(m.nbKill, r, "died (admin)")
    if not ok or not dead then return false, "A-Life would not mark them dead (" .. tostring(dead) .. ")" end
    m.nbScanCache = nil
    pcall(m.nbSimBase, b, hours(), nil, true)
    return true, tostring(old) .. " is dead. " .. tostring(b.name) .. " is now led by " .. tostring(b.leaderName or "nobody yet (next tick)")
        .. (b.b4Contest and (" - contested by " .. nameOf(b.b4Contest.r)) or "")
end
A.acts.spread = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    local o = A.nearestOther(b)
    if o == nil then return false, "no other group nearby" end
    if not fn(br, "ideaSpread") then return false, "Brain 6 ideas not loaded" end
    local n = br.ideaSpread(b, o, 25, 2, "admin")
    return n > 0, n > 0 and (tostring(b.name) .. "'s top " .. n .. " ideas pushed hard on " .. tostring(o.name)) or "nothing spread (ideas off, or a group is yours / not run by the brain)"
end
A.acts.rejoin = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local m = M()
    if b.kinOf == nil then return false, tostring(b.name) .. " never split from anyone" end
    local p = A.group(b.kinOf)
    if p == nil or p.status ~= "active" then return false, "the group they came from is gone" end
    if not fn(m, "nbAbsorb") then return false, "nbAbsorb missing" end
    local ok, done = pcall(m.nbAbsorb, p, b, hours())
    return ok and done == true, (ok and done) and (tostring(b.name) .. " went back to " .. tostring(p.name)) or ("absorb refused: " .. tostring(done))
end
A.acts.recruit = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local br = BR()
    if not fn(br, "call") then return false, "brain not loaded" end
    local ok = br.call("recruit", b, {}, nil)
    return ok == true, ok == true and (tostring(b.name) .. " took someone in") or "nobody to take in nearby"
end
A.acts.back = function(player, a)
    local b, why = needGroup(a.g)
    if b == nil then return false, why end
    local L = ALifeKingmaker
    if not fn(L, "back") then return false, "Kingmaker not loaded" end
    local ok, err = pcall(L.back, player, b, A.nearestOther(b))
    return ok, ok and ("you now back " .. tostring(b.name)) or tostring(err)
end
-- camp tools (around the admin)
local function nearShells(player, tiles)
    local out = {}
    local px, py = nil, nil
    pcall(function() px, py = player:getX(), player:getY() end)
    if px == nil then return out end
    pcall(function()
        ProjectALife.ActorRegistry.each(function(r)
            if type(r) ~= "table" or r.lifecycle ~= "active" then return end
            local sh = ProjectALife.Talk.shellFor(r.uid)
            if sh == nil then return end
            local d = (sh:getX() - px) ^ 2 + (sh:getY() - py) ^ 2
            if d <= tiles * tiles then out[#out + 1] = { record = r, shell = sh, d = d } end
        end)
    end)
    table.sort(out, function(x, y) return x.d < y.d end)
    return out
end
A.acts.towel = function(player, a)
    local RC = ALifeRecruit
    if not (fn(RC, "towelNearest") and fn(RC, "towel")) then return false, "towel recruit not loaded" end
    local l = RC.towelNearest(player)
    if l == nil then return false, "nobody within reach (towelHearTiles)" end
    local line, res = RC.towel(player, l, "Do you have a towel on you? It's a bit chilly.")
    return res == "answered", nameOf(l.record.uid) .. ": " .. tostring(line or res)
end
A.acts.bond = function(player, a)
    local B = ALifeBonds
    local list = nearShells(player, 10)
    if #list == 0 then return false, "nobody within 10 tiles" end
    if not (fn(B, "change") and fn(B, "keyOf")) then return false, "bonds not loaded" end
    local l = list[1]
    local ok, err = pcall(B.change, B.keyOf(player), l.record.uid, 20, 0, 0, { player = player, record = l.record })
    return ok, ok and (nameOf(l.record.uid) .. " likes you a lot more now") or tostring(err)
end
A.acts.heal = function(player, a)
    local n = 0
    for _, l in ipairs(nearShells(player, 25)) do
        local ok = pcall(function() l.shell:getBodyDamage():RestoreToFullHealth() end)
        if ok then n = n + 1 end
    end
    return n > 0, n .. " people within 25 tiles healed"
end
A.acts.unbusy = function(player, a)
    local n = 0
    for _, l in ipairs(nearShells(player, 25)) do
        local ok = pcall(ProjectALife.Talk.writeMemory, l.record.uid, function(m)
            if m.stance ~= "walkWith" then m.stance, m.stanceAnchor = nil, nil end
            m.walkCooldownUntilHours = nil
        end)
        if ok then n = n + 1 end
    end
    return n > 0, n .. " people within 25 tiles let go of their stance / walk cooldown"
end
-- profiler controls
A.acts.profReset = function()
    local HL = ALifeHealth
    if type(HL) ~= "table" or type(HL.stats) ~= "table" then return false, "no stats" end
    for _, s in pairs(HL.stats) do s.calls, s.ms, s.max, s.wCalls, s.wMs, s.windows, s.lastCalls, s.lastMs = 0, 0, 0, 0, 0, 0, 0, 0 end
    return true, "our handler counters reset (" .. (ALifeSide.server() and "server" or "here") .. ")"
end
function A.writeProfile(extra)
    local w = nil
    pcall(function() w = getFileWriter("ALifeChatPlus_profile.txt", true, true) end)
    if w == nil then return false end
    pcall(function()
        w:write("==== profile at game hour " .. f1(hours()) .. " (day " .. math.floor(hours() / 24) .. ")\r\n")
        for _, l in ipairs(A.profLines(ALifeSide.server() and "server" or "this game")) do w:write(l .. "\r\n") end
        for _, l in ipairs(A.views.world()) do w:write(l .. "\r\n") end
        for _, l in ipairs(extra or {}) do w:write(l .. "\r\n") end
        w:write("\r\n")
    end)
    pcall(function() w:close() end)
    return true
end
A.acts.profSave = function()
    local ok = A.writeProfile(A.views.data())
    return ok, ok and "appended to Zomboid/Lua/ALifeChatPlus_profile.txt" or "could not write the file"
end

----------------------------------------------------------------------------------------------------------------
-- network (server checks every ask)
----------------------------------------------------------------------------------------------------------------
A.metrics = { asks = 0, acts = 0, refused = 0 }
function A.ask(player, a)
    if type(a) ~= "table" or type(a.what) ~= "string" or A.views[a.what] == nil then return false end
    if not A.allowed(player) then A.metrics.refused = A.metrics.refused + 1; return false end
    A.metrics.asks = A.metrics.asks + 1
    local g = type(a.g) == "string" and a.g or (type(a.g) == "number" and tostring(a.g) or nil)
    local ok, lines = pcall(A.views[a.what], g)
    if not ok then lines = { "view failed: " .. tostring(lines) } end
    lines = type(lines) == "table" and lines or {}
    local pages = math.max(1, math.ceil(#lines / A.PAGE))
    local page = math.max(1, math.min(pages, math.floor(tonumber(a.page) or 1)))
    local out = {}
    for i = (page - 1) * A.PAGE + 1, math.min(#lines, page * A.PAGE) do out[#out + 1] = cut(lines[i]) end
    ALifeCmd.reply(player, "admView", { what = a.what, g = g, page = page, pages = pages, lines = out })
    return true
end
function A.act(player, a)
    if type(a) ~= "table" or type(a.act) ~= "string" or A.acts[a.act] == nil then return false end
    if not A.allowed(player) then
        A.metrics.refused = A.metrics.refused + 1
        ALifeCmd.reply(player, "admDone", { ok = false, text = "not allowed (admins only; single player needs -debug)" })
        return false
    end
    A.metrics.acts = A.metrics.acts + 1
    local args = { g = type(a.g) == "string" and a.g or (type(a.g) == "number" and tostring(a.g) or nil) }
    local ok, res, text = pcall(A.acts[a.act], player, args)
    if not ok then res, text = false, "error: " .. tostring(res) end
    print(A.TAG .. " " .. tostring(a.act) .. (args.g and (" " .. args.g) or "") .. ": " .. (res and "ok" or "no") .. " - " .. tostring(text))
    ALifeCmd.reply(player, "admDone", { ok = res == true, text = cut(text), act = a.act })
    return res == true
end
if fn(ALifeCmd, "onServer") then
    ALifeCmd.onServer("admAsk", function(player, a) pcall(A.ask, player, a) end)
    ALifeCmd.onServer("admDo", function(player, a) pcall(A.act, player, a) end)
end
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        print(A.TAG .. " ready v" .. A.VERSION .. ": admin panel + profiler " .. (A.on() and "on" or "off") .. " (" .. (ALifeSide.sp() and ("single player, -debug " .. (A.debugOn() and "yes" or "no")) or "multiplayer admins") .. ")")
    end)
end
return A
