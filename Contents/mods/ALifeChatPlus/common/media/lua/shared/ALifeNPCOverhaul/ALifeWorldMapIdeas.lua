-- A-Life NPC Overhaul pre-1.0: BRAIN 6 ON THE WORLD MAP (docs/PLAN-BRAIN-6.md V2.1, V2.2, V2.6, V2.10). World side.
--  V2.1 two new fact kinds in the ledger (ALifeWorldMap W1), past tense with a source like the others:
--       ways:<group>  "They say nobody owns food there" (what they believe, as heard)
--       case:<group>  "Threw Dale out last week" (their law, as heard)
--       Fed by what already reaches your camp: your scouts (sharp: both beliefs + their law), traders and visitors,
--       radio rumour, an exile you take in, the world chronicle lines your camp hears (exiles, purges, executions).
--       The group card gets "What they believe" and "Their law" lines (c.wy / c.lw); they never crowd the event lines.
--  V2.2 opportunities (kind "chance" on the map): an exile on the road; a group about to split over a belief (a card:
--       the rebels ask for your backing); someone wrongly blamed (a detective job: search where the clue points, then
--       bring proof to their leader: ALifeCmd "oppClear" { id, step = "search" | "clear" }).
--  V2.6 the belief layer: one small mark per group you've heard the ways of ("They share", "Hard rule" ...).
--  V2.10 Kingmaker row: who you back, the two strongest as heard (view "wlKm"); Stop backing = ALifeCmd "kmUnback".
-- No numbers (rule 6). Bounded: opportunities <= 20. Everything on events that already fire, no tick.
require "ALifeNPCOverhaul/ALifeBrain"
require "ALifeNPCOverhaul/ALifeCmd"
pcall(require, "ALifeNPCOverhaul/ALifeBrainIdeas")
pcall(require, "ALifeNPCOverhaul/ALifeBrainLaw")
pcall(require, "ALifeNPCOverhaul/ALifeWorldMap")
pcall(require, "ALifeNPCOverhaul/ALifeRemote")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
local WL = ALifeWorldMap
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(WL) ~= "table" or type(BR.ideasOf) ~= "function" then return end
local fn, hours = BR.fn, BR.hours
local TAG = "[ALifeWorldMapIdeas]"
ALifeWorldMapIdeas = ALifeWorldMapIdeas or {}
local WI = ALifeWorldMapIdeas
WI.stats = WI.stats or { ways = 0, cases = 0, opps = 0, searched = 0, cleared = 0, rifts = 0 }

function WI.on() return WL.on() and BR.ideasOn() end
-- short labels for the belief layer (V2.6), from the strongest held tenet
WI.LABEL = { share = "They share", own = "Each to their own", takein = "Open door", trouble = "Closed door", strong = "Hard rule", say = "Everyone has a say",
    mercy = "Merciful", blood = "Blood for blood", faith = "Believers", us = "No preachers", roots = "Dug in", move = "On the move",
    anyone = "Traders", ours = "Keep to their own", free = "No chains", taken = "Captives work", coming = "Waiting for help", nobody = "Nobody's coming" }
function WI.waysText(b, n)
    local top = BR.topTenets(b, n or 1)
    if #top == 0 then return nil, nil end
    local parts = {}
    for i, t in ipairs(top) do
        local h = BR.tenetHeard(t)
        if h then parts[#parts + 1] = i == 1 and h or string.lower(string.sub(h, 1, 1)) .. string.sub(h, 2) end
    end
    return table.concat(parts, ", and "), top[1]
end
function WI.addWays(b, src, by, sharp)
    if not WI.on() or type(b) ~= "table" or not tonumber(b.x) or b.isCamp then return nil end
    local t, top = WI.waysText(b, sharp and 2 or 1)
    if t == nil then return nil end
    local f, news = WL.add({ id = "ways:" .. tostring(b.id), k = "ways", g = b.id, x = b.x + 6, y = b.y - 6, t = t, src = src, by = by })
    if f then f.wl = top; if news then WI.stats.ways = WI.stats.ways + 1 end end
    return f
end
function WI.addCase(b, text, src, by)
    if not WI.on() or type(b) ~= "table" or not tonumber(b.x) or type(text) ~= "string" then return nil end
    local f, news = WL.add({ id = "case:" .. tostring(b.id), k = "case", g = b.id, x = b.x + 6, y = b.y + 6, t = WL.cap(text), src = src, by = by })
    if f and news then WI.stats.cases = WI.stats.cases + 1 end
    return f
end
local function campRec() if fn(BR, "youRec") then local ok, r = pcall(BR.youRec); if ok then return r end end return nil end

----------------------------------------------------------------------------------------------------------------
-- V2.2 opportunities (bounded store; the facts carry kind "chance" so they sit on the Opportunities layer)
----------------------------------------------------------------------------------------------------------------
function WI.store()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_WorldMapIdeas") end
    if type(d) ~= "table" then WI._mem = WI._mem or {}; d = WI._mem end
    if type(d.opps) ~= "table" then d.opps = {} end
    local keys = BR.sortedKeys(d.opps)
    while #keys > 20 do
        local oldK, oldH = nil, 1e12
        for _, k in ipairs(keys) do local o = d.opps[k]; if (tonumber(o.h) or 0) < oldH then oldK, oldH = k, tonumber(o.h) or 0 end end
        d.opps[oldK] = nil
        keys = BR.sortedKeys(d.opps)
    end
    return d
end
function WI.oppAdd(o)
    local d = WI.store()
    o.h = o.h or hours()
    d.opps[o.id] = o
    WI.stats.opps = WI.stats.opps + 1
    WL.add({ id = o.id, k = "chance", g = o.g, x = o.x, y = o.y, t = o.t, src = o.src or "radio" })
    return o
end
function WI.oppDone(id, why)
    local d = WI.store()
    if d.opps[id] then d.opps[id].done = hours() end
    WL.gone(id, why or "no longer true")
end
-- an exile on the road (heard)
function WI.onExile(b, uid, ex)
    if not WI.on() then return end
    if type(ex) ~= "table" or not WL.heard(ex.x, ex.y) then return end
    WI.oppAdd({ id = "exile:" .. tostring(uid), k = "exile", g = b.id, uid = tostring(uid), x = ex.tx or ex.x, y = ex.ty or ex.y,
        t = tostring(ex.n) .. ", thrown out of " .. tostring(ex.fromN) .. ", was last seen on the road here" })
end
-- a wrongly blamed person (the case log has a false accusation; your camp heard of the case)
function WI.onBlamed(b, e)
    if type(e) ~= "table" or e.truth ~= false or e.out or not WI.on() then return nil end
    local id = "blamed:" .. tostring(e.id)
    if WI.store().opps[id] then return nil end
    -- the clue points at the real one: where they are now (A-Life's record), else their group's place
    local x, y = b.x, b.y
    local r = K.rec(e.who)
    if r and type(r.worldPosition) == "table" and tonumber(r.worldPosition.x) then x, y = r.worldPosition.x, r.worldPosition.y end
    x = math.floor(x + (BR.hash(id) % 9) - 4); y = math.floor(y + (BR.hash(id .. "y") % 9) - 4)
    return WI.oppAdd({ id = id, k = "blamed", g = b.id, caseId = e.id, who = e.who, acc = e.acc, x = x, y = y,
        t = tostring(e.accN) .. " swears they never did it. Someone saw something near here" })
end
-- oppClear: search where the clue points, then bring proof to their leader
function WI.oppClear(player, a)
    if type(a) ~= "table" or type(a.id) ~= "string" then return false, "" end
    local o = WI.store().opps[a.id]
    if type(o) ~= "table" or o.k ~= "blamed" or o.done then return false, "That's settled." end
    local b = BR.base(o.g)
    if b == nil then WI.oppDone(a.id, "no longer true: they're gone"); return false, "They're gone." end
    local px, py = K.pos(player)
    if px == nil then return false, "" end
    if a.step == "search" then
        if BR.d2(px, py, o.x, o.y) > 25 * 25 then return false, "You need to be where the clue points." end
        o.found = hours()
        WI.stats.searched = WI.stats.searched + 1
        -- the real pile is a real thing: its items are the proof (they go back to their stores when you clear it)
        local pile = BR.pileOf and BR.pileOf(o.who) or nil
        if pile and #(pile.items or {}) > 0 then
            o.proof = #pile.items
            return true, "You find what was taken, hidden away. " .. tostring(K.first(o.who)) .. "'s things are with it. Take it to " .. tostring(b.name) .. "."
        end
        return true, "Someone nearby saw " .. tostring(K.first(o.who)) .. " with it. They'll say so to " .. tostring(b.name) .. "'s face."
    end
    if a.step == "clear" then
        if not o.found then return false, "You have nothing to show them yet." end
        if BR.d2(px, py, b.x, b.y) > 40 * 40 then return false, "Go to " .. tostring(b.name) .. " with it." end
        local L = BR.lawOf(b)
        local e = nil
        for _, x in ipairs(L.log) do if x.id == o.caseId then e = x end end
        if e == nil or e.out then WI.oppDone(a.id, "settled"); return false, "It's already come out." end
        local okT = BR.lawTruthOut(b, e, hours())
        if not okT then return false, "They won't hear it." end
        WI.stats.cleared = WI.stats.cleared + 1
        if BR.pileOf and BR.pileOf(o.who) then BR.pileInto(o.who, b) end
        if fn(M, "nbRep") then pcall(M.nbRep, b, 10, "The newcomer showed them who really did it") end
        K.opinion(o.acc, player, 15, "cleared my name")
        WI.oppDone(a.id, "settled: " .. tostring(K.first(o.acc)) .. " was cleared")
        WI.addCase(b, tostring(K.first(o.who)) .. " was the one, not " .. tostring(K.first(o.acc)), "you")
        return true, tostring(b.name) .. " heard you out. " .. tostring(K.first(o.acc)) .. " is cleared."
    end
    return false, ""
end
-- a rift argued in a group your camp hears of: the rebels ask for your backing (a card)
function WI.onRift(b, r)
    if not WI.on() or type(r) ~= "table" or r.ans ~= "argue" or not WL.heard(b.x, b.y) then return false end
    local I = BR.ideasOf(b)
    if I.riftAsked == r.week then return false end
    I.riftAsked = r.week
    WI.stats.rifts = WI.stats.rifts + 1
    local who = K.first(r.loud)
    WI.oppAdd({ id = "rift:" .. tostring(b.id), k = "rift", g = b.id, x = b.x, y = b.y, t = "Some at " .. tostring(b.name) .. " want to break away" })
    local player = ALifeSide.campPlayer()
    local card = { id = "rift:" .. tostring(b.id) .. ":" .. tostring(r.week), title = "A word from " .. tostring(b.name),
        text = who .. " and some others at " .. tostring(b.name) .. " can't go on pretending they believe " .. tostring(BR.tenetBelief(r.t))
            .. ". They're thinking of walking out, and they'd like to know you're with them. <LINE> <LINE> Backing them: the ones who leave will like you; "
            .. tostring(b.name) .. " won't.",
        default = 2,
        choices = {
            { label = "Back them", fn = function() I.riftBacked = r.week; if fn(M, "nbRep") then pcall(M.nbRep, b, -5, "The newcomer egged on the ones who wanted to leave") end end },
            { label = "Stay out of it", fn = function() end },
        } }
    if ALifeSide.canOutCard() then pcall(ALifeSide.outCard, player, card) end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- views
----------------------------------------------------------------------------------------------------------------
-- the group card: ways + law lines, never crowding the event lines
function WI.cardsAdd(cards, player)
    if type(cards) ~= "table" then return cards end
    local p, key = WL.pdata(player)
    local facts = WL.store().facts
    local h = hours()
    for _, c in ipairs(cards) do
        local fw, fc = facts["ways:" .. tostring(c.g)], facts["case:" .. tostring(c.g)]
        if fw and WL.visible(fw, p, key) then c.wy = fw.t; c.wys = WL.ageWord(fw.h, h) .. ", " .. tostring(fw.s) end
        if fc and WL.visible(fc, p, key) then c.lw = fc.t; c.lws = WL.ageWord(fc.h, h) .. ", " .. tostring(fc.s) end
        -- event lines: drop the ways / case ones and close the gaps
        local keep = {}
        for i = 1, 4 do if c["l" .. i] and c["k" .. i] ~= "ways" and c["k" .. i] ~= "case" then keep[#keep + 1] = { c["l" .. i], c["s" .. i], c["k" .. i] } end end
        for i = 1, 4 do local e = keep[i]; c["l" .. i], c["s" .. i], c["k" .. i] = e and e[1] or nil, e and e[2] or nil, e and e[3] or nil end
    end
    return cards
end
-- marks: case facts stay off the map; ways facts become the belief layer's short label
function WI.marksFix(list)
    if type(list) ~= "table" then return list end
    local facts = WL.store().facts
    local out = {}
    for _, m in ipairs(list) do
        if m.k == "case" then
        elseif m.k == "ways" then
            local f = facts[m.id]
            m.t = (f and WI.LABEL[f.wl]) or "Their ways"
            out[#out + 1] = m
        else out[#out + 1] = m end
    end
    return out
end
function WI.viewOpps(player)
    local p, key = WL.pdata(player)
    local facts = WL.store().facts
    local out = {}
    for _, id in ipairs(BR.sortedKeys(WI.store().opps)) do
        local o = WI.store().opps[id]
        local f = facts[id]
        if not o.done and f and WL.visible(f, p, key) then
            out[#out + 1] = { id = id, k = o.k, t = WL.clip and WL.clip(o.t, 140) or o.t, x = o.x, y = o.y, found = o.found and true or nil }
        end
        if #out >= 12 then break end
    end
    return out
end
-- V2.10 who you back, and the two strongest as heard
function WI.viewKm(player)
    local L = ALifeKingmaker
    local s = (type(L) == "table" and fn(L, "store")) and L.store() or nil
    local out = { on = type(L) == "table" and fn(L, "enabled") and L.enabled() or false }
    if s == nil then return out end
    out.backed = s.backedName and tostring(s.backedName) or nil
    out.state = tostring(s.state or "none")
    local cb = campRec()
    if cb and type(cb.brain) == "table" and type(cb.brain.know) == "table" then
        local rows = {}
        for id, k in pairs(cb.brain.know) do if id ~= "you" and type(k) == "table" and tonumber(k.str) then rows[#rows + 1] = { n = k.name or WL.nameOf(id), s = tonumber(k.str) } end end
        table.sort(rows, function(a, b) return a.s > b.s end)
        if rows[1] then out.top = tostring(rows[1].n) .. (rows[2] and (" and " .. tostring(rows[2].n)) or "") end
    end
    return out
end
-- K5: what an exile you took in knows (their old group, its ways, why they were thrown out)
function WL.factFromExile(ex, player)
    if type(ex) ~= "table" then return false end
    local b = ex.from and BR.base(ex.from) or nil
    if b == nil then return false end
    local cb = campRec()
    if cb and fn(BR, "learn") and type(ex.intel) == "table" then
        pcall(BR.learn, cb, b.id, { x = b.x, y = b.y, crew = ex.intel.crew, str = ex.intel.str, name = b.name }, 0.6, "told", hours())
    end
    WI.addWays(b, "told", ex.n, true)
    WI.addCase(b, "Threw " .. tostring(ex.n) .. " out for " .. tostring(ex.why), "told", ex.n)
    return true
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    -- your camp learns about a group: ways ride along (scouts sharp, traders and visitors the strongest one)
    K.wrap(BR, "learn", "WIWays", function(orig) return function(b, id, fields, conf, src, h, ...)
        local k = orig(b, id, fields, conf, src, h, ...)
        if k and WI.on() and type(b) == "table" and b.isCamp then
            pcall(function()
                local g = BR.base(id)
                if g == nil then return end
                if src == "scout" then
                    WI.addWays(g, "scout", nil, true)
                    local cue = fn(BR, "lawCue") and BR.lawCue(g) or nil
                    if cue then WI.addCase(g, cue, "scout") end
                elseif src == "trade" or src == "visitors" or src == "second" or src == "told" then WI.addWays(g, "traders", nil, false) end
            end)
        end
        return k
    end end)
    -- radio rumour about a group: its loudest belief
    K.wrap(BR, "hear", "WIWaysRadio", function(orig) return function(b, id, fields, conf, src, fromX, fromY, h, ...)
        local k = orig(b, id, fields, conf, src, fromX, fromY, h, ...)
        if WI.on() and type(b) == "table" and b.isCamp and src == "radio" then
            pcall(function() local g = BR.base(id); if g then WI.addWays(g, "radio", nil, false) end end)
        end
        return k
    end end)
    -- law news your camp hears: the group's law line, and a wrongly blamed person when there is one
    K.wrap(BR, "worldAdd", "WILaw", function(orig) return function(ev, ...)
        local e = orig(ev, ...)
        if e and WI.on() and type(ev) == "table" and (ev.k == "law" or ev.k == "purge") and WL.heard(e.x, e.y) then
            pcall(function()
                local g = type(ev.ids) == "table" and BR.base(ev.ids[1]) or nil
                if g == nil then return end
                WI.addCase(g, ev.text, "radio")
                local L = type(g.brain) == "table" and g.brain.law or nil
                if type(L) == "table" and type(L.log) == "table" then
                    local last = L.log[#L.log]
                    if last then WI.onBlamed(g, last) end
                end
            end)
        end
        return e
    end end)
    if fn(BR, "lawExile") then
        K.wrap(BR, "lawExile", "WIExile", function(orig) return function(b, uid, c, h, ...)
            local r = orig(b, uid, c, h, ...)
            if r and WI.on() then pcall(function() WI.onExile(b, uid, BR.lawStore().exiles[tostring(uid)]) end) end
            return r
        end end)
    end
    if fn(BR, "exileTakenIn") then
        K.wrap(BR, "exileTakenIn", "WIExileIn", function(orig) return function(b, uid, h, ...)
            local r, n = orig(b, uid, h, ...)
            if r then WI.oppDone("exile:" .. tostring(uid), "no longer true: " .. tostring(b and b.name or "a group") .. " took them in") end
            return r, n
        end end)
    end
    if fn(BR, "kmHarbour") then
        K.wrap(BR, "kmHarbour", "WIHarbour", function(orig) return function(player, uid, ...)
            local r = orig(player, uid, ...)
            if r then WI.oppDone("exile:" .. tostring(uid), "no longer true: they live with your people") end
            return r
        end end)
    end
    if fn(BR, "lawTruthOut") then
        K.wrap(BR, "lawTruthOut", "WITruth", function(orig) return function(b, e, h, ...)
            local r = orig(b, e, h, ...)
            if r and type(e) == "table" then WI.oppDone("blamed:" .. tostring(e.id), "settled: the truth came out") end
            return r
        end end)
    end
    if fn(BR, "riftDay") then
        K.wrap(BR, "riftDay", "WIRift", function(orig) return function(b, h, I, ...)
            local r = orig(b, h, I, ...)
            if r then pcall(WI.onRift, b, r) end
            return r
        end end)
    end
    -- backing the rebels: the split is likelier, and the splinter likes you
    K.wrap(BR, "splitReasons", "WIRiftBacked", function(orig) return function(b, sit, h, ...)
        local out = orig(b, sit, h, ...)
        local I = type(b) == "table" and type(b.brain) == "table" and b.brain.ideas or nil
        if type(out) == "table" and type(I) == "table" and type(I.rift) == "table" and I.riftBacked == I.rift.week then
            out[#out + 1] = { k = "belief", t = I.rift.t, rival = I.rift.loud, w = "they knew the newcomer was behind them" }
        end
        return out
    end end)
    K.wrap(BR, "splitDo", "WIRiftSplit", function(orig) return function(b, rival, go, reason, h, ...)
        local o = orig(b, rival, go, reason, h, ...)
        local I = type(b) == "table" and type(b.brain) == "table" and b.brain.ideas or nil
        if o and type(I) == "table" and I.riftBacked ~= nil then
            I.riftBacked = nil
            if fn(M, "nbRep") then pcall(M.nbRep, o, 15, "The newcomer stood with them when they walked out") end
            WI.oppDone("rift:" .. tostring(b.id), "they broke away")
        end
        return o
    end end)
    -- the views (registered by closures calling through the table: wraps take effect)
    K.wrap(WL, "viewGroups", "WIGroups", function(orig) return function(player, ...) return WI.cardsAdd(orig(player, ...), player) end end)
    K.wrap(WL, "viewMarks", "WIMarks", function(orig) return function(player, ...) return WI.marksFix(orig(player, ...)) end end)
    local R = ALifeRemote
    if type(R) == "table" and fn(R, "view") and not WI._views then
        WI._views = true
        R.view("wlOpps", function(p) return WI.viewOpps(p) end, {})
        R.view("wlKm", function(p) return WI.viewKm(p) end, { on = false })
    end
    if fn(ALifeCmd, "onServer") and not WI._cmd then
        WI._cmd = true
        ALifeCmd.onServer("oppClear", function(player, a)
            if type(a) ~= "table" then return end
            local ok, w = WI.oppClear(player, { id = type(a.id) == "string" and a.id or nil, step = (a.step == "search" or a.step == "clear") and a.step or nil })
            if fn(ALifeCmd, "reply") then ALifeCmd.reply(player, "wlDone", { ok = ok == true, words = tostring(w or "") }) end
        end)
    end
    return true
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeWorldMapIdeas")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": ways + law on the World map " .. (WI.on() and "on" or "off") .. ", opportunities: exiles, rifts, wrongly blamed")
        end)
    end
end
return WI
