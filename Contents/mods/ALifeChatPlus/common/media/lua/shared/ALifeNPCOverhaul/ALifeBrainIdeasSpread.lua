-- A-Life NPC Overhaul pre-1.0: BRAIN 6, IDEAS TRAVEL WITH PEOPLE + EXILES IN THE WORLD (docs/PLAN-BRAIN-6.md I2, L3).
-- Only on contacts that already happen, each pushing the sender's strongest 1-2 tenets on the receiver:
--   trade visits (BR.knowVisit), newcomers (M.nbRecruit: the person's carried ideas push hard; an exile also brings
--   their hidden pile, what they know about the old group and a grudge), splits (BR.splitDo: the splinter starts from
--   the parent's ways bent by the rival's own leanings), merges (M.nbAbsorb: blended by headcount), the radio
--   (BR.knowDay: faith and "help is coming" only, weak), your deeds seen by witnesses (M.valWitnessed).
-- People leaving a group carry its ideas (exile in ALifeBrainLaw; a base that falls apart: M.nbEnded).
-- Uptake (BR.ideaUptake): the group's lens fit x hardship x who decides. Adoption stays weekly (ALifeBrainIdeas).
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
pcall(require, "ALifeNPCOverhaul/ALifeBrainLaw")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.ideaPush) ~= "function" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeBrainIdeasSpread]"
BR.spreadStats = BR.spreadStats or { visits = 0, newcomers = 0, exilesTaken = 0, splits = 0, merges = 0, radio = 0, deeds = 0, carried = 0 }
local SS = BR.spreadStats

local function npc(b) return type(b) == "table" and b.status == "active" and BR.runs(b) and not b.isCamp and b.id ~= "you" end
-- push the sender's strongest n tenets on the receiver
function BR.ideaSpread(from, to, amt, n, why)
    if not BR.ideasOn() or not npc(from) or not npc(to) then return 0 end
    local k = 0
    for _, t in ipairs(BR.topTenets(from, n or 2)) do BR.ideaPush(to, t, amt, why); k = k + 1 end
    return k
end

-- a newcomer's ideas land on a group; one convert matters most in a small group
function BR.ideaNewcomer(b, uid, h)
    local c = BR.carried(uid)
    if #c == 0 then return 0 end
    local small = 1 + 2 / math.max(1, tonumber(b.crewN) or 1)
    for _, t in ipairs(c) do BR.ideaPush(b, t, 8 * small, "newcomer") end
    SS.newcomers = SS.newcomers + 1
    return #c
end
-- L3: an exile taken in brings the pile, what they know, and a grudge against the old group
function BR.exileTakenIn(b, uid, h)
    local ex = BR.lawStore and BR.lawStore().exiles[tostring(uid)] or nil
    if type(ex) ~= "table" or ex.takenBy then return false end
    ex.takenBy, ex.takenH, ex.takenN = b.id, h, b.name
    local items = BR.pileOf and BR.pileOf(uid) and BR.pileInto(uid, b) or 0
    local old = ex.from and fn(M, "nbOf") and M.nbOf(ex.from) or nil
    if BR.flag("lawExileIntel") and type(ex.intel) == "table" and ex.from and ex.from ~= b.id then
        local f = { x = ex.x, y = ex.y, crew = ex.intel.crew, str = ex.intel.str, name = ex.fromN, hostile = true }
        if old and old.status == "active" then f.x, f.y = old.x, old.y end
        pcall(BR.learn, b, ex.from, f, 0.6, "exile", h)
    end
    if ex.from and ex.from ~= b.id then BR.grudge(b, ex.from, (ex.wrong and 20 or 10), "they threw out " .. tostring(ex.n or "one of ours"), nil, h) end
    BR.event(b, tostring(ex.n or "Someone") .. " joined them after " .. tostring(ex.fromN or "another group") .. " threw them out", "law")
    SS.exilesTaken = SS.exilesTaken + 1
    return true, items
end

-- your deeds (seen by witnesses) push the matching beliefs in groups whose place it happened at
BR.DEED_TENETS = {
    gift = { share = 3, takein = 1 }, medicine = { mercy = 2, takein = 1 }, saved = { mercy = 2, takein = 2 },
    murder = { blood = 3 }, justified = { blood = 1 }, spared = { free = 3, mercy = 2 }, forced_labor = { taken = 3 },
    prisoner = { strong = 1 }, robbery = { own = 2, trouble = 2 }, trade = { anyone = 2 },
}
function BR.ideaDeed(deed, x, y, mul)
    if not BR.ideasOn() or not BR.flag("ideaYourDeeds") or not fn(M, "nbActive") or not tonumber(x) then return 0 end
    local push = BR.DEED_TENETS[deed]
    if push == nil then return 0 end
    local n = 0
    for _, b in ipairs(M.nbActive()) do
        if npc(b) and tonumber(b.x) and BR.d2(b.x, b.y, x, y) <= 60 * 60 then
            local m = tonumber(mul) or 1
            if fn(BR, "kmDeedMul") then local ok, v = pcall(BR.kmDeedMul, b); if ok and tonumber(v) then m = m * v end end
            for t, v in pairs(push) do BR.ideaPush(b, t, v * m, "you:" .. deed) end
            n = n + 1
        end
    end
    SS.deeds = SS.deeds + n
    return n
end

-- a split: the splinter starts from the parent's ways, bent by the rival's own leanings (and what the split was about)
function BR.ideaSplinter(parentS, o, rivalUid, reason)
    if not npc(o) then return nil end
    local I = BR.ideasOf(o)
    for t, v in pairs(parentS or {}) do I.s[t] = v end
    for _, t in ipairs(BR.TENET_ORDER) do
        local l = BR.lean(rivalUid, t)
        if l > 0.3 then I.s[t] = clamp((I.s[t] or 0) + 20 * l, 0, 100) end
    end
    -- a belief split: the other side of the pair, held from day one
    if type(reason) == "table" and reason.k == "belief" and reason.t and BR.TENETS[reason.t] then
        local opp = BR.TENETS[reason.t].pair
        I.s[opp] = math.max(I.s[opp] or 0, BR.num("ideaAdopt") + 10)
        I.s[reason.t] = math.min(I.s[reason.t] or 0, BR.num("ideaDrop") + 5)
        I.held[reason.t] = nil
        if BR.tenetOk(opp) then I.held[opp] = true end
    end
    I.held = I.held or {}
    for _, t in ipairs(BR.TENET_ORDER) do
        if (I.s[t] or 0) >= BR.num("ideaAdopt") and BR.tenetOk(t) and not I.held[BR.TENETS[t].pair] then I.held[t] = true end
        if (I.s[t] or 0) < BR.num("ideaDrop") then I.held[t] = nil end
    end
    while BR.heldCount(I) > BR.IDEA_MAX do
        local lowT, lowV = nil, 1e9
        for t, on in pairs(I.held) do if on and (I.s[t] or 0) < lowV then lowT, lowV = t, I.s[t] or 0 end end
        I.held[lowT] = nil
    end
    I.base = {}
    for k, v in pairs(I.s) do I.base[k] = v end
    I.creed = BR.creedFrom(I.held, I.s)
    if type(o.dir) == "table" then o.dir.creed = I.creed end
    SS.splits = SS.splits + 1
    return I
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    local ok = true
    -- trade visits: a small push, both ways
    ok = K.wrap(BR, "knowVisit", "IdeasVisit", function(orig) return function(from, to, h, ...)
        local r = orig(from, to, h, ...)
        if BR.ideasOn() then
            pcall(function()
                local a = BR.ideaSpread(from, to, 3, 2, "visitors")
                local c = BR.ideaSpread(to, from, 3, 2, "trade")
                if a + c > 0 then SS.visits = SS.visits + 1 end
            end)
        end
        return r
    end end) and ok
    -- newcomers carry ideas; exiles bring the pile, intel, a grudge
    ok = K.wrap(M, "nbRecruit", "IdeasRecruit", function(orig) return function(b, haven, h, scan, ...)
        local r = orig(b, haven, h, scan, ...)
        if r ~= nil and type(b) == "table" and BR.on() then
            pcall(function()
                local uid = tostring(r.uid)
                if BR.ideasOn() and npc(b) then BR.ideaNewcomer(b, uid, h or hours()) end
                if BR.lawOn and BR.lawOn() then BR.exileTakenIn(b, uid, h or hours()) end
            end)
        end
        return r
    end end) and ok
    -- splits: the splinter's ways
    K.wrap(BR, "splitDo", "IdeasSplit", function(orig) return function(b, rival, go, reason, h, ...)
        local parentS = nil
        if BR.ideasOn() and type(b) == "table" then
            local I = BR.ideasOf(b)
            parentS = {}
            for k, v in pairs(I and I.s or {}) do parentS[k] = v end
        end
        local o = orig(b, rival, go, reason, h, ...)
        if o and parentS then
            pcall(BR.ideaSplinter, parentS, o, rival and rival.uid, reason)
            -- those who walked out carry the parent's ways too (for wherever they end up later)
            pcall(function()
                local top = BR.topTenets(b, 2)
                if rival then BR.carry(rival.uid, BR.topTenets(o, 2), o.id, "split") end
                for _, r in ipairs(go or {}) do BR.carry(r.uid, top, b.id, "split") end
            end)
        end
        return o
    end end)
    -- merges: blended by headcount
    K.wrap(M, "nbAbsorb", "IdeasAbsorb", function(orig) return function(w, l, h, ...)
        local snap = nil
        if BR.ideasOn() and npc(w) and type(l) == "table" and l.status == "active" and type(l.brain) == "table" and type(l.brain.ideas) == "table" then
            snap = { nw = math.max(1, tonumber(w.crewN) or 1), nl = math.max(0, tonumber(l.crewN) or 0), s = {} }
            for k, v in pairs(l.brain.ideas.s or {}) do snap.s[k] = v end
        end
        local okA, moved = orig(w, l, h, ...)
        if okA and snap and snap.nl > 0 then
            pcall(function()
                local I = BR.ideasOf(w)
                for _, t in ipairs(BR.TENET_ORDER) do
                    local a = tonumber(I.s[t]) or 0
                    local c = tonumber(snap.s[t]) or a
                    I.s[t] = (a * snap.nw + c * snap.nl) / (snap.nw + snap.nl)
                end
                SS.merges = SS.merges + 1
            end)
        end
        return okA, moved
    end end)
    -- the radio: preachers and hope on the air (faith, "help is coming"), weak, groups within radio range
    K.wrap(BR, "knowDay", "IdeasRadio", function(orig) return function(b, h, ...)
        local r = orig(b, h, ...)
        if BR.ideasOn() and BR.flag("ideaRadio") and npc(b) and fn(M, "nbActive") then
            pcall(function()
                local r2 = BR.num("knowRadioTiles") ^ 2
                local heard = {}
                for _, o in ipairs(M.nbActive()) do
                    if o.id ~= b.id and npc(o) and tonumber(o.x) and tonumber(b.x) and BR.d2(o.x, o.y, b.x, b.y) <= r2 and type(o.brain) == "table" and type(o.brain.ideas) == "table" then
                        local held = o.brain.ideas.held or {}
                        if held.faith then heard.faith = true end
                        if held.coming then heard.coming = true end
                    end
                end
                if heard.faith then BR.ideaPush(b, "faith", 1.5, nil); SS.radio = SS.radio + 1 end
                if heard.coming then BR.ideaPush(b, "coming", 1.5, nil); SS.radio = SS.radio + 1 end
            end)
        end
        return r
    end end)
    -- your deeds, seen by witnesses
    K.wrap(M, "valWitnessed", "IdeasDeeds", function(orig) return function(deed, player, exclude, at, ...)
        local n = orig(deed, player, exclude, at, ...)
        if (tonumber(n) or 0) > 0 and BR.ideasOn() then
            pcall(function()
                local x, y = nil, nil
                if type(at) == "table" then x, y = at.x, at.y end
                if x == nil then x, y = K.pos(player) end
                BR.ideaDeed(deed, x, y)
            end)
        end
        return n
    end end)
    -- a base that falls apart: the living carry its ideas (not a merge: those blend above)
    K.wrap(M, "nbEnded", "IdeasEnded", function(orig) return function(b, reason, ...)
        if BR.ideasOn() and type(b) == "table" and b.status == "active" and reason ~= "absorbed" and type(b.brain) == "table" and type(b.brain.ideas) == "table"
                and type(b.roster) == "table" then
            pcall(function()
                local top = BR.topTenets(b, 2)
                for _, e in pairs(b.roster) do if type(e) == "table" and e.u then BR.carry(e.u, top, b.id, tostring(reason)); SS.carried = SS.carried + 1 end end
            end)
        end
        return orig(b, reason, ...)
    end end)
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainIdeasSpread")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": ideas travel " .. (BR.ideasOn() and "on" or "off") .. " (visits, newcomers, splits, merges, radio "
                .. (BR.flag("ideaRadio") and "on" or "off") .. ", your deeds " .. (BR.flag("ideaYourDeeds") and "on" or "off") .. "), exiles carry pile + intel")
        end)
    end
end
