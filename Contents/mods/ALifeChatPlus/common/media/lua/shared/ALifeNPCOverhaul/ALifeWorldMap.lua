-- A-Life NPC Overhaul pre-1.0: THE WORLD ON YOUR MAP (docs/PLAN-WORLD-MAP.md, Joe's picks Dec 5 2026).
-- What your camp knows happened out there, as facts that become handwritten marks on the vanilla world map
-- (client: ALifeWorldMapUI.lua) and lines in the World window. This file is the world side (server in MP):
--   W1  the ledger: one list of facts for your camp. Sources: the camp brain's beliefs about groups (Brain B1), world
--       chronicle lines your camp hears (takeovers, falls, splits, merges, new leaders), wars you know of (war map),
--       caravans and war parties seen on the road, Brain 5 danger places, your people's deaths, lost scouts.
--   W1  removal: a fact comes off the map when it's proven untrue (a lie found out, a scout / your eyes saw
--       otherwise), no longer true (they moved, fell, the war ended, the war party turned back) or forgotten (the
--       belief faded). It stays in the history log, struck through, with the reason. Past events (fights, splits)
--       leave the map after wlEventDays and stay in the log.
--   W9  news via contact: your copy of the map only learns what the camp heard when you're at camp (inside your base)
--       or you heard a walkie call from home. Away for days = come home to a map full of news (and a letter).
--   W12 your own eyes: walking past a camp you know updates it (or shows it empty); walking past one you didn't know
--       adds it; a looted stash comes off.
--   W14 opportunities: a fallen camp whose stash may still be there, caravans that passed, the dead thick somewhere,
--       graves of your people.
--   W17 what they say about you: your deeds as each group took them (their reputation reasons).
--   W7 / W16 letters: coming home, first fact ever, threats, a weekly summary that also goes out on the radio.
-- Past events only, never a group's plans. No numbers (rule 6). Every number a setting (fileKeys at load).
-- MP: facts on the server, per-player copies keyed by player; the client gets views (ALifeRemote) and places the
-- symbols itself. Nothing here touches the screen.
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("world", "ALifeWorldMap")
require "ALifeLLMTalk/ALifeLLMTalk_Main"
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
pcall(require, "ALifeNPCOverhaul/ALifeRemote")
local M = ALifeLLMTalk
local K = ALifeCampKit
if type(M) ~= "table" or type(K) ~= "table" then return end

ALifeWorldMap = ALifeWorldMap or {}
local WL = ALifeWorldMap
local TAG = "[ALifeWorldMap]"
local fn, clamp, d2 = K.fn, K.clamp, K.d2
local function hours() return K.hours() end
local function BRx() return type(ALifeBrain) == "table" and ALifeBrain or nil end
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end

WL.DEFAULTS = {
    wlOn = true,             -- the world on your map
    wlMax = 80,              -- facts kept for your camp (the oldest past events go first)
    wlHistMax = 150,         -- lines kept in the history log
    wlEventDays = 14,        -- days a past event (a fight, a split) stays on the map; the log keeps it
    wlRunDays = 2,           -- days a caravan you saw stays on the map
    wlForgetDays = 0,        -- extra: forget what you heard about a group after this many days (0 = when the belief fades)
    wlContact = true,        -- news reaches you only at camp or by walkie (off = anywhere)
    wlAwayH = 12,            -- hours away before coming home gets a "while you were away" letter
    wlSeeTiles = 40,         -- how close you must pass to see a camp yourself
    wlEmptyTiles = 20,       -- how close you must be, and see the spot, to say a place stood empty
    wlOwnEyes = true,        -- your own sightings update the map
    wlOpportunities = true,  -- fallen camps, caravans, the dead thick somewhere, graves
    wlHordeAt = 160,         -- percent: how thick the dead must be (Brain 5 places) to go on the map
    wlAboutYou = true,       -- what groups hold for and against you
    wlThreatLetter = true,   -- a letter when word comes a group is heading your way
    wlWeekly = true,         -- a weekly letter of the biggest news
    wlBulletin = true,       -- the weekly news also goes out on the radio
    wlFirstLetter = true,    -- one letter the first time something goes on your map
    wlMarkScale = 100,       -- percent: size of the marks on your map
    wlFade = true,           -- old news fades on the map
    wlNew = true,            -- "NEW" on marks you haven't had on screen yet
    wlDetailZoom = 0,        -- the when / who line shows from this map zoom in (0 = always; the map opens at 18)
    wlClusterZoom = 15,      -- four or more marks close together show as one below this zoom (0 = never)
    wlColorKind = true,      -- marks are coloured by what they are (camp, takeover, fight, threat...), not by who told you
    wlSizeKind = true,       -- bigger news is written bigger
    wlStack = true,          -- marks that would overlap on your screen are written one under the other (judged at the current zoom)
}
WL.ROWS = {
    { "wlOn", "World map: what your camp knows goes on your map as notes, with a World window (history, groups, pins)" },
    { "wlMax", "World map: most facts kept", { 40, 80, 120 } },
    { "wlHistMax", "World map: lines kept in the history log", { 60, 150, 300 } },
    { "wlEventDays", "World map: days a past event stays on the map", { 7, 14, 30 } },
    { "wlRunDays", "World map: days a caravan you saw stays on the map", { 1, 2, 5 } },
    { "wlForgetDays", "World map: forget old word about a group after (days, 0 = when it fades)", { 0, 14, 30, 60 } },
    { "wlContact", "World map: news reaches you only at camp or by walkie" },
    { "wlAwayH", "World map: hours away before a 'while you were away' letter", { 6, 12, 24, 48 } },
    { "wlSeeTiles", "World map: how close you pass to see a camp yourself (tiles)", { 25, 40, 60 } },
    { "wlEmptyTiles", "World map: how close you must be to see a place stand empty (tiles)", { 12, 20, 30 } },
    { "wlOwnEyes", "World map: what you see yourself updates the map" },
    { "wlOpportunities", "World map: fallen camps, caravans, hordes and graves go on the map" },
    { "wlHordeAt", "World map: how thick the dead must be to go on the map (percent)", { 130, 160, 200 } },
    { "wlAboutYou", "World map: what groups hold for and against you" },
    { "wlThreatLetter", "World map: a letter when word comes a group is heading your way" },
    { "wlWeekly", "World map: a weekly letter of the biggest news" },
    { "wlBulletin", "World map: the weekly news also goes out on the radio" },
    { "wlFirstLetter", "World map: a letter the first time something goes on your map" },
    { "wlMarkScale", "World map: size of the marks (percent)", { 75, 100, 125, 150 } },
    { "wlFade", "World map: old news fades on the map" },
    { "wlNew", "World map: NEW on marks you haven't seen yet" },
    { "wlDetailZoom", "World map: zoom from which the when / who line shows (0 = always)", { 0, 15, 17, 19 } },
    { "wlClusterZoom", "World map: below this zoom, crowded marks show as one (0 = never)", { 0, 13, 15, 17 } },
    { "wlColorKind", "World map: colour marks by what they are (off: by who told you)" },
    { "wlSizeKind", "World map: bigger news is written bigger" },
    { "wlStack", "World map: marks that would overlap are written one under the other" },
}
K.reg(WL.DEFAULTS, WL.ROWS, "Groups, trade and the world")
local function set(k) return K.set(WL.DEFAULTS, k) end
local function num(k) return K.num(WL.DEFAULTS, k) end
local function flag(k) return set(k) ~= false end
function WL.on() return flag("wlOn") end
WL.setting, WL.num, WL.flag = set, num, flag

WL.stats = WL.stats or { facts = 0, gone = 0, synced = 0, letters = 0, eyes = 0, heard = 0, deeds = 0, views = 0 }
local S = WL.stats

----------------------------------------------------------------------------------------------------------------
-- words (past tense, no numbers)
----------------------------------------------------------------------------------------------------------------
function WL.sizeWord(n)
    n = tonumber(n)
    if n == nil then return nil end
    if n <= 1 then return "one person" elseif n == 2 then return "a couple of people" elseif n <= 5 then return "a handful"
    elseif n <= 14 then return "about a dozen" end
    return "a crowd"
end
function WL.ageWord(h0, now)
    local d = math.floor(((now or hours()) - (tonumber(h0) or 0)) / 24)
    if d <= 0 then return "today" elseif d == 1 then return "yesterday" elseif d < 7 then return d .. " days ago"
    elseif d < 14 then return "a week ago" elseif d < 30 then return "weeks ago" end
    return "a long time ago"
end
-- a source -> (words, ink). ink: you / scout / trader / radio / rumour / threat (the client maps it to a pen colour)
WL.SRC = {
    saw = { "you saw it", "you" }, eyes = { "you saw it", "you" }, fight = { "you heard the shooting", "you" },
    scout = { "your scout", "scout" }, radio = { "on the radio", "radio" }, rumour = { "a rumour", "rumour" }, rumor = { "a rumour", "rumour" },
    traders = { "a trader", "trader" }, trader = { "a trader", "trader" }, caravan = { "a trader", "trader" }, told = { "someone told you", "trader" },
    seen = { "you saw it", "you" }, camp = { "your people", "you" }, heard = { "word going round", "rumour" }, cheat = { "word going round", "rumour" },
}
function WL.srcWords(src, by)
    local e = WL.SRC[tostring(src or "")]
    local w, ink = e and e[1] or "word going round", e and e[2] or "rumour"
    if by and by ~= "" then
        if src == "scout" then w = tostring(by) .. ", scouting" elseif src == "told" or src == "traders" or src == "trader" then w = tostring(by) .. " told you" end
    end
    return w, ink
end

----------------------------------------------------------------------------------------------------------------
-- the store (world ModData; one camp ledger + per-player copies)
----------------------------------------------------------------------------------------------------------------
function WL.store()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_WorldMap") end
    if type(d) ~= "table" then WL._mem = WL._mem or {}; d = WL._mem end
    for _, k in ipairs({ "facts", "hist", "p", "deeds", "leaks" }) do if type(d[k]) ~= "table" then d[k] = {} end end
    d.seq = tonumber(d.seq) or 0
    return d
end
function WL.keyOf(player)
    local k = nil
    if player ~= nil and fn(ALifeSide, "keyOf") then pcall(function() k = ALifeSide.keyOf(player) end) end
    return tostring(k or "sp")
end
function WL.pdata(player)
    local d = WL.store()
    local key = type(player) == "string" and player or WL.keyOf(player)
    local p = d.p[key]
    if type(p) ~= "table" then p = { have = {}, seen = {}, erased = {} }; d.p[key] = p end
    for _, k in ipairs({ "have", "seen", "erased" }) do if type(p[k]) ~= "table" then p[k] = {} end end
    return p, key
end
local function histAdd(f, what)
    local d = WL.store()
    d.hist[#d.hist + 1] = { id = f.id, k = f.k, g = f.g, t = f.t, s = f.s, ink = f.ink, h = f.h or hours(), hd = f.hd or hours(), x = f.x, y = f.y, gone = what }
    while #d.hist > math.max(20, num("wlHistMax")) do table.remove(d.hist, 1) end
end
-- the kinds that say how things ARE (removed when no longer true); the rest are past events (age off the map)
WL.STATE = { camp = true, took = true, threat = true, fell = true, horde = true, pin = true }
-- add or update a fact. f = { id, k, g, g2, x, y, t, h, src, by, pend }. Returns the fact, and true when it's news.
function WL.add(f)
    if not WL.on() or type(f) ~= "table" or f.id == nil or not tonumber(f.x) or not tonumber(f.y) or type(f.t) ~= "string" then return nil end
    local d = WL.store()
    local h = hours()
    local id = tostring(f.id)
    local o = d.facts[id]
    local s, ink = WL.srcWords(f.src, f.by)
    if f.k == "threat" then ink = "threat" end
    if f.ink then ink = f.ink end
    local news = o == nil or o.gone ~= nil or o.t ~= f.t
    if o == nil then
        d.seq = d.seq + 1
        o = { id = id, n = d.seq, ver = 1 }
        d.facts[id] = o
        S.facts = S.facts + 1
    elseif news then
        o.ver = (tonumber(o.ver) or 1) + 1
    end
    o.k, o.g, o.g2 = tostring(f.k or "news"), f.g and tostring(f.g) or nil, f.g2 and tostring(f.g2) or nil
    o.x, o.y = math.floor(tonumber(f.x)), math.floor(tonumber(f.y))
    o.t, o.src, o.by, o.s, o.ink = f.t, f.src, f.by, s, ink
    o.h = tonumber(f.h) or o.h or h
    if news then o.hd = h; o.gone, o.goneH, o.goneWhy, o.goneBy = nil, nil, nil, nil end
    o.pend = f.pend
    if news then histAdd(o, nil) end
    WL.trim()
    return o, news
end
-- take a fact off the map (stays in the log, struck through, with why). byKey: the player who found out (seen at once)
function WL.gone(id, why, byKey)
    local d = WL.store()
    local f = d.facts[tostring(id)]
    if f == nil or f.gone ~= nil then return false end
    f.gone, f.goneH, f.goneWhy, f.goneBy = true, hours(), tostring(why or "no longer true"), byKey
    S.gone = S.gone + 1
    histAdd(f, f.goneWhy)
    return true
end
-- every "how things are" fact about a group comes off (they fell, moved, merged)
function WL.groupGone(g, why, byKey, keepId)
    local n = 0
    for id, f in pairs(WL.store().facts) do
        if f.g == tostring(g) and f.gone == nil and (f.k == "camp" or f.k == "took") and id ~= keepId then
            if WL.gone(id, why, byKey) then n = n + 1 end
        end
    end
    return n
end
-- a player's have / seen / erased keep only ids of facts that still exist, and asked keeps today only. At most once a game hour
-- (a fact is only ever trimmed then), 200 player rows a pass with a cursor so a big server never does it all at once.
WL.PRUNE_ROWS = 200
function WL.prunePlayers(d, h)
    if h - (tonumber(d.prunedH) or -99) < 1 then return end
    d.prunedH = h
    local day = math.floor(h / 24)
    local skip, done = tonumber(d.pruneAt) or 0, 0
    local i, ended = 0, true
    for _, p in pairs(d.p) do
        i = i + 1
        if i > skip then
            if done >= WL.PRUNE_ROWS then ended = false; break end
            done = done + 1
            if type(p) == "table" then
                for _, k in ipairs({ "have", "seen", "erased" }) do
                    if type(p[k]) == "table" then for id in pairs(p[k]) do if d.facts[id] == nil then p[k][id] = nil end end end
                end
                if type(p.asked) == "table" then for uid, dd in pairs(p.asked) do if dd ~= day then p.asked[uid] = nil end end end
            end
        end
    end
    d.pruneAt = ended and 0 or (skip + done)
end
-- bounded: gone facts older than a few days go, then the oldest past events
function WL.trim()
    local d = WL.store()
    local h = hours()
    local list = {}
    for id, f in pairs(d.facts) do
        if f.gone and h - (tonumber(f.goneH) or h) > 24 * 7 then d.facts[id] = nil else list[#list + 1] = f end
    end
    WL.prunePlayers(d, h)
    local max = math.max(20, num("wlMax"))
    if #list <= max then return end
    table.sort(list, function(a, b)
        local sa, sb = WL.STATE[a.k] and 1 or 0, WL.STATE[b.k] and 1 or 0
        if (a.gone ~= nil) ~= (b.gone ~= nil) then return a.gone ~= nil end
        if sa ~= sb then return sa < sb end
        return (tonumber(a.n) or 0) < (tonumber(b.n) or 0)
    end)
    for i = 1, #list - max do d.facts[list[i].id] = nil end
end

----------------------------------------------------------------------------------------------------------------
-- W9 contact: what YOU know is what your camp had heard the last time you were in touch
----------------------------------------------------------------------------------------------------------------
local function campPlayers()
    local B = BRx()
    if B and fn(B, "campPlayers") then local ok, l = pcall(B.campPlayers); if ok and type(l) == "table" then return l end end
    local p = ALifeSide.you and ALifeSide.you() or nil
    return p and { p } or {}
end
WL.campPlayers = campPlayers
local function pxy(p) local x, y = nil, nil; if p ~= nil then pcall(function() x, y = p:getX(), p:getY() end) end; return tonumber(x), tonumber(y) end
WL.pxy = pxy
-- at camp: inside your base (Jeem's areas via the walkie's home check, else our own player base + 10)
function WL.atCamp(player)
    local W = ALifeWalkie
    if type(W) == "table" and fn(W, "homeOf") then
        local ok, base, dist = pcall(W.homeOf, player)
        if ok and base ~= nil and tonumber(dist) then return dist <= 0 end
    end
    local x, y = pxy(player)
    if x and fn(M, "playerBase") then
        local ok, b = pcall(M.playerBase, player)
        if ok and type(b) == "table" and tonumber(b.x1) then return x >= b.x1 - 10 and x <= b.x2 + 10 and y >= b.y1 - 10 and y <= b.y2 + 10 end
    end
    return false
end
local function letter(player, text, bad)
    S.letters = S.letters + 1
    local T = ALifeTrade
    if fn(T, "letter") then return pcall(T.letter, player, text, bad == true) end
    if fn(ALifeSide, "outLetter") then return pcall(ALifeSide.outLetter, player, text, nil, nil, nil, bad == true) end
end
WL.letter = letter
-- does this player get to see fact f right now?
function WL.visible(f, p, key)
    if f.pend ~= nil and f.pend ~= key then return false end
    if p.erased[f.id] ~= nil and tonumber(p.erased[f.id]) == tonumber(f.ver) then return false end
    if not flag("wlContact") then return f.gone == nil end
    if p.have[f.id] == nil and f.pend ~= key then return false end
    if f.gone ~= nil then
        -- you learn it's gone when you're in touch again (or you found out yourself)
        if f.goneBy == key then return false end
        return (tonumber(p.sync) or 0) < (tonumber(f.goneH) or 0)
    end
    return true
end
-- the key the player really has on the map (vanilla KeybindId.MAP, M by default; never a guess), or nil
function WL.mapKeyName()
    local name = nil
    pcall(function()
        local k = getCore():getKey(KeybindId.MAP)
        if k ~= nil and k ~= 0 then name = Keyboard.getKeyName(k) end
    end)
    if type(name) == "string" and name ~= "" then return name end
    return nil
end
-- in touch: you learn everything the camp heard since. why: "camp" | "walkie"
WL.BIG = { threat = 6, fell = 5, took = 5, fight = 4, camp = 3, news = 3, grave = 3, horde = 2, caravan = 1, pin = 0 }
function WL.sync(player, why)
    if not WL.on() then return 0 end
    local p, key = WL.pdata(player)
    local h = hours()
    local fresh = {}
    for id, f in pairs(WL.store().facts) do
        if f.gone == nil and (f.pend == nil or f.pend == key) and (p.have[id] == nil or (tonumber(p.have[id]) or 0) < (tonumber(f.hd) or 0)) then
            p.have[id] = h
            p.seen[id] = nil
            fresh[#fresh + 1] = f
        end
        if f.pend == key then f.pend = nil end -- what you learned out there, the camp knows now too
    end
    local away = h - (tonumber(p.sync) or h)
    p.sync = h
    S.synced = S.synced + 1
    if #fresh > 0 then
        table.sort(fresh, function(a, b) local x, y = WL.BIG[a.k] or 1, WL.BIG[b.k] or 1; if x ~= y then return x > y end return (tonumber(a.n) or 0) > (tonumber(b.n) or 0) end)
        if why == "camp" and away >= num("wlAwayH") and flag("wlContact") then
            local lines = {}
            for i = 1, math.min(3, #fresh) do lines[#lines + 1] = fresh[i].t end
            letter(player, "While you were away, your people heard " .. (#fresh == 1 and "one thing" or (#fresh .. " things")) .. ". " .. table.concat(lines, ". ") .. ". It's on your map.")
        elseif not p.firstLetter and flag("wlFirstLetter") then
            local mk = WL.mapKeyName()
            letter(player, "Your people mark what they hear about the world on your map: who lives where, who fell, who fought. Open your map" .. (mk and (" (" .. mk .. ")") or "") .. " to see it.")
        end
        p.firstLetter = true
        if p.weekPend then letter(player, p.weekPend); p.weekPend = nil end
    end
    return #fresh
end
-- a fact this player found out themselves goes straight onto their map (and to the camp when they're back)
function WL.mine(player, f)
    local p, key = WL.pdata(player)
    f.pend = flag("wlContact") and key or nil
    local o, news = WL.add(f)
    if o then p.have[o.id] = hours(); if news then p.seen[o.id] = nil end end
    return o, news
end
function WL.contactTick()
    for _, p in ipairs(campPlayers()) do
        if not flag("wlContact") or WL.atCamp(p) then WL.sync(p, "camp") end
    end
end

----------------------------------------------------------------------------------------------------------------
-- W1 sources
----------------------------------------------------------------------------------------------------------------
local function cb()
    local B = BRx()
    if B and fn(B, "youRec") then local ok, r = pcall(B.youRec); if ok and type(r) == "table" then return r end end
    return nil
end
local function know()
    local c = cb()
    return c, (c and type(c.brain) == "table" and type(c.brain.know) == "table") and c.brain.know or {}
end
local function nameOf(id)
    local o = fn(M, "nbOf") and M.nbOf(id) or nil
    if o and o.name then return tostring(o.name) end
    local _, kn = know()
    local k = kn[tostring(id)]
    return k and k.name and tostring(k.name) or "a group"
end
WL.nameOf = nameOf
local function cap(s) s = tostring(s or ""); return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2) end
WL.cap = cap
-- the camp's beliefs about groups -> one "camp" fact per group
function WL.fromBeliefs(h)
    local c, kn = know()
    if c == nil then return 0 end
    local B = BRx()
    local n = 0
    local d = WL.store()
    for id, k in pairs(kn) do
        if id ~= "you" and type(k) == "table" and tonumber(k.x) then
            local fid = "camp:" .. id
            local f = d.facts[fid]
            local conf = (B and fn(B, "confNow")) and B.confNow(c, k, h) or (tonumber(k.conf) or 0)
            local stale = conf < 0.05 or (num("wlForgetDays") > 0 and h - (tonumber(k.h) or h) > num("wlForgetDays") * 24)
            if stale then
                if f and f.gone == nil then WL.gone(fid, "forgotten: the word was too old") end
            else
                local wrongH = type(k.wrong) == "table" and tonumber(k.wrong.h) or nil
                if f and f.gone == nil and wrongH and wrongH > (tonumber(f.hd) or 0) then
                    local liar = type(k.wrong) == "table" and k.wrong.by and nameOf(k.wrong.by) or nil
                    WL.gone(fid, "turned out to be a lie" .. (liar and (": " .. liar .. " lied") or ""))
                    f = nil
                end
                if f and f.gone == nil and d2(f.x, f.y, k.x, k.y) > 100 * 100 then
                    WL.gone(fid, "no longer true: they moved on")
                    f = nil
                end
                local nm = cap(k.name or nameOf(id))
                local size = WL.sizeWord(k.crew)
                local t = nm .. " live here" .. (size and (", " .. size) or "") .. (k.hostile and ", armed" or "")
                local _, news = WL.add({ id = fid, k = "camp", g = id, x = k.x, y = k.y, t = t, h = tonumber(k.h) or h, src = k.src, by = k.via and nameOf(k.via) or nil })
                if news then n = n + 1 end
            end
        end
    end
    return n
end
-- the camp hears what happens within radio reach of home (or of one of you)
function WL.heard(x, y)
    if not (tonumber(x) and tonumber(y)) then return false end
    local B = BRx()
    local reach = (B and fn(B, "num")) and B.num("knowRadioTiles") or 1500
    if B and fn(B, "youXY") then local hx, hy = B.youXY(); if hx and d2(hx, hy, x, y) <= reach * reach then return true end end
    for _, p in ipairs(campPlayers()) do local px, py = pxy(p); if px and d2(px, py, x, y) <= reach * reach then return true end end
    return false
end
local function stashLeft(g)
    local n = 0
    pcall(function()
        local hv = PA().Havens
        local raw = hv and fn(hv, "store") and hv.store().byId[tostring(g)] or nil
        local list = raw and fn(M, "nbStashList") and M.nbStashList(raw) or nil
        n = type(list) == "table" and #list or 0
    end)
    return n
end
WL.stashLeft = stashLeft
-- a world chronicle line (Brain 4 / building prefs): ev = { k, text, x, y, ids }, e = the entry
function WL.fromWorld(ev, e)
    if not WL.on() or type(ev) ~= "table" or type(e) ~= "table" or not WL.heard(e.x, e.y) then return nil end
    S.heard = S.heard + 1
    local ids = type(ev.ids) == "table" and ev.ids or {}
    local g, g2 = ids[1], ids[2]
    local src = "radio"
    local B = BRx()
    if B and fn(B, "flag") and not B.flag("worldRadio") then src = "rumour" end
    local k = ev.k
    local t = cap(ev.text)
    if k == "place" then
        WL.groupGone(g, "no longer true: they moved", nil, nil)
        return WL.add({ id = "w:" .. tostring(e.id), k = "took", g = g, x = e.x, y = e.y, t = t, h = e.h, src = src })
    elseif k == "fall" then
        WL.groupGone(g, "no longer true: they're gone")
        if flag("wlOpportunities") and stashLeft(g) > 0 then
            return WL.add({ id = "fell:" .. tostring(g), k = "fell", g = g, x = e.x, y = e.y, t = cap(nameOf(g)) .. " are gone. Their stash may still be there", h = e.h, src = src })
        end
        return WL.add({ id = "w:" .. tostring(e.id), k = "news", g = g, x = e.x, y = e.y, t = t, h = e.h, src = src })
    elseif k == "merge" then
        WL.groupGone(g2, "no longer true: they joined " .. nameOf(g))
    end
    return WL.add({ id = "w:" .. tostring(e.id), k = "news", g = g, g2 = g2, x = e.x, y = e.y, t = t, h = e.h, src = src })
end
-- wars you know of (the war map's knowledge); an ended war comes off
function WL.fromWars(h)
    local st = fn(M, "nbStore") and M.nbStore() or nil
    local known = st and type(st.wmKnown) == "table" and st.wmKnown or {}
    local _, kn = know()
    local n = 0
    for key, w in pairs(known) do
        local fid = "war:" .. tostring(key)
        if w.live == false then
            if WL.gone(fid, "no longer true: the fighting stopped") then n = n + 1 end
        else
            local a, b = kn[tostring(w.a)], kn[tostring(w.b)]
            local oa, ob = fn(M, "nbOf") and M.nbOf(w.a) or nil, fn(M, "nbOf") and M.nbOf(w.b) or nil
            local ax, ay = (a and a.x) or (oa and oa.x), (a and a.y) or (oa and oa.y)
            local bx, by = (b and b.x) or (ob and ob.x), (b and b.y) or (ob and ob.y)
            if tonumber(ax) and tonumber(bx) then
                local lean = ""
                local aw, bw = tonumber(w.aWins) or 0, tonumber(w.bWins) or 0
                if aw >= bw + 2 then lean = ", " .. cap(nameOf(w.a)) .. " won most of it" elseif bw >= aw + 2 then lean = ", " .. cap(nameOf(w.b)) .. " won most of it" end
                local t = cap(nameOf(w.a)) .. " and " .. nameOf(w.b) .. " fought" .. lean
                local src = ({ seen = "fight", traders = "traders", radio = "radio", rumor = "rumour" })[tostring(w.src)] or "rumour"
                local _, news = WL.add({ id = fid, k = "fight", g = w.a, g2 = w.b, x = (ax + bx) / 2, y = (ay + by) / 2, t = t, h = tonumber(w.lastFight) or h, src = src, by = w.by })
                if news then n = n + 1 end
            end
        end
    end
    return n
end
-- caravans and war parties on the road: seen by one of you (or near home); war parties coming for you
local function runXY(run, h)
    local f = clamp((h - (tonumber(run.leave) or h)) / math.max(0.01, (tonumber(run.arrive) or h) - (tonumber(run.leave) or h)), 0, 1)
    if run.state == "siege" then f = 1 end
    return (tonumber(run.x0) or 0) + ((tonumber(run.x1) or 0) - (tonumber(run.x0) or 0)) * f, (tonumber(run.y0) or 0) + ((tonumber(run.y1) or 0) - (tonumber(run.y0) or 0)) * f
end
local function placeName(id) if id == "you" then return "your place" end return nameOf(id) end
-- One warning letter per war run per player, never two (Stage 9 item 3). The brain's own "word on the radio" letter is
-- skipped whenever this one is on (BR.runHalfway asks WL.threatOn first). The fact remembers who got it: fact.lettered[key].
WL.THREAT_PER_HOUR = 2   -- most threat letters one player gets in a game hour; more runs go on the map only
function WL.threatOn() return WL.on() and flag("wlThreatLetter") end
local function dirWord(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    if ax < 1 and ay < 1 then return nil end
    local ns = dy > 0 and "south" or "north"   -- y grows to the south
    local ew = dx > 0 and "east" or "west"
    if ay < ax * 0.4 then return ew end
    if ax < ay * 0.4 then return ns end
    return ns .. "-" .. ew
end
local function whenWord(left)
    if left <= 4 then return "within a few hours" end
    if left <= 12 then return "by tonight" end
    if left <= 36 then return "by tomorrow" end
    return "in a day or two"
end
local function threatText(run, h, fx, fy)
    local text = "Word on the radio: armed people from " .. placeName(run.from) .. " are heading your way"
    local B = BRx()
    local cx, cy = nil, nil
    if B and fn(B, "youXY") then local ok, a, b = pcall(B.youXY); if ok then cx, cy = tonumber(a), tonumber(b) end end
    if cx and tonumber(run.x0) and tonumber(run.y0) then
        local dw = dirWord(run.x0 - cx, run.y0 - cy)
        if dw then text = text .. " from the " .. dw end
    end
    text = text .. ". They should be here " .. whenWord(math.max(0, (tonumber(run.arrive) or h) - h)) .. ". It's marked on your map."
    return text
end
-- send the warning for this war run to every camp player who hasn't had it. Returns how many got a letter now,
-- or nil when this isn't ours to send (setting off, nobody to tell, or the brain already wrote its own letter).
function WL.threatLetter(run, h)
    if not WL.threatOn() or type(run) ~= "table" or run.id == nil then return nil end
    if run.kind ~= "war" or run.target ~= "you" or run.state ~= "out" or run.brainLettered then return nil end
    h = h or hours()
    local players = campPlayers()
    if #players == 0 then return nil end
    local d = WL.store()
    local fid = "threat:" .. tostring(run.id)
    local f = d.facts[fid]
    if f == nil then
        local x, y = runXY(run, h)
        f = WL.add({ id = fid, k = "threat", g = run.from, x = x, y = y, t = "Armed people from " .. placeName(run.from) .. " heading your way", h = h, src = "radio" })
        if f == nil then return nil end
        f.lettered = {}
    end
    if type(f.lettered) ~= "table" then -- a fact from before letters were remembered: it counts as sent to everyone now in the camp
        f.lettered = {}
        for _, p in ipairs(players) do f.lettered[WL.keyOf(p)] = true end
        return 0
    end
    d.thr = type(d.thr) == "table" and d.thr or {}
    local hr = math.floor(h)
    local sent, held = 0, 0
    for _, p in ipairs(players) do
        local key = WL.keyOf(p)
        if f.lettered[key] == nil then
            local t = d.thr[key]
            if type(t) ~= "table" or t.hr ~= hr then t = { hr = hr, n = 0, more = t and t.more or nil }; d.thr[key] = t end
            if t.n >= WL.THREAT_PER_HOUR then
                f.lettered[key] = "map" -- on the map only; the next letter says there are more
                t.more = true
                held = held + 1
            else
                local text = threatText(run, h)
                if t.more then text = text .. " And more are marked on your map."; t.more = nil end
                letter(p, text, true)
                t.n = t.n + 1
                f.lettered[key] = true
                sent = sent + 1
            end
        end
    end
    if sent > 0 then print(TAG .. " threat letter run=" .. tostring(run.id) .. " sent to " .. sent .. " players") end
    if held > 0 then print(TAG .. " threat letter run=" .. tostring(run.id) .. " held back for " .. held .. " players (hourly cap), on the map only") end
    return sent
end
function WL.fromRuns(h)
    local T = ALifeTrade
    local runs = (T and fn(T, "store")) and T.store().runs or {}
    local d = WL.store()
    local live = {}
    for _, run in pairs(runs) do
        if type(run) == "table" and run.id then
            local x, y = runXY(run, h)
            local leg = type(run.legs) == "table" and run.legs[run.leg] or nil
            if run.kind == "war" and run.target == "you" and run.seenHalf and run.state == "out" then
                local fid = "threat:" .. tostring(run.id)
                live[fid] = true
                local existed = d.facts[fid] ~= nil
                local o, news = WL.add({ id = fid, k = "threat", g = run.from, x = x, y = y, t = "Armed people from " .. placeName(run.from) .. " heading your way", h = h, src = "radio" })
                if o ~= nil and not existed then o.lettered = {} end -- made now: nobody has been written to yet
                if news and flag("wlThreatLetter") then
                    for _, p in ipairs(campPlayers()) do WL.sync(p, "walkie") end -- the radio told everyone
                end
                -- the catch-up: a loaded save, or someone who joined the camp after halfway (one look per live war run)
                if flag("wlThreatLetter") then pcall(WL.threatLetter, run, h) end
            elseif run.from ~= "you" and flag("wlOpportunities") and (run.kind == "swap" or run.kind == "trade" or run.kind == "market" or run.kind == nil) then
                local seen = false
                for _, p in ipairs(campPlayers()) do local px, py = pxy(p); if px and d2(px, py, x, y) <= 120 * 120 then seen = true end end
                if seen and d.facts["run:" .. tostring(run.id)] == nil then
                    local who = placeName(run.from)
                    local to = leg and leg.to and placeName(leg.to) or "somewhere"
                    for _, p in ipairs(campPlayers()) do
                        local px, py = pxy(p)
                        if px and d2(px, py, x, y) <= 120 * 120 then
                            WL.mine(p, { id = "run:" .. tostring(run.id), k = "caravan", g = run.from, x = x, y = y, t = "A caravan from " .. who .. " passed here, heading to " .. to, h = h, src = "saw" })
                        end
                    end
                end
            end
        end
    end
    -- war parties that are no longer on their way
    for id, f in pairs(d.facts) do
        if f.k == "threat" and f.gone == nil and not live[id] then
            local run = runs[string.sub(id, 8)]
            local why = "no longer true: they turned back"
            if type(run) == "table" and (run.state == "siege" or run.state == "wait") then why = "no longer true: they reached your place" end
            -- turned back (not arrived): one all-clear, only to the players who got the warning. Arrival sends nothing new.
            if type(run) == "table" and run.state == "home" and type(f.lettered) == "table" and not f.cleared and WL.threatOn() then
                f.cleared = true
                local n = 0
                for _, p in ipairs(campPlayers()) do
                    if f.lettered[WL.keyOf(p)] == true then letter(p, "The people from " .. placeName(run.from) .. " turned back.", false); n = n + 1 end
                end
                if n > 0 then print(TAG .. " threat all-clear run=" .. tostring(run.id) .. " sent to " .. n .. " players") end
            end
            WL.gone(id, why)
        end
    end
end
-- Brain 5: the camp's danger places (the dead thick there)
function WL.fromPlaces(h)
    if not flag("wlOpportunities") then return end
    local c = cb()
    local pl = c and type(c.brain) == "table" and type(c.brain.places) == "table" and c.brain.places or {}
    local B = BRx()
    local seen = {}
    for key, p in pairs(pl) do
        if type(p) == "table" and tonumber(p.x) then
            local v = (B and fn(B, "placeAt")) and B.placeAt(c, p.x, p.y, h) or tonumber(p.v) or 1
            local fid = "horde:" .. tostring(key)
            if v * 100 >= num("wlHordeAt") then
                seen[fid] = true
                WL.add({ id = fid, k = "horde", x = p.x, y = p.y, t = "The dead are thick around here", h = tonumber(p.h) or h, src = p.src == "heard" and "rumour" or "camp" })
            end
        end
    end
    for id, f in pairs(WL.store().facts) do
        if f.k == "horde" and f.gone == nil and not seen[id] then WL.gone(id, "no longer true: the dead thinned out (as far as you know)") end
    end
end
-- the past events leave the map after a while (the log keeps them)
function WL.ageOut(h)
    local life, run = num("wlEventDays") * 24, num("wlRunDays") * 24
    for id, f in pairs(WL.store().facts) do
        if f.gone == nil and not WL.STATE[f.k] and f.k ~= "grave" then
            local age = h - (tonumber(f.hd) or h)
            if (f.k == "caravan" and age > run) or (f.k ~= "caravan" and age > life) then
                f.gone, f.goneH, f.goneWhy = true, h, nil -- quietly off the map (it still happened)
            end
        end
    end
end

----------------------------------------------------------------------------------------------------------------
-- W12 your own eyes
----------------------------------------------------------------------------------------------------------------
local FIELDS = { "x", "y", "str", "crew", "food", "mood", "hostile", "wealth", "stage", "walls", "name" }
-- can this player really see the spot (x, y) right now, within maxTiles? Real sight: the square is loaded and in view
-- (vanilla IsoGridSquare:isCouldSee(playerNum), the call the game's own cursors use). Someone who teleported next to a
-- camp, or stands behind a wall, has seen nothing (Joe Dec 6: "live here" then "are gone" in minutes, nobody on screen).
-- Where the engine can't answer (a server), the distance alone decides, as before.
function WL.sees(player, x, y, maxTiles)
    local px, py = pxy(player)
    if px == nil or x == nil then return false end
    if maxTiles ~= nil and d2(px, py, x, y) > maxTiles * maxTiles then return false end
    if type(isServer) == "function" and isServer() then return true end
    local ok, seen = pcall(function()
        local sq = getCell():getGridSquare(math.floor(x), math.floor(y), math.floor(player:getZ()))
        if sq == nil then return false end
        return sq:isCouldSee(player:getPlayerNum()) == true
    end)
    return ok and seen == true
end
function WL.eyesFor(player, h)
    if not flag("wlOwnEyes") then return 0 end
    local px, py = pxy(player)
    if px == nil then return 0 end
    local c, kn = know()
    local B = BRx()
    local r = num("wlSeeTiles")
    local n = 0
    local key = WL.keyOf(player)
    -- camps you knew about
    for id, k in pairs(kn) do
        if id ~= "you" and type(k) == "table" and tonumber(k.x) and d2(px, py, k.x, k.y) <= r * r then
            local o = fn(M, "nbOf") and M.nbOf(id) or nil
            local fid = "camp:" .. id
            if o and o.status == "active" and d2(px, py, o.x, o.y) <= r * r and WL.sees(player, o.x, o.y) then
                if B and fn(B, "truth") and fn(B, "learn") and h - (tonumber(k.h) or 0) > 2 then
                    local t = B.truth(id)
                    if t then
                        local fields = {}
                        for _, f in ipairs(FIELDS) do fields[f] = t[f] end
                        pcall(B.learn, c, id, fields, 0.95, "saw", h)
                        n = n + 1
                    end
                end
            elseif (o == nil or o.status ~= "active") and WL.sees(player, k.x, k.y, num("wlEmptyTiles")) then
                local f = WL.store().facts[fid]
                if f and f.gone == nil then
                    WL.gone(fid, "no longer true: you saw the place empty", key)
                    WL.groupGone(id, "no longer true: you saw the place empty", key)
                    if flag("wlOpportunities") and stashLeft(id) > 0 then
                        WL.mine(player, { id = "fell:" .. id, k = "fell", g = id, x = k.x, y = k.y, t = cap(k.name or nameOf(id)) .. " are gone. Their stash may still be there", h = h, src = "saw" })
                    else
                        WL.mine(player, { id = "empty:" .. id, k = "news", g = id, x = k.x, y = k.y, t = cap(k.name or nameOf(id)) .. " are gone. The place stood empty", h = h, src = "saw" })
                    end
                    n = n + 1
                end
                kn[id] = nil -- they no longer believe a camp is there (the brain forgets it)
            end
        end
    end
    -- camps you didn't know about
    for _, o in ipairs(fn(M, "nbActive") and M.nbActive() or {}) do
        if not o.isCamp and not o.outpostOf and tonumber(o.x) and kn[tostring(o.id)] == nil and d2(px, py, o.x, o.y) <= r * r and WL.sees(player, o.x, o.y) and B and fn(B, "truth") and fn(B, "learn") and c then
            local t = B.truth(o.id)
            if t then
                local fields = {}
                for _, f in ipairs(FIELDS) do fields[f] = t[f] end
                pcall(B.learn, c, o.id, fields, 0.95, "saw", h)
                n = n + 1
            end
        end
    end
    -- a stash that's gone
    for id, f in pairs(WL.store().facts) do
        if f.k == "fell" and f.gone == nil and d2(px, py, f.x, f.y) <= 15 * 15 and stashLeft(f.g) == 0 then WL.gone(id, "no longer true: picked clean", key) end
    end
    if n > 0 then S.eyes = S.eyes + n; WL.fromBeliefs(h); WL.claimMine(player) end
    return n
end
-- what the camp brain just learned from your eyes counts as yours at once
function WL.claimMine(player)
    local p, key = WL.pdata(player)
    for id, f in pairs(WL.store().facts) do
        if f.gone == nil and f.src == "saw" and f.k == "camp" and (p.have[id] == nil or (tonumber(p.have[id]) or 0) < (tonumber(f.hd) or 0)) then
            p.have[id] = hours()
            if flag("wlContact") and f.pend == nil and not WL.atCamp(player) then f.pend = key end
        end
    end
end

----------------------------------------------------------------------------------------------------------------
-- graves (your people) and lost scouts
----------------------------------------------------------------------------------------------------------------
local function isCampPerson(uid)
    for _, p in ipairs(campPlayers()) do
        for _, u in ipairs(K.people(p) or {}) do if tostring(u) == tostring(uid) then return true end end
    end
    return false
end
function WL.grave(uid, r, why)
    if not flag("wlOpportunities") or not isCampPerson(uid) then return nil end
    local x, y = nil, nil
    if type(r) == "table" and type(r.worldPosition) == "table" then x, y = tonumber(r.worldPosition.x), tonumber(r.worldPosition.y) end
    if x == nil then local sh = K.shell(uid); if sh then x, y = K.pos(sh) end end
    if x == nil then return nil end
    local nm = K.first(uid) or "One of yours"
    return WL.add({ id = "grave:" .. tostring(uid), k = "grave", x = x, y = y, t = nm .. " died here", h = hours(), src = "camp" })
end
function WL.lostScout(run, where)
    if type(run) ~= "table" or run.from ~= "you" then return nil end
    local names = {}
    for _, uid in ipairs(run.crew or {}) do names[#names + 1] = K.first(uid) or "someone" end
    local x, y = tonumber(run.x1), tonumber(run.y1)
    if x == nil then return nil end
    local nm = #names > 0 and table.concat(names, " and ") or "Your scout"
    return WL.add({ id = "lost:" .. tostring(run.id), k = "grave", x = x, y = y, t = nm .. " never came back from " .. placeName(run.target), h = hours(), src = "camp" })
end

----------------------------------------------------------------------------------------------------------------
-- W17 what they say about you
----------------------------------------------------------------------------------------------------------------
function WL.deed(b, d, why)
    if not flag("wlAboutYou") or type(b) ~= "table" or b.isCamp or type(why) ~= "string" or math.abs(tonumber(d) or 0) < 2 then return end
    local st = WL.store().deeds
    local g = tostring(b.id)
    st[g] = type(st[g]) == "table" and st[g] or {}
    local list = st[g]
    for _, e in ipairs(list) do if e.t == why and hours() - (tonumber(e.h) or 0) < 24 then return end end
    list[#list + 1] = { t = why, h = hours(), w = d > 0 and 1 or 0 }
    while #list > 6 do table.remove(list, 1) end
    S.deeds = S.deeds + 1
end

----------------------------------------------------------------------------------------------------------------
-- W7 / W16 the weekly word
----------------------------------------------------------------------------------------------------------------
function WL.weekly(h)
    if not flag("wlWeekly") and not flag("wlBulletin") then return end
    local d = WL.store()
    local week = math.floor(h / 168)
    if d.week == week then return end
    if d.week == nil then d.week = week; return end
    d.week = week
    local list = {}
    for _, f in pairs(d.facts) do
        if (f.k ~= "pin" and f.k ~= "caravan") and h - (tonumber(f.hd) or 0) <= 168 and f.pend == nil then list[#list + 1] = f end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b) local x, y = WL.BIG[a.k] or 1, WL.BIG[b.k] or 1; if x ~= y then return x > y end return (tonumber(a.n) or 0) > (tonumber(b.n) or 0) end)
    local lines = {}
    for i = 1, math.min(4, #list) do lines[#lines + 1] = list[i].t end
    local text = "This week's word: " .. table.concat(lines, ". ") .. "."
    if flag("wlWeekly") then
        for _, p in ipairs(campPlayers()) do
            if not flag("wlContact") or WL.atCamp(p) then letter(p, text) else local pd = WL.pdata(p); pd.weekPend = text end
        end
    end
    if flag("wlBulletin") and fn(M, "outNews") then pcall(M.outNews, "politics", "The week: " .. table.concat(lines, ". ")) end
end

----------------------------------------------------------------------------------------------------------------
-- views for the client (ALifeRemote; ALifeCmd: 3 levels deep, 40 keys, strings 300)
----------------------------------------------------------------------------------------------------------------
local function clip(s, n) s = tostring(s or ""); if #s > n then return string.sub(s, 1, n - 3) .. "..." end return s end
WL.clip = clip
-- the marks this player sees, newest first (at most 40)
function WL.viewMarks(player)
    S.views = S.views + 1
    local p, key = WL.pdata(player)
    local h = hours()
    local list = {}
    for _, f in pairs(WL.store().facts) do if WL.visible(f, p, key) then list[#list + 1] = f end end
    table.sort(list, function(a, b) return (tonumber(a.n) or 0) > (tonumber(b.n) or 0) end)
    local out = {}
    for i = 1, math.min(40, #list) do
        local f = list[i]
        out[i] = { id = f.id, k = f.k, x = f.x, y = f.y, t = clip(f.t, 120), a = WL.ageWord(f.h, h), s = clip(f.s, 60), ink = f.ink, v = tonumber(f.ver) or 1,
            new = p.seen[f.id] == nil, g = f.g, gone = f.gone and true or nil, why = f.goneWhy and clip(f.goneWhy, 80) or nil }
    end
    return out
end
-- the groups this player knows, a flat card each (lines l1..l4 = their facts, y1..y3 = what they say about you)
function WL.viewGroups(player)
    local p, key = WL.pdata(player)
    local h = hours()
    local by = {}
    local order = {}
    for _, f in pairs(WL.store().facts) do
        if f.g and WL.visible(f, p, key) then
            local g = f.g
            if by[g] == nil then by[g] = {}; order[#order + 1] = g end
            by[g][#by[g] + 1] = f
        end
    end
    local orders = {}
    local B = BRx()
    if B and fn(B, "youOrders") then local ok, o = pcall(B.youOrders); if ok and type(o) == "table" and type(o.groups) == "table" then orders = o.groups end end
    local cards = {}
    for _, g in ipairs(order) do
        local fs = by[g]
        table.sort(fs, function(a, b) return (tonumber(a.n) or 0) > (tonumber(b.n) or 0) end)
        local c = { g = g, n = clip(cap(nameOf(g)), 60), o = orders[g], new = false, top = tonumber(fs[1].n) or 0 }
        for i = 1, math.min(4, #fs) do
            local f = fs[i]
            c["l" .. i] = clip(f.t, 140)
            c["s" .. i] = clip(WL.ageWord(f.h, h) .. ", " .. tostring(f.s), 70)
            c["k" .. i] = f.k
            if p.seen[f.id] == nil then c.new = true end
            if f.k == "camp" and c.w == nil then c.w = clip(f.t, 140); c.x, c.y = f.x, f.y end
        end
        if c.x == nil then c.x, c.y = fs[1].x, fs[1].y end
        local deeds = WL.store().deeds[g]
        if type(deeds) == "table" then
            local j = 0
            for i = #deeds, 1, -1 do
                j = j + 1
                if j > 3 then break end
                c["y" .. j] = clip(deeds[i].t, 120)
                c["w" .. j] = deeds[i].w
            end
        end
        cards[#cards + 1] = c
    end
    table.sort(cards, function(a, b) return a.top > b.top end)
    local out = {}
    for i = 1, math.min(40, #cards) do cards[i].top = nil; out[i] = cards[i] end
    return out
end
-- the history log, newest first (what this player knows; struck lines say why)
function WL.viewHistory(player)
    local p, key = WL.pdata(player)
    local d = WL.store()
    local out = {}
    for i = #d.hist, 1, -1 do
        local e = d.hist[i]
        local f = d.facts[tostring(e.id)]
        local mine = p.have[tostring(e.id)] ~= nil or (f and f.pend == key) or not flag("wlContact")
        if mine and (e.gone == nil or (tonumber(p.sync) or 0) >= (tonumber(e.hd) or 0) or (f and f.goneBy == key)) then
            out[#out + 1] = { t = clip(e.t, 140), s = clip(e.s, 60), k = e.k, g = e.g, day = math.floor((tonumber(e.hd) or 0) / 24) + 1, hr = math.floor((tonumber(e.hd) or 0) % 24),
                why = e.gone and clip(e.gone, 90) or nil, x = e.x, y = e.y }
            if #out >= 40 then break end
        end
    end
    return out
end
function WL.viewStatus(player)
    local p, key = WL.pdata(player)
    local newN = 0
    for _, f in pairs(WL.store().facts) do if WL.visible(f, p, key) and p.seen[f.id] == nil then newN = newN + 1 end end
    local h = hours()
    local away = flag("wlContact") and not WL.atCamp(player)
    return { newN = newN, away = away and true or false, last = p.sync and WL.ageWord(p.sync, h) or "never", contact = flag("wlContact") and true or false, on = WL.on() }
end

----------------------------------------------------------------------------------------------------------------
-- commands from the client (seen, erased)
----------------------------------------------------------------------------------------------------------------
WL.MAX_IDS = 38   -- most ids one wlSeen call may carry (the map sends 38 at a time)
function WL.markSeen(player, args)
    if type(args) ~= "table" then return 0 end
    local p = WL.pdata(player)
    local n = 0
    if args.all == true then -- only this player's own list
        for id in pairs(p.have) do p.seen[id] = true; n = n + 1 end
        return n
    end
    local facts = WL.store().facts
    for _, id in pairs(args) do
        if n >= WL.MAX_IDS then break end
        if type(id) == "string" and facts[id] ~= nil then p.seen[id] = true; n = n + 1 end
    end
    return n
end
-- the player rubbed our mark off (or pressed Forget): it stays off until there's newer news about it
function WL.markErased(player, args)
    if type(args) ~= "table" then return 0 end
    local p = WL.pdata(player)
    local d = WL.store()
    if args.all == true then
        for id, f in pairs(d.facts) do p.erased[id] = tonumber(f.ver) or 1 end
        return 1
    end
    local id = tostring(args.id or "")
    local f = d.facts[id]
    if f == nil then return 0 end
    p.erased[id] = tonumber(args.v) or tonumber(f.ver) or 1
    return 1
end
local Cmd = ALifeCmd
if type(Cmd) ~= "table" then pcall(require, "ALifeNPCOverhaul/ALifeCmd"); Cmd = ALifeCmd end
if type(Cmd) == "table" and fn(Cmd, "onServer") then
    -- never rethrown (an error would switch the command off); the first error per command is logged once
    local errOnce = {}
    local function safe(name, f)
        return function(player, args)
            local ok, err = pcall(f, player, args)
            if not ok and not errOnce[name] then errOnce[name] = true; print(TAG .. " " .. name .. " error (logged once): " .. tostring(err)) end
        end
    end
    Cmd.onServer("wlSeen", safe("wlSeen", function(player, args) WL.markSeen(player, args) end))
    Cmd.onServer("wlErased", safe("wlErased", function(player, args) WL.markErased(player, args) end))
end
local R = ALifeRemote
if type(R) == "table" and fn(R, "view") then
    R.view("wlMarks", function(p) return WL.viewMarks(p) end, {})
    R.view("wlGroups", function(p) return WL.viewGroups(p) end, {})
    R.view("wlHistory", function(p) return WL.viewHistory(p) end, {})
    R.view("wlStatus", function(p) return WL.viewStatus(p) end, { newN = 0, away = false, last = "never", on = true })
end

----------------------------------------------------------------------------------------------------------------
-- ticks + wraps
----------------------------------------------------------------------------------------------------------------
function WL.hourly()
    if not WL.on() then return end
    local h = hours()
    pcall(WL.fromBeliefs, h)
    pcall(WL.fromWars, h)
    pcall(WL.fromRuns, h)
    pcall(WL.fromPlaces, h)
    pcall(WL.ageOut, h)
    pcall(WL.weekly, h)
end
WL.eyeN = 0
function WL.minute()
    if not WL.on() then return end
    WL.eyeN = WL.eyeN + 1
    if WL.eyeN % 3 == 0 then
        local h = hours()
        for _, p in ipairs(campPlayers()) do pcall(WL.eyesFor, p, h) end
    end
    if WL.eyeN % 10 == 0 then pcall(WL.contactTick); pcall(WL.fromRuns, hours()) end
end
function WL.install()
    local B = BRx()
    if B and fn(B, "worldAdd") then
        K.wrap(B, "worldAdd", "WLWorldAdd", function(orig) return function(ev, ...)
            local e = orig(ev, ...)
            if e then pcall(WL.fromWorld, ev, e) end
            return e
        end end)
    end
    if B and fn(B, "partyLost") then
        K.wrap(B, "partyLost", "WLPartyLost", function(orig) return function(run, h, ...)
            if type(run) == "table" and run.from == "you" and run.kind == "scout" then pcall(WL.lostScout, run) end
            return orig(run, h, ...)
        end end)
    end
    if fn(M, "markFinalDead") then
        K.wrap(M, "markFinalDead", "WLGrave", function(orig) return function(uid, why, r, ...)
            local res = orig(uid, why, r, ...)
            pcall(WL.grave, uid, r, why)
            return res
        end end)
    end
    if fn(M, "nbRep") then
        K.wrap(M, "nbRep", "WLDeed", function(orig) return function(b, d, why, ...)
            local res = orig(b, d, why, ...)
            pcall(WL.deed, b, d, why)
            return res
        end end)
    end
    if B and fn(B, "youPins") then -- the camp's map pins: the World map writes them now (one writer)
        K.wrap(B, "youPins", "WLPins", function(orig) return function(...)
            if WL.on() then return 0 end
            return orig(...)
        end end)
    end
    local W = ALifeWalkie
    if type(W) == "table" and fn(W, "serverIncomingSeen") then
        K.wrap(W, "serverIncomingSeen", "WLWalkie", function(orig) return function(player, args, ...)
            local res = orig(player, args, ...)
            if type(args) == "table" and args.heard == true then pcall(WL.sync, player, "walkie") end
            return res
        end end)
    end
    return true
end
pcall(WL.install)
if type(Events) == "table" then
    if Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(WL.install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": " .. (WL.on() and "on" or "off") .. ", contact " .. (flag("wlContact") and "on" or "off")
                .. ", own eyes " .. (flag("wlOwnEyes") and "on" or "off") .. ", facts " .. tostring((function() local n = 0; for _ in pairs(WL.store().facts) do n = n + 1 end; return n end)()))
        end)
    end
    local function guard(name, f) return function() local ok, err = pcall(f); if not ok then print(TAG .. " " .. name .. " error: " .. tostring(err)) end end end
    local hourlyF, minuteF = guard("hourly", WL.hourly), guard("minute", WL.minute)
    if ALifeHealth and fn(ALifeHealth, "wrap") then hourlyF = ALifeHealth.wrap("WorldMapHour", hourlyF) or hourlyF; minuteF = ALifeHealth.wrap("WorldMapMin", minuteF) or minuteF end
    if Events.EveryHours then Events.EveryHours.Add(hourlyF) end
    if Events.EveryOneMinute then Events.EveryOneMinute.Add(minuteF) end
end
function WL.perf()
    return "worldmap: facts " .. S.facts .. ", gone " .. S.gone .. ", synced " .. S.synced .. ", letters " .. S.letters .. ", eyes " .. S.eyes .. ", heard " .. S.heard .. ", deeds " .. S.deeds
end
