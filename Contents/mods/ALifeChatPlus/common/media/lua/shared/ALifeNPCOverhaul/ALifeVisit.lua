-- A-Life NPC Overhaul: A VISIT (docs/PLAN-VISIT.md V1). Someone who agreed to come look: walking -> waiting at the
-- edge of your base -> visiting (one running mood) -> gone. They decide the moment the mood tips; nothing is shown as
-- a number. This file: settings, the row, arrival, who hosts, the mood and its causes, the decision, letters, log.
-- Questions: ALifeVisitTalk. Walk-with, remarks, gestures: ALifeVisitTour. Residents + terms: ALifeVisitPeople.
-- Scouts and walk-ins: ALifeVisitScout. UI: client/ALifeNPCOverhaul/ALifeVisitUI. Rows live in the "visits" bucket.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeCmd"
require "ALifeNPCOverhaul/ALifeRecruit"
local Events = ALifeSide.hooks("world", "ALifeVisit")

local TAG = "[ALifeVisit]"
ALifeVisit = ALifeVisit or {}
local V = ALifeVisit
local RC = ALifeRecruit

V.DEFAULTS = {
    visitOn = true, visitWaitHours = 4, visitHostTiles = 40, visitTourTiles = 25, visitQuestions = 2, visitAskSec = 45,
    visitWalkIns = true, visitWalkInChance = 5, visitRadioCalls = true, visitWaryBar = 10, visitSureBar = 55,
    visitMaxHours = 8, visitAnswerCap = 10, visitTourCap = 10, visitBadCap = 15, visitGestureBonus = 3,
    visitResidentCap = 8, visitResidentTiles = 20, visitTermsChance = 25, visitLieDays = 7, visitSpotChance = 35,
    visitHeistDays = 3, visitMax = 2, visitAgainDays = 3, visitScouts = true, visitTheftNotice = 15,
    visitTheftStewardMult = 3, visitTheftPerHead = true, visitConfrontCrack = 40,
    visitChip = true, visitHeadIcon = true, visitFlashSec = 4, visitScoutChance = 3, visitKillsBusy = 30,
}
V.ROWS = {
    { "visitOn", "Visitors: someone who comes to look is hosted (tour, questions) before they decide" },
    { "visitWaitHours", "Visitors: hours they wait at your base for somebody", { 1, 2, 4, 8 } },
    { "visitHostTiles", "Visitors: you count as home within this many tiles", { 25, 40, 80 } },
    { "visitTourTiles", "Visitors: walk further than this from them and they look around alone", { 15, 25, 40 } },
    { "visitQuestions", "Visitors: questions they ask per visit", { 0, 1, 2, 3 } },
    { "visitAskSec", "Visitors: seconds to answer", { 20, 45, 90 } },
    { "visitWalkIns", "Visitors: people can turn up uninvited" },
    { "visitWalkInChance", "Visitors: walk-in chance a day, before your camp's size and name (percent)", { 0, 2, 5, 10, 20 } },
    { "visitRadioCalls", "Visitors: your radio broadcasts draw people" },
    { "visitMaxHours", "Visitors: longest they stay undecided (hours)", { 4, 8, 16, 24 } },
    { "visitTermsChance", "Visitors: chance they ask for one condition before staying (percent)", { 0, 25, 50 } },
    { "visitScouts", "Visitors: hostile groups can send a scout posing as a drifter" },
    { "visitMax", "Visitors: visits at once", { 1, 2, 3 } },
    { "visitAgainDays", "Visitors: days before you can invite someone again after a no", { 1, 3, 7 } },
    { "visitChip", "Visitors: the chip that shows how it is going" },
    { "visitHeadIcon", "Visitors: a mark over a visitor's head" },
    { "visitFlashSec", "Visitors: seconds the chip shows what moved them", { 2, 4, 8 } },
    { "visitScoutChance", "Visitors: chance a day a hostile group sends a scout on its own (percent)", { 0, 1, 3, 8 } },
    { "visitWaryBar", "Visitors: they leave at this mood or lower", { 0, 10, 20 } },
    { "visitSureBar", "Visitors: they stay at this mood or higher", { 45, 55, 70 } },
    { "visitAnswerCap", "Visitors: most your answers can move them", { 5, 10, 20 } },
    { "visitTourCap", "Visitors: most the good things they see can move them", { 5, 10, 20 } },
    { "visitBadCap", "Visitors: most the bad things they see can move them", { 5, 15, 25 } },
    { "visitResidentCap", "Visitors: most your people can move them", { 4, 8, 16 } },
    { "visitResidentTiles", "Visitors: your people speak up from this many tiles", { 10, 20, 40 } },
    { "visitGestureBonus", "Visitors: how much food, water or care moves them", { 0, 3, 6 } },
    { "visitLieDays", "Visitors: days a lie can still be caught", { 0, 3, 7, 14 } },
    { "visitSpotChance", "Visitors: chance your people notice a scout (percent)", { 10, 35, 60 } },
    { "visitConfrontCrack", "Visitors: chance a scout cracks when asked (percent)", { 15, 40, 65 } },
    { "visitHeistDays", "Visitors: days before a scout who joined steals", { 1, 3, 7 } },
    { "visitKillsBusy", "Visitors: kills by your base in two days that make it look unsafe", { 15, 30, 60 } },
    { "visitTheftNotice", "Visitors: chance a day each of your people notices a theft (percent)", { 5, 15, 30 } },
    { "visitTheftStewardMult", "Visitors: your steward notices this many times better", { 1, 2, 3, 5 } },
    { "visitTheftPerHead", "Visitors: more people, more chance a theft is noticed" },
}
do
    local M = ALifeLLMTalk
    if type(M) == "table" and type(M.settings) == "table" then
        M.fileKeys = M.fileKeys or {}
        M.settingRows = M.settingRows or {}
        M.settingCatOf = M.settingCatOf or {}
        local have = {}
        for _, k in ipairs(M.fileKeys) do have[k] = true end
        for k, v in pairs(V.DEFAULTS) do
            if M.settings[k] == nil then M.settings[k] = v end
            if not have[k] then M.fileKeys[#M.fileKeys + 1] = k end
        end
        local rows = {}
        for _, r in ipairs(M.settingRows) do if type(r) == "table" then rows[r[1]] = true end end
        for _, r in ipairs(V.ROWS) do
            if not rows[r[1]] then M.settingRows[#M.settingRows + 1] = r end
            M.settingCatOf[r[1]] = "Your camp and base"
        end
    end
end

function V.set(k)
    local M = ALifeLLMTalk
    local v = nil
    if type(M) == "table" and type(M.settings) == "table" then v = M.settings[k] end
    if v == nil then v = V.DEFAULTS[k] end
    if v == nil then v = RC.set(k) end
    return v
end
function V.num(k) return tonumber(V.set(k)) or tonumber(V.DEFAULTS[k]) or 0 end
function V.on() return V.set("visitOn") ~= false end

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
V.fn = fn
local function J() return type(ProjectALifeJimmy) == "table" and ProjectALifeJimmy or nil end
V.J = J
function V.log(msg) if fn(ALifeHealth, "note") then ALifeHealth.note(TAG, msg) end end
function V.hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
function V.ms() local n = 0; pcall(function() n = getTimestampMs() end); return n end
-- real seconds at this world's day length -> game hours (GameTime:getMinutesPerDay, the call ALifeTalkPatch.dayFactor already
-- uses; the sandbox default, then 90, when it can't be read). At least 1 game minute. Questions run on game time, so a
-- pause or a reload doesn't use up the player's answer time.
function V.dayMinutes()
    local mpd = nil
    pcall(function() mpd = tonumber(getGameTime():getMinutesPerDay()) end)
    if mpd == nil or mpd <= 0 then pcall(function() mpd = tonumber(getSandboxOptions():getDayLengthMinutesDefault()) end) end
    if mpd == nil or mpd <= 0 then mpd = 90 end
    return mpd
end
function V.secToGameHours(sec)
    local h = (tonumber(sec) or 0) * 24 / (V.dayMinutes() * 60)
    if h < 1 / 60 then h = 1 / 60 end
    return h
end
function V.gameHoursToSec(h) return (tonumber(h) or 0) * V.dayMinutes() * 60 / 24 end
-- which question windows this session has already put on which player's screen (not saved: a reload starts empty, so every
-- question still open after a load is shown once again). Reset past 200 so it can't grow.
V.opened = V.opened or {}
V.openedN = V.openedN or 0
function V.openedKey(id, player) return tostring(id) .. "|" .. tostring(ALifeBonds ~= nil and ALifeBonds.keyOf(player) or "") end
function V.markOpen(id, player)
    if V.openedN > 200 then V.opened, V.openedN = {}, 0 end
    local k = V.openedKey(id, player)
    if not V.opened[k] then V.opened[k] = true; V.openedN = V.openedN + 1 end
end
function V.askUntilH() return V.hours() + V.secToGameHours(V.num("visitAskSec")) end
-- has this open question run out (+ the 3 s grace, in game time)? An old save's question has untilMs and no untilH: it is
-- still open, so it gets a fresh deadline instead of expiring.
function V.askExpired(ask)
    if type(ask) ~= "table" then return false end
    if ask.untilH == nil then ask.untilH = V.askUntilH(); ask.untilMs = nil; return false end
    return V.hours() > ask.untilH + V.secToGameHours(3)
end
function V.roll(n) if type(ZombRand) == "function" then return ZombRand(n) end return 0 end
function V.pick(l) return l[V.roll(#l) + 1] end
function V.chance(pct) return V.roll(100) < (tonumber(pct) or 0) end

function V.bucket(name)
    local M = ALifeLLMTalk
    if fn(M, "bucket") then local ok, b = pcall(M.bucket, name); if ok and type(b) == "table" then return b end end
    V._mem = V._mem or {}
    V._mem[name] = V._mem[name] or {}
    return V._mem[name]
end
function V.visits() return RC.visits() end
function V.rec(uid) local r = nil; pcall(function() r = ProjectALife.ActorRegistry.read(tostring(uid)) end); return r end
function V.shell(uid) local s = nil; pcall(function() s = ProjectALife.Talk.shellFor(tostring(uid)) end); return s end
function V.posOf(uid, record)
    local sh = V.shell(uid)
    if sh ~= nil then
        local x, y, z = nil, nil, nil
        pcall(function() x, y, z = sh:getX(), sh:getY(), sh:getZ() end)
        if x ~= nil then return x, y, z end
    end
    record = record or V.rec(uid)
    local p = record and record.worldPosition
    if type(p) == "table" then return p.x, p.y, p.z or 0 end
    return nil
end
function V.name(record)
    local n = nil
    pcall(function() n = ProjectALife.Names.of(record) end)
    if type(n) == "string" and n ~= "" then return n end
    return "Someone"
end
function V.first(record) return string.match(V.name(record), "^(%S+)") or "Someone" end
function V.say(uid, line, player)
    local sh = V.shell(uid)
    if sh == nil or line == nil or line == "" then return false end
    return pcall(function() ProjectALife.Speech.say(sh, line, { face = player }) end)
end

-- the base and who is home
function V.base(v) local B = J() and J().BaseAreas; if B == nil or v == nil then return nil end; local ok, b = pcall(B.base, v.baseId); return ok and b or nil end
function V.areas(base)
    local B = J() and J().BaseAreas
    local list = nil
    if B ~= nil and base ~= nil and type(B.areasOf) == "function" then pcall(function() list = B.areasOf(base.id) end) end
    if type(list) ~= "table" or #list == 0 then list = { base } end
    return list
end
-- tiles from (x, y) to the base box (0 = inside)
function V.distToBase(base, x, y)
    local best = nil
    for _, a in ipairs(V.areas(base)) do
        if tonumber(a.x1) and tonumber(a.x2) then
            local dx = math.max(a.x1 - x, 0, x - a.x2)
            local dy = math.max(a.y1 - y, 0, y - a.y2)
            local d = math.sqrt(dx * dx + dy * dy)
            if best == nil or d < best then best = d end
        end
    end
    return best or 1e9
end
-- G3: the point of the base on their side (nearest point of the box to where they start)
function V.arrivalSpot(base, x, y)
    local best, bx, by = nil, nil, nil
    for _, a in ipairs(V.areas(base)) do
        if tonumber(a.x1) and tonumber(a.x2) then
            local px = math.max(a.x1, math.min(a.x2, x or (a.x1 + a.x2) / 2))
            local py = math.max(a.y1, math.min(a.y2, y or (a.y1 + a.y2) / 2))
            local d = (px - (x or px)) ^ 2 + (py - (y or py)) ^ 2
            if best == nil or d < best then best, bx, by = d, px, py end
        end
    end
    if bx == nil then return tonumber(base and base.x), tonumber(base and base.y) end
    return math.floor(bx), math.floor(by)
end

----------------------------------------------------------------------------------------------------------------
-- gates: an outdoor door (no room on either side) in or just round your base. Found by itself, nothing to mark.
-- Looked once per visit; the square's own flags only, so a whole base is a cheap pass.
----------------------------------------------------------------------------------------------------------------
V.GATE_MARGIN, V.GATE_SCAN = 2, 20000
-- nil = not loaded; else door on the north edge, door on the west edge, in a room
function V.squareFlags(x, y)
    local sq = nil
    pcall(function() sq = getCell():getGridSquare(x, y, 0) end)
    if sq == nil then return nil end
    local dn, dw, room = false, false, false
    pcall(function()
        local p = sq:getProperties()
        if p ~= nil and IsoFlagType ~= nil then dn, dw = p:has(IsoFlagType.doorN) == true, p:has(IsoFlagType.doorW) == true end
    end)
    pcall(function() room = sq:getRoom() ~= nil end)
    return dn, dw, room
end
-- every gate: { x, y = the square outside it }. Second result false = some ground was not loaded.
function V.gatesOf(base)
    local out, complete, seen = {}, true, 0
    for _, a in ipairs(V.areas(base)) do
        if tonumber(a.x1) and tonumber(a.x2) then
            local cx, cy = (a.x1 + a.x2) / 2, (a.y1 + a.y2) / 2
            for x = a.x1 - V.GATE_MARGIN, a.x2 + V.GATE_MARGIN do
                for y = a.y1 - V.GATE_MARGIN, a.y2 + V.GATE_MARGIN do
                    seen = seen + 1
                    if seen > V.GATE_SCAN then return out, complete end
                    local dn, dw, room = V.squareFlags(x, y)
                    if dn == nil then complete = false
                    elseif not room then
                        if dn then
                            local _, _, other = V.squareFlags(x, y - 1)
                            if other == false then out[#out + 1] = { x = x, y = (y <= cy) and y - 1 or y } end
                        end
                        if dw then
                            local _, _, other = V.squareFlags(x - 1, y)
                            if other == false then out[#out + 1] = { x = (x <= cx) and x - 1 or x, y = y } end
                        end
                    end
                end
            end
        end
    end
    return out, complete
end
-- the gate on their side: nearest to the edge point they would have used, and not round the other side of the base
function V.gateFor(base, fromX, fromY)
    local list, complete = V.gatesOf(base)
    local ex, ey = V.arrivalSpot(base, fromX, fromY)
    if ex == nil then return nil, complete end
    local reach = 0
    for _, a in ipairs(V.areas(base)) do
        if tonumber(a.x1) and tonumber(a.x2) then reach = math.max(reach, (a.x2 - a.x1) / 2, (a.y2 - a.y1) / 2) end
    end
    local best, bd = nil, (reach + V.GATE_MARGIN) ^ 2
    for _, g in ipairs(list) do
        local d = (g.x - ex) ^ 2 + (g.y - ey) ^ 2
        if d <= bd then best, bd = g, d end
    end
    return best, complete
end
-- while they walk: the ground may only load once you or they get close
function V.lookForGate(v, base)
    if v.gateDone then return end
    local gate, complete = V.gateFor(base, v.homeX, v.homeY)
    if gate == nil then
        if complete then v.gateDone = true end
        return
    end
    v.gateDone, v.gate = true, true
    if gate.x == v.x and gate.y == v.y then return end
    v.x, v.y = gate.x, gate.y
    local M = ALifeLLMTalk
    if v.phase == "walking" and fn(M, "lvSend") then
        local o = { tx = gate.x, ty = gate.y, final = { x = gate.x, y = gate.y, z = 0 }, tag = "visit" }
        pcall(M.lvSend, tostring(v.uid), o)
        for _, uid in ipairs(v.others or {}) do pcall(M.lvSend, uid, o) end
    end
end

local function onlinePlayers()
    local M = ALifeLLMTalk
    local list = nil
    if fn(M, "players") then pcall(function() list = M.players() end) end
    if type(list) ~= "table" or #list == 0 then list = ALifeSide.online() end
    return list
end
V.players = onlinePlayers
local function playerXY(p) local x, y = nil, nil; pcall(function() x, y = p:getX(), p:getY() end); return x, y end
-- can this player manage that base (Jeem's own check)?
local function manages(p, base)
    if p == nil or base == nil then return false end
    local mine = false
    pcall(function()
        local B = J().BaseAreas
        local who = B.who(p)
        mine = type(B.canManage) == "function" and B.canManage(base, who.key, who.faction, who.admin) == true
    end)
    return mine
end
V.manages = manages
-- the online player this visit belongs to: the one whose key is the visit's key, else one who can manage its base;
-- single-player with no key: the one player. Nobody fits: nil (callers skip; never "the first player").
-- Rate: once per call, loops the online players (a handful).
function V.ownerOnline(v, base)
    local list = onlinePlayers()
    local key = type(v) == "table" and v.key or nil
    if key ~= nil and ALifeBonds ~= nil then
        for _, p in ipairs(list) do if ALifeBonds.keyOf(p) == key then return p end end
    end
    base = base or (type(v) == "table" and V.base(v)) or nil
    if base ~= nil then
        for _, p in ipairs(list) do if manages(p, base) then return p end end
    end
    if key == nil and ALifeSide.sp() then return list[1] end
    return nil
end
-- may this player answer for the visit (its owner, or someone who can manage its base; always in single-player)?
function V.canAnswer(player, v)
    if player == nil then return false end
    if ALifeSide.sp() then return true end
    local o = V.ownerOnline(v)
    return o == player or manages(player, V.base(v))
end
-- an hourly/daily job that has no visit: the next online player who owns a base, after the one it took last time
-- (a saved index, so it rotates). Returns player, base; nil when nobody fits (the job runs again next time).
function V.pickOwner(slot)
    local list = onlinePlayers()
    local n = #list
    if n == 0 then return nil end
    local st = V.bucket("visitRot")
    local start = tonumber(st[slot]) or 0
    for i = 1, n do
        local idx = (start + i - 1) % n + 1
        local base = nil
        pcall(function() base = RC.baseFor(list[idx], nil, nil) end)
        if base ~= nil then st[slot] = idx; return list[idx], base end
    end
    return nil
end
-- G4: the player hosting: the inviter if close to the base, else (MP) any player of that camp close to it
function V.hostPlayer(v, base)
    if base == nil then return nil end
    local far = V.num("visitHostTiles")
    local any = nil
    for _, p in ipairs(onlinePlayers()) do
        local x, y = playerXY(p)
        if x ~= nil and V.distToBase(base, x, y) <= far then
            local key = ALifeBonds and ALifeBonds.keyOf(p) or nil
            if v.key == nil or key == v.key then return p end
            if manages(p, base) then any = any or p end
        end
    end
    return any
end
function V.owner(v) return V.ownerOnline(v) end
-- residents who live at that base and are at it
function V.residentsAt(base)
    local out = {}
    local R = J() and J().Residents
    if R == nil or type(R.residents) ~= "function" or base == nil then return out end
    local list = nil
    pcall(function() list = R.residents(base.id) end)
    for _, r in ipairs(type(list) == "table" and list or {}) do
        if r.lifecycle ~= "dead" then
            local x, y = V.posOf(r.uid, r)
            if x == nil or V.distToBase(base, x, y) <= V.num("visitHostTiles") then out[#out + 1] = r end
        end
    end
    return out
end
-- the lieutenant first, else the first resident home
function V.hostResident(base)
    local list = V.residentsAt(base)
    for _, uid in ipairs(V.lieutenants()) do
        for _, r in ipairs(list) do if tostring(r.uid) == tostring(uid) then return r end end
    end
    return list[1]
end
-- your lieutenants, first one first (ALifeTalk_Settlement)
function V.lieutenants()
    local l = nil
    if fn(ALifeSettlement, "lieutenants") then pcall(function() l = ALifeSettlement.lieutenants() end) end
    return type(l) == "table" and l or {}
end

----------------------------------------------------------------------------------------------------------------
-- the mood (a number inside, words outside) and its causes
----------------------------------------------------------------------------------------------------------------
V.WORDS = { "wary", "uneasy", "curious", "warming up" }
function V.moodWord(v)
    local lo, hi = V.num("visitWaryBar"), V.num("visitSureBar")
    local f = ((tonumber(v.mood) or lo) - lo) / math.max(1, hi - lo)
    local i = math.floor(f * 4) + 1
    if i < 1 then i = 1 elseif i > 4 then i = 4 end
    return V.WORDS[i]
end
-- group = "answers" / "tour" / "bad" / "residents" / "other", each capped
V.CAPS = { answers = "visitAnswerCap", tour = "visitTourCap", bad = "visitBadCap", residents = "visitResidentCap" }
function V.move(v, group, amount, cause, flash)
    v.sum = v.sum or {}
    local cap = V.CAPS[group] and V.num(V.CAPS[group]) or 100
    local had = tonumber(v.sum[group]) or 0
    local now = math.max(-cap, math.min(cap, had + amount))
    v.sum[group] = now
    local d = now - had
    v.mood = (tonumber(v.mood) or 0) + d
    if cause ~= nil and cause ~= "" then
        v.causes = v.causes or {}
        v.causes[#v.causes + 1] = { w = cause, d = amount }
        if #v.causes > 12 then table.remove(v.causes, 1) end
    end
    V.pushChip(v, flash ~= false and cause or nil)
    return d
end
-- the two biggest reasons, for the letter
function V.topCauses(v)
    local best = {}
    for _, c in ipairs(v.causes or {}) do best[#best + 1] = c end
    table.sort(best, function(a, b) return math.abs(a.d) > math.abs(b.d) end)
    return best[1], best[2]
end
function V.why(v)
    local a, b = V.topCauses(v)
    local out = {}
    for _, c in ipairs({ a or false, b or false }) do
        if c then
            local line = c.d >= 0 and ("Liked " .. c.w .. ".") or ("Didn't like " .. c.w .. ".")
            out[#out + 1] = line
        end
    end
    return table.concat(out, " ")
end

-- the chip: only sent when something changes. What was sent is kept for this session only (not on the saved row),
-- with who got it: after a reload, or when you rejoin, it goes out again.
V.sent = V.sent or {}
function V.pushChip(v, flash)
    if V.set("visitChip") == false then return end
    local record = V.rec(v.uid)
    if record == nil then return end
    local word = v.phase == "visiting" and V.moodWord(v) or "waiting"
    local doing = v.phase == "visiting" and (v.doing or "looking around") or "at the edge"
    local key = word .. "|" .. doing .. "|" .. tostring(flash)
    local player = V.owner(v)
    if player == nil then return end
    local had = V.sent[tostring(v.uid)]
    if had ~= nil and had.key == key and had.player == player and flash == nil then return end
    V.sent[tostring(v.uid)] = { key = key, player = player }
    ALifeCmd.reply(player, "visitChip", { uid = tostring(v.uid), name = V.first(record), word = word, doing = doing, flash = flash,
        sec = V.num("visitFlashSec"), head = V.set("visitHeadIcon") ~= false })
end
function V.clearChip(v)
    V.sent[tostring(v.uid)] = nil
    local player = V.owner(v)
    if player ~= nil then ALifeCmd.reply(player, "visitChip", { uid = tostring(v.uid), gone = true }) end
end

----------------------------------------------------------------------------------------------------------------
-- letters, log, memory
----------------------------------------------------------------------------------------------------------------
function V.tell(player, text, bad)
    if player == nil then return end
    pcall(ALifeSide.outLetter, player, text, 200, 200, 170, bad)
end
function V.chron(k, record, what)
    if fn(ALifeChronicle, "add") then
        pcall(ALifeChronicle.add, { k = k, who = V.first(record), uid = tostring(record.uid), what = what })
    end
end
function V.remember(record, line) if fn(ALifeMemory, "add") then pcall(ALifeMemory.add, record, line) end end

function V.popup(v, record, player)
    local title = V.first(record) .. (v.gate and " is at your gate" or " is at the edge of your base")
    pcall(ALifeSide.outCard, player, { id = "visit:" .. tostring(v.uid), title = title,
        text = "They came to look around before they decide.", default = 1, choices = { { label = "Go and see them" } } })
end

-- the crew who came along go home on every ending but two: "joined" (V.join already let them go their own way) and
-- "held" (a scout you hold: their people stay put for the stand-off). Not the dead, not anyone who has since become a
-- resident. One lvSend each, the same call V.leave used to make; the main visitor's own walk home stays where it was.
V.CREW_STAYS = { joined = true, held = true }
function V.crewHome(v, outcome)
    if V.CREW_STAYS[outcome] or type(v.others) ~= "table" or v.homeX == nil then return end
    local M = ALifeLLMTalk
    if not fn(M, "lvSend") then return end
    for _, uid in ipairs(v.others) do
        local r = V.rec(uid)
        if r ~= nil and r.lifecycle ~= "dead" and not (type(r.memory) == "table" and r.memory.jimmyResident) then
            pcall(M.lvSend, uid, { tx = v.homeX, ty = v.homeY, tag = "visitHome" })
        end
    end
end
-- the end: remove the row, tidy up. outcome = joined / left / no_room / lost / dead / gave_up / nobody
function V.finish(v, outcome)
    V.visits()[tostring(v.uid)] = nil
    V.clearChip(v)
    if fn(V, "onEnd") then pcall(V.onEnd, v, outcome) end
    V.crewHome(v, outcome)
    if outcome == "left" or outcome == "nobody" then
        V.bucket("visitNo")[tostring(v.uid)] = { h = V.hours(), why = v.lastWhy }
    end
    return outcome
end
-- G23: too soon after a no
function V.tooSoon(uid)
    local row = V.bucket("visitNo")[tostring(uid)]
    if type(row) ~= "table" then return nil end
    if V.hours() - (tonumber(row.h) or 0) >= V.num("visitAgainDays") * 24 then return nil end
    return row.why or "Not yet."
end
function V.full()
    local n = 0
    for _ in pairs(V.visits()) do n = n + 1 end
    return n >= V.num("visitMax")
end

----------------------------------------------------------------------------------------------------------------
-- the score they start from: how they feel about you and their own state (ALifeRecruit.weigh)
----------------------------------------------------------------------------------------------------------------
function V.startMood(v, record, shell, player)
    local score, why, no = 0, "trust", nil
    pcall(function() score, why, no = RC.weigh(record, shell, player, "", "join") end)
    v.why = why or "trust"
    v.hard = (no == "no_hostile" or no == "no_harm") or nil
    v.base0 = score
    v.mood = score
    v.sum, v.causes, v.seenSet = {}, {}, {}
    return v.hard
end

----------------------------------------------------------------------------------------------------------------
-- deciding
----------------------------------------------------------------------------------------------------------------
V.JOIN_LINES = { "Alright. I'd stay.", "Okay. I'm in, if you'll have me.", "This'll do. I'll stay." }
V.LEAVE_LINES = { "I should get back before dark.", "Think I'll move on. Thanks for showing me round.", "I've got people waiting. Another time." }
function V.crewJoinOthers(v)
    local M = ALifeLLMTalk
    for _, uid in ipairs(v.others or {}) do if fn(M, "lvCancel") then pcall(M.lvCancel, uid) end end
end
function V.join(v, record, player, base, quiet)
    local joined, why = RC.join(player, record, base)
    if not joined then
        V.tell(player, V.name(record) .. " came by " .. tostring(base.name) .. ", but there was no room.", true)
        return V.finish(v, "no_room")
    end
    V.crewJoinOthers(v)
    RC.colour(player, record, v.why or "trust")
    if not quiet then V.say(v.uid, V.pick(V.JOIN_LINES), player) end
    local first = V.first(record)
    local by = v.hostName and (" " .. v.hostName .. " showed them round.") or ""
    V.tell(player, V.name(record) .. " looked around " .. tostring(base.name) .. " and is staying. " .. V.why(v) .. by)
    V.chron("join", record, first .. " came to look at " .. tostring(base.name) .. " and stayed.")
    if fn(V, "onJoin") then pcall(V.onJoin, v, record, player, base) end
    return V.finish(v, "joined")
end
function V.leave(v, record, player, base, line)
    if line == nil then line = V.pick(V.LEAVE_LINES) end
    V.say(v.uid, line, player)
    local why = V.why(v)
    v.lastWhy = why ~= "" and why or nil
    local by = v.hostName and (" " .. v.hostName .. " showed them round.") or ""
    V.tell(player, V.name(record) .. " came by " .. tostring(base.name) .. " and decided not to stay. " .. why .. by)
    V.remember(record, "looked at the stranger's base, " .. tostring(base.name) .. ", and left")
    V.chron("turnaway", record, V.first(record) .. " came to look at " .. tostring(base.name) .. " and left.")
    local M = ALifeLLMTalk
    local x, y = v.homeX, v.homeY
    if fn(M, "lvSend") and x ~= nil then
        pcall(M.lvSend, v.uid, { tx = x, ty = y, tag = "visitHome" })
    end
    return V.finish(v, "left")
end
-- the mood tipped? "join" / "leave" / nil. Never before visitLookHours of LOOKING: counted from when the tour
-- started (tourH), not from when they got to the edge and stood waiting for you or for daylight.
function V.tipped(v, h)
    local from = tonumber(v.tourH) or tonumber(v.arrivedH) or h
    if h - from < V.num("visitLookHours") then return nil end
    local m = tonumber(v.mood) or 0
    if m >= V.num("visitSureBar") then return "join" end
    if m <= V.num("visitWaryBar") then return "leave" end
    if h - from >= V.num("visitMaxHours") then
        return m >= V.num("recruitJoinBar") and "join" or "leave" -- they can't hang about for ever
    end
    return nil
end
function V.decide(v, how, record, player, base)
    if fn(V, "intercept") then
        local took = V.intercept(v, how, record, player, base) -- scout / terms (later modules)
        if took ~= nil then return took end
    end
    if how == "join" then return V.join(v, record, player, base) end
    return V.leave(v, record, player, base)
end

----------------------------------------------------------------------------------------------------------------
-- the steps
----------------------------------------------------------------------------------------------------------------
local function night()
    local t = 12
    pcall(function() t = getGameTime():getTimeOfDay() end)
    return t >= 21 or t < 6
end
V.night = night

function V.beginVisit(v, record, player, base, h)
    v.phase, v.hostName = "visiting", nil
    v.exile = V.isExile(v.uid) or nil
    v.tourH = h
    local shell = V.shell(v.uid)
    if V.startMood(v, record, shell, player) then return V.leave(v, record, player, base, "No. Not after what I know about you.") end
    v.nextMin = h
    if fn(V, "onVisit") then pcall(V.onVisit, v, record, player, base) end
    V.log(tostring(v.uid) .. ": tour starts, mood " .. tostring(v.mood) .. " (" .. tostring(v.why) .. ")")
    V.pushChip(v, nil)
    return "visiting"
end

-- thrown out of their last place and not taken in yet (Brain 6 exiles)
function V.isExile(uid)
    local row = nil
    if type(ALifeBrain) == "table" and fn(ALifeBrain, "lawStore") then pcall(function() row = ALifeBrain.lawStore().exiles[tostring(uid)] end) end
    return type(row) == "table" and row.takenBy == nil
end

-- nobody of yours home but a resident is: they show them round (no tour, no questions, the truth)
function V.awayDecide(v, record, base, host)
    local player = V.owner(v)
    if player == nil then return "waiting" end
    V.startMood(v, record, V.shell(v.uid), player)
    v.hostName = V.first(host)
    if fn(V, "onAway") then pcall(V.onAway, v, record, player, base) end
    local total = (tonumber(v.mood) or 0) + RC.seen(base)
    if not v.hard and total >= V.num("recruitJoinBar") then return V.join(v, record, player, base, true) end
    return V.leave(v, record, player, base, "")
end

function V.step(v, h)
    local key = tostring(v.uid)
    local record = V.rec(key)
    if record == nil or record.lifecycle == "dead" then return V.finish(v, "dead") end
    if h - (tonumber(v.startH) or h) > V.num("visitGiveUpDays") * 24 then return V.finish(v, "gave_up") end
    local M = ALifeLLMTalk
    local base = V.base(v)
    if base == nil then return V.finish(v, "no_base") end
    v.phase = v.phase or "walking"
    if (v.q ~= nil or v.spotAsk ~= nil or v.termsAsk ~= nil) and fn(V, "reopen") then pcall(V.reopen, v, record, base) end
    if v.phase == "walking" then
        V.lookForGate(v, base)
        local x, y = V.posOf(key, record)
        local near = x ~= nil and (x - v.x) ^ 2 + (y - v.y) ^ 2 <= V.num("visitArriveTiles") ^ 2
        if not near then
            local walking = false
            pcall(function() walking = M.lvIsAway(key) == true end)
            if not walking then return V.finish(v, "lost") end
            return "walking"
        end
        pcall(M.lvCancel, key)
        v.arrivedH, v.phase = h, "waiting"
        local owner = V.owner(v)
        if owner ~= nil then V.popup(v, record, owner) end
        V.pushChip(v, nil)
    end
    if v.phase ~= "walking" then V.pushChip(v, nil) end -- sends only if it is new to them
    if v.phase == "waiting" then
        -- up to the spot itself (arriving counts from visitArriveTiles away)
        local wx, wy = V.posOf(key, record)
        if fn(V, "walkTo") and wx ~= nil and (wx - v.x) ^ 2 + (wy - v.y) ^ 2 > 4 then V.walkTo(key, v.x, v.y, V.owner(v)) end
        -- G22: they wait for light at night unless they badly need it
        if night() and v.nightOk == nil then
            local needs = {}
            pcall(function() needs = J().Needs.needs(record.memory) or {} end)
            if (tonumber(needs.hunger) or 0) < 60 and (tonumber(needs.thirst) or 0) < 60 then return "waiting" end
            v.nightOk = true
        end
        local player = V.hostPlayer(v, base)
        if player ~= nil then return V.beginVisit(v, record, player, base, h) end
        local waited = h - (tonumber(v.arrivedH) or h)
        if waited >= V.num("visitLookHours") then
            local host = V.hostResident(base)
            if host ~= nil then return V.awayDecide(v, record, base, host) end
        end
        if waited >= V.num("visitWaitHours") then
            local owner = V.owner(v)
            V.tell(owner, V.name(record) .. " waited at " .. tostring(base.name) .. ". Nobody came.", true)
            V.chron("turnaway", record, V.first(record) .. " waited at " .. tostring(base.name) .. ". Nobody came.")
            v.lastWhy = "nobody came"
            if fn(M, "lvSend") and v.homeX ~= nil then pcall(M.lvSend, key, { tx = v.homeX, ty = v.homeY, tag = "visitHome" }) end
            return V.finish(v, "nobody")
        end
        return "waiting"
    end
    -- visiting
    local player = V.hostPlayer(v, base) or V.owner(v)
    if player == nil then return "visiting" end
    -- G22: a fight or the dead among them: the visit stands still
    if fn(V, "trouble") and V.trouble(v, record, base) then return "trouble" end
    if fn(V, "tick") then V.tick(v, record, player, base, h) end
    if V.visits()[key] == nil then return "gone" end
    local how = V.tipped(v, h)
    if how ~= nil then V.log(key .. ": decides " .. how .. ", mood " .. tostring(v.mood) .. ". " .. V.why(v)) end
    if how ~= nil then return V.decide(v, how, record, player, base) end
    return "visiting"
end

-- later modules add their parts here: V.tickers (every game minute while visiting)
V.tickers = V.tickers or {}
function V.tick(v, record, player, base, h)
    for _, f in ipairs(V.tickers) do
        local ok, err = pcall(f, v, record, player, base, h)
        if not ok and not V._tickErr then V._tickErr = true; print(TAG .. " step failed (shown once): " .. tostring(err)) end
        if V.visits()[tostring(v.uid)] == nil then return end
    end
end

-- ALifeRecruit asks: this row is ours now
RC.visitHook = function(v, h) if V.on() then return V.step(v, h) end return nil end
print(TAG .. " loaded")
return V
