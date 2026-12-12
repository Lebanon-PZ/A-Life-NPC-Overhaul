-- A-Life NPC Overhaul, settlement Fix 2 (Stage 4): OUR OWN "natural" mark and a stable group key.
-- Why: A-Life's memory.natural flag is lost when a group is taken into an off-screen squad and rebuilt on render
-- (new uid, groupId "squad:N", no natural flag). Founding, age and the group key all read that flag and groupId,
-- so such groups could never found a base and their age restarted. Here:
--   * settleMarks (ModData bucket via M.bucket, created inside the functions): per person key (identitySeed or uid)
--     { f = first hour seen natural, l = last hour seen natural, fac = faction, h = havenId when base crew, lg = logged }
--   * stIsNatural: A-Life's flag, else (setting settleOwnNatural) our mark seen within 14 days with the same faction
--   * stGroupKey / stGroupAge: from person keys, never from memory.groupId ("squad:N" changes on every rebuild)
--   * stRestoreMemory: the memoryFor wrap (Seeded) puts a base crew member's havenId / depot / home back
--   * stDaily: once a game day, world side: keeps marks of people inside off-screen squads fresh, tags squads, cleans up
-- HARD RULE: nothing here ever writes memory.natural. Writing the flag would wake A-Life's own natural-NPC code
-- (its Havens founding beside ours, and its load-time drop of natural NPCs standing in a player base).
-- Call rates: stNoteNatural / stNoteCrew / stIsNatural once per record per nbScan (cached 20 s) or per eligibility
-- check, O(1) table lookups; stRestoreMemory one lookup per squad member when A-Life renders or retasks them;
-- stDaily once per game day. Logs: once per person ever (lg on the mark), once per squad per game day.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeLLMTalk/ALifeLLMTalk_Main"
local M = ALifeLLMTalk
if type(M) ~= "table" then return end
local TAG = "[ALifeSettle]"
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function hoursNow() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
local function writable() return type(ALifeSide) == "table" and fn(ALifeSide, "world") and ALifeSide.world() end
local function marks() return M.bucket("settleMarks") end -- created here, never at file load
local function say(text) if type(ALifeSettle) == "table" and fn(ALifeSettle, "on") and ALifeSettle.on() then print(TAG .. " " .. text) end end

M.stCfg = { windowH = 336, keepH = 24 * 14, cap = 4000, tagDays = 3 }
M.stStats = M.stStats or { flag = 0, mark = 0, restored = 0, tagged = 0, day = -1, restoredToday = 0 }
M.stTagQueue = M.stTagQueue or {} -- squad id -> { b = base id, n = people restored, day = first day queued }

-- the setting (a file key at LOAD, or it resets on restart) and its row in the settings window
local ROWS = { { "settleOwnNatural", "Settlement: keep our own record of natural groups, so a group A-Life rebuilt from a squad can still settle" } }
if M.settings ~= nil and M.settings.settleOwnNatural == nil then M.settings.settleOwnNatural = true end
if type(M.fileKeys) == "table" then
    local have = false
    for _, k in ipairs(M.fileKeys) do if k == "settleOwnNatural" then have = true end end
    if not have then M.fileKeys[#M.fileKeys + 1] = "settleOwnNatural" end
end
if type(M.settingRows) == "table" then
    local have = {}
    for _, r in ipairs(M.settingRows) do have[r[1]] = true end
    for _, r in ipairs(ROWS) do if not have[r[1]] then M.settingRows[#M.settingRows + 1] = r end end
end
if type(M.settingCatOf) == "table" then for _, r in ipairs(ROWS) do M.settingCatOf[r[1]] = "Groups, trade and the world" end end

function M.stMarks() return marks() end
function M.stPersonKey(r)
    if type(r) ~= "table" then return nil end
    if M.nbRosterKey then return M.nbRosterKey(r) end
    local m = type(r.memory) == "table" and r.memory or {}
    return type(m.identitySeed) == "string" and m.identitySeed or tostring(r.uid)
end

-- living natural record with no base: remember them (first seen once, last seen refreshed)
function M.stNoteNatural(r, h, mk)
    if not writable() or type(r) ~= "table" or r.lifecycle == "dead" then return end
    local m = r.memory
    if type(m) ~= "table" or m.natural ~= true or m.havenId ~= nil then return end
    local key = M.stPersonKey(r)
    if key == nil then return end
    mk = mk or marks()
    local e = mk[key]
    if type(e) ~= "table" then mk[key] = { f = h, l = h, fac = r.factionId }; return end
    if e.f == nil then e.f = h end
    e.l, e.fac = h, r.factionId or e.fac
end
-- base crew: keep which base they belong to on their mark (only people who already have a mark)
function M.stNoteCrew(r, mk)
    if not writable() or type(r) ~= "table" or type(r.memory) ~= "table" or r.memory.havenId == nil then return end
    local key = M.stPersonKey(r)
    local e = key ~= nil and (mk or marks())[key] or nil
    if type(e) == "table" and e.h ~= r.memory.havenId then e.h = r.memory.havenId end
end
-- natural by A-Life's flag, else by our mark. 2nd result: "flag" or "mark"
function M.stIsNatural(r, h, mk)
    local m = type(r) == "table" and r.memory or nil
    if type(m) ~= "table" then return false end
    if m.natural == true then return true, "flag" end
    if M.settings.settleOwnNatural == false then return false end
    local key = M.stPersonKey(r)
    local e = key ~= nil and (mk or marks())[key] or nil
    if type(e) == "table" and tonumber(e.l) and (tonumber(h) or hoursNow()) - e.l <= M.stCfg.windowH and r.factionId == e.fac then
        if e.lg ~= true and writable() then -- once per person ever
            e.lg = true
            local nm = "someone"
            pcall(function() nm = tostring(PA().Names.of(r)) end)
            say("natural " .. (string.match(nm, "^(%S+)") or nm) .. " (seed " .. tostring(key) .. ") OK kept by mark: A-Life flag gone, last seen natural "
                .. tostring(math.floor((tonumber(h) or hoursNow()) - e.l + 0.5)) .. "h ago")
        end
        return true, "mark"
    end
    return false
end
-- the group key never comes from memory.groupId ("squad:N" changes on every adopt)
function M.stGroupKey(members)
    local best = nil
    for _, r in ipairs(members or {}) do
        local k = M.stPersonKey(r)
        if k ~= nil and (best == nil or tostring(k) < best) then best = tostring(k) end
    end
    if best == nil then return nil end
    return (#members == 1 and "solo:" or "g:") .. best
end
function M.stGroupAge(members, h)
    local mk = marks()
    local first = h
    for _, r in ipairs(members or {}) do
        local k = M.stPersonKey(r)
        local e = k ~= nil and mk[k] or nil
        if type(e) == "table" and tonumber(e.f) and e.f < first then first = e.f end
    end
    return h - first
end
-- ONE place that says what an A-Life squad member is for settling: nil = not in a squad; "busy" = an expedition /
-- outpost / homed squad (never founded from, never pulled home); "ok" = a plain squad (counts for founding and age,
-- but cannot be moved by writing the live record, so the bring-in and the seeding skip it)
function M.stSquad(r)
    local m = type(r) == "table" and r.memory or nil
    if type(m) ~= "table" or m.squadId == nil then return nil end
    if m.outpostId ~= nil or m.expeditionId ~= nil then return "busy" end
    local led = PA().SquadLedger
    local q = fn(led, "peek") and led.peek(m.squadId) or nil
    if type(q) == "table" and (q.homeOutpostId ~= nil or q.expedition ~= nil or q.expeditionReservedFor ~= nil or q.nbHavenId ~= nil) then return "busy" end
    return "ok"
end

-- memoryFor wrap (Seeded): a rebuilt member of a base we did not seed gets their base back from their mark.
-- NEVER writes the ledger here (A-Life patches that squad by revision during render): the squad is queued and
-- tagged in stDaily. Skips outposts and expeditions.
function M.stRestoreMemory(squad, index, mem)
    if type(mem) ~= "table" or type(squad) ~= "table" or M.settings.settleOwnNatural == false then return end
    if mem.outpostId ~= nil or mem.expeditionId ~= nil or squad.homeOutpostId ~= nil or squad.expedition ~= nil or squad.expeditionReservedFor ~= nil then return end
    local member = type(squad.members) == "table" and squad.members[index] or nil
    local seed = M.sbSeedOf and M.sbSeedOf(squad, index, member) or nil
    local e = seed ~= nil and marks()[seed] or nil
    if type(e) ~= "table" or e.h == nil or not M.sbActiveBase then return end
    local b = M.sbActiveBase(e.h)
    if b == nil then return end
    local hv = PA().Havens
    local haven = fn(hv, "of") and hv.of(b.id) or nil
    local dp = haven and type(haven.depot) == "table" and haven.depot or { x = b.x, y = b.y, z = 0 }
    mem.havenId = b.id
    mem.supplyDepot = { x = dp.x, y = dp.y, z = dp.z or 0 }
    mem.home = { x = dp.x, y = dp.y, z = dp.z or 0 }
    mem.nbSeeded = true
    M.stStats.restored = M.stStats.restored + 1
    local sid = tostring(squad.id)
    local q = M.stTagQueue[sid]
    if q == nil then
        local n = 0
        for _ in pairs(M.stTagQueue) do n = n + 1; if n >= 200 then return end end -- bounded
        q = { b = b.id, n = 0, day = math.floor(hoursNow() / 24) }
        M.stTagQueue[sid] = q
    end
    q.n = q.n + 1
end
-- a founding group that includes squad members: their squads must be tagged, or A-Life rebuilds them from its
-- ledger with no havenId. Queued here; tagged at once only when the squad is off screen
function M.stQueueSquads(members, baseId, h)
    for _, r in ipairs(members or {}) do
        local sid = type(r.memory) == "table" and r.memory.squadId or nil
        if sid ~= nil and M.stTagQueue[tostring(sid)] == nil then
            M.stTagQueue[tostring(sid)] = { b = baseId, n = 0, day = math.floor(h / 24) }
        end
        if sid ~= nil then M.stTagQueue[tostring(sid)].n = M.stTagQueue[tostring(sid)].n + 1 end
    end
end

local function seedOfMember(q, i, member)
    if M.sbSeedOf then return M.sbSeedOf(q, i, member) end
    return (type(member) == "table" and type(member.identitySeed) == "string" and member.identitySeed) or (tostring(q.id) .. ":member:" .. tostring(i))
end
-- once per game day, world side
function M.stDaily(h)
    if not writable() then return end
    local day = math.floor(h / 24)
    local mk = marks()
    local st = M.stStats
    if st.day ~= day then st.day, st.restoredToday = day, 0 end
    local led = PA().SquadLedger
    -- 1. people inside off-screen squads are never seen by nbScan: refresh their marks from the squad ledger
    if fn(led, "eachLive") then
        pcall(led.eachLive, function(q)
            if type(q) == "table" and type(q.members) == "table" then
                for i, member in ipairs(q.members) do
                    local e = mk[seedOfMember(q, i, member)]
                    if type(e) == "table" then e.l = h end
                end
            end
        end)
    end
    -- 2. tag queued squads (only when off screen; a rendered squad is left alone until it goes off)
    for sid, q in pairs(M.stTagQueue) do
        local done = false
        local sq = fn(led, "peek") and led.peek(sid) or nil
        local b = M.sbActiveBase and M.sbActiveBase(q.b) or nil
        if sq == nil or sq.state == "wiped" or b == nil or sq.nbHavenId ~= nil or day - q.day > M.stCfg.tagDays then
            done = true
        elseif sq.state == "offline" and M.sbHomeSquad then
            local hv = PA().Havens
            local haven = fn(hv, "of") and hv.of(b.id) or nil
            local dp = haven and type(haven.depot) == "table" and haven.depot or { x = b.x, y = b.y, z = 0 }
            if M.sbHomeSquad(sq, b, dp, h) then
                st.tagged, st.restoredToday = st.tagged + 1, st.restoredToday + 1
                say("squad " .. tostring(sid) .. " crew restored to " .. tostring(b.name) .. " (" .. tostring(q.n) .. " people)")
            end
            done = true
        end
        if done then M.stTagQueue[sid] = nil end
    end
    -- 3. cleanup: old marks without a base, the finally dead, bases that are gone; then the cap
    local count, rows = 0, nil
    for key, e in pairs(mk) do
        count = count + 1
        local drop = type(e) ~= "table"
        if not drop then
            if e.h ~= nil and not (M.sbActiveBase and M.sbActiveBase(e.h)) then e.h = nil end
            if e.h == nil and (tonumber(e.l) or -1e9) < h - M.stCfg.keepH then drop = true end
            if not drop and M.isFinalDead and select(2, pcall(M.isFinalDead, tostring(key))) == true then drop = true end
        end
        if drop then mk[key] = nil; count = count - 1 end
    end
    if count > M.stCfg.cap then
        rows = {}
        for key, e in pairs(mk) do rows[#rows + 1] = { k = key, l = tonumber(e.l) or -1e9 } end
        table.sort(rows, function(a, b) if a.l ~= b.l then return a.l < b.l end return tostring(a.k) < tostring(b.k) end)
        for i = 1, count - M.stCfg.cap do mk[rows[i].k] = nil end
    end
end
-- numbers for ALifeSettle.report
function M.stReport()
    local mk = marks()
    local n = 0
    for _ in pairs(mk) do n = n + 1 end
    local scan = M.nbScanCache
    return "natural people by flag " .. tostring(scan and scan.natFlag or 0) .. ", by mark only " .. tostring(scan and scan.natMark or 0)
        .. ", marks kept " .. n .. ", squads restored today " .. tostring(M.stStats.restoredToday)
end
print(TAG .. " settle keys loaded (own natural mark, stable group key)")
