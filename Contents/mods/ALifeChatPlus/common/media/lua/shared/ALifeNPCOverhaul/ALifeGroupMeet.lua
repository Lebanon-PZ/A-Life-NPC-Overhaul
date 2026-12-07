-- A-Life NPC Overhaul pre-1.0 (Dec 7 live test, entry 19): WHEN TWO GROUPS MEET.
-- A-Life (42.20 ChatterDirector.passNpcs -> meetPair) lets two groups that cross paths near a player trade one greeting
-- line each, then maybe gossip. Fights only if their factions are already hostile. Our brain works base to base only.
-- Joe: full meetings. On top of A-Life's greeting (its meetPair runs first, unchanged), now and then (groupMeet,
-- meetPct) the leaders stop and talk, and something comes of it, by how they stand (A-Life Relations), who they are
-- (outlaw registers, as A-Life's own spot list) and the odds (people, guns):
--   * shakedown: an outlaw side clearly stronger (meetOddsMul) leans on a non-outlaw side (meetShakedownPct). The weaker
--     pays (up to 2 real things from their packs: ammo, meds, food first) when unarmed or overwhelmed, else refuses
--     and it comes to a fight (ALifeTalkPatch.npcFeud: our NPC stand-off card if you're close, else they fight).
--   * news: groups that run a base (ours) swap what they know (Brain knowVisit both ways: places, crews, threats).
--   * trade (meetTradePct): one side short on food and holding ammo / meds, the other with food to spare: one for one,
--     real items (A-Life's own Scavenging.moveItem, kept as theirs with ShellState.markScavenged).
--   * join (meetJoinPct): one or two people meeting a group of 3+ that isn't hostile ask to come along: they take the
--     group's id and faction (and its base, if it has one).
-- Hostile pairs are left to A-Life's fight. Your party, camp, companions and Jeem residents never take part.
-- Remembered per pair (meetCoolH), written to the Activity-style log, to the base's events and, if you were there
-- (30 tiles), your chronicle. Settings: Groups, trade and the world.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeLLMTalk/ALifeLLMTalk_Main"
local Events = ALifeSide.hooks("world", "ALifeGroupMeet")

ALifeGroupMeet = ALifeGroupMeet or {}
local G = ALifeGroupMeet
local TAG = "[ALifeGroupMeet]"
G.stats = G.stats or { met = 0, shakedown = 0, paid = 0, refused = 0, news = 0, trade = 0, joined = 0 }
G.cool = G.cool or {}
G.OUTLAW = { outlaw = true, raider = true, gang = true, club = true, prison = true, crime = true } -- A-Life Presence.spotRegisters
G.LINES = {
    stop = { "Hold up. Who are you people?", "Easy. We're just passing.", "Morning. Quiet road today." },
    news = { "Anything out that way we should know about?", "Dead are thick past the river.", "Heard there's a group holed up north." },
    trade = { "We've got food. Need ammo.", "Swap you. Fair's fair.", "Deal." },
    join = { "Mind if we walk with you?", "Safer in numbers.", "Come on, then. Keep up." },
    shake = { "Hand over what you've got. Nobody gets hurt.", "Toll road. Pay up." },
    pay = { "Fine. Take it and go.", "Alright, alright. Here." },
    refuse = { "Not a chance.", "Come and take it." },
}

local M = ALifeLLMTalk
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return tonumber(h) or 0 end
local function roll(n) if type(ZombRand) == "function" then return ZombRand(n) end return 0 end
local function log(msg) print(TAG .. " " .. tostring(msg)) end

G.DEFAULTS = { groupMeet = true, meetPct = 60, meetCoolH = 12, meetShakedownPct = 50, meetTradePct = 50, meetJoinPct = 25, meetOddsMul = 1.5 }
G.ROWS = {
    { "groupMeet", "When two groups meet they stop and deal: news, trade, joining, or a shakedown by outlaws" },
    { "meetPct", "... chance a meeting comes to more than a greeting (percent)", { 25, 60, 100 } },
    { "meetCoolH", "... the same two groups deal again after this many game hours", { 4, 12, 48 } },
    { "meetShakedownPct", "... outlaws who clearly outmatch a group shake them down (percent)", { 0, 25, 50, 75 } },
    { "meetTradePct", "... a fair swap when one side needs what the other has (percent)", { 0, 25, 50, 75 } },
    { "meetJoinPct", "... a loner or pair asks to come along with a bigger group (percent)", { 0, 10, 25, 50 } },
    { "meetOddsMul", "... how much stronger counts as clearly outmatched (x)", { 1.25, 1.5, 2 } },
}
function G.settings()
    if type(M) ~= "table" or type(M.settings) ~= "table" then return end
    for k, v in pairs(G.DEFAULTS) do if M.settings[k] == nil then M.settings[k] = v end end
    if type(M.fileKeys) == "table" then
        local have = {}
        for _, k in ipairs(M.fileKeys) do have[k] = true end
        for k in pairs(G.DEFAULTS) do if not have[k] then M.fileKeys[#M.fileKeys + 1] = k end end
    end
    if type(M.settingRows) == "table" then
        local have = {}
        for _, r in ipairs(M.settingRows) do have[r[1]] = true end
        for _, r in ipairs(G.ROWS) do if not have[r[1]] then M.settingRows[#M.settingRows + 1] = r end end
    end
    if type(M.settingCatOf) == "table" then for _, r in ipairs(G.ROWS) do M.settingCatOf[r[1]] = "Groups, trade and the world" end end
end
G.settings()
function G.get(k)
    local v = nil
    if type(M) == "table" and type(M.settings) == "table" then v = M.settings[k] end
    if v == nil then v = G.DEFAULTS[k] end
    return v
end

----------------------------------------------------------------------------------------------------------------
-- a side of the meeting: A-Life's chatter unit { key, members = { { uid, actor, shell, x, y, z } } }
----------------------------------------------------------------------------------------------------------------
local function memOf(e) return type(e) == "table" and type(e.actor) == "table" and type(e.actor.memory) == "table" and e.actor.memory or {} end
function G.armed(shell)
    local a = false
    pcall(function()
        local w = shell:getPrimaryHandItem()
        a = w ~= nil and (type(instanceof) ~= "function" or instanceof(w, "HandWeapon"))
    end)
    return a
end
function G.registerOf(e)
    local gossip = PA().Gossip
    if fn(gossip, "registerOf") then local ok, r = pcall(gossip.registerOf, { actor = e.actor }); if ok and r then return tostring(r) end end
    return nil
end
-- people who never take part: your party / camp, companions, Jeem residents, someone under orders
function G.outOfIt(e)
    local m = memOf(e)
    local uid = tostring(e.uid or (e.actor and e.actor.uid) or "")
    if m.orderedTo ~= nil or m.robbery ~= nil or type(m.jimmyResident) == "table" or m.walkWith ~= nil then return true end
    if fn(M, "bucket") then local ok, party = pcall(M.bucket, "party"); if ok and type(party) == "table" and party[uid] then return true end end
    if fn(M, "settlerHome") and M.settlerHome(uid) then return true end
    local P = ALifeTalkPatch
    if fn(P, "companionOf") and P.companionOf(uid) then return true end
    return false
end
function G.side(unit)
    if type(unit) ~= "table" or type(unit.members) ~= "table" or #unit.members == 0 then return nil end
    local s = { key = tostring(unit.key), members = {}, n = 0, armed = 0, outlaw = false }
    for _, e in ipairs(unit.members) do
        if type(e) == "table" and e.actor ~= nil then
            if G.outOfIt(e) then return nil end
            s.members[#s.members + 1] = e
            s.n = s.n + 1
            if e.shell ~= nil and G.armed(e.shell) then s.armed = s.armed + 1 end
            if G.OUTLAW[G.registerOf(e) or ""] then s.outlaw = true end
            if s.leader == nil or memOf(e).groupRole == "leader" then s.leader = e end
        end
    end
    if s.n == 0 then return nil end
    s.strength = s.n + s.armed
    s.mem = memOf(s.leader)
    s.base = fn(M, "nbOfMember") and M.nbOfMember(s.leader.actor) or nil
    return s
end

----------------------------------------------------------------------------------------------------------------
-- goods: real things in their packs
----------------------------------------------------------------------------------------------------------------
function G.kindOf(item)
    local t = nil
    pcall(function() t = item:getFullType() end)
    if fn(M, "nbKindOf") then return M.nbKindOf(t) end
    return "other"
end
function G.goods(s, kind)
    local out = {}
    for _, e in ipairs(s.members) do
        pcall(function()
            local inv = e.shell:getInventory()
            local items = inv:getItems()
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it ~= nil and G.kindOf(it) == kind then out[#out + 1] = { item = it, inv = inv, owner = e } end
            end
        end)
    end
    return out
end
function G.move(entry, to)
    local pa = PA()
    local dest = nil
    pcall(function() dest = to.shell:getInventory() end)
    if dest == nil or entry == nil then return false end
    local ok = false
    if fn(pa.Scavenging, "moveItem") then
        local okM, r = pcall(pa.Scavenging.moveItem, entry.inv, dest, entry.item, to.shell)
        ok = okM and r == true
    end
    if ok and fn(pa.ShellState, "markScavenged") then pcall(pa.ShellState.markScavenged, entry.item) end -- theirs now: A-Life keeps it
    return ok
end

local function say(e, list)
    if e == nil or e.shell == nil or type(list) ~= "table" or #list == 0 then return end
    local text = list[roll(#list) + 1]
    if fn(M, "say") then pcall(M.say, e.shell, nil, text, { record = e.actor }) end
end
local function nameOf(e)
    local n = nil
    pcall(function() n = PA().Names.of(e.actor) end)
    return n and tostring(n) or "someone"
end
local function event(b, text) if b ~= nil and fn(M, "nbEvent") then pcall(M.nbEvent, b, text, "meet") end end
-- your chronicle, only if you were there
function G.witnessed(s)
    local p = nil
    pcall(function() p = ALifeSide.you() end)
    if p == nil or s.leader == nil then return false end
    local ok, d2 = pcall(function() return (p:getX() - s.leader.x) ^ 2 + (p:getY() - s.leader.y) ^ 2 end)
    return ok and d2 <= 30 * 30
end
function G.tell(a, b, what)
    log(what)
    if (G.witnessed(a) or G.witnessed(b)) and type(ALifeChronicle) == "table" and fn(ALifeChronicle, "add") then
        pcall(ALifeChronicle.add, { k = "other", who = nameOf(a.leader), what = what, gx = a.leader.x, gy = a.leader.y })
    end
end

----------------------------------------------------------------------------------------------------------------
-- the meeting
----------------------------------------------------------------------------------------------------------------
function G.pairKey(a, b) local x, y = tostring(a), tostring(b); if x < y then return x .. "|" .. y end return y .. "|" .. x end

function G.shakedown(rob, vic, h)
    G.stats.shakedown = G.stats.shakedown + 1
    say(rob.leader, G.LINES.shake)
    local odds = tonumber(G.get("meetOddsMul")) or 1.5
    -- unarmed, or overwhelmed (half again past "clearly outmatched"): they pay; armed and only outmatched: they refuse
    if vic.armed == 0 or rob.strength >= vic.strength * odds * 1.5 then
        local took = 0
        for _, kind in ipairs({ "ammo", "meds", "food" }) do
            for _, g in ipairs(G.goods(vic, kind)) do
                if took >= 2 then break end
                if G.move(g, rob.leader) then took = took + 1 end
            end
        end
        say(vic.leader, G.LINES.pay)
        G.stats.paid = G.stats.paid + 1
        G.tell(rob, vic, nameOf(rob.leader) .. "'s people shook down " .. nameOf(vic.leader) .. "'s on the road: " .. took .. " thing(s) handed over")
        return "paid", took
    end
    say(vic.leader, G.LINES.refuse)
    G.stats.refused = G.stats.refused + 1
    local P = ALifeTalkPatch
    if fn(P, "npcFeud") then pcall(P.npcFeud, tostring(rob.leader.uid or rob.leader.actor.uid), tostring(vic.leader.uid or vic.leader.actor.uid), "shakedown refused", 2, true) end
    G.tell(rob, vic, nameOf(vic.leader) .. " wouldn't pay " .. nameOf(rob.leader) .. "'s toll; it came to a fight")
    return "fight"
end

function G.trade(a, b)
    local function want(s) return #G.goods(s, "food") <= 1 end
    local function spare(s) return #G.goods(s, "food") >= 3 end
    local short, full = nil, nil
    if want(a) and spare(b) then short, full = a, b elseif want(b) and spare(a) then short, full = b, a end
    if short == nil then return nil end
    local pay = G.goods(short, "ammo")[1] or G.goods(short, "meds")[1]
    if pay == nil then return nil end
    local food = G.goods(full, "food")[1]
    if not G.move(pay, full.leader) then return nil end
    if not G.move(food, short.leader) then -- give it back
        local inv = nil
        pcall(function() inv = full.leader.shell:getInventory() end)
        G.move({ item = pay.item, inv = inv }, short.leader)
        return nil
    end
    G.stats.trade = G.stats.trade + 1
    say(short.leader, G.LINES.trade)
    G.tell(a, b, nameOf(short.leader) .. " traded " .. G.kindOf(pay.item) .. " for food with " .. nameOf(full.leader) .. "'s people")
    return "trade"
end

function G.join(a, b)
    local small, big = nil, nil
    if a.n <= 2 and b.n >= 3 then small, big = a, b elseif b.n <= 2 and a.n >= 3 then small, big = b, a end
    if small == nil or small.outlaw ~= big.outlaw then return nil end
    local gid = big.mem.groupId
    if gid == nil or gid == "" then return nil end
    local reg = PA().ActorRegistry
    if not fn(reg, "update") then return nil end
    local fac, haven = big.leader.actor.factionId, big.mem.havenId
    local n = 0
    for _, e in ipairs(small.members) do
        local ok = pcall(reg.update, tostring(e.actor.uid), e.actor.revision, function(r)
            r.memory = type(r.memory) == "table" and r.memory or {}
            r.memory.groupId, r.memory.groupRole = gid, nil
            if haven ~= nil then r.memory.havenId = haven end
            if fac ~= nil then r.factionId = fac end
        end)
        if ok then n = n + 1 end
    end
    if n == 0 then return nil end
    G.stats.joined = G.stats.joined + n
    say(small.leader, G.LINES.join)
    event(big.base, nameOf(small.leader) .. (n > 1 and " and company" or "") .. " met them on the road and came along")
    G.tell(a, b, nameOf(small.leader) .. (n > 1 and " and company" or "") .. " joined " .. nameOf(big.leader) .. "'s group on the road")
    return "join", n
end

function G.news(a, b, h)
    if a.base == nil or b.base == nil then return nil end
    local BR = ALifeBrain
    if not fn(BR, "knowVisit") then return nil end
    pcall(BR.knowVisit, a.base, b.base, h)
    pcall(BR.knowVisit, b.base, a.base, h)
    G.stats.news = G.stats.news + 1
    say(a.leader, G.LINES.news)
    event(a.base, "Met " .. tostring(b.base.name) .. " on the road and swapped news")
    event(b.base, "Met " .. tostring(a.base.name) .. " on the road and swapped news")
    return "news"
end

-- one meeting (A-Life's units); returns what came of it
function G.meet(ua, ub, now)
    if G.get("groupMeet") == false then return nil, "off" end
    local h = hours()
    local key = G.pairKey(ua and ua.key, ub and ub.key)
    if h < (G.cool[key] or -1e9) then return nil, "cooldown" end
    local a, b = G.side(ua), G.side(ub)
    if a == nil or b == nil then return nil, "not_free" end
    local rel = PA().Relations
    local st = "neutral"
    if fn(rel, "status") then local ok, s = pcall(rel.status, a.leader.actor, b.leader.actor); if ok and s then st = tostring(s) end end
    if st == "hostile" then return nil, "hostile" end -- A-Life's fight
    G.cool[key] = h + (tonumber(G.get("meetCoolH")) or 12)
    if roll(100) >= (tonumber(G.get("meetPct")) or 60) then return nil, "passed_by" end
    G.stats.met = G.stats.met + 1
    say(a.leader, G.LINES.stop)
    -- outlaws lean on a group they clearly outmatch
    local odds = tonumber(G.get("meetOddsMul")) or 1.5
    local friendly = st == "friendly" or st == "allied"
    for _, pair in ipairs({ { a, b }, { b, a } }) do
        local rob, vic = pair[1], pair[2]
        if not friendly and rob.outlaw and not vic.outlaw and rob.strength >= vic.strength * odds
                and roll(100) < (tonumber(G.get("meetShakedownPct")) or 50) then
            return G.shakedown(rob, vic, h)
        end
    end
    local got = {}
    local n = G.news(a, b, h)
    if n then got[#got + 1] = n end
    if roll(100) < (tonumber(G.get("meetTradePct")) or 50) then local t = G.trade(a, b); if t then got[#got + 1] = t end end
    if roll(100) < (tonumber(G.get("meetJoinPct")) or 25) then local j = G.join(a, b); if j then got[#got + 1] = j end end
    if #got == 0 then
        G.tell(a, b, nameOf(a.leader) .. "'s and " .. nameOf(b.leader) .. "'s people stopped and talked a while")
        return "talked"
    end
    return table.concat(got, "+")
end

function G.install()
    G.settings()
    local D = PA().ChatterDirector
    if type(D) ~= "table" or not fn(D, "meetPair") then return false end
    if D._alnoMeet then return true end
    D._alnoMeet = true
    local meetPair = D.meetPair
    D.meetPair = function(a, b, best, pairKey, percent, now, ...)
        local r = meetPair(a, b, best, pairKey, percent, now, ...)
        if r == 1 then pcall(G.meet, a, b, now) end -- A-Life's greeting happened: both calm, not hostile
        return r
    end
    log("ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": groups that meet stop and deal (news, trade, joining, shakedowns) "
        .. (G.get("groupMeet") ~= false and "on" or "off"))
    return true
end
if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(G.install) end) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(function() pcall(G.install) end) end
end
