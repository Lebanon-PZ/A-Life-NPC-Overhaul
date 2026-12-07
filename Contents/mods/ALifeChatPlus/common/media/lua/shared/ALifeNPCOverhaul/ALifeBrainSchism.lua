-- A-Life NPC Overhaul pre-1.0: BRAIN 6, SCHISM AND THE LEADER'S ANSWER (docs/PLAN-BRAIN-6.md I3).
-- People hold ideas as leans (their nature + what they carry, BR.lean). When a third of a group leans against one of
-- its strong tenets, that's a rift. The leader answers by who they are:
--   tolerate (calm / kind): the tenet softens, the rift closes;
--   argue (proud, or nobody stands out): nothing changes, unrest, and the split reason "belief" (the splinter takes
--     the other side of the pair: ALifeBrainIdeasSpread);
--   purge (paranoid / mean under "the strong lead"): the loudest believer is charged (a real case, ALifeBrainLaw:
--     the same trial, the same exile, so the idea walks out with them and lands elsewhere).
-- Runs in the ideas day (BR.ideaDayHooks): once a game day per group, a rift answered at most once a week.
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
pcall(require, "ALifeNPCOverhaul/ALifeBrainLaw")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.ideaDayHooks) ~= "table" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeBrainSchism]"
BR.schismStats = BR.schismStats or { rifts = 0, tolerate = 0, argue = 0, purge = 0 }
local SC = BR.schismStats

BR.defaults({ ideaRiftShare = 34 }) -- percent of a group leaning against a strong belief before it's a rift
BR.addRows({ { "ideaRiftShare", "Ideas: share of a group against one of its beliefs before it splits them (percent)", { 25, 34, 50 } } })

local function people(b)
    local out = {}
    if not fn(BR, "people") then return out end
    for _, p in ipairs((BR.people(b))) do if not p.away then out[#out + 1] = p end end
    return out
end
-- the strongest rift: a held tenet >= 70 with enough members leaning the other way
function BR.rift(b)
    local ppl = people(b)
    if #ppl < 3 then return nil end
    local I = BR.ideasOf(b)
    local best = nil
    for _, t in ipairs(BR.topTenets(b, 6)) do
        if (tonumber(I.s[t]) or 0) >= 70 then
            local opp = BR.TENETS[t].pair
            local n, loud, lv = 0, nil, 0
            for _, p in ipairs(ppl) do
                if not p.leader then
                    local v = BR.lean(p.uid, opp) - BR.lean(p.uid, t)
                    if v >= 0.4 then n = n + 1; if v > lv then loud, lv = p.uid, v end end
                end
            end
            if n >= 2 and n / #ppl >= BR.num("ideaRiftShare") / 100 and (best == nil or n > best.n) then best = { t = t, opp = opp, n = n, loud = loud } end
        end
    end
    return best
end
-- how this leader answers
function BR.riftAnswer(b)
    local l = K.lens(b.leader) or {}
    local calm, kind = tonumber(l.calm) or 0, tonumber(l.kind) or 0
    local hard = (tonumber(l.paranoid) or 0) + (tonumber(l.mean) or 0)
    if hard >= 0.4 and BR.tenetHeld(b, "strong") and BR.lawOn and BR.lawOn() then return "purge" end
    if calm >= 0.4 or kind >= 0.4 then return "tolerate" end
    return "argue"
end
function BR.riftDay(b, h, I)
    if (tonumber(b.crewN) or 0) < 3 or b.leader == nil then return nil end
    if ALifeSide.nearest(b.x, b.y, (M.nbCfg and M.nbCfg.farTiles) or 150) ~= nil then return nil end -- off screen only
    local r = BR.rift(b)
    if r == nil then
        if type(I.rift) == "table" and h - (tonumber(I.rift.h) or -1e9) > 168 then I.rift = nil end
        return nil
    end
    local week = math.floor(h / 168)
    if type(I.rift) == "table" and I.rift.t == r.t and I.rift.week == week then return I.rift end
    SC.rifts = SC.rifts + 1
    local ans = BR.riftAnswer(b)
    local lead = tostring(b.leaderName or K.first(b.leader))
    local belief = BR.tenetBelief(r.t)
    r.h, r.week, r.ans = h, week, ans
    I.rift = r
    if ans == "tolerate" then
        SC.tolerate = SC.tolerate + 1
        BR.ideaPush(b, r.t, -8, "rift:tolerate", { raw = true })
        BR.event(b, lead .. " let them argue it out. Not everyone there believes " .. tostring(belief) .. " anymore", "ideas")
    elseif ans == "purge" then
        SC.purge = SC.purge + 1
        local L = BR.lawOf(b)
        L.seq = L.seq + 1
        local c = { id = b.id .. ":" .. L.seq, k = "purge", t = r.opp, who = r.loud, whoN = K.first(r.loud), truth = true, h = h }
        local saved = M.settings.lawFalseAccuse
        M.settings.lawFalseAccuse = 0
        local ok, v = pcall(BR.lawTry, b, c, h)
        M.settings.lawFalseAccuse = saved
        r.purged, r.v = c.acc, ok and v or nil
        if ok and (v == "exile" or v == "death") and fn(BR, "worldAdd") then
            pcall(BR.worldAdd, { k = "purge", text = lead .. " purged " .. tostring(b.name) .. " of anyone saying " .. tostring(BR.tenetBelief(r.opp)), x = b.x, y = b.y, ids = { b.id } })
        end
    else
        SC.argue = SC.argue + 1
        b.morale = math.max(0, (tonumber(b.morale) or 50) - 2)
        BR.event(b, "They're arguing over whether " .. tostring(belief) .. ". " .. lead .. " won't budge", "ideas")
    end
    return r
end

local function install()
    -- the split reason "belief": an argued rift this week (tolerated ones closed; a purge already cut it out)
    return K.wrap(BR, "splitReasons", "IdeasBelief", function(orig) return function(b, sit, h, ...)
        local out = orig(b, sit, h, ...)
        if BR.ideasOn() and type(out) == "table" and type(b) == "table" and type(b.brain) == "table" and type(b.brain.ideas) == "table" then
            local r = b.brain.ideas.rift
            if type(r) == "table" and r.ans == "argue" and (h or hours()) - (tonumber(r.h) or -1e9) < 168 then
                out[#out + 1] = { k = "belief", t = r.t, rival = r.loud, w = "they couldn't go on pretending they believe " .. tostring(BR.tenetBelief(r.t)) }
            end
        end
        return out
    end end)
end
-- the rift check rides the ideas day (registered once)
if not BR._riftHooked then BR._riftHooked = true; BR.ideaDayHooks[#BR.ideaDayHooks + 1] = function(b, h, I) return BR.riftDay(b, h, I) end end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainSchism")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": rifts at " .. BR.num("ideaRiftShare") .. " percent, leaders tolerate / argue / purge")
        end)
    end
end
