-- A-Life NPC Overhaul pre-1.0: BRAIN 6, MAKING IT SEEN (docs/PLAN-BRAIN-6.md V1, V2.5 data, V2.9). World side.
--  * the AI's picture of a group member: what the group believes, what they themselves believe (their nature + what
--    they carry), and the latest case worth talking about (M.nbExtras: goals.today + events)
--  * members grumble about beliefs they don't share (BR.mutter: the same shape as the stance grumbles)
--  * talk (V2.9): "what do you believe" / "what does your group believe" / "what do you do with thieves" / "what
--    happened to <name>": AI on = their own words from that context; AI off = stock lines from the same data. Every
--    answer puts what you learned on your World map (talking is a source).
--  * your residents talk about big news (one line, when someone is near enough to hear it)
--  * the Work tab's "What we believe" page (V2.5): view "icBeliefs" = each resident's ideas in words and the laws
--    they'd change; "Put it to a vote" uses ALifeDemocracy's existing ALifeCmd "demVote".
-- No numbers (rule 6).
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
pcall(require, "ALifeNPCOverhaul/ALifeBrainLaw")
pcall(require, "ALifeNPCOverhaul/ALifeIdeasCamp")
pcall(require, "ALifeNPCOverhaul/ALifeRemote")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.ideasOf) ~= "function" then return end
local fn, hours = BR.fn, BR.hours
local TAG = "[ALifeBrainIdeasWords]"
BR.wordStats = BR.wordStats or { asked = 0, stock = 0, mutters = 0, news = 0 }
local WS = BR.wordStats

-- a person's own beliefs: what they carry, else their strongest leans
function BR.personBeliefs(uid, n)
    local out = {}
    for _, t in ipairs(BR.carried(uid)) do if BR.tenetOk(t) and #out < (n or 2) then out[#out + 1] = t end end
    if #out == 0 then
        local rows = {}
        for _, t in ipairs(BR.TENET_ORDER) do if BR.tenetOk(t) then local v = BR.lean(uid, t); if v >= 0.5 then rows[#rows + 1] = { t = t, v = v } end end end
        table.sort(rows, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.t < b.t end)
        for _, r in ipairs(rows) do if #out < (n or 2) then out[#out + 1] = r.t end end
    end
    return out
end
-- a member against one of the group's strong beliefs: their grumble (the belief they hold instead, in their words)
function BR.ideaMutter(b, uid, h)
    if not BR.ideasOn() or type(b) ~= "table" or type(b.brain) ~= "table" or type(b.brain.ideas) ~= "table" then return nil end
    for _, t in ipairs(BR.topTenets(b, 3)) do
        local opp = BR.TENETS[t].pair
        if BR.lean(uid, opp) - BR.lean(uid, t) >= 0.5 and BR.roll(tostring(uid) .. "#imut" .. t .. math.floor(h / 24)) < 0.35 then
            WS.mutters = WS.mutters + 1
            return BR.tenetSay(opp)
        end
    end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- V2.9 talk
----------------------------------------------------------------------------------------------------------------
BR.TALK_ASK = {
    { k = "group", w = { "what does your group believe", "what do you people believe", "what do you all believe", "what's your group about", "what are you people about" } },
    { k = "self", w = { "what do you believe", "what do you think is right" } },
    { k = "law", w = { "what do you do with thieves", "what happens to thieves", "what do you do to thieves", "what are your rules", "what's the law here" } },
    { k = "who", w = { "what happened to " } },
}
local function has(low, list) for _, w in ipairs(list) do local i = string.find(low, w, 1, true); if i then return w, i end end return nil end
function BR.talkKind(text)
    local low = " " .. string.lower(tostring(text or "")) .. " "
    for _, row in ipairs(BR.TALK_ASK) do
        local w, i = has(low, row.w)
        if w then
            if row.k == "who" then local name = string.match(string.sub(low, i + #w), "^(%a+)"); return "who", name end
            return row.k
        end
    end
    return nil
end
-- the answer (stock), and what it teaches your map
function BR.talkAnswer(b, uid, kind, name, h)
    h = h or hours()
    if kind == "group" then
        local top = BR.topTenets(b, 2)
        if #top == 0 then return "We don't sit around talking about it. We get by." end
        local parts = {}
        for _, t in ipairs(top) do parts[#parts + 1] = BR.tenetBelief(t) end
        return "Here? We believe " .. table.concat(parts, ", and that ") .. ".", "ways"
    elseif kind == "self" then
        local mine = BR.personBeliefs(uid, 1)
        if mine[1] then return BR.tenetSay(mine[1]), "self" end
        return "I believe in getting through the day."
    elseif kind == "law" then
        local g = BR.lawGossip and BR.lawGossip(b, h) or nil
        local cue = BR.lawCue and BR.lawCue(b, h) or nil
        if g then return g, "case" end
        if cue == "Hard on thieves" then return "Take from us and you'll wish you hadn't.", "case" end
        if cue == "Quick to forgive" then return "Everybody gets a second chance here. Most of us needed one.", "case" end
        return "Don't take what isn't yours and we'll get along."
    elseif kind == "who" and name then
        local L = type(b.brain) == "table" and b.brain.law or nil
        for i = #((type(L) == "table" and L.log) or {}), 1, -1 do
            local e = L.log[i]
            if string.lower(tostring(e.accN or "")) == name or string.lower(tostring(e.whoN or "")) == name then
                local what = BR.crimeWords(e)
                if e.out then return "Turned out it wasn't " .. tostring(e.accN) .. ". It was " .. tostring(e.whoN) .. ". We got it wrong.", "case" end
                local v = BR.VERDICT_WORDS[e.v] or "dealt with it"
                return "They said " .. tostring(e.accN) .. " was " .. what .. ". We " .. v .. ".", "case"
            end
        end
        local ex = BR.lawStore and BR.lawStore().exiles or {}
        for _, x in pairs(ex) do
            if string.lower(tostring(x.n or "")) == name and x.from == b.id then return tostring(x.n) .. "? Gone. We threw them out.", "case" end
        end
        return nil
    end
    return nil
end
function BR.onIdeaWords(player, text, loud, hearers)
    if not BR.ideasOn() or type(text) ~= "string" then return end
    local l = type(hearers) == "table" and hearers[1] or nil
    if l == nil or type(l.record) ~= "table" then return end
    local kind, name = BR.talkKind(text)
    if kind == nil then return end
    local b = fn(M, "nbOfMember") and M.nbOfMember(l.record) or nil
    if b == nil or b.isCamp then return end
    WS.asked = WS.asked + 1
    local uid = tostring(l.record.uid)
    local line, learned = BR.talkAnswer(b, uid, kind, name, hours())
    -- your map learns it (talking is a source; straight onto your map, the camp hears when you're back)
    local WI = ALifeWorldMapIdeas
    local WL = ALifeWorldMap
    if learned and type(WI) == "table" and type(WL) == "table" and fn(WL, "mine") then
        pcall(function()
            local by = K.first(uid)
            if learned == "ways" then
                local t, top = WI.waysText(b, 2)
                if t then local f = WL.mine(player, { id = "ways:" .. tostring(b.id), k = "ways", g = b.id, x = b.x + 6, y = b.y - 6, t = t, src = "told", by = by }); if f then f.wl = top end end
            elseif learned == "case" and line then
                WL.mine(player, { id = "case:" .. tostring(b.id), k = "case", g = b.id, x = b.x + 6, y = b.y + 6, t = line, src = "told", by = by })
            end
        end)
    end
    -- AI off: say it (AI on: the AI answers from the same context, BR.why + nbExtras)
    if line and not (fn(M, "bridgeAlive") and M.bridgeAlive(type(getTimestampMs) == "function" and getTimestampMs() or 0)) and fn(M, "say") and l.shell then
        WS.stock = WS.stock + 1
        pcall(M.say, l.shell, player, line, { record = l.record })
    end
end

----------------------------------------------------------------------------------------------------------------
-- V2.5 data: what your people believe, the laws they'd change
----------------------------------------------------------------------------------------------------------------
BR.PERSON_THINKS = { share = "thinks the food should be shared", own = "thinks what you find is yours", takein = "wants the door open to people in need",
    trouble = "doesn't trust strangers", strong = "thinks someone strong should call the shots", say = "wants everyone to have a say",
    mercy = "believes in mercy", blood = "thinks blood pays for blood", faith = "keeps the faith", us = "has no time for preachers",
    roots = "wants to dig in and stay", move = "thinks staying put gets you killed", anyone = "would trade with anyone", ours = "would keep to our own",
    free = "won't stand for chains", taken = "thinks captives should work", coming = "believes help is coming", nobody = "knows nobody's coming" }
function BR.viewBeliefs(player)
    local IC = ALifeIdeasCamp
    if type(IC) ~= "table" or not IC.on() then return { { k = "off" } } end
    local base = IC.base(player)
    local people = IC.residents(base)
    local laws = IC.laws(base)
    local out = {}
    for _, r in ipairs(people) do
        local uid = tostring(r.uid)
        local ideas = IC.ideasOf(uid)
        local words, would = {}, {}
        for _, t in ipairs(ideas) do words[#words + 1] = BR.PERSON_THINKS[t] or t end
        for _, t in ipairs(ideas) do
            for _, p in ipairs(IC.PULL[t] or {}) do
                if p[3] >= 8 and not IC.inForce(laws, p[1], p[2]) and fn(ALifeDemocracy, "lawWords") then would[#would + 1] = ALifeDemocracy.lawWords(p[1], p[2]) end
            end
        end
        out[#out + 1] = { k = "p", uid = uid, name = K.first(uid), says = #words > 0 and table.concat(words, ", and ") or nil, would = #would > 0 and table.concat(would, "; ") or nil,
            t = #ideas > 0 and table.concat(ideas, ",") or nil, tw = #ideas > 0 and BR.tenetBelief(ideas[1]) or nil }
        if #out >= 30 then break end
    end
    -- every law someone wants, most wanted first
    local tally = {}
    for _, r in ipairs(people) do
        for _, t in ipairs(IC.ideasOf(tostring(r.uid))) do
            for _, p in ipairs(IC.PULL[t] or {}) do
                if p[3] >= 8 and not IC.inForce(laws, p[1], p[2]) then
                    local key = p[1] .. ":" .. p[2]
                    tally[key] = tally[key] or { k = "law", law = p[1], value = p[2], n = 0 }
                    tally[key].n = tally[key].n + 1
                end
            end
        end
    end
    local rows = {}
    for _, x in pairs(tally) do
        x.words = fn(ALifeDemocracy, "lawWords") and ALifeDemocracy.lawWords(x.law, x.value) or (x.law .. " " .. x.value)
        x.who = fn(ALifeDemocracy, "words") and ALifeDemocracy.words(x.n, #people) or nil
        x.n = nil
        rows[#rows + 1] = x
    end
    table.sort(rows, function(a, b) return tostring(a.words) < tostring(b.words) end)
    for _, x in ipairs(rows) do out[#out + 1] = x end
    return out
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    -- the AI's picture of a member
    K.wrap(M, "nbExtras", "IdeasExtras", function(orig) return function(req, player, listener, now, ...)
        local r = orig(req, player, listener, now, ...)
        if BR.ideasOn() and type(req) == "table" and type(req.npcBase) == "table" and type(listener) == "table" and type(listener.record) == "table" then
            pcall(function()
                local b = M.nbOfMember(listener.record)
                if b == nil or not BR.runs(b) then return end
                local uid = tostring(listener.record.uid)
                local parts = {}
                local top = BR.topTenets(b, 2)
                if #top > 0 then
                    local g = {}
                    for _, t in ipairs(top) do g[#g + 1] = BR.tenetBelief(t) end
                    parts[#parts + 1] = "your group believes " .. table.concat(g, ", and ")
                end
                local mine = BR.personBeliefs(uid, 2)
                if #mine > 0 then
                    local g = {}
                    for _, t in ipairs(mine) do g[#g + 1] = BR.tenetBelief(t) end
                    parts[#parts + 1] = "you yourself believe " .. table.concat(g, ", and ")
                end
                local row = BR.carryRow(uid)
                if row and row.why == "exiled" and row.fromN then parts[#parts + 1] = "you were thrown out of " .. tostring(row.fromN) end
                if #parts > 0 then
                    req.npcBase.goals = type(req.npcBase.goals) == "table" and req.npcBase.goals or {}
                    req.npcBase.goals.today = (req.npcBase.goals.today and (tostring(req.npcBase.goals.today) .. "; ") or "") .. table.concat(parts, "; ")
                end
                local gossip = BR.lawGossip and BR.lawGossip(b, hours()) or nil
                if gossip then
                    req.npcBase.events = type(req.npcBase.events) == "table" and req.npcBase.events or {}
                    table.insert(req.npcBase.events, 1, gossip)
                    while #req.npcBase.events > 3 do table.remove(req.npcBase.events) end
                end
            end)
        end
        return r
    end end)
    -- belief grumbles ride the stance grumbles
    K.wrap(BR, "mutter", "IdeasMutter", function(orig) return function(b, uid, h, ...)
        local m = orig(b, uid, h, ...)
        if m == nil and BR.ideasOn() then local ok, x = pcall(BR.ideaMutter, b, uid, h or hours()); if ok then m = x end end
        return m
    end end)
    -- your people talk about big news (law, purges, ways changing) when someone's near to hear it
    K.wrap(BR, "worldAdd", "IdeasCampNews", function(orig) return function(ev, ...)
        local e = orig(ev, ...)
        if e and BR.ideasOn() and type(ev) == "table" and (ev.k == "law" or ev.k == "purge" or ev.k == "ways") then
            pcall(function()
                local IC = ALifeIdeasCamp
                if type(IC) ~= "table" or not IC.on() or not (type(ALifeWorldMap) == "table" and ALifeWorldMap.heard(e.x, e.y)) then return end
                local people = IC.residents(IC.base())
                if #people == 0 then return end
                local r = people[1 + BR.hash(tostring(e.id)) % #people]
                local uid = tostring(r.uid)
                local mine = IC.ideasOf(uid)
                local line = ev.k == "ways" and "Heard " .. string.lower(string.sub(ev.text, 1, 1)) .. string.sub(ev.text, 2) .. ". Times change people."
                    or ((ev.k == "purge" or string.find(ev.text, "to death", 1, true)) and "Did you hear what they did over there? " .. ev.text .. "." or "Word is " .. ev.text .. ".")
                for _, t in ipairs(mine) do if t == "mercy" and (ev.k == "purge" or string.find(ev.text, "to death", 1, true)) then line = "They killed one of their own over it. I don't care what they did - that's not right." end end
                K.say(uid, line)
                WS.news = WS.news + 1
            end)
        end
        return e
    end end)
    -- V2.7: a word tag on the hover line for an exile you know of ("Thrown out of Mill Farm"), never a stranger's secret
    local U = ALifeCues
    if type(U) == "table" then
        K.wrap(U, "facts", "IdeasHoverFacts", function(orig) return function(player, uid, ...)
            local f, why = orig(player, uid, ...)
            if type(f) == "table" and BR.ideasOn() and BR.lawStore then
                local ex = BR.lawStore().exiles[tostring(uid)]
                local WI = ALifeWorldMapIdeas
                local known = type(ex) == "table" and (ex.takenBy == "you" or (type(WI) == "table" and WI.store().opps["exile:" .. tostring(uid)] ~= nil))
                if known then f.tag = string.sub("Thrown out of " .. tostring(ex.fromN or "their group"), 1, 60) end
            end
            return f, why
        end end)
        K.wrap(U, "lines", "IdeasHoverLines", function(orig) return function(f, ...)
            local out, tone = orig(f, ...)
            if type(f) == "table" and type(f.tag) == "string" and type(out) == "table" and #out < 2 then out[#out + 1] = f.tag .. "." end
            return out, tone
        end end)
    end
    if type(M.playerWordHooks) == "table" and not BR._ideaWordsHooked then
        BR._ideaWordsHooked = true
        table.insert(M.playerWordHooks, function(player, text, loud, hearers) pcall(BR.onIdeaWords, player, text, loud, hearers) end)
    end
    local R = ALifeRemote
    if type(R) == "table" and fn(R, "view") and not BR._beliefView then
        BR._beliefView = true
        R.view("icBeliefs", function(p) return BR.viewBeliefs(p) end, {})
    end
    return true
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainIdeasWords")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": beliefs in talk, the AI's picture, the World map and the Work tab")
        end)
    end
end
