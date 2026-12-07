-- A-Life NPC Overhaul pre-1.0: BRAIN 6, YOUR CAMP CATCHES IDEAS (docs/PLAN-BRAIN-6.md I4).
-- Your residents (Jeem residents) carry ideas like anyone (the carried list, <= 3, ALifeBrainIdeas): from the group
-- they came from, their own nature (seeded once from their leans), traders at your gate, the radio, the side you back.
--   * votes: ALifeDemocracy D.view is bent by what each resident believes (share it all -> full rations, "share the
--     food"; take people in / trouble -> the door; mercy -> "no killing prisoners"; keep your own -> against sharing).
--   * mood: a camp law (or tradition) that fights a resident's idea is a mood hook (positive = worse, ideaCampMood);
--     matching laws ease them a little.
--   * asks: when ideaCampAsk residents want a law your camp doesn't have, one of them asks for a vote (a card: Call
--     the vote / Not now / Never on this). They ask; you decide. Ignoring it = mood, never a revolt by itself.
--   * never leadership: no idea starts an election or touches who leads (love / need / fear, ALifeBondsMind).
-- Work: once a game day (CampKit's hourly beat) over your residents; events that already happen (trade legs at your
-- gate). World side (server in MP); the card goes to the camp's player.
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.carried) ~= "function" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeIdeasCamp]"
ALifeIdeasCamp = ALifeIdeasCamp or {}
local IC = ALifeIdeasCamp
IC.stats = IC.stats or { caught = 0, asks = 0, votes = 0, days = 0 }

function IC.on() return BR.ideasOn() and BR.flag("ideaYourCamp") end
-- which laws each idea pulls on: { law, value, s } (s > 0 = wants it, < 0 = against it)
IC.PULL = {
    share = { { "rations", "full", 8 }, { "rations", "guards", -12 }, { "rule", "share", 15 } },
    own = { { "rule", "share", -15 }, { "rations", "guards", 6 } },
    takein = { { "door", "open", 12 }, { "door", "closed", -12 } },
    trouble = { { "door", "open", -12 }, { "door", "closed", 12 } },
    mercy = { { "rule", "prisoners", 15 }, { "rule", "harmless", 12 } },
    blood = { { "rule", "prisoners", -10 } },
    free = { { "rule", "prisoners", 8 } },
    anyone = { { "rule", "steal", 8 } },
    strong = { { "rations", "guards", 8 } },
    faith = { { "rule", "harmless", 6 } },
}
-- traditions an idea fights / likes
IC.TRAD = { trouble = { open_door = -1, shut_door = 1 }, takein = { shut_door = -1, open_door = 1 }, blood = { words = -0.5 }, mercy = { words = 0.5 } }

-- the camp
function IC.player() local p = nil; pcall(function() p = ALifeSide.campPlayer() end); return p end
function IC.base(player)
    player = player or IC.player()
    if player == nil then return nil end
    if type(ALifeCamp) == "table" and fn(ALifeCamp, "base") then local ok, b = pcall(ALifeCamp.base, player, false); if ok and type(b) == "table" then return b end end
    if type(ALifeCampVote) == "table" and fn(ALifeCampVote, "baseFor") then local ok, b = pcall(ALifeCampVote.baseFor, player); if ok and type(b) == "table" then return b end end
    return nil
end
function IC.residents(base)
    if base == nil or type(ALifeCampVote) ~= "table" or not fn(ALifeCampVote, "residents") then return {} end
    local ok, l = pcall(ALifeCampVote.residents, base.id)
    return ok and type(l) == "table" and l or {}
end
-- the laws in force: rations level, door, rules (ALifeRations, ALifeDemocracy)
function IC.laws(base)
    local out = { rations = "full", door = nil, rules = {} }
    if base == nil then return out end
    if type(ALifeRations) == "table" and fn(ALifeRations, "levelOf") then local ok, v = pcall(ALifeRations.levelOf, base.id); if ok and type(v) == "string" then out.rations = v end end
    local D = ALifeDemocracy
    if type(D) == "table" and fn(D, "store") then
        local row = D.store().by[tostring(base.id)]
        if type(row) == "table" then out.door = row.door; if type(row.rules) == "table" then for k, v in pairs(row.rules) do out.rules[k] = v end end end
    end
    return out
end
-- is (law, value) in force?
function IC.inForce(laws, law, value)
    if law == "rule" then return laws.rules[value] == true end
    if law == "door" then return laws.door == value end
    if law == "rations" then return laws.rations == value end
    return false
end

-- a resident's ideas: their carried list; seeded once from their nature (top leans) when they have none
function IC.ideasOf(uid)
    local c = BR.carried(uid)
    if #c > 0 or BR.carryRow(uid) then return c end
    local rows = {}
    for _, t in ipairs(BR.TENET_ORDER) do
        if BR.tenetOk(t) then local v = BR.lean(uid, t); if v >= 0.5 then rows[#rows + 1] = { t = t, v = v } end end
    end
    table.sort(rows, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.t < b.t end)
    local pick = {}
    for _, r in ipairs(rows) do
        local opp = false
        for _, x in ipairs(pick) do if BR.TENETS[x].pair == r.t then opp = true end end
        if not opp and #pick < 2 then pick[#pick + 1] = r.t end
    end
    BR.carry(uid, pick, nil, "nature")
    return BR.carried(uid)
end
-- a resident catches an idea (at most one change a week each; the opposite goes, the oldest makes room)
function IC.catch(uid, t, why)
    if not IC.on() or not BR.tenetOk(t) then return false end
    local row = BR.carryRow(uid)
    local week = math.floor(hours() / 168)
    if row and row.caughtWeek == week then return false end
    local c = {}
    c[1] = t
    for _, x in ipairs(IC.ideasOf(uid)) do if x ~= t and x ~= BR.TENETS[t].pair and #c < 3 then c[#c + 1] = x end end
    local old = BR.carryRow(uid)
    BR.carry(uid, c, old and old.from or nil, why or "caught")
    BR.carryRow(uid).caughtWeek = week
    IC.stats.caught = IC.stats.caught + 1
    return true
end

-- ALifeDemocracy: one resident's vote, bent by what they believe
function IC.voteBend(uid, law, value)
    local s, why = 0, nil
    for _, t in ipairs(IC.ideasOf(uid)) do
        for _, p in ipairs(IC.PULL[t] or {}) do
            if p[1] == law and p[2] == value then
                s = s + p[3]
                if math.abs(p[3]) >= 8 then why = "they believe " .. tostring(BR.tenetBelief(t)) end
            end
        end
    end
    return s, why
end
-- mood: laws (and traditions) against what they believe hurt; matching ones ease (positive = worse)
IC.moodExtras = IC.moodExtras or {} -- f(uid, ideas) -> push (Kingmaker: the side you back)
function IC.mood(uid, laws)
    if not IC.on() then return 0 end
    laws = laws or IC._laws
    if type(laws) ~= "table" then return 0 end
    local push = 0
    local ideas = IC.ideasOf(uid)
    for _, t in ipairs(ideas) do
        for _, p in ipairs(IC.PULL[t] or {}) do
            local on = IC.inForce(laws, p[1], p[2])
            if p[3] > 0 and on then push = push - 0.3
            elseif p[3] < 0 and on then push = push + math.abs(p[3]) / 10
            elseif p[3] >= 12 and not on and p[1] == "rule" then push = push + 0.4 end
        end
        local T = ALifeTraditions
        if type(T) == "table" and fn(T, "has") then
            for id, w in pairs(IC.TRAD[t] or {}) do if T.has(id) then push = push - w end end
        end
    end
    -- asks you ignored
    local s = IC.store()
    for _, x in pairs(s.ignored) do if type(x) == "table" and type(x.who) == "table" and x.who[tostring(uid)] then push = push + math.min(2, (tonumber(x.n) or 0) * 0.5) end end
    for _, f in ipairs(IC.moodExtras) do local ok, v = pcall(f, uid, ideas); if ok and tonumber(v) then push = push + v end end
    return clamp(push * BR.num("ideaCampMood") / 100, -2, 4)
end

-- asks: store (world side) { asked = { [key] = h }, never = { [key] = true }, ignored = { [key] = { n, who } } }
function IC.store()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_IdeasCamp") end
    if type(d) ~= "table" then IC._mem = IC._mem or {}; d = IC._mem end
    for _, k in ipairs({ "asked", "never", "ignored" }) do if type(d[k]) ~= "table" then d[k] = {} end end
    return d
end
-- the law most wanted that your camp doesn't have: { law, value, who = { uid }, loud, t }
function IC.wanted(base, laws)
    local tally = {}
    for _, r in ipairs(IC.residents(base)) do
        local uid = tostring(r.uid)
        for _, t in ipairs(IC.ideasOf(uid)) do
            for _, p in ipairs(IC.PULL[t] or {}) do
                if p[3] >= 8 and not IC.inForce(laws, p[1], p[2]) then
                    local key = p[1] .. ":" .. p[2]
                    local row = tally[key] or { law = p[1], value = p[2], who = {}, n = 0, t = t, key = key }
                    if not row.who[uid] then row.who[uid] = true; row.n = row.n + 1; row.loud = row.loud or uid end
                    tally[key] = row
                end
            end
        end
    end
    local best = nil
    for _, k in ipairs(BR.sortedKeys(tally)) do local row = tally[k]; if best == nil or row.n > best.n then best = row end end
    return best
end
function IC.ask(player, base, w, h)
    local s = IC.store()
    local D = ALifeDemocracy
    if type(D) ~= "table" or not fn(D, "voteLaw") then return false end
    local name = K.first(w.loud)
    local lawW = fn(D, "lawWords") and D.lawWords(w.law, w.value) or (w.law .. " " .. w.value)
    s.asked[w.key] = h
    IC.stats.asks = IC.stats.asks + 1
    local card = { id = "ideasAsk:" .. w.key, title = name .. " wants a vote",
        text = name .. " and " .. (w.n - 1 == 1 and "one other" or "a few others") .. " believe " .. tostring(BR.tenetBelief(w.t)) .. ". <LINE> <LINE> "
            .. "They want " .. tostring(lawW) .. " put to a vote. It's your call whether it comes to that.",
        default = 2,
        choices = {
            { label = "Call the vote", fn = function()
                s.ignored[w.key] = nil
                local ok, passed, t = pcall(D.voteLaw, player, w.law, w.value)
                IC.stats.votes = IC.stats.votes + 1
                local words = type(t) == "table" and t.words or "some of them"
                local head = string.gsub(tostring(lawW), "^%l", string.upper)
                K.letter(head .. ": " .. ((ok and passed) and "passed" or "voted down") .. ", " .. tostring(words) .. " for it.")
            end },
            { label = "Not now", fn = function()
                local x = s.ignored[w.key] or { n = 0, who = {} }
                x.n = (tonumber(x.n) or 0) + 1
                for u in pairs(w.who) do x.who[u] = true end
                s.ignored[w.key] = x
            end },
            { label = "Never on this", fn = function()
                s.never[w.key] = true
                local x = s.ignored[w.key] or { n = 0, who = {} }
                x.n = (tonumber(x.n) or 0) + 2
                for u in pairs(w.who) do x.who[u] = true end
                s.ignored[w.key] = x
            end },
        } }
    if ALifeSide.canOutCard() then return pcall(ALifeSide.outCard, player, card) end
    if fn(M, "momCard") then return pcall(M.momCard, card) end
    return false
end

-- the camp's day: seed / catch ideas, refresh the laws for mood, maybe an ask
IC.dayHooks = IC.dayHooks or {} -- f(base, residents, h) (Kingmaker: the side you back pushes its ideas)
function IC.day(player, h)
    if not IC.on() then return nil end
    local d = math.floor(h / 24)
    if IC._day == d then return nil end
    IC._day = d
    IC.stats.days = IC.stats.days + 1
    local base = IC.base(player)
    if base == nil then return nil end
    local people = IC.residents(base)
    if #people == 0 then return nil end
    IC._laws = IC.laws(base)
    for _, r in ipairs(people) do IC.ideasOf(tostring(r.uid)) end
    -- the radio: preachers and hope on the air reach the devout and the hopeful (a slow trickle)
    if BR.flag("ideaRadio") and fn(M, "nbActive") then
        local x, y = K.pos(player)
        local faith, coming = false, false
        if x then
            for _, b in ipairs(M.nbActive()) do
                local I = type(b.brain) == "table" and b.brain.ideas or nil
                if type(I) == "table" and tonumber(b.x) and BR.d2(b.x, b.y, x, y) <= BR.num("knowRadioTiles") ^ 2 then
                    if I.held and I.held.faith then faith = true end
                    if I.held and I.held.coming then coming = true end
                end
            end
        end
        for _, r in ipairs(people) do
            local uid = tostring(r.uid)
            local l = K.lens(uid) or {}
            if faith and BR.roll(uid .. "#radioF" .. d) < 0.03 + (tonumber(l.devout) or 0) * 0.1 then IC.catch(uid, "faith", "radio") end
            if coming and BR.roll(uid .. "#radioC" .. d) < 0.03 then IC.catch(uid, "coming", "radio") end
        end
    end
    for _, f in ipairs(IC.dayHooks) do pcall(f, base, people, h) end
    -- asking for a vote
    if BR.num("ideaCampAsk") > 0 then
        local w = IC.wanted(base, IC._laws)
        local s = IC.store()
        if w and w.n >= BR.num("ideaCampAsk") and not s.never[w.key] and h - (tonumber(s.asked[w.key]) or -1e9) >= 7 * 24 then IC.ask(player, base, w, h); return w end
    end
    return true
end

-- traders at your gate (and your traders on the road) bring ideas back
function IC.onLeg(run, leg)
    if not IC.on() or type(run) ~= "table" or type(leg) ~= "table" then return end
    local other = nil
    if leg.to == "you" and run.from ~= "you" then other = BR.base(run.from)
    elseif run.from == "you" and leg.to ~= "you" then other = BR.base(leg.to) end
    if other == nil or type(other.brain) ~= "table" or type(other.brain.ideas) ~= "table" then return end
    local top = BR.topTenets(other, 1)
    if #top == 0 then return end
    local base = IC.base()
    local people = IC.residents(base)
    if #people == 0 then return end
    local h = hours()
    local pick = people[1 + BR.hash(tostring(run.id) .. tostring(leg.to) .. math.floor(h)) % #people]
    local uid = tostring(pick.uid)
    local fit = BR.lean(uid, top[1])
    if BR.roll(uid .. "#leg" .. math.floor(h)) < 0.2 + math.max(0, fit) * 0.3 then IC.catch(uid, top[1], "traders") end
end

local function install()
    local ok = true
    local D = ALifeDemocracy
    ok = K.wrap(D, "view", "IdeasCampVote", function(orig) return function(r, law, value, ctx, player, ...)
        local s, why = orig(r, law, value, ctx, player, ...)
        if IC.on() and type(r) == "table" and r.uid ~= nil and type(s) == "number" then
            local d, w = IC.voteBend(tostring(r.uid), law, value)
            if d ~= 0 then s = s + d; if w and math.abs(d) >= math.abs(s - d) then why = w end end
        end
        return s, why
    end end) and ok
    if not IC._mood then IC._mood = true; K.addMood(function(uid) return IC.mood(uid) end) end
    if not IC._hourly then IC._hourly = true; K.hourly("ALifeIdeasCamp", function(p, h) IC.day(p or IC.player(), hours()) end) end
    local T = ALifeTrade
    if type(T) == "table" and type(T.onLeg) == "table" and not T._ideasCampLeg then
        T._ideasCampLeg = true
        T.onLeg[#T.onLeg + 1] = function(run, leg) pcall(IC.onLeg, run, leg) end
    end
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeIdeasCamp")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": your residents carry ideas " .. (IC.on() and "on" or "off") .. " (votes, mood, asks at "
                .. BR.num("ideaCampAsk") .. "), never who leads")
        end)
    end
end
return IC
