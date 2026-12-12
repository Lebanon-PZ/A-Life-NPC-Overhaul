-- A-Life NPC Overhaul: the visit's PEOPLE (docs/PLAN-VISIT.md V5, V6). Residents with real history speak up, warm or
-- cold. Sometimes one condition before yes (a named person comes too / no guard shifts / own bed): enforced, and
-- breaking it is a grudge, never a walk-out. Claims you made are checked later against the real thing (G13).
require "ALifeNPCOverhaul/ALifeVisit"
require "ALifeNPCOverhaul/ALifeVisitTalk"
local Events = ALifeSide.hooks("world", "ALifeVisitPeople")
local V = ALifeVisit
local RC = ALifeRecruit
local fn = V.fn
local TAG = "[ALifeVisitPeople]"

----------------------------------------------------------------------------------------------------------------
-- V5: who here knows them
----------------------------------------------------------------------------------------------------------------
local function groupOf(r) local m = type(r) == "table" and type(r.memory) == "table" and r.memory or {}; return m.oldGroupId or m.groupId end
V.groupOf = groupOf
local function pairScore(a, b)
    local M = ALifeLLMTalk
    if not fn(M, "pairRow") then return 0 end
    local ok, v = pcall(function() local row = M.pairRow(tostring(a), tostring(b), false); return row and tonumber(row.s) end)
    return ok and v or 0
end
-- the A-Life settlement they come from (memory.havenId, what the group brain knows them by). Joining clears it, so
-- it is kept the moment they join (V.keepHaven, on Jeem's recruit).
function V.havenOf(r)
    if type(r) ~= "table" then return nil end
    local m = type(r.memory) == "table" and r.memory or {}
    return m.havenId or V.bucket("visitHaven")[tostring(r.uid)]
end
function V.keepHaven(uid)
    local r = V.rec(uid)
    local m = r and type(r.memory) == "table" and r.memory or nil
    if m ~= nil and m.havenId ~= nil then V.bucket("visitHaven")[tostring(uid)] = m.havenId end
end
-- did those two settlements fight? (the brain keeps it as a grudge: "raided them" / "tried to raid them")
function V.fought(a, b)
    local M, BR = ALifeLLMTalk, ALifeBrain
    if a == nil or b == nil or a == b or not (fn(M, "nbOf") and type(BR) == "table" and fn(BR, "of")) then return false end
    local function hit(x, y)
        local ok, yes = pcall(function()
            local group = M.nbOf(x)
            local g = group and BR.of(group).grudges[tostring(y)] or nil
            return type(g) == "table" and string.find(tostring(g.why), "raid", 1, true) ~= nil
                and (not fn(BR, "grudgeV") or BR.grudgeV(group, tostring(y)) >= 5)
        end)
        return ok and yes == true
    end
    return hit(a, b) or hit(b, a)
end
local function memoryNames(resident, name)
    if not (fn(ALifeMemory, "about")) or name == "Someone" then return nil end
    local ok, s = pcall(ALifeMemory.about, resident)
    if not ok or type(s) ~= "string" then return nil end
    for line in string.gmatch(s, "[^|]+") do
        if string.find(line, name, 1, true) then
            if string.find(line, "kill", 1, true) or string.find(line, "robbed", 1, true) or string.find(line, "attack", 1, true) then return "cold" end
            return "warm"
        end
    end
    return nil
end
-- "warm" / "cold" / nil, from real history only; second result "fight" when it is their groups that fought
function V.opinionOf(resident, visitor)
    local s = pairScore(resident.uid, visitor.uid)
    if s <= -30 then return "cold" end
    local m = memoryNames(resident, V.name(visitor))
    if m == "cold" then return "cold" end
    if s >= 30 or m == "warm" then return "warm" end
    local mine, theirs = V.havenOf(resident), V.havenOf(visitor)
    if V.fought(mine, theirs) then return "cold", "fight" end
    if mine ~= nil and mine == theirs then return "warm" end
    local g = groupOf(visitor)
    if g ~= nil and groupOf(resident) == g then return "warm" end
    return nil
end
V.WARM_LINES = { "I know %s. Good one to have around.", "%s? We've been through things. I'd vouch.", "That's %s. They're alright." }
V.FIGHT_LINES = { "We've traded shots with %s's lot.", "%s's people came at us once.", "Last I saw %s's crew, we were shooting at each other." }
V.COLD_LINES = { "I know %s. I wouldn't.", "%s? I've not forgotten.", "You're not letting %s in. Not after before." }
function V.residentsSpeak(v, record, base, player, silent)
    v.spoke = v.spoke or {}
    local vx, vy = V.posOf(v.uid)
    local near = V.num("visitResidentTiles")
    local people = { record }
    for _, u in ipairs(v.others or {}) do local r = V.rec(u); if r then people[#people + 1] = r end end
    for _, res in ipairs(V.residentsAt(base)) do
        local uid = tostring(res.uid)
        if uid ~= tostring(v.uid) then
            local x, y = V.posOf(uid, res)
            if silent or (x ~= nil and vx ~= nil and (x - vx) ^ 2 + (y - vy) ^ 2 <= near * near) then
                for _, them in ipairs(people) do
                    local k, how = V.opinionOf(res, them)
                    if k ~= nil and not v.spoke[k] then
                        v.spoke[k] = true
                        local pool = (how == "fight" and V.FIGHT_LINES) or (k == "warm" and V.WARM_LINES) or V.COLD_LINES
                        local line = string.format(V.pick(pool), V.first(them))
                        if not silent then V.say(uid, line, player) end
                        if k == "cold" then v.coldBy = v.coldBy or {}; v.coldBy[uid] = tostring(them.uid) end
                        V.move(v, "residents", k == "warm" and V.num("visitResidentCap") or -V.num("visitResidentCap"), V.first(res))
                    end
                end
            end
        end
    end
end
V.tickers[#V.tickers + 1] = function(v, record, player, base) V.residentsSpeak(v, record, base, player, false) end
local oldAway = V.onAway
V.onAway = function(v, record, player, base)
    if oldAway then oldAway(v, record, player, base) end
    V.residentsSpeak(v, record, base, player, true)
end

----------------------------------------------------------------------------------------------------------------
-- V6: terms
----------------------------------------------------------------------------------------------------------------
V.TERM_ASK = {
    comes = "I'll stay if %s comes too.",
    noguard = "I'll stay, but no guard shifts. I'm done standing in the dark.",
    bed = "I'll stay if I get a bed of my own.",
}
-- a real person tied to them, alive, not already with them or yours
function V.kinOf(v, record)
    local mine = { [tostring(record.uid)] = true }
    for _, u in ipairs(v.others or {}) do mine[tostring(u)] = true end
    local best, bs = nil, 0
    local about = ""
    if fn(ALifeMemory, "about") then pcall(function() about = tostring(ALifeMemory.about(record)) end) end
    local haven, group = V.havenOf(record), groupOf(record)
    pcall(function()
        ProjectALife.ActorRegistry.each(function(r)
            if type(r) ~= "table" or r.lifecycle == "dead" or mine[tostring(r.uid)] then return end
            if type(r.memory) == "table" and r.memory.jimmyResident ~= nil then return end
            local s = pairScore(record.uid, r.uid)
            if s < 30 then -- not a close friend: from their old place, or someone they remember
                if s <= -30 then return end
                local n = V.name(r)
                if (haven ~= nil and V.havenOf(r) == haven) or (group ~= nil and groupOf(r) == group) then s = 25
                elseif n ~= "Someone" and string.find(about, n, 1, true) then s = 20
                else return end
            end
            if s > bs then best, bs = r, s end
        end)
    end)
    return best
end
function V.pickTerm(v, record, base)
    if v.termDone or v.scout ~= nil or not V.chance(V.num("visitTermsChance")) then return nil end
    local list = { "noguard" }
    if type(ALifeBeds) == "table" and fn(ALifeBeds, "bedsIn") then list[#list + 1] = "bed" end
    local kin = V.kinOf(v, record)
    if kin ~= nil then list[#list + 1] = "comes" end
    local k = V.pick(list)
    return { kind = k, who = (k == "comes") and tostring(kin.uid) or nil, whoName = (k == "comes") and V.first(kin) or nil }
end
V.TERMS_OPTIONS = { { id = "yes", label = "Alright. Deal.", tone = "important" }, { id = "no", label = "No. No conditions.", tone = "risky" } }
function V.askTerms(v, record, player, term)
    v.qn = (v.qn or 0) + 1
    local id = "VISIT#" .. tostring(v.uid) .. "#" .. tostring(v.qn)
    local text = V.TERM_ASK[term.kind]
    if term.kind == "comes" then text = string.format(text, term.whoName) end
    v.termsAsk = { id = id, term = term, untilH = V.askUntilH(), text = text }
    V.markOpen(id, player)
    v.termDone = true
    V.say(v.uid, text, player)
    ALifeCmd.reply(player, "visitAskOpen", { id = id, uid = tostring(v.uid), name = V.name(record), topic = "Terms", kind = "callout", text = text,
        options = V.TERMS_OPTIONS,
        seconds = V.num("visitAskSec"), autoOpen = true })
end
function V.needBadly(record)
    local needs = {}
    pcall(function() needs = V.J().Needs.needs(record.memory) or {} end)
    local hp = tonumber(record.memory and record.memory.health) or 100
    if hp <= 1.5 then hp = hp * 100 end
    return (tonumber(needs.hunger) or 0) >= 60 or (tonumber(needs.thirst) or 0) >= 60 or hp < 50
end
function V.termsAnswer(v, player, option)
    local t = v.termsAsk
    if t == nil then return false end
    v.termsAsk = nil
    local record = V.rec(v.uid)
    local base = V.base(v)
    if record == nil or base == nil then return false end
    if option == "yes" then
        v.term = t.term
        V.join(v, record, player, base)
        return true
    end
    if V.needBadly(record) then
        V.say(v.uid, "...Fine. Forget I said it.", player)
        V.join(v, record, player, base)
        return true
    end
    v.why = v.why or "trust"
    V.move(v, "other", -3, "being refused")
    V.leave(v, record, player, base, "Then no. Not like that.")
    return true
end

local oldIntercept = V.intercept
V.intercept = function(v, how, record, player, base)
    if oldIntercept then local r = oldIntercept(v, how, record, player, base); if r ~= nil then return r end end
    if v.termsAsk ~= nil then
        if V.askExpired(v.termsAsk) then V.termsAnswer(v, player, "no") end
        return "terms"
    end
    if how == "join" then
        local term = V.pickTerm(v, record, base)
        if term ~= nil then V.askTerms(v, record, player, term); return "terms" end
    end
    return nil
end

function V.termsStore() return V.bucket("visitTerms") end
function V.termOf(uid, kind)
    local r = V.termsStore()[tostring(uid)]
    return (type(r) == "table" and r.kind == kind) and r or nil
end
-- broken: a grudge and a line, once a day. They stay.
function V.broke(uid, what)
    local r = V.termsStore()[tostring(uid)]
    if type(r) ~= "table" then return end
    local day = math.floor(V.hours() / 24)
    if r.brokenDay == day then return end
    r.brokenDay = day
    local M = ALifeLLMTalk
    if fn(M, "grudgeAdd") then pcall(M.grudgeAdd, tostring(uid), 1, "you broke the deal: " .. what, nil, "deal") end
    local store = fn(M, "store") and M.store() or nil
    if type(store) == "table" then
        store.unrest = store.unrest or {}
        local u = store.unrest[tostring(uid)] or { v = 0 }
        u.v = math.min(100, u.v + 10)
        store.unrest[tostring(uid)] = u
    end
    V.say(uid, "We had a deal.", V.ownerOnline(r)) -- r: the terms row (key, baseId)
end

local oldJoin = V.onJoin
V.onJoin = function(v, record, player, base)
    if oldJoin then oldJoin(v, record, player, base) end
    local uid = tostring(record.uid)
    -- someone who spoke against them still feels it
    local M = ALifeLLMTalk
    if fn(M, "pairBump") then
        for res, them in pairs(v.coldBy or {}) do pcall(M.pairBump, res, them, -40, "knew them from before") end
    end
    if v.exile and type(ALifeBrain) == "table" and fn(ALifeBrain, "exileTakenIn") and fn(ALifeBrain, "youRec") then
        pcall(function() ALifeBrain.exileTakenIn(ALifeBrain.youRec(), uid, V.hours()) end)
    end
    -- a claim you made is checked later
    if v.claims ~= nil and #v.claims > 0 then
        V.bucket("visitLies")[uid] = { claims = v.claims, baseId = base.id, key = v.key, untilH = V.hours() + V.num("visitLieDays") * 24, lastDay = nil }
        V.checkLies(uid, player, true)
    end
    if v.term == nil then return end
    local row = { kind = v.term.kind, who = v.term.who, baseId = base.id, key = v.key }
    V.termsStore()[uid] = row
    if v.term.kind == "bed" and type(ALifeBeds) == "table" then
        pcall(function()
            for _, a in ipairs(V.areas(base)) do
                for _, p in ipairs(ALifeBeds.bedsIn(a)) do
                    if ALifeBeds.ownerAt(p.x, p.y, p.z) == nil then
                        V.binding = true
                        ALifeBeds.assign(uid, p.x, p.y, p.z)
                        V.binding = false
                        row.bed = { x = p.x, y = p.y, z = p.z }
                        return
                    end
                end
            end
        end)
        V.binding = false
        if row.bed == nil then V.broke(uid, "no bed for me") end
    elseif v.term.kind == "comes" and v.term.who ~= nil then
        local other = V.rec(v.term.who)
        if other ~= nil and other.lifecycle ~= "dead" then
            local sh = V.shell(v.term.who)
            if sh ~= nil and RC.sendVisit(other, sh, player, base) then
                local nv = V.visits()[tostring(v.term.who)]
                if nv then nv.autoJoin = true end
            end
        end
    end
end
-- the person they asked for joins on arrival if they still want to
local oldVisit = V.onVisit
V.onVisit = function(v, record, player, base)
    if oldVisit then oldVisit(v, record, player, base) end
    if v.autoJoin and not v.hard then v.mood = math.max(v.mood, V.num("visitSureBar")); v.tourH = V.hours() - V.num("visitLookHours") end
end

----------------------------------------------------------------------------------------------------------------
-- terms enforced where shifts and beds change
----------------------------------------------------------------------------------------------------------------
function V.wrapRecruit()
    local R = V.J() and V.J().Residents
    if V._recruit or not fn(R, "recruit") then return end
    V._recruit = true
    local recruit = R.recruit
    R.recruit = function(player, uid, ...)
        pcall(V.keepHaven, uid)
        return recruit(player, uid, ...)
    end
end
function V.wrapTerms()
    if V._terms then return end
    local W, C, D = ALifeWork, ALifeCamp, ALifeBeds
    if type(W) ~= "table" and type(C) ~= "table" then return end
    V._terms = true
    if type(W) == "table" and fn(W, "pass") then
        local pass = W.pass
        W.pass = function(player, why, ...)
            local prev = V.auto
            V.auto = true
            local ok, r = pcall(pass, player, why, ...)
            V.auto = prev
            if not ok then error(r) end
            return r
        end
    end
    if type(W) == "table" and fn(W, "give") then
        local give = W.give
        W.give = function(uid, id, player, ...)
            if id == "guard" and V.termOf(uid, "noguard") then
                if V.auto then return false, "terms" end -- the camp brain leaves them off the wall
                V.broke(uid, "guard duty")
            end
            return give(uid, id, player, ...)
        end
    end
    if type(C) == "table" and fn(C, "setShift") then
        local set = C.setShift
        C.setShift = function(uid, shift, kind, player, ...)
            if kind == "guard" and V.termOf(uid, "noguard") then
                if V.auto then return nil, "terms" end
                V.broke(uid, "guard duty")
            end
            return set(uid, shift, kind, player, ...)
        end
    end
    -- orders too: "stand guard" by word or by the command wheel
    local P = ALifeTalkPatch
    if type(P) == "table" and fn(P, "playerOrder") then
        local order = P.playerOrder
        P.playerOrder = function(uid, kind, player, ...)
            if kind == "guard" and V.termOf(uid, "noguard") then V.broke(uid, "guard duty") end
            return order(uid, kind, player, ...)
        end
    end
    local Talk = ProjectALife and ProjectALife.Talk
    local watch = Talk and Talk.choiceHandlers and Talk.choiceHandlers.ACTION_WATCH or nil
    if watch ~= nil then
        Talk.choiceHandlers.ACTION_WATCH = function(record, ...)
            if type(record) == "table" and V.termOf(record.uid, "noguard") then V.broke(record.uid, "guard duty") end
            return watch(record, ...)
        end
    end
    if type(D) == "table" and fn(D, "assign") then
        local assign = D.assign
        D.assign = function(uid, x, y, z, ...)
            if not V.binding then
                local owner = D.ownerAt(x, y, z)
                for _, who in ipairs({ tostring(uid), owner and tostring(owner) or "" }) do
                    local row = V.termOf(who, "bed")
                    if row and row.bed and (who ~= tostring(uid) or math.abs(row.bed.x - x) > 1 or math.abs(row.bed.y - y) > 1) then V.broke(who, "my bed") end
                end
            end
            return assign(uid, x, y, z, ...)
        end
    end
end

----------------------------------------------------------------------------------------------------------------
-- G13: lies caught: at join and once a day for visitLieDays
----------------------------------------------------------------------------------------------------------------
V.LIE_LINES = { Food = "\"Plenty\", you said. Look at those shelves.", Safety = "\"Walled in\", you said. It isn't.",
    Work = "\"No watch for you\", you said.", other = "That's not how you told it." }
function V.checkLies(uid, player, atJoin)
    local store = V.bucket("visitLies")
    local row = store[tostring(uid)]
    if type(row) ~= "table" then return end
    if V.hours() > (tonumber(row.untilH) or 0) then store[tostring(uid)] = nil; return end
    local base = nil
    pcall(function() base = V.J().BaseAreas.base(row.baseId) end)
    local record = V.rec(uid)
    if base == nil or record == nil or record.lifecycle == "dead" then store[tostring(uid)] = nil; return end
    local left = {}
    local caught = nil
    local v = { uid = uid, check = true }
    for _, c in ipairs(row.claims) do
        local t = V.Q[c.topic] and V.truth[V.Q[c.topic].key]
        local ok, state = false, nil
        if t then ok, state = pcall(t, base, v) end
        if ok and state == false then caught = c else left[#left + 1] = c end
    end
    if caught == nil then return end
    row.claims = left
    if #left == 0 then store[tostring(uid)] = nil end
    if player ~= nil then
        pcall(function() ALifeBonds.change(ALifeBonds.keyOf(player), uid, -6, 0, 0, { player = player, record = record }) end)
    end
    local M = ALifeLLMTalk
    local s = fn(M, "store") and M.store() or nil
    if type(s) == "table" then
        s.unrest = s.unrest or {}
        local u = s.unrest[tostring(uid)] or { v = 0 }
        u.v = math.min(100, u.v + 15)
        s.unrest[tostring(uid)] = u
    end
    local line = V.LIE_LINES[caught.topic] or V.LIE_LINES.other
    V.say(uid, line, player)
    V.tell(player, V.name(record) .. " saw it wasn't like you said.", true)
    local leave = type(M) == "table" and type(M.settings) == "table" and M.settings.peopleLeave ~= false
    if leave and not atJoin and fn(M, "baseLeave") and V.chance(15) then pcall(M.baseLeave, tostring(uid), player, "you lied to them") end
end
function V.lieDay()
    local store = V.bucket("visitLies")
    for uid, row in pairs(store) do
        if type(row) ~= "table" or V.hours() > (tonumber(row.untilH) or 0) then store[uid] = nil
        else
            local owner = V.ownerOnline(row) -- nobody of that base online: tomorrow
            if owner ~= nil then pcall(V.checkLies, uid, owner, false) end
        end
    end
end
if Events ~= nil and Events.EveryDays ~= nil then Events.EveryDays.Add(V.lieDay) end
if Events ~= nil and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(V.wrapTerms); pcall(V.wrapRecruit) end) end
print(TAG .. " loaded")
return V
