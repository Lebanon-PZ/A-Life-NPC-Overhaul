-- A-Life NPC Overhaul: the visit's QUESTIONS (docs/PLAN-VISIT.md V3, G10-G12). Each is about a real thing and tagged
-- with its topic (Safety / Food / Rules / People / Work). The ask opens on A-Life's answer strip (client:
-- ALifeVisitUI); a typed line is read too (keywords, AI optional). Which answer is a lie is worked out at ask time.
require "ALifeNPCOverhaul/ALifeVisit"
local Events = ALifeSide.hooks("world", "ALifeVisitTalk")
local V = ALifeVisit
local fn = V.fn
local TAG = "[ALifeVisitTalk]"

V.TOPICS = { "Safety", "Food", "Rules", "People", "Work" }

----------------------------------------------------------------------------------------------------------------
-- what is really true right now
----------------------------------------------------------------------------------------------------------------
V.truth = V.truth or {}
function V.truth.food(base)
    local R = V.J() and V.J().Residents
    local n = nil
    pcall(function() n = tonumber(R.stores.foodCount(base).items) end)
    local heads = 1
    pcall(function() heads = math.max(1, R.headcount(base.id)) end)
    if n == nil then return nil end
    return n >= heads * 3
end
-- walls: one flood look per visit, remembered on the row
function V.truth.walls(base, v)
    if v ~= nil and v.walls ~= nil then return v.walls == "closed" end
    local r = nil
    if fn(ALifeStewardWalls, "look") then pcall(function() r = ALifeStewardWalls.look(base) end) end
    local word = (r == "closed") and "closed" or (type(r) == "table" and "gaps") or (r == "open" and "open") or nil
    if v ~= nil then v.walls = word end
    if word == nil or word == "partial" then return nil end
    return word == "closed"
end
function V.truth.guard(base)
    local n = 0
    for _, r in ipairs(V.residentsAt(base)) do
        local j = nil
        if fn(ALifeWork, "current") then pcall(function() j = ALifeWork.current(tostring(r.uid)) end) end
        if j == "guard" then n = n + 1 end
    end
    return n > 0, n
end
function V.heads(base)
    local n = 0
    local R = V.J() and V.J().Residents
    pcall(function() n = R.headcount(base.id) end)
    return tonumber(n) or 0
end
-- someone living there holds a grudge against you
function V.grudgeHolder(base)
    local M = ALifeLLMTalk
    if not fn(M, "grudgeOf") then return false end
    for _, r in ipairs(V.residentsAt(base)) do
        local ok, g = pcall(M.grudgeOf, tostring(r.uid))
        if ok and g ~= nil then return true end
    end
    return false
end
-- "a place with people who all get on"
function V.truth.people(base)
    return V.heads(base) >= 3 and not V.grudgeHolder(base)
end
-- "no watch for you": for a visitor, nobody there stands watch; once they live there, they were never put on it
function V.truth.work(base, v)
    if v ~= nil and v.check then
        local j = nil
        if fn(ALifeWork, "current") then pcall(function() j = ALifeWork.current(tostring(v.uid)) end) end
        return j ~= "guard"
    end
    return not V.truth.guard(base)
end
-- the dead killed round your base, today and yesterday
function V.killsLately()
    local k = V.bucket("visitKills")
    local day = math.floor(V.hours() / 24)
    if k.day == day then return (k.n or 0) + (k.prev or 0) end
    if k.day == day - 1 then return k.n or 0 end
    return 0
end
-- not what the rosy answer claims, but not bad either
V.okAnyway = {
    walls = function(base) return V.truth.guard(base) == true and V.killsLately() < V.num("visitKillsBusy") end,
    food = function(base)
        local SF, n = ALifeStewardFarm, 0
        if fn(SF, "data") then pcall(function() for _, t in ipairs(SF.data(base.id).tiles) do if t.state == "done" then n = n + 1 end end end) end
        return n >= 3
    end,
    people = function(base) return V.heads(base) >= 3 end,
}
-- are the camp's laws against what this person believes? true = fine, false = a clash
function V.truth.rules(base, v)
    if not (fn(ALifeIdeasCamp, "mood") and fn(ALifeIdeasCamp, "laws")) then return true end
    local m = nil
    pcall(function() m = ALifeIdeasCamp.mood(tostring(v.uid), ALifeIdeasCamp.laws(base)) end)
    return (tonumber(m) or 0) >= 0
end

-- question lines: { good = state is good, bad = state is not }. answers: true / rosy / blunt, each a plain line
V.Q = {
    Safety = { q = { "How safe is it here, really?", "What happens when the dead come?" },
        key = "walls", rosyWords = { "walled", "safe", "secure", "nothing gets in", "solid" },
        good = { honest = "Walled all the way round. We keep an eye out.", rosy = "Nothing gets in here. Nothing.", blunt = "Safe enough. Nowhere's safe." },
        mid = { honest = "No full wall, but someone's always watching.", rosy = "We're walled in tight.", blunt = "Safe enough if you stay awake." },
        bad = { honest = "There are gaps. We're working on it.", rosy = "We're walled in tight.", blunt = "No. Not yet." } },
    Food = { q = { "Is there food enough for one more?", "What do you people eat?" },
        key = "food", rosyWords = { "plenty", "lots", "full", "more than enough", "stocked" },
        good = { honest = "We've got a store of it. Enough for now.", rosy = "Plenty. More than we can eat.", blunt = "There's food. Don't waste it." },
        mid = { honest = "Shelves are thin, but there's food in the ground.", rosy = "Plenty. You won't go hungry.", blunt = "It's growing. Help or wait." },
        bad = { honest = "It's thin. Real thin.", rosy = "Plenty. You won't go hungry.", blunt = "Not enough. You'd be one more mouth." } },
    Rules = { q = { "What are the rules here?", "What gets you thrown out?" },
        key = "rules", rosyWords = { "fair", "free", "anything", "no rules", "your own way" },
        good = { honest = "Pull your weight and don't take what isn't yours.", rosy = "It's all very fair here. You'll like it.", blunt = "My place. My rules." },
        bad = { honest = "Some won't sit well with you. That's how it is.", rosy = "Live how you like. Nobody minds.", blunt = "You'll follow them or leave." } },
    People = { q = { "Who else lives here?", "How many of you are there?" },
        key = "people", rosyWords = { "lots of people", "big family", "many", "a whole crowd" },
        good = { honest = "A fair few. Good people, mostly.", rosy = "Everyone gets on. Never a cross word.", blunt = "Enough. You'll meet them." },
        mid = { honest = "A fair few. Not all of them are happy with me.", rosy = "Everyone gets on. Never a cross word.", blunt = "Enough. Some grumble." },
        bad = { honest = "Not many. It's a small place.", rosy = "Loads of us. Never lonely.", blunt = "Few. That's why you're being asked." } },
    Work = { q = { "Do I have to stand guard?", "What would I be doing?" },
        key = "work", rosyWords = { "no guard", "rest", "easy", "take it easy", "whatever you like" },
        good = { honest = "Chores, mostly. Nobody stands watch yet.", rosy = "Put your feet up. No watch for you.", blunt = "Whatever needs doing. Don't ask twice." },
        bad = { honest = "We all take a turn on watch, and the chores.", rosy = "Easy days. No watch for you.", blunt = "You work or you don't eat." } },
}
V.EXILE_Q = "Would you take someone who was thrown out of their last place?"
V.EXILE_A = { honest = "Depends what they did. Tell me.", rosy = "Course. Everyone's welcome.", blunt = "Not if they're trouble." }

-- scouts only ask where the soft spots are
V.SCOUT_Q = {
    Safety = { "How many on watch at night?", "Where do you keep the guns?", "Which way is the gate?" },
    People = { "How many of you sleep here?", "Who's on when it's dark?" },
}

function V.askState(base, v, topic)
    local key = V.Q[topic].key
    local t = V.truth[key]
    if t == nil then return true end
    local ok, state = pcall(t, base, v)
    if not ok or state == nil then return nil end
    return state
end

local function alreadyAsked(v, topic) return v.asked ~= nil and v.asked[topic] == true end

-- put a question (topic) to the player. false = not now.
function V.ask(v, record, player, base, topic)
    if player == nil or V.Q[topic] == nil then return false end
    if v.q ~= nil or alreadyAsked(v, topic) then return false end
    if (v.nAsked or 0) >= V.num("visitQuestions") then return false end
    -- G21: one visit in the asking at a time
    for _, o in pairs(V.visits()) do if o ~= v and o.q ~= nil then return false end end
    local good = V.askState(base, v, topic)
    if good == nil then return false end
    local key = V.Q[topic].key
    local mid = false
    if not good and V.okAnyway[key] ~= nil then local ok, yes = pcall(V.okAnyway[key], base); mid = ok and yes == true end
    local set = V.Q[topic][(good and "good") or (mid and "mid") or "bad"]
    if topic == "People" and good then -- who leads
        local lead = V.lieutenants()[1]
        local r = lead and V.rec(lead) or nil
        set = { honest = (r and (V.first(r) .. " runs the place when I'm out.") or "I run the place.") .. " Good people, mostly.",
            rosy = set.rosy, blunt = set.blunt }
    end
    local text = V.pick(V.Q[topic].q)
    if v.scout ~= nil and V.SCOUT_Q[topic] then text = V.pick(V.SCOUT_Q[topic]) end
    local options = {
        { id = "honest", label = set.honest, tone = "normal" },
        { id = "rosy", label = set.rosy, tone = "normal" },
        { id = "blunt", label = set.blunt, tone = "normal" },
    }
    if topic == "Rules" and v.exile then
        text, set, options = V.EXILE_Q, V.EXILE_A, { { id = "honest", label = V.EXILE_A.honest, tone = "normal" },
            { id = "rosy", label = V.EXILE_A.rosy, tone = "normal" }, { id = "blunt", label = V.EXILE_A.blunt, tone = "normal" } }
    end
    v.asked = v.asked or {}
    v.asked[topic] = true
    v.nAsked = (v.nAsked or 0) + 1
    v.qn = (v.qn or 0) + 1
    local id = "VISIT#" .. tostring(v.uid) .. "#" .. tostring(v.qn)
    v.q = { id = id, topic = topic, good = good, mid = mid or nil, untilH = V.askUntilH(), exile = (topic == "Rules" and v.exile) or nil,
        text = text, options = options }
    V.sendQ(v, record, player)
    V.say(v.uid, text, player)
    return true
end
-- sec: given when a question is put back on screen after a load (the time left); nil = a fresh full window
function V.sendQ(v, record, player, sec)
    local q = v.q
    if q == nil then return end
    local opts = {}
    for i, o in ipairs(q.options) do opts[i] = { id = o.id, label = o.label, tone = o.tone } end
    if sec == nil then q.untilH, q.untilMs = V.askUntilH(), nil end
    V.markOpen(q.id, player)
    ALifeCmd.reply(player, "visitAskOpen", { id = q.id, uid = tostring(v.uid), name = V.name(record), topic = q.topic, kind = "callout",
        text = q.text, options = opts, seconds = sec or V.num("visitAskSec"), autoOpen = true })
end
-- after a load (or when the owner comes online): every question still open goes back on their screen, once per session,
-- with the time it has left (a question from an old save, which has no game-time deadline, gets a fresh full window).
-- Runs from V.step: once a game minute per open visit; a few field checks, and one reply when something is due.
function V.reopen(v, record, base)
    local player = V.ownerOnline(v, base)
    if player == nil then return end -- the owner is offline: it stays open; checked again next minute
    local function left(ask)
        if V.askExpired(ask) then return nil end -- timing out this minute anyway
        return math.max(5, math.floor(V.gameHoursToSec(ask.untilH - V.hours())))
    end
    local q = v.q
    if q ~= nil and not V.opened[V.openedKey(q.id, player)] then
        local sec = left(q)
        if sec ~= nil then V.sendQ(v, record, player, sec) end
    end
    local a = v.spotAsk
    if a ~= nil and not V.opened[V.openedKey(a.id, player)] then
        local sec = left(a)
        if sec ~= nil then
            V.markOpen(a.id, player)
            ALifeCmd.reply(player, "visitAskOpen", { id = a.id, uid = tostring(v.uid), name = V.name(record), topic = "Caught", kind = "callout",
                text = a.text or "They were caught looking around.", options = V.SPOT_OPTIONS, seconds = sec, autoOpen = true })
        end
    end
    local t = v.termsAsk
    if t ~= nil and not V.opened[V.openedKey(t.id, player)] then
        local sec = left(t)
        if sec ~= nil then
            V.markOpen(t.id, player)
            ALifeCmd.reply(player, "visitAskOpen", { id = t.id, uid = tostring(v.uid), name = V.name(record), topic = "Terms", kind = "callout",
                text = t.text or "", options = V.TERMS_OPTIONS, seconds = sec, autoOpen = true })
        end
    end
end

-- how an answer lands
function V.judge(v, record, player, option)
    local q = v.q
    if q == nil then return false end
    v.q = nil
    local good = q.good
    local move, cause
    if option == "honest" then
        move = (good and 5) or (q.mid and 3) or -1
        cause = (good or q.mid) and ("what you said about " .. string.lower(q.topic)) or nil
    elseif option == "rosy" then
        move = good and 4 or 4
        cause = "what you said about " .. string.lower(q.topic)
        if not good and not q.exile then -- a lie, kept to be checked (G13)
            v.claims = v.claims or {}
            v.claims[#v.claims + 1] = { topic = q.topic, h = V.hours() }
        end
    elseif option == "blunt" then
        local temper = ""
        pcall(function() temper = tostring(ProjectALife.Speech.contextFor(record, player).temperament or "") end)
        move = (temper == "veteran" or temper == "predator") and 3 or ((good or q.mid) and 2 or -3)
        cause = move > 0 and "your plain talk" or "how you said it"
    else
        move, cause = -2, "being dodged"
    end
    if q.topic == "Rules" and not good and option == "honest" then move, cause = -4, "your rules" end
    V.move(v, "answers", move, cause)
    return true
end

-- strip / typed answers come back here (server side)
function V.answer(player, id, option)
    if type(id) ~= "string" or type(option) ~= "string" then return false end
    local uid = string.match(id, "^VISIT#(.-)#%d+$")
    if uid == nil then return false end
    local v = V.visits()[uid]
    if v == nil then return false end
    -- only the visit's owner (or someone who can manage its base) answers; the question stays open for them
    local open = (v.spotAsk ~= nil and v.spotAsk.id == id) or (v.termsAsk ~= nil and v.termsAsk.id == id) or (v.q ~= nil and v.q.id == id)
    if open and not V.canAnswer(player, v) then
        V.tell(player, "That's for " .. tostring(v.key or "the owner") .. " to answer.")
        return false
    end
    if v.spotAsk ~= nil and v.spotAsk.id == id then
        if fn(V, "spotAnswer") then return V.spotAnswer(v, player, option) end
        return false
    end
    if v.termsAsk ~= nil and v.termsAsk.id == id then
        if fn(V, "termsAnswer") then return V.termsAnswer(v, player, option) end
        return false
    end
    if v.q == nil or v.q.id ~= id then return false end
    local base = V.base(v)
    if base == nil then return false end
    local ok = false
    for _, o in ipairs(v.q.options) do if o.id == option then ok = true end end
    if not ok then return false end
    return V.judge(v, V.rec(uid), player, option)
end

-- a typed line near someone with an open question
local function has(t, words)
    for _, w in ipairs(words) do if string.find(t, w, 1, true) then return true end end
    return false
end
V.HONEST_WORDS = { "not much", "not enough", "thin", "low", "gaps", "working on", "some", "depends", "pull your weight", "turn on watch" }
V.BLUNT_WORDS = { "deal with it", "or leave", "no.", "my rules", "no choice", "tough" }
function V.readLine(topic, text)
    local t = " " .. string.lower(tostring(text or "")) .. " "
    if has(t, V.BLUNT_WORDS) then return "blunt" end
    local q = V.Q[topic]
    if q ~= nil and has(t, q.rosyWords) then return "rosy" end
    if has(t, V.HONEST_WORDS) then return "honest" end
    if string.find(t, " yes ", 1, true) or string.find(t, " yeah ", 1, true) or string.find(t, " we ", 1, true) then return "honest" end
    return nil
end
function V.typed(player, text)
    if type(text) ~= "string" or text == "" then return false end
    local px, py = nil, nil
    pcall(function() px, py = player:getX(), player:getY() end)
    if px == nil then return false end
    local best, bd = nil, 15 * 15
    for _, v in pairs(V.visits()) do
        if v.q ~= nil then
            local x, y = V.posOf(v.uid)
            if x ~= nil and (x - px) ^ 2 + (y - py) ^ 2 < bd then best, bd = v, (x - px) ^ 2 + (y - py) ^ 2 end
        end
    end
    if best == nil then return false end
    local q = best.q
    local kind = V.readLine(q.topic, text)
    if kind == nil then return false end -- said something else: the strip stays open
    best.lastQ = { q = q.text, at = V.ms() }
    V.judge(best, V.rec(best.uid), player, kind)
    ALifeCmd.reply(player, "visitAskClose", { id = q.id })
    return true
end

-- each game minute while visiting: a timed-out question, or a prompt
V.tickers[#V.tickers + 1] = function(v, record, player, base, h)
    if v.q ~= nil then
        if V.askExpired(v.q) then
            local id = v.q.id
            V.judge(v, record, player, "none")
            ALifeCmd.reply(player, "visitAskClose", { id = id })
        end
        return
    end
    if v.parked ~= nil then
        v.parked = nil
        if v.heldQ ~= nil then v.q, v.heldQ = v.heldQ, nil; V.sendQ(v, record, player) end
        return
    end
    -- nothing seen prompted one: their own worry, once they've been here a while
    if (v.nAsked or 0) < V.num("visitQuestions") and h - (v.lastPromptH or v.arrivedH) >= 0.2 then
        v.lastPromptH = h
        local order = V.worries(v, record)
        for _, t in ipairs(order) do if V.ask(v, record, player, base, t) then return end end
    end
end

-- what they care about first, from their real state
function V.worries(v, record)
    if v.scout ~= nil then return { "Safety", "People" } end
    local needs = {}
    pcall(function() needs = V.J().Needs.needs(record.memory) or {} end)
    local out = {}
    local function put(t) for _, x in ipairs(out) do if x == t then return end end out[#out + 1] = t end
    if (tonumber(needs.hunger) or 0) >= 40 or (tonumber(needs.thirst) or 0) >= 40 then put("Food") end
    local hp = tonumber(record.memory and record.memory.health) or 100
    if hp <= 1.5 then hp = hp * 100 end
    if hp < 60 then put("Safety") end
    local temper = "" -- who they are, after what they need
    local who = V.ownerOnline(v)
    if who ~= nil then pcall(function() temper = tostring(ProjectALife.Speech.contextFor(record, who).temperament or "") end) end
    if temper == "veteran" or temper == "predator" then put("Work"); put("Rules") elseif temper == "fresh" then put("Safety"); put("People") end
    for _, t in ipairs({ "Rules", "People", "Work", "Safety", "Food" }) do put(t) end
    return out
end

if fn(ALifeCmd, "onServer") then
    ALifeCmd.onServer("visitAnswer", function(player, a)
        if type(a) ~= "table" then return end
        V.answer(player, a.id, a.option)
    end)
    -- a real stand-off took the strip: park the question, ask again later
    ALifeCmd.onServer("visitPark", function(player, a)
        if type(a) ~= "table" or type(a.id) ~= "string" then return end
        local uid = string.match(a.id, "^VISIT#(.-)#%d+$")
        local v = uid and V.visits()[uid] or nil
        if v ~= nil and v.q ~= nil and v.q.id == a.id then v.heldQ, v.q, v.parked = v.q, nil, true end
    end)
end

-- typed lines are read before A-Life picks who answers; they still go to them (AI reply knows what was asked)
function V.wrapTalk()
    local Talk = ProjectALife and ProjectALife.Talk
    if Talk == nil or type(Talk.onPlayerText) ~= "function" or V._talk then return end
    V._talk = true
    local orig = Talk.onPlayerText
    Talk.onPlayerText = function(player, text, loud, ...)
        if V.on() then
            if fn(V, "confrontSaid") and V.confrontSaid(text) then
                local ok, done = pcall(V.confrontTyped, player)
                if ok and done then return true, "visit" end
            end
            pcall(V.typed, player, text)
        end
        return orig(player, text, loud, ...)
    end
end
do
    local M = ALifeLLMTalk
    if type(M) == "table" and type(M.requestExtras) == "table" and not V._extra then
        V._extra = true
        table.insert(M.requestExtras, function(req, player, listener)
            local uid = listener and listener.record and tostring(listener.record.uid)
            local v = uid and V.visits()[uid] or nil
            if v ~= nil and v.lastQ ~= nil and V.ms() - v.lastQ.at < 20000 then
                req.answering = { q = v.lastQ.q, ago = math.floor((V.ms() - v.lastQ.at) / 1000) }
                v.lastQ = nil
                if ALifeAskBack ~= nil and ALifeAskBack.open ~= nil then ALifeAskBack.open[uid] = nil end
            end
        end)
    end
end
if Events ~= nil and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(V.wrapTalk) end) end
print(TAG .. " loaded")
return V
