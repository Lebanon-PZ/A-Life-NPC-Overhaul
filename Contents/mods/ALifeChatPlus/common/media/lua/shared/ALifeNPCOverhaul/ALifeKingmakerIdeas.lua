-- A-Life NPC Overhaul pre-1.0: BRAIN 6, KINGMAKER: YOU DECIDE WHICH IDEAS RULE (docs/PLAN-BRAIN-6.md K1-K6).
-- Kingmaker (ALifeKingmaker) weighed strength and standing; now backing a side is backing what it believes.
--  K1 they court you with their beliefs (the card says each side's strongest two; the AI's picture too); two strongest
--     groups holding opposed beliefs court you sooner (kmRivalAsk: half the wait).
--  K2 backing is a side: your deeds push their beliefs harder (kmDeedPush); their beliefs reach your residents; residents
--     whose ideas fight them say so (mood, never a vote on who you back); their law goes easy on you, the other side's hard.
--  K3 the winner's beliefs become the region's law (ALifeRegionRules), and every group under the boss feels it weekly.
--  K4 the one who rules here: your camp's ways pull weakly on weaker groups within reach; those against them resent it.
--  K5 asylum: exiles from groups within reach seek you out (ruler) or the side you back; a card at your gate. Take them
--     in = harbouring under their old group's law; turn them away = they go to whoever will have them (the rivals).
--  K6 the side you back does something your people abhor (an execution, a purge, chains): world news + keep / drop.
-- All on Kingmaker's day (L.day, once a game day), the ideas day and events that already fire. World side.
-- ALifeCmd "kmUnback" (Stop backing, World map row V2.10): plain table, the camp's player only.
require "ALifeNPCOverhaul/ALifeBrain"
require "ALifeNPCOverhaul/ALifeCmd"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
pcall(require, "ALifeNPCOverhaul/ALifeKingmaker")
pcall(require, "ALifeNPCOverhaul/ALifeIdeasCamp")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
local L = ALifeKingmaker
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(L) ~= "table" or type(BR.ideasOf) ~= "function" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeKingmakerIdeas]"

BR.defaults({
    kmIdeas = true,       -- backing a side is backing what it believes
    kmRivalAsk = true,    -- two strong groups with opposed beliefs court you sooner
    kmDeedPush = 150,     -- percent: your deeds push the side you back harder
    kmRegionPull = true,  -- the region boss's beliefs pull on every group under it
    kmRulerPull = true,   -- the one who rules here pulls weaker groups toward its ways
    kmAsylum = true,      -- exiles seek you (or the side you back) out
})
BR.addRows({
    { "kmIdeas", "Kingmaker: backing a side is backing what it believes" },
    { "kmRivalAsk", "Kingmaker: two strong groups with opposed beliefs court you sooner" },
    { "kmDeedPush", "Kingmaker: how much more your deeds sway the side you back (percent)", { 100, 150, 200 } },
    { "kmRegionPull", "Kingmaker: the region boss's beliefs pull on every group under it" },
    { "kmRulerPull", "Kingmaker: when you rule here, weaker groups drift toward your ways" },
    { "kmAsylum", "Kingmaker: exiles seek you out (or the side you back)" },
})
function BR.kmOn() return BR.ideasOn() and BR.flag("kmIdeas") and L.enabled() end
BR.kmStats = BR.kmStats or { offers = 0, rivalFast = 0, regionPulls = 0, rulerPulls = 0, asylum = 0, harboured = 0, turnedAway = 0, ugly = 0, unbacked = 0 }
local KS = BR.kmStats
local function S() return L.store() end
local function byId(id) return id and fn(M, "nbOf") and M.nbOf(id) or nil end
local function alive(b) return type(b) == "table" and b.status == "active" end
local function letter(player, text, bad)
    if ALifeSide.server() and fn(ALifeSide, "outLetter") then pcall(ALifeSide.outLetter, player, text, nil, nil, nil, bad == true); return end
    if type(ALifeLetter) == "function" then pcall(ALifeLetter, player, text) end
end
local function card(player, c)
    if ALifeSide.canOutCard() then local ok, r = pcall(ALifeSide.outCard, player or ALifeSide.campPlayer(), c); return ok and r end
    return false
end
-- held tenets of a opposed to held tenets of b?
function BR.kmOpposed(a, b)
    if not (alive(a) and alive(b)) then return false end
    local Ia, Ib = BR.ideasOf(a), BR.ideasOf(b)
    for t, on in pairs(Ia.held) do if on and BR.TENETS[t] and Ib.held[BR.TENETS[t].pair] then return true, t end end
    return false
end
function BR.kmBacked() local s = S(); local b = s and byId(s.backed) or nil; return alive(b) and b or nil end

----------------------------------------------------------------------------------------------------------------
-- K1 the offer, with beliefs
----------------------------------------------------------------------------------------------------------------
function BR.kmOfferText(a, b)
    local wa, wb = BR.waysWords(a, 2), BR.waysWords(b, 2)
    local t = tostring(a.name) .. " and " .. tostring(b.name) .. " are the two strongest groups around here, and they're close. "
        .. "Whichever way your people lean decides it. Word reaches you from both of them. <LINE> <LINE> "
    if wa or wb then
        t = t .. (wa and (tostring(a.name) .. " " .. wa .. ". ") or "") .. (wb and (tostring(b.name) .. " " .. wb .. ". ") or "")
        t = t .. "Back one and their ways are the ones that spread. <LINE> <LINE> "
    end
    return t .. "Backing one makes them stronger in every fight they pick, and the other side won't forget it."
end
local function offer(orig, player, A, B)
    local s = S()
    if s == nil or type(A) ~= "table" or type(B) ~= "table" then return orig(player, A, B) end
    local a, b = A.b, B.b
    local key = tostring(a.id) .. "|" .. tostring(b.id)
    local h = hours()
    local gap = L.cfg.askGapH
    if BR.flag("kmRivalAsk") and BR.kmOpposed(a, b) then gap = gap / 2 end
    if h - (tonumber(s.asked[key]) or -1e9) < gap then return end
    if gap < L.cfg.askGapH and h - (tonumber(s.asked[key]) or -1e9) < L.cfg.askGapH then KS.rivalFast = KS.rivalFast + 1 end
    s.asked[key] = h
    KS.offers = KS.offers + 1
    local c = { id = "kingmaker:" .. key, title = "Both sides want you", text = BR.kmOfferText(a, b), default = 3,
        choices = {
            { label = "Back " .. tostring(a.name), fn = function() L.back(player, a, b) end },
            { label = "Back " .. tostring(b.name), fn = function() L.back(player, b, a) end },
            { label = "Stay out of it", fn = function() end },
        } }
    card(ALifeSide.campPlayer(), c)
end

----------------------------------------------------------------------------------------------------------------
-- K2 backing is a side
----------------------------------------------------------------------------------------------------------------
function BR.kmDeedMul(b)
    local s = S()
    if not BR.kmOn() or s == nil or s.backed == nil or type(b) ~= "table" or b.id ~= s.backed then return 1 end
    return BR.num("kmDeedPush") / 100
end
-- their law on you: the side you back goes easy (a warning, never capture), the side you backed against goes hard
function BR.kmLawMode(b, player)
    local s = S()
    if not BR.kmOn() or s == nil or type(b) ~= "table" then return nil end
    if s.backed ~= nil and b.id == s.backed then return "easy" end
    if s.against ~= nil and b.id == s.against then return "hard" end
    return nil
end
-- residents whose ideas fight the side you back
BR.KM_GRUMBLE = {
    taken = "We're standing behind people who keep chains?",
    blood = "The people we're backing kill anyone who crosses them. That's who we are now?",
    strong = "We back a bunch who do whatever their boss says. Great.",
    trouble = "They'd shoot a stranger at their gate. And we're on their side.",
    own = "They let their own go hungry so a few can keep their piles. We back that?",
    share = "They want everyone's things in one pile. Ours next, I bet.",
    faith = "Preachers. We're backing preachers.",
}
function BR.kmClash(uid)
    local b = BR.kmBacked()
    if b == nil or not BR.kmOn() then return nil end
    local I = BR.ideasOf(b)
    local IC = ALifeIdeasCamp
    local ideas = type(IC) == "table" and fn(IC, "ideasOf") and IC.ideasOf(uid) or BR.carried(uid)
    for _, t in ipairs(ideas) do
        local opp = BR.TENETS[t] and BR.TENETS[t].pair
        if opp and I.held[opp] then return opp, t end
    end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- K3 the region's law from the winner's beliefs
----------------------------------------------------------------------------------------------------------------
function BR.kmRegionRules(boss)
    local I = BR.ideasOf(boss)
    local r = {}
    if I.held.strong and I.held.blood then r.raid = "ours" elseif I.held.anyone or I.held.mercy or I.held.share then r.raid = "none" end
    if I.held.free then r.chains = true end
    if I.held.mercy then r.mercy = true end
    if I.held.trouble or I.held.ours then r.outsiders = true end
    return r
end
local function regionBoss() local RR = ALifeRegionRules; if type(RR) == "table" and fn(RR, "boss") then local ok, b = pcall(RR.boss); if ok then return b end end return nil end
-- the boss's beliefs pull weekly on every group within reach (resist: opposed beliefs = unrest)
function BR.kmRegionPull(b, h, I)
    if not (BR.kmOn() and BR.flag("kmRegionPull")) then return end
    local boss = regionBoss()
    local s = S()
    if not alive(boss) or boss.id == b.id or s == nil or s.backed ~= boss.id then return end
    if I.regionWeek == math.floor(h / 168) then return end
    I.regionWeek = math.floor(h / 168)
    if BR.d2(boss.x, boss.y, b.x, b.y) > (L.cfg.reach or 5000) ^ 2 then return end
    KS.regionPulls = KS.regionPulls + 1
    for _, t in ipairs(BR.topTenets(boss, 2)) do
        if I.held[BR.TENETS[t].pair] and (tonumber(I.s[BR.TENETS[t].pair]) or 0) >= 70 then
            b.morale = math.max(0, (tonumber(b.morale) or 50) - 2)
            BR.event(b, "They won't live by " .. tostring(boss.name) .. "'s ways", "ideas")
        else BR.ideaPush(b, t, 3, "region") end
    end
end

----------------------------------------------------------------------------------------------------------------
-- K4 the one who rules here: your camp's ways
----------------------------------------------------------------------------------------------------------------
function BR.kmCampWays()
    local IC = ALifeIdeasCamp
    local tally = {}
    if type(IC) == "table" and fn(IC, "residents") then
        local people = IC.residents(IC.base())
        for _, r in ipairs(people) do for _, t in ipairs(IC.ideasOf(tostring(r.uid))) do tally[t] = (tally[t] or 0) + 1 end end
        local laws = IC._laws or IC.laws(IC.base())
        if laws.rules.prisoners then tally.mercy = (tally.mercy or 0) + 2 end
        if laws.rules.share then tally.share = (tally.share or 0) + 2 end
        if laws.door == "open" then tally.takein = (tally.takein or 0) + 2 elseif laws.door == "closed" then tally.trouble = (tally.trouble or 0) + 2 end
    end
    local T = ALifeTraditions
    if type(T) == "table" and fn(T, "has") then
        if T.has("open_door") then tally.takein = (tally.takein or 0) + 2 end
        if T.has("shut_door") then tally.trouble = (tally.trouble or 0) + 2 end
    end
    local rows = {}
    for t, n in pairs(tally) do if BR.tenetOk(t) then rows[#rows + 1] = { t = t, n = n } end end
    table.sort(rows, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.t < b.t end)
    local out = {}
    for _, r in ipairs(rows) do
        local opp = false
        for _, x in ipairs(out) do if BR.TENETS[x].pair == r.t then opp = true end end
        if not opp and #out < 2 then out[#out + 1] = r.t end
    end
    return out
end
function BR.kmRulerPull(b, h, I)
    if not (BR.kmOn() and BR.flag("kmRulerPull")) then return end
    local s = S()
    if s == nil or s.state ~= "ruler" or I.rulerWeek == math.floor(h / 168) then return end
    local p = ALifeSide.campPlayer()
    local cx, cy = nil, nil
    if p then cx, cy = L.center(p) end
    if cx == nil or BR.d2(cx, cy, b.x, b.y) > (L.cfg.reach or 5000) ^ 2 then return end
    if BR.str(b) >= (L.last and L.last.mine or 0) then return end
    I.rulerWeek = math.floor(h / 168)
    KS.rulerPulls = KS.rulerPulls + 1
    for _, t in ipairs(BR.kmCampWays()) do
        local opp = BR.TENETS[t].pair
        if I.held[opp] then
            BR.grudge(b, "you", 5, "the newcomer wants everyone living their way")
            if fn(M, "nbRep") then pcall(M.nbRep, b, -2, nil) end
        else BR.ideaPush(b, t, 2, "ruler") end
    end
end

----------------------------------------------------------------------------------------------------------------
-- K5 asylum
----------------------------------------------------------------------------------------------------------------
-- where an exile from b heads first: you (ruler), the side you back, else nil (A-Life's world)
function BR.kmAsylumFor(b, uid)
    if not (BR.kmOn() and BR.flag("kmAsylum")) then return nil end
    local s = S()
    if s == nil then return nil end
    local p = ALifeSide.campPlayer()
    local cx, cy = nil, nil
    if p then cx, cy = L.center(p) end
    if cx == nil or BR.d2(cx, cy, b.x, b.y) > (L.cfg.reach or 5000) ^ 2 then return nil end
    if s.state == "ruler" then return "you", cx, cy end
    local bk = BR.kmBacked()
    if bk and bk.id ~= b.id then return bk.id, bk.x, bk.y end
    return nil
end
-- an exile at your gate (checked on the camp's day): take them in, or turn them away
function BR.kmAsylumDay(player, h)
    local st = BR.lawStore and BR.lawStore() or nil
    if st == nil then return 0 end
    local n = 0
    for _, uid in ipairs(BR.sortedKeys(st.exiles)) do
        local ex = st.exiles[uid]
        if type(ex) == "table" and ex.seek == "you" and not ex.asked and not ex.takenBy and h >= (tonumber(ex.arriveH) or 1e12) then
            ex.asked = h
            n = n + 1
            KS.asylum = KS.asylum + 1
            local old = byId(ex.from)
            local why = ex.wrong and "They swear they never did it." or ("They say it was for " .. tostring(ex.why) .. ".")
            local c = { id = "asylum:" .. uid, title = tostring(ex.n) .. " is at your gate",
                text = tostring(ex.n) .. " was thrown out of " .. tostring(ex.fromN) .. ". " .. why .. " <LINE> <LINE> "
                    .. "Take them in and " .. tostring(ex.fromN) .. " will call it harbouring. Turn them away and they'll go to whoever will have them.",
                default = 2,
                choices = {
                    { label = "Take them in", fn = function() BR.kmHarbour(player, uid) end },
                    { label = "Turn them away", fn = function() BR.kmTurnAway(player, uid) end },
                } }
            card(player, c)
        end
    end
    return n
end
function BR.kmHarbour(player, uid)
    local ex = BR.lawStore().exiles[tostring(uid)]
    if type(ex) ~= "table" or ex.takenBy then return false end
    local C = ALifeCamp
    local ok = false
    if type(C) == "table" and fn(C, "join") then local okJ, r = pcall(C.join, uid, player); ok = okJ and r == true end
    if not ok then letter(player, tostring(ex.n) .. " couldn't stay - there's no room for them."); return false end
    ex.takenBy, ex.takenH, ex.takenN = "you", hours(), "your camp"
    KS.harboured = KS.harboured + 1
    -- the pile comes with them (into your trading post box when there is one)
    local pile = BR.pileOf and BR.pileOf(uid) or nil
    if pile and type(ALifeTrade) == "table" and fn(ALifeTrade, "postBox") then
        local box = ALifeTrade.postBox()
        if box then for _, e in ipairs(pile.items or {}) do local t = type(e) == "table" and e.type or e; if type(t) == "string" then pcall(function() box:AddItem(t) end) end end end
        BR.lawStore().piles[tostring(uid)] = nil
    end
    -- what they know: their old group's place goes on your World map (ALifeWorldMap ledger)
    if type(ALifeWorldMap) == "table" and fn(ALifeWorldMap, "factFromExile") then pcall(ALifeWorldMap.factFromExile, ex, player) end
    local old = byId(ex.from)
    if alive(old) then
        -- the side you back takes it hard, but not as betrayal (Kingmaker ends a backing at its breakRep)
        local hit = (S() and S().backed == old.id) and math.max(L.cfg.breakRep + 1, -4) or -10
        if fn(M, "nbRep") then pcall(M.nbRep, old, hit, "The newcomer took in " .. tostring(ex.n) .. " after they threw them out") end
        if fn(BR, "lawYouOffence") then pcall(BR.lawYouOffence, old, player, hours(), "harbour") end
    end
    BR.carry(uid, BR.carried(uid), ex.from, "exiled")
    letter(player, tostring(ex.n) .. " lives with your people now.")
    return true
end
function BR.kmTurnAway(player, uid)
    local ex = BR.lawStore().exiles[tostring(uid)]
    if type(ex) ~= "table" then return false end
    ex.seek = nil
    KS.turnedAway = KS.turnedAway + 1
    -- they go to whoever will have them: the old group's rivals (the strongest group with bad blood toward it)
    local old = byId(ex.from)
    local best, bv = nil, 0
    if alive(old) and fn(M, "nbActive") then
        for _, o in ipairs(M.nbActive()) do
            if o.id ~= old.id and BR.runs(o) then local t = BR.tie(o, old); if t < bv then best, bv = o, t end end
        end
    end
    if best and fn(M, "lvSend") then pcall(M.lvSend, uid, { tx = best.x, ty = best.y, final = { x = best.x + 3, y = best.y + 3, z = 0 }, tag = "exile" }); ex.seek = best.id end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- K6 the side you back does something ugly
----------------------------------------------------------------------------------------------------------------
local UGLY = { death = "mercy", chain = "free", purge = "say" }
function BR.kmUgly(b, c)
    local s = S()
    if not BR.kmOn() or s == nil or s.backed == nil or type(b) ~= "table" or b.id ~= s.backed or type(c) ~= "table" then return false end
    local what = (c.k == "purge" and (c.v == "exile" or c.v == "death")) and "purge" or c.v
    local against = UGLY[what]
    if against == nil then return false end
    local IC = ALifeIdeasCamp
    local n = 0
    if type(IC) == "table" and fn(IC, "residents") then
        for _, r in ipairs(IC.residents(IC.base())) do for _, t in ipairs(IC.ideasOf(tostring(r.uid))) do if t == against then n = n + 1 end end end
    end
    if n == 0 then return false end
    KS.ugly = KS.ugly + 1
    local words = ({ death = "put " .. tostring(c.accN) .. " to death", chain = "put " .. tostring(c.accN) .. " in chains", purge = "drove out " .. tostring(c.accN) .. " for what they believed" })[what]
    local text = tostring(b.name) .. " " .. words
    if fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = "law", text = text .. ". The newcomer stands behind them", x = b.x, y = b.y, ids = { b.id } }) end
    local player = ALifeSide.campPlayer()
    local cc = { id = "kmUgly:" .. tostring(c.id), title = "The people you back",
        text = text .. ". Some of your own people can't stomach it. <LINE> <LINE> Drop them and they'll remember it. Keep backing them and your people will.",
        default = 1,
        choices = {
            { label = "Keep backing them", fn = function() s.uglyH, s.uglyT = hours(), against end },
            { label = "Drop them", fn = function()
                KS.unbacked = KS.unbacked + 1
                if fn(M, "nbRep") then pcall(M.nbRep, b, -10, "The newcomer dropped them over what they did") end
                BR.grudge(b, "you", 15, "dropped them when it counted")
                L.unback(player, "you couldn't stand behind what they did")
            end },
        } }
    card(player, cc)
    return true
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    local ok = true
    ok = K.wrap(L, "offer", "KmIdeasOffer", function(orig) return function(player, A, B, ...)
        if not BR.kmOn() then return orig(player, A, B, ...) end
        return offer(orig, player, A, B)
    end end) and ok
    -- remember who you backed against (K2: their law goes hard on you)
    K.wrap(L, "back", "KmIdeasBack", function(orig) return function(player, b, other, ...)
        local r = orig(player, b, other, ...)
        local s = S()
        if s then s.against = type(other) == "table" and other.id or nil end
        return r
    end end)
    K.wrap(L, "unback", "KmIdeasUnback", function(orig) return function(player, why, ...)
        local s = S()
        local r = orig(player, why, ...)
        if s and s.backed == nil then s.against, s.uglyH, s.uglyT = nil, nil, nil end
        return r
    end end)
    -- the AI's picture: what each side believes
    K.wrap(L, "requestExtra", "KmIdeasExtra", function(orig) return function(req, player, listener, now, ...)
        orig(req, player, listener, now, ...)
        if BR.kmOn() and type(req) == "table" and type(req.persona) == "table" then
            local b = BR.kmBacked()
            if b then
                local w = BR.waysWords(b, 2)
                if w then req.persona.story = tostring(req.persona.story or "") .. " The stranger backs " .. tostring(b.name) .. ", who " .. w .. "." end
            end
        end
    end end)
    -- K3: the boss's rules from its beliefs (only a boss you backed into power)
    local RR = ALifeRegionRules
    if type(RR) == "table" then
        K.wrap(RR, "rules", "KmIdeasRules", function(orig) return function(boss, ...)
            local r = orig(boss, ...)
            local s = S()
            if BR.kmOn() and alive(boss) and s and s.backed == boss.id and type(r) == "table" then
                local t = BR.kmRegionRules(boss)
                for k, v in pairs(t) do r[k] = v end
            end
            return r
        end end)
        K.wrap(RR, "rulesText", "KmIdeasRulesText", function(orig) return function(boss, ...)
            local txt = orig(boss, ...)
            local r = RR.rules(boss)
            if type(r) == "table" then
                if r.mercy then txt = tostring(txt) .. " Nobody kills the beaten." end
                if r.outsiders then txt = tostring(txt) .. " Outsiders stay off their land." end
            end
            return txt
        end end)
    end
    -- K2 / K4 / K6 / K5 on the days that already run
    K.wrap(L, "day", "KmIdeasDay", function(orig) return function(...)
        local r = orig(...)
        if BR.kmOn() then
            pcall(function()
                local s = S()
                local boss = regionBoss()
                if s and alive(boss) and s.backed == boss.id and s.kmLawOf ~= boss.id then
                    s.kmLawOf = boss.id
                    local text = "With the newcomer behind them, " .. tostring(boss.name) .. "'s ways became the law of the land"
                    if fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = "ways", text = text, x = boss.x, y = boss.y, ids = { boss.id } }) end
                    if fn(BR, "campLetter") then pcall(BR.campLetter, text .. ".", false) end
                end
            end)
        end
        return r
    end end)
    if not BR._kmDayHooked then
        BR._kmDayHooked = true
        BR.ideaDayHooks[#BR.ideaDayHooks + 1] = function(b, h, I) BR.kmRegionPull(b, h, I); BR.kmRulerPull(b, h, I) end
    end
    local IC = ALifeIdeasCamp
    if type(IC) == "table" and not IC._kmHooked then
        IC._kmHooked = true
        -- residents: the backed side's ideas reach them; those against it grumble (mood + a line)
        IC.dayHooks[#IC.dayHooks + 1] = function(base, people, h)
            local b = BR.kmBacked()
            if b and BR.kmOn() then
                local top = BR.topTenets(b, 1)
                local d = math.floor(h / 24)
                for _, r in ipairs(people) do
                    local uid = tostring(r.uid)
                    if top[1] and BR.roll(uid .. "#kmPush" .. d) < 0.04 then IC.catch(uid, top[1], "allies") end
                end
                for _, r in ipairs(people) do
                    local uid = tostring(r.uid)
                    local opp = BR.kmClash(uid)
                    if opp and BR.KM_GRUMBLE[opp] and BR.roll(uid .. "#kmSay" .. d) < 0.15 then K.say(uid, BR.KM_GRUMBLE[opp]); K.campLog("ideas", K.first(uid) .. ": \"" .. BR.KM_GRUMBLE[opp] .. "\""); break end
                end
            end
            pcall(BR.kmAsylumDay, ALifeSide.campPlayer(), h)
        end
        IC.moodExtras[#IC.moodExtras + 1] = function(uid)
            local opp = BR.kmClash(uid)
            local v = opp and 0.8 or 0
            local s = S()
            -- K6 kept backing after something ugly: those who abhor it remember for a week
            if s and s.uglyT and hours() - (tonumber(s.uglyH) or -1e9) < 168 then
                for _, t in ipairs(IC.ideasOf(uid)) do if t == s.uglyT then v = v + 1 end end
            end
            return v
        end
    end
    -- K5: exiles seek you / the side you back
    K.wrap(BR, "lawExile", "KmIdeasAsylum", function(orig) return function(b, uid, c, h, ...)
        local r = orig(b, uid, c, h, ...)
        if r and BR.kmOn() then
            pcall(function()
                local to, x, y = BR.kmAsylumFor(b, uid)
                local ex = BR.lawStore().exiles[tostring(uid)]
                if to and type(ex) == "table" and x then
                    ex.seek = to
                    local th = 6
                    if fn(M, "travelH") then local okT, t = pcall(M.travelH, b.x, b.y, x, y, nil); if okT and tonumber(t) then th = t end end
                    ex.arriveH = (h or hours()) + th
                    if fn(M, "lvSend") then pcall(M.lvSend, uid, { tx = x, ty = y, untilH = ex.arriveH, final = { x = x + 2, y = y + 2, z = 0 }, tag = "exile" }) end
                end
            end)
        end
        return r
    end end)
    -- K6: something ugly by the side you back
    K.wrap(BR, "lawApply", "KmIdeasUgly", function(orig) return function(b, c, h, ...)
        local v = orig(b, c, h, ...)
        if BR.kmOn() then pcall(BR.kmUgly, b, c) end
        return v
    end end)
    -- V2.10: Stop backing from the World map
    if fn(ALifeCmd, "onServer") and not BR._kmUnbackCmd then
        BR._kmUnbackCmd = true
        ALifeCmd.onServer("kmUnback", function(player, a)
            local s = S()
            if s == nil or s.backed == nil then return end
            if fn(BR, "isCampPlayer") and not BR.isCampPlayer(player) then return end
            KS.unbacked = KS.unbacked + 1
            L.unback(player, "you stopped backing them")
            if fn(ALifeCmd, "reply") then ALifeCmd.reply(player, "kmState", { backed = false }) end
        end)
    end
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeKingmakerIdeas")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": kingmaker ideas " .. (BR.kmOn() and "on" or "off") .. ", region pull "
                .. (BR.flag("kmRegionPull") and "on" or "off") .. ", ruler pull " .. (BR.flag("kmRulerPull") and "on" or "off") .. ", asylum " .. (BR.flag("kmAsylum") and "on" or "off"))
        end)
    end
end
