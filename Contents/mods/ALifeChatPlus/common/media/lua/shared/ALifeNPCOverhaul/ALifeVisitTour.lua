-- A-Life NPC Overhaul: the TOUR (docs/PLAN-VISIT.md V2) and GESTURES (V4). They walk with you whatever their stance
-- (a walking claim renewed each game minute), remark once on each real thing they pass, good or bad (G8). A remark
-- can prompt a question of its topic. Leave them and they look around alone.
require "ALifeNPCOverhaul/ALifeVisit"
require "ALifeNPCOverhaul/ALifeVisitTalk"
local Events = ALifeSide.hooks("world", "ALifeVisitTour")
local V = ALifeVisit
local fn = V.fn
local TAG = "[ALifeVisitTour]"

local function patch() return type(ALifeTalkPatch) == "table" and ALifeTalkPatch or nil end
-- walk toward (x, y), the same claim A-Life Talk Patch walks leavers with
function V.walkTo(uid, x, y, player)
    local P = patch()
    if not (P and fn(P, "claim")) or x == nil then return false end
    local ok, res = pcall(P.claim, tostring(uid), "leave", { ms = 90000, anchor = { x = math.floor(x), y = math.floor(y), z = 0 }, player = player })
    return ok and res == true
end
function V.stopWalk(uid)
    local P = patch()
    if P and fn(P, "release") then pcall(P.release, tostring(uid), "visit over") end
end
V.onEnd = function(v) V.stopWalk(v.uid); for _, u in ipairs(v.others or {}) do V.stopWalk(u) end end

function V.follow(v, player, base)
    local x, y = V.posOf(v.uid)
    local px, py = nil, nil
    pcall(function() px, py = player:getX(), player:getY() end)
    if x == nil or px == nil then return end
    local d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
    if d > V.num("visitTourTiles") then
        v.alone = true -- looks around alone: a spot inside the base
        local a = V.areas(base)[1]
        if a and a.x1 then V.walkTo(v.uid, a.x1 + V.roll(math.max(1, a.x2 - a.x1 + 1)), a.y1 + V.roll(math.max(1, a.y2 - a.y1 + 1)), player) end
        return
    end
    v.alone = nil
    if d > 3 then V.walkTo(v.uid, px + 1, py + 1, player) end
    local i = 0
    for _, u in ipairs(v.others or {}) do i = i + 1; V.walkTo(u, x - i - 1, y + 1, player) end
end

----------------------------------------------------------------------------------------------------------------
-- the things they pass
----------------------------------------------------------------------------------------------------------------
local function nearResidents(v, base, tiles)
    local x, y = V.posOf(v.uid)
    if x == nil then return {} end
    local out = {}
    for _, r in ipairs(V.residentsAt(base)) do
        local rx, ry = V.posOf(r.uid, r)
        if rx ~= nil and (rx - x) ^ 2 + (ry - y) ^ 2 <= tiles * tiles and tostring(r.uid) ~= tostring(v.uid) then out[#out + 1] = r end
    end
    return out
end
-- squares round them (small, once a game minute)
local function lookAround(v, tiles, f)
    local x, y, z = V.posOf(v.uid)
    if x == nil then return end
    local cell = nil
    pcall(function() cell = getCell() end)
    if cell == nil then return end
    for dx = -tiles, tiles do
        for dy = -tiles, tiles do
            local sq = nil
            pcall(function() sq = cell:getGridSquare(math.floor(x) + dx, math.floor(y) + dy, math.floor(z or 0)) end)
            if sq ~= nil then f(sq) end
        end
    end
end
local function bodiesNear(v)
    local found = false
    lookAround(v, 6, function(sq)
        if found then return end
        local ok, b = pcall(function() return sq:getDeadBody() end) -- unverified on 42.21, guarded
        if ok and b ~= nil then found = true end
    end)
    return found
end
local function zombiesInside(base)
    local n = 0
    pcall(function()
        local list = getCell():getZombieList()
        for i = 0, list:size() - 1 do
            local z = list:get(i)
            if V.distToBase(base, z:getX(), z:getY()) == 0 then n = n + 1 end
        end
    end)
    return n
end
V.zombiesInside = zombiesInside
local function sick(base)
    for _, r in ipairs(V.residentsAt(base)) do
        local hp = tonumber(type(r.memory) == "table" and r.memory.health) or 100
        if hp <= 1.5 then hp = hp * 100 end
        if hp < 50 then return true end
    end
    return false
end
local function medicHome(base)
    for _, r in ipairs(V.residentsAt(base)) do
        local j = nil
        if fn(ALifeWork, "current") then pcall(function() j = ALifeWork.current(tostring(r.uid)) end) end
        local role = type(r.memory) == "table" and r.memory.role or nil
        local s = string.lower(tostring(j) .. " " .. tostring(role))
        if string.find(s, "medic", 1, true) or string.find(s, "doctor", 1, true) then return true end
    end
    return false
end

-- each: when(v, base) -> the move (+ good, - bad), or nil if there is nothing to see
V.THINGS = {
    { id = "food", topic = "Food", cause = "the stores", badCause = "how thin the stores are",
        when = function(v, base) local t = V.truth.food(base); if t == nil then return nil end return t and 4 or -4 end,
        good = { "That's a lot of food.", "You've been busy." }, bad = { "Not much on those shelves.", "That's all of it?" } },
    { id = "beds", topic = "People", cause = "the beds", badCause = "nowhere to sleep",
        when = function(v, base)
            local R = V.J() and V.J().Residents
            local free = nil
            pcall(function() free = tonumber((R.inviteRoom(base, 1))) end)
            if free == nil then return nil end
            return free > 0 and 3 or -4
        end,
        good = { "A real bed. Huh." }, bad = { "Where would I even sleep?" } },
    { id = "walls", topic = "Safety", cause = "the walls", badCause = "the broken walls",
        when = function(v, base) local t = V.truth.walls(base, v); if t == nil then return nil end return t and 4 or -3 end,
        good = { "Walls all round. Good." }, bad = { "You've got holes in your fence." } },
    { id = "medic", topic = "Safety", cause = "having a medic", when = function(v, base) return medicHome(base) and 3 or nil end,
        good = { "You've got a medic. That's something." }, bad = {} },
    { id = "people", topic = "People", cause = "your people",
        when = function(v, base) return #nearResidents(v, base, 8) > 0 and 2 or nil end,
        good = { "Nice to see faces.", "People who aren't trying to kill me. Nice." }, bad = {} },
    { id = "dead", topic = "Safety", badCause = "the bodies",
        when = function(v) return bodiesNear(v) and -5 or nil end, good = {}, bad = { "You leave them lying like that?" } },
    { id = "zeds", topic = "Safety", badCause = "the dead inside your fence",
        when = function(v, base) return zombiesInside(base) > 0 and -6 or nil end, good = {}, bad = { "There's one of them inside." } },
    { id = "sick", topic = "People", badCause = "your sick",
        when = function(v, base) return sick(base) and -3 or nil end, good = {}, bad = { "Someone here's in a bad way." } },
}
function V.noticeNext(v, record, player, base)
    v.seenSet = v.seenSet or {}
    local x, y = V.posOf(v.uid)
    if x == nil or V.distToBase(base, x, y) > 3 then return end
    for _, t in ipairs(V.THINGS) do
        if not v.seenSet[t.id] then
            local ok, d = pcall(t.when, v, base)
            if ok and d ~= nil and d ~= 0 then
                v.seenSet[t.id] = true
                local lines = d > 0 and t.good or t.bad
                if #lines > 0 then V.say(v.uid, V.pick(lines), player) end
                V.move(v, d > 0 and "tour" or "bad", d, d > 0 and t.cause or t.badCause)
                if v.scout == nil or t.topic == "Safety" or t.topic == "People" then V.ask(v, record, player, base, t.topic) end
                return -- one remark a minute
            end
        end
    end
end

-- their top worry, said once at the start
V.WORRY = { hungry = "I haven't eaten right in days.", hurt = "I'm not in great shape.", alone = "It's been just me out there a while.", scared = "Out there's getting bad." }
function V.worryLine(v, record, player)
    local needs = {}
    pcall(function() needs = V.J().Needs.needs(record.memory) or {} end)
    local hp = tonumber(record.memory and record.memory.health) or 100
    if hp <= 1.5 then hp = hp * 100 end
    local k = nil
    if (tonumber(needs.hunger) or 0) >= 40 then k = "hungry" elseif hp < 60 then k = "hurt" elseif v.why == "fear" or V.night() then k = "scared" elseif #(v.others or {}) == 0 then k = "alone" end
    if v.scout ~= nil then k = V.pick({ "hungry", "alone", "hurt" }) end -- G: the story doesn't fit what you can see
    if k ~= nil then V.say(v.uid, V.WORRY[k], player) end
end
local oldVisit = V.onVisit
V.onVisit = function(v, record, player, base)
    if oldVisit then oldVisit(v, record, player, base) end
    V.worryLine(v, record, player)
end

V.tickers[#V.tickers + 1] = function(v, record, player, base, h)
    if v.scout == nil then V.follow(v, player, base) end -- a scout wanders its own way (ALifeVisitScout)
    V.noticeNext(v, record, player, base)
end

-- G22: a stray inside is just seen (a remark). Three or more is a fight: the visit stands still until it is over;
-- how it ended counts: nobody lost = plus, losing people = minus
function V.trouble(v, record, base)
    local z = zombiesInside(base)
    local R = V.J() and V.J().Residents
    local n = nil
    pcall(function() n = R.headcount(base.id) end)
    if z > 0 then
        if not v.inTrouble then v.inTrouble, v.heads = true, n end
        return z >= 3
    end
    if v.inTrouble then
        v.inTrouble = nil
        if v.heads ~= nil and n ~= nil and n < v.heads then V.move(v, "bad", -6, "losing people")
        else V.move(v, "other", 3, "how you handled that") end
    end
    return false
end

----------------------------------------------------------------------------------------------------------------
-- V4 gestures: food / water given, wound treated. Small, once per kind, never a minus. Nothing for the proud.
----------------------------------------------------------------------------------------------------------------
function V.gesture(uid, kind, player)
    local v = V.visits()[tostring(uid)]
    if v == nil or v.phase ~= "visiting" then return false end
    v.gestures = v.gestures or {}
    if v.gestures[kind] then return false end
    local record = V.rec(uid)
    if record == nil then return false end
    local temper = ""
    pcall(function() temper = tostring(ProjectALife.Speech.contextFor(record, player).temperament or "") end)
    if temper == "veteran" or temper == "predator" then return false end
    local needs = {}
    pcall(function() needs = V.J().Needs.needs(record.memory) or {} end)
    local fits = (kind == "food" and (tonumber(needs.hunger) or 0) >= 30) or (kind == "water" and (tonumber(needs.thirst) or 0) >= 30)
        or kind == "wound"
    if not fits then return false end
    v.gestures[kind] = true
    V.move(v, "other", V.num("visitGestureBonus"), kind == "wound" and "being patched up" or ("the " .. kind))
    return true
end
local WATER = { "water", "waterbottle", "popbottle", "bottle", "juice", "soda", "drink" }
function V.kindOfItem(fullType)
    local t = string.lower(tostring(fullType or ""))
    for _, w in ipairs(WATER) do if string.find(t, w, 1, true) then return "water" end end
    local food = nil
    pcall(function()
        local item = ScriptManager.instance:getItem(fullType)
        local typ = item and (item.getTypeString and item:getTypeString() or tostring(item:getType()))
        food = typ ~= nil and string.find(string.lower(tostring(typ)), "food", 1, true) ~= nil
    end)
    return food and "food" or nil
end
function V.wrapGifts()
    local G = ALifeGivenKeep
    if G ~= nil and type(G.onGiven) == "function" and not V._given then
        V._given = true
        local orig = G.onGiven
        G.onGiven = function(ev, ...)
            if type(ev) == "table" and ev.uid ~= nil then
                local k = V.kindOfItem(ev.fullType)
                if k ~= nil then pcall(V.gesture, ev.uid, k, nil) end
            end
            return orig(ev, ...)
        end
    end
    local M = ALifeLLMTalk
    if M ~= nil and type(M.onTreatGift) == "function" and not V._treat then
        V._treat = true
        local orig = M.onTreatGift
        M.onTreatGift = function(player, listener, items, ...)
            if listener and listener.record then pcall(V.gesture, listener.record.uid, "wound", player) end
            return orig(player, listener, items, ...)
        end
    end
end
if Events ~= nil and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(V.wrapGifts) end) end
print(TAG .. " loaded")
return V
