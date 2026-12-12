-- A-Life NPC Overhaul pre-1.0: BRAIN 6, LAW (docs/PLAN-BRAIN-6.md L1-L3). Crimes from real state, judged by the
-- group's own rule and beliefs, the punished walking out into the world.
--  L1 crimes (one a day per group at most, off screen only): theft from the stores (real stash entries move to the
--     thief's hidden pile), hoarding (under "share it all": rations kept back), breaking the group's tenets, leaving
--     the wall when the dead or raiders got in, a killing (real off-screen death, lawKillings). Not all are found; a
--     paranoid or mean accuser can blame the wrong person (lawFalseAccuse), and the truth can come out later.
--  L2 judgment by the group's rule (leader / council / vote / faith = BR.voices): forgive, pay it back (works it off:
--     fewer hands for lawPayDays), shunned, exiled (real: leaves the group, walks out on the road), chained (dark
--     content + "the taken work"), put to death (lawDeath, killings and betrayal). Unfair verdicts breed unrest and
--     the split reason "unjust".
--  L3 exiles carry their hidden pile, their ideas and what they know; whoever takes them in gets it all
--     (ALifeBrainIdeasSpread wraps M.nbRecruit).
-- Store: per group BR.of(b).law (cases <= 4, log <= 8); people in global ModData "ALifeChatPlus_Law" (piles, exiles).
-- Work: once a game day per group inside Directive's day (M.dirPolitics). Nothing on OnTick, no scans.
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainMind")
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.ideasOf) ~= "function" then return end
local fn, hours, clamp, roll = BR.fn, BR.hours, BR.clamp, BR.roll
local TAG = "[ALifeBrainLaw]"

BR.defaults({
    brainLaw = true,        -- groups have laws: crimes, trials, exiles
    lawCrimeChance = 8,     -- percent a day per group under pressure
    lawFalseAccuse = 15,    -- percent of accusations that blame the wrong person (more under paranoid or mean accusers)
    lawKillings = true,     -- a quarrel inside a group can end in a real death (off screen; the key and default stay as saved)
    lawDeath = true,        -- groups can put someone to death (off screen, a real death; the key and default stay as saved)
    lawPayDays = 3,         -- days someone works off what they took
    lawGapDays = 3,         -- calm days after a verdict before the next crime
    lawExileIntel = true,   -- exiles tell whoever takes them in about their old group
    lawOnYou = true,        -- their law applies to you on their land
    lawYouForgetDays = 14,  -- days before they forget your last offence
})
BR.addRows({
    { "brainLaw", "Law: NPC groups have crimes, trials and exiles (off = no law)" },
    { "lawCrimeChance", "Law: chance a day of a crime in a group under pressure (percent)", { 4, 8, 15 } },
    { "lawFalseAccuse", "Law: share of accusations that blame the wrong person (percent)", { 0, 15, 30 } },
    { "lawKillings", "Law: quarrels inside a group can end in a real death (off screen)" },
    { "lawDeath", "Law: groups can put someone to death (off screen, a real death)" },
    { "lawPayDays", "Law: days someone works off what they took", { 1, 3, 7 } },
    { "lawGapDays", "Law: calm days after a verdict before the next crime", { 1, 3, 7 } },
    { "lawExileIntel", "Law: exiles tell whoever takes them in about their old group" },
    { "lawOnYou", "Law: their law applies to you on their land" },
    { "lawYouForgetDays", "Law: days before a group forgets your last offence", { 7, 14, 30 } },
})
function BR.lawOn() return BR.on() and BR.flag("brainLaw") end
BR.lawStats = BR.lawStats or { crimes = 0, found = 0, wrong = 0, truth = 0, exiles = 0, deaths = 0, killings = 0, unjust = 0, days = 0, ms = 0,
    dayN = 0, dayMs = 0, dayAt = -1 }
local LS = BR.lawStats

----------------------------------------------------------------------------------------------------------------
-- stores
----------------------------------------------------------------------------------------------------------------
function BR.lawStore()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_Law") end
    if type(d) ~= "table" then BR._lawMem = BR._lawMem or {}; d = BR._lawMem end
    if type(d.piles) ~= "table" then d.piles = {} end
    if type(d.exiles) ~= "table" then d.exiles = {} end
    return d
end
function BR.lawOf(b)
    local s = BR.of(b)
    if s == nil then return nil end
    local L = s.law
    if type(L) ~= "table" then L = {}; s.law = L end
    if type(L.cases) ~= "table" then L.cases = {} end
    if type(L.log) ~= "table" then L.log = {} end
    if type(L.payers) ~= "table" then L.payers = {} end
    L.seq = tonumber(L.seq) or 0
    return L
end
local function bound(t, n, keyH)
    local keys = BR.sortedKeys(t)
    while #keys > n do
        local oldK, oldH = nil, 1e12
        for _, k in ipairs(keys) do local r = t[k]; if type(r) == "table" and (tonumber(r[keyH or "h"]) or 0) < oldH then oldK, oldH = k, tonumber(r[keyH or "h"]) or 0 end end
        if oldK == nil then break end
        t[oldK] = nil
        keys = BR.sortedKeys(t)
    end
end
function BR.pileOf(uid) local p = BR.lawStore().piles[tostring(uid)]; return type(p) == "table" and p or nil end
local function pileAdd(uid, from, items, rations)
    local st = BR.lawStore().piles
    local p = st[tostring(uid)]
    if type(p) ~= "table" then p = { items = {}, rations = 0 }; st[tostring(uid)] = p end
    for _, e in ipairs(items or {}) do p.items[#p.items + 1] = e end
    p.rations = (tonumber(p.rations) or 0) + (tonumber(rations) or 0)
    p.from, p.h = from, hours()
    bound(st, 80)
    return p
end
-- the pile goes into a group's stores (found, paid back, or brought by an exile who was taken in)
function BR.pileInto(uid, b)
    local p = BR.pileOf(uid)
    if p == nil or type(b) ~= "table" then return 0 end
    local n = 0
    local list = fn(M, "nbStashList") and fn(M, "nbHavenOf") and M.nbStashList(M.nbHavenOf(b), true) or nil
    if type(list) == "table" then for _, e in ipairs(p.items or {}) do list[#list + 1] = e; n = n + 1 end end
    b.rations = (tonumber(b.rations) or 0) + (tonumber(p.rations) or 0)
    BR.lawStore().piles[tostring(uid)] = nil
    if fn(M, "nbFoodSync") then pcall(M.nbFoodSync, b, M.nbHavenOf(b)) end
    return n + math.floor(tonumber(p.rations) or 0)
end

----------------------------------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------------------------------
local function farFromAll(b) local far = (M.nbCfg and M.nbCfg.farTiles) or 150; return ALifeSide.nearest(b.x, b.y, far) == nil end
local function first(uid) return K.first(uid) or "Someone" end
local function lens(uid) return K.lens(uid) or {} end
local function day(h) return math.floor(h / 24) end
local function members(b)
    local out = {}
    if not fn(BR, "people") then return out end
    local people = BR.people(b)
    for _, p in ipairs(people) do if not p.away then out[#out + 1] = p end end
    return out
end
local function pairS(a, c) return K.pairS(a, c) end
local function held(b, t) return BR.tenetHeld(b, t) end
BR.CRIME_SEV = { theft = 2, hoard = 1, tenet = 1, desert = 2, kill = 4, purge = 3 }
BR.CRIME_WORDS = { theft = "taking from the stores", hoard = "keeping food back from the others", desert = "leaving the wall when the attack came",
    kill = "killing %s", purge = "believing the wrong thing" }
BR.TENET_CRIME = { share = "keeping things for themselves", own = "taking from someone else's pile", takein = "turning away someone in need",
    trouble = "letting a stranger in without asking", strong = "going against the leader", say = "deciding for everyone on their own",
    mercy = "killing someone already beaten", blood = "letting a killing go unanswered", faith = "mocking the faith", roots = "leaving their post",
    move = "wanting to stay put when it was time to go", anyone = "running off a trader", ours = "trading with an enemy", free = "keeping a captive",
    taken = "letting a captive go", coming = "telling people nobody's coming", nobody = "filling heads with rescue talk" }
function BR.crimeWords(c)
    if type(c) ~= "table" then return "something" end
    if c.k == "kill" then return string.format(BR.CRIME_WORDS.kill, tostring(c.victimN or "one of their own")) end
    if c.k == "tenet" then return BR.TENET_CRIME[c.t] or "breaking their ways" end
    if c.k == "purge" and c.t and BR.TENETS[c.t] then return "saying " .. tostring(BR.TENETS[c.t].belief) end
    return BR.CRIME_WORDS[c.k] or "something"
end
BR.VERDICT_WORDS = { forgive = "forgave them", pay = "made them pay it back", shun = "turned their backs on them", exile = "threw them out",
    chain = "put them in chains", death = "put them to death", none = "never found out who did it" }
BR.VERDICT_RANK = { none = 0, forgive = 0, pay = 1, shun = 2, exile = 3, chain = 3, death = 4 }

----------------------------------------------------------------------------------------------------------------
-- L1 crimes
----------------------------------------------------------------------------------------------------------------
-- pressure (0.25 calm .. 2): hunger, low spirits, an attack that got in
function BR.lawPressure(b, h)
    local p = 0.25
    if (tonumber(b.starveH) or 0) >= 24 then p = p + 0.9 elseif BR.foodDays(b) < 2 then p = p + 0.4 end
    local mo = tonumber(b.morale) or 50
    if mo < 35 then p = p + 0.5 elseif mo < 50 then p = p + 0.2 end
    if type(b.lastAttack) == "table" and h - (tonumber(b.lastAttack.h) or -1e9) < 48 then p = p + 0.3 end
    if h - (tonumber(BR.lawOf(b).unjustH) or -1e9) < 168 then p = p + 0.3 end
    return clamp(p, 0.25, 2)
end
local function stashOf(b) return fn(M, "nbStashList") and fn(M, "nbHavenOf") and M.nbStashList(M.nbHavenOf(b)) or nil end
local PREFER = { meds = 4, food = 3, ammo = 2, water = 1 }
-- the thief takes real entries (meds, then food, then ammo); 1-2, more when starving
local function steal(b, uid, hungry)
    local list = stashOf(b)
    local want = hungry and 2 or 1
    local taken = {}
    if type(list) == "table" and #list > 0 then
        for _ = 1, want do
            local bi, bv = nil, -1
            for i, e in ipairs(list) do
                local k = fn(M, "nbKindOf") and M.nbKindOf(type(e) == "table" and e.type or e) or "other"
                local v = PREFER[k] or 0
                if v > bv then bi, bv = i, v end
            end
            if bi == nil then break end
            taken[#taken + 1] = table.remove(list, bi)
        end
    end
    local rations = 0
    if #taken == 0 then rations = math.min(2, math.max(0, tonumber(b.rations) or 0)); b.rations = (tonumber(b.rations) or 0) - rations end
    if #taken == 0 and rations <= 0 then return nil end
    pileAdd(uid, b.id, taken, rations)
    if fn(M, "nbFoodSync") then pcall(M.nbFoodSync, b, M.nbHavenOf(b)) end
    return #taken + rations
end
-- who'd do it: the greedy, the mean, the hungry, the unhappy (never the leader judging them)
local function pickBy(b, list, score, key)
    local best, bv = nil, 0
    for _, p in ipairs(list) do
        if not p.leader then
            local v = score(p) + roll(key .. p.uid) * 0.3
            if v > bv then best, bv = p, v end
        end
    end
    return best
end
function BR.lawCrime(b, h)
    local L = BR.lawOf(b)
    local ppl = members(b)
    if #ppl < 3 then return nil end
    local dk = b.id .. "#crime" .. day(h)
    local hungry = (tonumber(b.starveH) or 0) >= 24 or BR.foodDays(b) < 1
    local opts = {}
    local function greedOf(p) local l = lens(p.uid); return (tonumber(l.greedy) or 0) + (tonumber(l.mean) or 0) * 0.6 + (hungry and 0.4 or 0) + math.max(0, BR.lean(p.uid, "own")) * 0.3 end
    local list = stashOf(b)
    if (type(list) == "table" and #list > 0) or (tonumber(b.rations) or 0) >= 1 then opts[#opts + 1] = { k = "theft", w = 1 + (hungry and 1.5 or 0) } end
    if held(b, "share") and (tonumber(b.rations) or 0) >= 1 then opts[#opts + 1] = { k = "hoard", w = 0.7 + (hungry and 1 or 0) } end
    -- someone whose lean fights a strong held tenet
    local tenetWho, tenetT = nil, nil
    for _, t in ipairs(BR.topTenets(b, 3)) do
        local opp = BR.TENETS[t].pair
        local who = pickBy(b, ppl, function(p) local v = BR.lean(p.uid, opp) - BR.lean(p.uid, t); return v >= 0.5 and v or 0 end, dk .. t)
        if who then tenetWho, tenetT = who, t; break end
    end
    if tenetWho then opts[#opts + 1] = { k = "tenet", w = 0.8 } end
    local la = b.lastAttack
    if type(la) == "table" and h - (tonumber(la.h) or -1e9) < 24 and (tonumber(la.str) or 0) > (tonumber(la.def) or 0) then opts[#opts + 1] = { k = "desert", w = 1.2 } end
    local killer, victim = nil, nil
    if BR.flag("lawKillings") and (tonumber(b.morale) or 50) < 35 then
        for _, p in ipairs(ppl) do
            local l = lens(p.uid)
            if ((tonumber(l.volatile) or 0) + (tonumber(l.mean) or 0)) >= 0.4 then
                for _, q in ipairs(ppl) do
                    if q.uid ~= p.uid and q.dormant and pairS(p.uid, q.uid) <= -30 then killer, victim = p, q; break end
                end
            end
            if killer then break end
        end
        if killer then opts[#opts + 1] = { k = "kill", w = 0.4 } end
    end
    if #opts == 0 then return nil end
    local tot = 0
    for _, o in ipairs(opts) do tot = tot + o.w end
    local r = roll(dk .. "kind") * tot
    local pick = opts[#opts]
    for _, o in ipairs(opts) do r = r - o.w; if r <= 0 then pick = o; break end end
    local c = { k = pick.k, h = h }
    if pick.k == "theft" then
        local who = pickBy(b, ppl, greedOf, dk .. "thief")
        if who == nil then return nil end
        if steal(b, who.uid, hungry) == nil then return nil end
        c.who = who.uid
    elseif pick.k == "hoard" then
        local who = pickBy(b, ppl, greedOf, dk .. "hoard")
        if who == nil then return nil end
        local amt = math.min(1.5, math.max(0, tonumber(b.rations) or 0))
        b.rations = (tonumber(b.rations) or 0) - amt
        pileAdd(who.uid, b.id, nil, amt)
        if fn(M, "nbFoodSync") then pcall(M.nbFoodSync, b, M.nbHavenOf(b)) end
        c.who = who.uid
    elseif pick.k == "tenet" then
        c.who, c.t = tenetWho.uid, tenetT
    elseif pick.k == "desert" then
        local who = pickBy(b, ppl, function(p) local l = lens(p.uid); return 0.2 + (tonumber(l.fearful) or 0) - (tonumber(l.disciplined) or 0) * 0.5 - (tonumber(l.brave) or 0) * 0.5 end, dk .. "desert")
        if who == nil then return nil end
        c.who = who.uid
    elseif pick.k == "kill" then
        local r0 = K.rec(victim.uid)
        if r0 == nil or not fn(M, "nbKill") then return nil end
        local okK, dead = pcall(M.nbKill, r0, "killed by " .. first(killer.uid) .. " at " .. tostring(b.name))
        if not okK or not dead then return nil end
        c.who, c.victim, c.victimN = killer.uid, victim.uid, first(victim.uid)
        c.found = true -- a body is found
        LS.killings = LS.killings + 1
        print("[ALifeBrainLaw] " .. tostring(c.victimN) .. " killed by " .. tostring(first(killer.uid)) .. " at " .. tostring(b.name)) -- a real death: rare, one line each
        M.nbScanCache = nil
        BR.event(b, c.victimN .. " was found dead at " .. tostring(b.name), "law")
    end
    c.whoN = first(c.who)
    L.seq = L.seq + 1
    c.id = b.id .. ":" .. L.seq
    c.truth = true
    L.cases[#L.cases + 1] = c
    while #L.cases > 4 do table.remove(L.cases, 1) end
    LS.crimes = LS.crimes + 1
    return c
end

----------------------------------------------------------------------------------------------------------------
-- found out, accused (maybe the wrong person), judged
----------------------------------------------------------------------------------------------------------------
local function groupLens(b) local L = {}; pcall(function() L = BR.groupLens(b) or {} end); return L end
function BR.lawFindChance(b)
    local G = groupLens(b)
    local disc = 0
    pcall(function() local _, d = BR.w(b); disc = tonumber(d) or 0 end)
    return clamp(0.3 + math.max(0, disc) * 0.2 + (tonumber(G.paranoid) or 0) * 0.3, 0.1, 0.9)
end
-- the accuser: the most paranoid / mean voice (the leader if nobody stands out)
local function accuserOf(b, ppl)
    local best, bv = nil, -1
    for _, v in ipairs(BR.voices(b)) do
        local l = lens(v[1])
        local x = (tonumber(l.paranoid) or 0) + (tonumber(l.mean) or 0) + v[2] * 0.1
        if x > bv then best, bv = v[1], x end
    end
    return best or b.leader
end
function BR.lawAccuse(b, c, h)
    local ppl = members(b)
    local accuser = accuserOf(b, ppl)
    c.accuser = accuser and tostring(accuser) or nil
    c.acc = c.who
    local l = lens(accuser)
    local p = BR.num("lawFalseAccuse") / 100 * (0.6 + (tonumber(l.paranoid) or 0) + (tonumber(l.mean) or 0) * 0.5)
    if roll(c.id .. "#false") < p then
        local worst, wv = nil, 1e9
        for _, q in ipairs(ppl) do
            if q.uid ~= c.who and q.uid ~= tostring(accuser) and not q.leader then
                local s = pairS(accuser, q.uid) + roll(c.id .. q.uid) * 5
                if s < wv then worst, wv = q, s end
            end
        end
        if worst then c.acc = worst.uid; c.truth = false; LS.wrong = LS.wrong + 1 end
    end
    c.accN = first(c.acc)
    return c
end
-- the score the judges reach (higher = harsher); lensT = the lens doing the judging
function BR.lawScore(b, c, lensT)
    local s = BR.CRIME_SEV[c.k] or 1
    if c.k == "theft" or c.k == "hoard" then
        if held(b, "share") then s = s + 1 end
        if held(b, "own") and c.k == "theft" then s = s + 1 end
        if c.k == "theft" and c.pileFound == false then s = s - 1 end -- nothing was found on them
    end
    if c.k == "tenet" and BR.tenetStr(b, c.t) >= 80 then s = s + 1 end
    if held(b, "mercy") then s = s - 1 end
    if held(b, "blood") then s = s + 1; if c.k == "kill" then s = s + 1 end end
    s = s + (tonumber(lensT.mean) or 0) * 1.5 + (tonumber(lensT.paranoid) or 0) * 0.5 - (tonumber(lensT.kind) or 0) * 1.5
    -- standing: the leader's favourite, the well liked
    if b.leader and c.acc and tostring(b.leader) ~= tostring(c.acc) and pairS(b.leader, c.acc) >= 40 then s = s - 1.5 end
    local L = BR.lawOf(b)
    for _, e in ipairs(L.log) do if e.acc == c.acc and e.truth and e.v ~= "none" then s = s + 1; break end end
    return s
end
function BR.lawHarsh(b)
    local d = type(b.dir) == "table" and b.dir or {}
    local l = lens(b.leader)
    return held(b, "strong") and (d.rule == "leader" or d.rule == "faith") and ((tonumber(l.mean) or 0) + (tonumber(l.proud) or 0)) >= 0.5
end
function BR.lawVerdictFor(b, c, score)
    if score < 1.5 then return "forgive" end
    if score < 2.5 then return (c.k == "theft" or c.k == "hoard") and "pay" or "shun" end
    if score < 3.5 then return (c.k == "theft" or c.k == "hoard") and c.pileFound ~= false and "pay" or "shun" end
    local betray = c.k == "kill" or c.k == "desert" or c.k == "purge"
    if score >= 5 and betray and BR.flag("lawDeath") and (held(b, "blood") or BR.lawHarsh(b)) then return "death" end
    if M.settings.darkContent == true and held(b, "taken") and roll(c.id .. "#chain") < 0.5 then return "chain" end
    return "exile"
end
function BR.lawJudge(b, c, h)
    local G = groupLens(b)
    local score = BR.lawScore(b, c, G)
    if BR.lawHarsh(b) then score = score + 1 end
    local v = BR.lawVerdictFor(b, c, score)
    c.v, c.score = v, math.floor(score * 10 + 0.5) / 10
    return v
end

-- the verdict happens
local function rosterDrop(b, uid)
    if type(b.roster) ~= "table" then return end
    for k, e in pairs(b.roster) do if type(e) == "table" and tostring(e.u) == tostring(uid) then b.roster[k] = nil end end
    b.crewN = math.max(0, (tonumber(b.crewN) or 1) - 1)
    b.lastGone = "left"
end
-- out on the road: away from home toward a spot on the road 300-500 tiles off (A-Life's own loner after that)
function BR.lawExile(b, uid, c, h)
    uid = tostring(uid)
    if K.shell(uid) ~= nil then return false end -- never in front of you
    local R = BR.PA().ActorRegistry
    local r = K.rec(uid)
    if r == nil or r.lifecycle == "dead" or not fn(R, "update") then return false end
    -- unverified on 42.21: A-Life treats a natural person with no havenId and no groupId as a loner (nbScan reads it so)
    local ok, res = pcall(R.update, r.uid, r.revision, function(e)
        e.memory = type(e.memory) == "table" and e.memory or {}
        e.memory.havenId, e.memory.supplyDepot, e.memory.groupId, e.memory.alcpJob = nil, nil, nil, nil
    end)
    if not ok or res == nil or res == false then return false end
    rosterDrop(b, uid)
    M.nbScanCache = nil
    local ang = (BR.hash(uid .. b.id) % 360) * math.pi / 180
    local dist = 300 + BR.hash(uid) % 200
    local tx, ty = math.floor(b.x + math.cos(ang) * dist), math.floor(b.y + math.sin(ang) * dist)
    if fn(M, "lvRoadSpot") then local okS, sp = pcall(M.lvRoadSpot, tx, ty); if okS and type(sp) == "table" then tx, ty = sp.x, sp.y end end
    if fn(M, "lvSend") then pcall(M.lvSend, uid, { tx = tx, ty = ty, final = { x = tx, y = ty, z = 0 }, tag = "exile" }) end
    -- what they carry: their old group's ideas (I2), and what they know (L3)
    local carry = {}
    if c and c.k == "purge" and c.t and BR.TENETS[c.t] then carry[1] = c.t end -- purged for a belief: they keep it
    for _, t in ipairs(BR.topTenets(b, 2)) do if not (carry[1] and BR.TENETS[t].pair == carry[1]) then carry[#carry + 1] = t end end
    BR.carry(uid, carry, b.id, "exiled")
    local ex = { from = b.id, fromN = b.name, x = b.x, y = b.y, h = h, k = c and c.k or "purge", why = c and BR.crimeWords(c) or "their beliefs",
        wrong = c and c.truth == false or nil, purge = c and c.k == "purge" or nil, tx = tx, ty = ty, n = first(uid) }
    if BR.flag("lawExileIntel") then
        ex.intel = { crew = tonumber(b.crewN) or 0, str = BR.str(b), goods = fn(M, "nbGoodsWords") and M.nbGoodsWords(b) or nil,
            food = fn(M, "nbFoodWord") and M.nbFoodWord(b) or nil }
    end
    BR.lawStore().exiles[uid] = ex
    bound(BR.lawStore().exiles, 40)
    LS.exiles = LS.exiles + 1
    return true
end
function BR.lawApply(b, c, h)
    local v = c.v
    local L = BR.lawOf(b)
    local acc = c.acc
    -- the search: a true accusation finds the pile (mostly); a false one finds nothing
    if (c.k == "theft" or c.k == "hoard") and c.truth and v ~= "exile" and v ~= "death" and BR.pileOf(acc) then BR.pileInto(acc, b)
    elseif (c.k == "theft" or c.k == "hoard") and c.truth and BR.pileOf(acc) and roll(c.id .. "#hid") < 0.75 then BR.pileInto(acc, b) end
    if v == "pay" then L.payers[tostring(acc)] = h + BR.num("lawPayDays") * 24
    elseif v == "shun" or v == "chain" then
        for _, p in ipairs(members(b)) do if p.uid ~= tostring(acc) then K.pairBump(acc, p.uid, v == "chain" and -25 or -15, "shunned") end end
        b.morale = math.max(0, (tonumber(b.morale) or 50) - 2)
    elseif v == "death" then
        local r = K.rec(acc)
        local notYet = r == nil -- no live record (inside an off-screen A-Life squad): the verdict can't be carried out here
        local okK, dead = false, false
        if r and fn(M, "nbKill") then okK, dead = pcall(M.nbKill, r, "put to death by " .. tostring(b.name) .. " for " .. BR.crimeWords(c)) end
        if okK and dead then
            LS.deaths = LS.deaths + 1; M.nbScanCache = nil
            print("[ALifeBrainLaw] " .. tostring(first(acc)) .. " put to death by " .. tostring(b.name) .. " for " .. tostring(BR.crimeWords(c))) -- a real death: rare, one line each
        else v = "exile"; c.v = "exile"; c.notYet = notYet or nil end
    end
    if v == "exile" and not BR.lawExile(b, acc, c, h) then v = "shun"; c.v = "shun" end
    -- words
    local what = BR.crimeWords(c)
    local line = ({
        forgive = "%s was caught %s. They let it go this time",
        pay = "%s was caught %s and has to work it off",
        shun = "%s was caught %s. Nobody talks to them now",
        exile = "%s was thrown out of %s for %s",
        chain = "%s was put in chains at %s for %s",
        death = "%s was put to death at %s for %s",
    })[v]
    local text
    if v == "exile" or v == "chain" or v == "death" then text = string.format(line, c.accN, tostring(b.name), what)
    else text = string.format(line, c.accN, what) end
    -- a death verdict that couldn't be carried out (no live record) is only a sentence, not a death
    if c.notYet and v ~= "death" and v ~= "exile" then text = string.format("%s was sentenced to death at %s for %s, but it hasn't been carried out", c.accN, tostring(b.name), what) end
    BR.event(b, text, "law")
    if v == "exile" or v == "death" then
        if fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = c.k == "purge" and "purge" or "law", text = text, x = b.x, y = b.y, ids = { b.id } }) end
        if fn(BR, "nearLetter") then pcall(BR.nearLetter, b.x, b.y, BR.num("knowRadioTiles"), "Word came: " .. text, v == "death") end
    end
    return v
end
-- members who think the verdict was wrong (their own lens + the crime, two steps off) -> unrest, "unjust"
function BR.lawUnjust(b, c, h)
    local ppl = members(b)
    local rank = BR.VERDICT_RANK[c.v] or 0
    local off, loud, lv = 0, nil, -1
    for _, p in ipairs(ppl) do
        if p.uid ~= tostring(c.acc) then
            local l = lens(p.uid)
            local own = BR.VERDICT_RANK[BR.lawVerdictFor(b, c, BR.lawScore(b, c, l))] or 0
            local gap = math.abs(own - rank)
            if (c.v == "death" and (tonumber(l.kind) or 0) >= 0.4) then gap = gap + 1 end
            if pairS(p.uid, c.acc) >= 40 then gap = gap + 1 end
            if gap >= 2 then off = off + 1; if gap > lv then loud, lv = p.uid, gap end end
        end
    end
    if #ppl > 0 and off / #ppl >= 0.34 then
        local L = BR.lawOf(b)
        L.unjustH, L.unjustBy, L.unjustN = h, loud, off
        b.morale = math.max(0, (tonumber(b.morale) or 50) - 3 * off)
        BR.event(b, "Not everyone agreed with what they did to " .. tostring(c.accN), "law")
        LS.unjust = LS.unjust + 1
        return true
    end
    return false
end
local function logCase(b, c)
    local L = BR.lawOf(b)
    for i = #L.cases, 1, -1 do if L.cases[i].id == c.id then table.remove(L.cases, i) end end
    L.log[#L.log + 1] = { id = c.id, k = c.k, t = c.t, who = c.who, whoN = c.whoN, acc = c.acc, accN = c.accN, accuser = c.accuser, truth = c.truth,
        v = c.v, h = c.h, jh = c.jh, victimN = c.victimN }
    while #L.log > 8 do table.remove(L.log, 1) end
end
function BR.lawTry(b, c, h)
    LS.found = LS.found + 1
    c.found = true
    BR.lawAccuse(b, c, h)
    if (c.k == "theft" or c.k == "hoard") then c.pileFound = c.truth and BR.pileOf(c.acc) ~= nil end
    BR.lawJudge(b, c, h)
    c.jh = h
    BR.lawApply(b, c, h)
    pcall(BR.lawUnjust, b, c, h)
    logCase(b, c)
    BR.lawOf(b).gapUntil = h + BR.num("lawGapDays") * 24
    return c.v
end
-- the truth comes out: the wrongly blamed are cleared, the real one is charged, the accuser and judges pay for it
function BR.lawTruthOut(b, e, h)
    if type(e) ~= "table" or e.truth ~= false or e.out then return false end
    e.out = h
    LS.truth = LS.truth + 1
    local text = tostring(e.whoN) .. " was the one " .. BR.crimeWords(e) .. " at " .. tostring(b.name) .. " - not " .. tostring(e.accN)
    BR.event(b, text, "law")
    if e.v == "exile" or e.v == "death" then
        if fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = "law", text = text .. ". They blamed the wrong one", x = b.x, y = b.y, ids = { b.id } }) end
        if fn(BR, "nearLetter") then pcall(BR.nearLetter, b.x, b.y, BR.num("knowRadioTiles"), "Word came: " .. text, false) end
        local ex = BR.lawStore().exiles[tostring(e.acc)]
        if type(ex) == "table" then ex.wrong = true; ex.cleared = h end
    end
    if e.accuser then for _, p in ipairs(members(b)) do if p.uid ~= e.accuser then K.pairBump(e.accuser, p.uid, -10, "blamed the wrong one") end end end
    b.morale = math.max(0, (tonumber(b.morale) or 50) - 5)
    BR.lawOf(b).unjustH, BR.lawOf(b).unjustBy = h, tostring(e.acc)
    -- the real one is charged (if they're still here)
    local here = false
    for _, p in ipairs(members(b)) do if p.uid == tostring(e.who) then here = true end end
    if here then
        local L = BR.lawOf(b)
        L.seq = L.seq + 1
        local c = { id = b.id .. ":" .. L.seq, k = e.k, t = e.t, who = e.who, whoN = e.whoN, truth = true, h = h, victimN = e.victimN }
        local saved = M.settings.lawFalseAccuse
        M.settings.lawFalseAccuse = 0
        pcall(BR.lawTry, b, c, h)
        M.settings.lawFalseAccuse = saved
    end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- the day
----------------------------------------------------------------------------------------------------------------
function BR.lawDay(b, h)
    if not BR.lawOn() or not BR.runs(b) then return nil end
    local L = BR.lawOf(b)
    local d = day(h)
    if L.day == d then return nil end
    L.day = d
    if not farFromAll(b) then return nil end -- off screen only: skip the day while you're near
    LS.days = LS.days + 1
    for uid, untilH in pairs(L.payers) do if h >= (tonumber(untilH) or 0) then L.payers[uid] = nil end end
    -- hidden crimes may be found
    for i = #L.cases, 1, -1 do
        local c = L.cases[i]
        if type(c) == "table" and c.v == nil then
            if c.found or roll(c.id .. "#find" .. d) < BR.lawFindChance(b) then
                local still = false
                for _, p in ipairs(members(b)) do if p.uid == tostring(c.who) then still = true end end
                if still then BR.lawTry(b, c, h) else table.remove(L.cases, i) end
                return c
            elseif h - (tonumber(c.h) or h) > 24 * 14 then table.remove(L.cases, i) end -- never found out
        end
    end
    -- the truth about a false accusation (4 % a day, more if the real one is being watched now)
    for _, e in ipairs(L.log) do
        if e.truth == false and not e.out and roll(e.id .. "#truth" .. d) < 0.04 then BR.lawTruthOut(b, e, h); return e end
    end
    if h < (tonumber(L.gapUntil) or -1e9) then return nil end
    local open = 0
    for _, c in ipairs(L.cases) do if c.v == nil then open = open + 1 end end
    if open >= 1 then return nil end
    if roll(b.id .. "#crimeday" .. d) >= BR.num("lawCrimeChance") / 100 * BR.lawPressure(b, h) then return nil end
    local c = BR.lawCrime(b, h)
    if c and c.found then BR.lawTry(b, c, h) end
    return c
end

-- a stock line about the group's law (AI off, and the AI's picture): the newest case worth talking about
function BR.lawGossip(b, h)
    local L = type(b) == "table" and type(b.brain) == "table" and b.brain.law or nil
    if type(L) ~= "table" or type(L.log) ~= "table" then return nil end
    h = h or hours()
    for i = #L.log, 1, -1 do
        local e = L.log[i]
        if h - (tonumber(e.jh or e.h) or -1e9) < 24 * 30 then
            local what = BR.crimeWords(e)
            if e.truth == false and not e.out and (e.v == "exile" or e.v == "death") then
                return tostring(e.accN) .. "'s gone. They said " .. tostring(e.accN) .. " was " .. what .. ". " .. tostring(e.accN) .. " didn't do anything."
            elseif e.out then return "Turns out it was " .. tostring(e.whoN) .. " " .. what .. ", not " .. tostring(e.accN) .. ". We threw out the wrong one."
            elseif e.v == "exile" then return "We threw " .. tostring(e.accN) .. " out. Caught " .. what .. "."
            elseif e.v == "death" then return tostring(e.accN) .. " is dead. That's what happens here for " .. what .. "."
            elseif e.v == "pay" then return tostring(e.accN) .. " is working off what they took. Caught " .. what .. "."
            elseif e.v == "shun" then return "Nobody talks to " .. tostring(e.accN) .. " anymore. Not after " .. what .. "." end
        end
    end
    return nil
end
-- "Hard on thieves" / "Threw Dale out last week" (V1 / V2.1 cues)
function BR.lawCue(b, h)
    local L = type(b) == "table" and type(b.brain) == "table" and b.brain.law or nil
    h = h or hours()
    if type(L) == "table" and type(L.log) == "table" then
        for i = #L.log, 1, -1 do
            local e = L.log[i]
            if (e.v == "exile" or e.v == "death") and h - (tonumber(e.jh or e.h) or -1e9) < 24 * 21 then
                return (e.v == "exile" and "Threw " or "Put ") .. tostring(e.accN) .. (e.v == "exile" and " out" or " to death") .. (h - (tonumber(e.jh or e.h) or h) < 24 * 8 and " last week" or " not long ago")
            end
        end
    end
    if held(b, "blood") or BR.lawHarsh(b) then return "Hard on thieves" end
    if held(b, "mercy") then return "Quick to forgive" end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function lawPerfDay(h)
    local d = day(h)
    if LS.dayAt ~= d then
        if LS.dayAt >= 0 and LS.dayN > 0 and M.settings.logDetail ~= false then
            print(TAG .. " day: " .. LS.dayN .. " groups, " .. LS.dayMs .. " ms")
        end
        LS.dayAt, LS.dayN, LS.dayMs = d, 0, 0
    end
end
local function install()
    local ok = K.wrap(M, "dirPolitics", "BrainLawDay", function(orig) return function(b, h, ...)
        local r = orig(b, h, ...)
        if BR.lawOn() and BR.runs(b) and type(b.dir) == "table" then
            local t0 = type(getTimestampMs) == "function" and getTimestampMs() or 0
            lawPerfDay(h)
            local L = BR.lawOf(b)
            local before = L.day
            local okL, err = pcall(BR.lawDay, b, h)
            if not okL then BR.log("law day failed for " .. tostring(b.name) .. ": " .. tostring(err)) end
            if L.day ~= before then
                local ms = (type(getTimestampMs) == "function" and getTimestampMs() or 0) - t0
                LS.dayN, LS.dayMs, LS.ms = LS.dayN + 1, LS.dayMs + ms, LS.ms + ms
            end
        end
        return r
    end end)
    -- working it off: fewer hands for the brain's jobs (they rest at home = not on a job)
    K.wrap(BR, "people", "BrainLawPayers", function(orig) return function(b, ...)
        local out, virtual = orig(b, ...)
        if BR.lawOn() and type(out) == "table" and type(b) == "table" and type(b.brain) == "table" and type(b.brain.law) == "table" then
            local pay = b.brain.law.payers or {}
            local h = hours()
            for _, p in ipairs(out) do if not p.away and (tonumber(pay[p.uid]) or 0) > h then p.hurt = true; p.lawPay = true end end
        end
        return out, virtual
    end end)
    -- the split reason "unjust": a verdict a third of them thought wrong, this week
    K.wrap(BR, "splitReasons", "BrainLawUnjust", function(orig) return function(b, sit, h, ...)
        local out = orig(b, sit, h, ...)
        if BR.lawOn() and type(out) == "table" and type(b) == "table" and type(b.brain) == "table" and type(b.brain.law) == "table" then
            local L = b.brain.law
            if (h or hours()) - (tonumber(L.unjustH) or -1e9) < 168 and L.unjustBy then
                out[#out + 1] = { k = "unjust", w = "they couldn't stomach how " .. tostring(b.leaderName or "their leader") .. " dealt out justice", rival = L.unjustBy }
            end
        end
        return out
    end end)
    -- the AI's picture: their law
    K.wrap(BR, "why", "BrainLawWhy", function(orig) return function(b, h, ...)
        local w = orig(b, h, ...)
        if w and BR.lawOn() then local g = BR.lawGossip(b, h); if g then w = w .. "; lately: " .. g end end
        return w
    end end)
    K.wrap(BR, "perf", "BrainLawPerf", function(orig) return function(...)
        local s = orig(...)
        return tostring(s) .. "; law: crimes " .. LS.crimes .. ", found " .. LS.found .. ", wrong " .. LS.wrong .. ", truth out " .. LS.truth
            .. ", exiles " .. LS.exiles .. ", deaths " .. LS.deaths .. ", killings " .. LS.killings .. ", " .. LS.ms .. " ms"
    end end)
    M.brainPerf = function(...) return BR.perf(...) end
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainLaw")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            local n = 0
            for _ in pairs(BR.lawStore().exiles) do n = n + 1 end
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": law " .. (BR.lawOn() and "on" or "off") .. ", crime " .. BR.num("lawCrimeChance")
                .. " a day under pressure, killings " .. (BR.flag("lawKillings") and "on" or "off") .. ", death " .. (BR.flag("lawDeath") and "on" or "off")
                .. ", " .. n .. " exiles out there")
        end)
    end
end
