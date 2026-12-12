-- A-Life NPC Overhaul: SCOUTS and WALK-INS (docs/PLAN-VISIT.md V7, G1, G18, G19, "Scout, obvious", theft noticed).
-- A hostile group whose picture of you is weak sends a real member posing as a drifter. They can be caught by what
-- they do. Unspotted: a strong group learns your camp (they make an excuse and go), a weak or hungry one has them
-- join and carry real things off later. Walk-ins: real people turn up uninvited, weighted by how you look.
require "ALifeNPCOverhaul/ALifeVisit"
require "ALifeNPCOverhaul/ALifeVisitTalk"
require "ALifeNPCOverhaul/ALifeVisitTour"
require "ALifeNPCOverhaul/ALifeVisitPeople"
local Events = ALifeSide.hooks("world", "ALifeVisitScout")
local V = ALifeVisit
local RC = ALifeRecruit
local fn = V.fn
local TAG = "[ALifeVisitScout]"

local function BR() return type(ALifeBrain) == "table" and ALifeBrain or nil end
function V.groupBase(record)
    local M = ALifeLLMTalk
    if not fn(M, "nbOfMember") then return nil end
    local ok, b = pcall(M.nbOfMember, record)
    return ok and b or nil
end
function V.hostileGroup(b)
    if b == nil then return false end
    local B = BR()
    if B and fn(B, "truth") then
        local ok, t = pcall(B.truth, b.id)
        if ok and t and t.hostile then return true end
    end
    return (b.dir and b.dir.creed == "raiders") or b.trade == "warband" or b.trade == "slavers" or false
end
-- weak intel: their brain would only send a scout
function V.weakIntel(b)
    local B = BR()
    if not (B and fn(B, "of") and fn(B, "confNow")) then return true end
    local ok, c = pcall(function() return B.confNow(b, B.of(b).know["you"]) end)
    return not ok or (tonumber(c) or 0) < 0.5
end
function V.asScout(record)
    if V.set("visitScouts") == false then return nil end
    local b = V.groupBase(record)
    if b == nil or not V.hostileGroup(b) or not V.weakIntel(b) then return nil end
    return { gid = b.id, gname = b.name }
end
-- every visit that starts walking is checked for who sent them
local send = RC.sendVisit
RC.sendVisit = function(record, shell, player, base)
    if not send(record, shell, player, base) then return false end
    local v = V.visits()[tostring(record.uid)]
    if v ~= nil then v.scout = V.asScout(record) end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- the tells: what a scout does that a watcher can catch
----------------------------------------------------------------------------------------------------------------
-- the places they drift to: your stores, your walls/gate, the guard
function V.drift(v, record, player, base, h)
    if v.scout == nil then return end
    if h - (v.driftH or -1) < 0.1 then return end
    v.driftH = h
    local spots = {}
    if type(ALifeSteward) == "table" and fn(ALifeSteward, "storesOf") then
        local ok, list = pcall(ALifeSteward.storesOf, base)
        if ok and type(list) == "table" and list[1] then spots[#spots + 1] = { x = list[1].x, y = list[1].y, word = "by the stores" } end
    end
    if v.gate then spots[#spots + 1] = { x = v.x, y = v.y, word = "by the gate" } end
    local a = V.areas(base)[1]
    if a and a.x1 then
        spots[#spots + 1] = { x = a.x1, y = (a.y1 + a.y2) / 2, word = "along the walls" }
    end
    for _, r in ipairs(V.residentsAt(base)) do
        local j = nil
        if fn(ALifeWork, "current") then pcall(function() j = ALifeWork.current(tostring(r.uid)) end) end
        if j == "guard" then
            local x, y = V.posOf(r.uid, r)
            if x then spots[#spots + 1] = { x = x + 2, y = y + 2, word = "near the guard post" } end
            break
        end
    end
    if #spots == 0 then return end
    local pickAt = V.roll(#spots) + 1
    if V.night() and v.gate then
        for i, s in ipairs(spots) do if s.word == "by the gate" then pickAt = i end end
    end
    local s = spots[math.min(pickAt, #spots)]
    V.walkTo(v.uid, s.x, s.y, player)
    v.doing = s.word
    V.pushChip(v, nil)
end
V.tickers[#V.tickers + 1] = V.drift

-- someone of yours knows them: "I've seen her with the Rivermen." (only with real history)
function V.vouchAgainst(v, record, player, base)
    if v.scout == nil or v.recognised then return end
    local x, y = V.posOf(v.uid)
    local near = V.num("visitResidentTiles")
    for _, res in ipairs(V.residentsAt(base)) do
        local rx, ry = V.posOf(res.uid, res)
        if x and rx and (rx - x) ^ 2 + (ry - y) ^ 2 <= near * near then
            local k = V.opinionOf(res, record)
            local same = V.havenOf(res) == v.scout.gid
            if same or k == "cold" then
                v.recognised = true
                V.say(res.uid, "I've seen " .. V.first(record) .. " with " .. tostring(v.scout.gname or "that lot") .. ".", player)
                V.move(v, "residents", -V.num("visitResidentCap"), V.first(res))
                return
            end
        end
    end
end
V.tickers[#V.tickers + 1] = V.vouchAgainst

----------------------------------------------------------------------------------------------------------------
-- spotted (G18): a resident on guard or near them; first a whisper, then a catch
----------------------------------------------------------------------------------------------------------------
function V.spotRoll(v, record, player, base, h)
    if v.scout == nil or v.spotAsk ~= nil or v.spotDone then return end
    if h - (v.spotH or v.arrivedH) < 0.5 then return end
    v.spotH = h
    local x, y = V.posOf(v.uid)
    local sharp = nil
    for _, res in ipairs(V.residentsAt(base)) do
        local rx, ry = V.posOf(res.uid, res)
        local j = nil
        if fn(ALifeWork, "current") then pcall(function() j = ALifeWork.current(tostring(res.uid)) end) end
        if j == "guard" or (x and rx and (rx - x) ^ 2 + (ry - y) ^ 2 <= 64) then sharp = res; break end
    end
    if sharp == nil then return end
    local pct = V.num("visitSpotChance") * (V.night() and 0.6 or 1)
    if not V.chance(pct) then return end
    if not v.whispered then
        v.whispered = true
        V.say(sharp.uid, "Keep an eye on that one. Keeps counting us.", player)
        return
    end
    V.askSpot(v, record, player, V.first(sharp) .. " says " .. V.first(record) .. " is counting your people.")
end
V.tickers[#V.tickers + 1] = V.spotRoll

V.SPOT_OPTIONS = { { id = "go", label = "Let them go.", tone = "normal" }, { id = "hold", label = "Hold them.", tone = "important" },
    { id = "run", label = "Run them off.", tone = "risky" } }
function V.askSpot(v, record, player, why)
    if v.spotAsk ~= nil then return end
    v.qn = (v.qn or 0) + 1
    local id = "VISIT#" .. tostring(v.uid) .. "#" .. tostring(v.qn)
    v.spotAsk = { id = id, untilH = V.askUntilH(), text = why }
    V.markOpen(id, player)
    ALifeCmd.reply(player, "visitAskOpen", { id = id, uid = tostring(v.uid), name = V.name(record), topic = "Caught", kind = "callout",
        text = why, options = V.SPOT_OPTIONS, seconds = V.num("visitAskSec"), autoOpen = true })
end
-- their group learns they were caught
function V.groupKnows(v, record, how)
    local B = BR()
    local b = v.scout and fn(ALifeLLMTalk, "nbOf") and ALifeLLMTalk.nbOf(v.scout.gid) or nil
    if B == nil or b == nil then return end
    pcall(function() local s = B.of(b); s.youTrust = math.max(0, (tonumber(s.youTrust) or 50) - (how == "go" and 10 or 25)) end)
    if how ~= "go" and fn(B, "grudge") then pcall(B.grudge, b, "you", 10, "caught our scout") end
end
function V.hold(player, record)
    local P = ALifeBondsPower
    if not fn(P, "take") then return false end
    pcall(ProjectALife.Talk.writeMemory, record.uid, function(m)
        m.orderedTo = { kind = "surrender", playerKey = ALifeBonds and ALifeBonds.keyOf(player) or nil, untilMs = V.ms() + 600000 }
    end)
    local ok, done = pcall(P.take, player, tostring(record.uid))
    return ok and done == true
end
function V.spotAnswer(v, player, option)
    if v.spotAsk == nil then return false end
    if option ~= "go" and option ~= "hold" and option ~= "run" then return false end
    local record = V.rec(v.uid)
    if record == nil then v.spotAsk = nil; return false end
    v.spotAsk, v.spotDone = nil, true
    V.groupKnows(v, record, option)
    local base = V.base(v)
    V.crewJoinOthers(v)
    if option == "hold" and V.hold(player, record) then
        V.tell(player, V.name(record) .. " was a scout. You're holding them.")
        V.chron("other", record, V.first(record) .. " was caught scouting your place. You're holding them.")
        V.finish(v, "held")
        return true
    end
    if option == "run" then V.say(v.uid, "Alright, alright. I'm gone.", player) end
    v.causes = { { w = "being caught", d = -20 } }
    V.chron("other", record, V.first(record) .. " was caught scouting your place and " .. (option == "run" and "run off." or "let go."))
    V.leave(v, record, player, base or { name = "your base" }, option == "go" and "...Yeah. I'll go." or "")
    return true
end

----------------------------------------------------------------------------------------------------------------
-- you can confront them: "Who sent you?"
----------------------------------------------------------------------------------------------------------------
function V.confrontSaid(text)
    local t = string.lower(tostring(text or ""))
    return string.find(t, "who sent you", 1, true) ~= nil
end
V.HONEST_OFFENDED = { "Nobody sent me. What's wrong with you?", "Sent me? I walked here on my own feet." }
V.BAD_LIES = { "What? Nobody. I'm... on my own. Always.", "Sent? No. Why would anyone... no." }
function V.confront(v, player)
    if v.phase ~= "visiting" or v.confronted or v.spotDone then return false end
    local record = V.rec(v.uid)
    if record == nil then return false end
    v.confronted = true
    if v.scout == nil then
        V.say(v.uid, V.pick(V.HONEST_OFFENDED), player)
        V.move(v, "other", -6, "being accused")
        return true
    end
    local temper = ""
    pcall(function() temper = tostring(ProjectALife.Speech.contextFor(record, player).temperament or "") end)
    local pct = V.num("visitConfrontCrack") * ((temper == "fresh" and 1.5) or ((temper == "veteran" or temper == "predator") and 0.6) or 1)
    if V.chance(pct) then
        V.say(v.uid, "...Alright. They wanted to know what you've got.", player)
        V.askSpot(v, record, player, V.first(record) .. " cracked. " .. tostring(v.scout.gname or "A hostile group") .. " sent them.")
    else
        V.say(v.uid, V.pick(V.BAD_LIES), player)
    end
    return true
end
function V.nearestVisit(player, tiles)
    local px, py = nil, nil
    pcall(function() px, py = player:getX(), player:getY() end)
    if px == nil then return nil end
    local best, bd = nil, tiles * tiles
    for _, v in pairs(V.visits()) do
        if v.phase == "visiting" then
            local x, y = V.posOf(v.uid)
            if x and (x - px) ^ 2 + (y - py) ^ 2 <= bd then best, bd = v, (x - px) ^ 2 + (y - py) ^ 2 end
        end
    end
    return best
end
function V.confrontTyped(player)
    local v = V.nearestVisit(player, 10)
    return v ~= nil and V.confront(v, player)
end
if fn(ALifeCmd, "onServer") then
    ALifeCmd.onServer("visitConfront", function(player, a)
        local v = type(a) == "table" and a.uid and V.visits()[tostring(a.uid)] or nil
        if v ~= nil and V.nearestVisit(player, 15) == v then V.confront(v, player) end
    end)
end

----------------------------------------------------------------------------------------------------------------
-- unspotted (G19): the group decides
----------------------------------------------------------------------------------------------------------------
function V.strongGroup(b)
    local B = BR()
    if B == nil or b == nil then return false end
    local hungry, mine, theirs = false, 1, 1
    pcall(function() hungry = B.foodDays(b) < 3 end)
    pcall(function() theirs = B.str(b) end)
    pcall(function() mine = (B.truth("you") or {}).str or 1 end)
    return not hungry and theirs >= mine
end
function V.report(v, base)
    local B = BR()
    local b = v.scout and fn(ALifeLLMTalk, "nbOf") and ALifeLLMTalk.nbOf(v.scout.gid) or nil
    if B == nil or b == nil or not fn(B, "learn") then return false end
    local x, y = V.arrivalSpot(base)
    local walls = V.truth.walls(base, v) and 1 or 0
    local crew = V.heads(base) -- the real headcount (V.truth.people only answers yes or no)
    local items = 0
    pcall(function() items = tonumber(V.J().Residents.stores.foodCount(base).items) or 0 end)
    pcall(B.learn, b, "you", { walls = walls, crew = crew, food = items / math.max(1, crew), x = x, y = y }, 0.9, "scout")
    -- the scouting group's own log names who counted (the report itself has no player-facing text)
    if fn(B, "event") then pcall(B.event, b, tostring(v.scout and v.scout.gname or b.name or "Their") .. "'s scout counted " .. crew .. (crew == 1 and " person" or " people") .. " at your base", "brain") end
    return true
end
local oldIntercept = V.intercept
V.intercept = function(v, how, record, player, base)
    if v.scout == nil then return oldIntercept and oldIntercept(v, how, record, player, base) or nil end
    if v.spotAsk ~= nil then
        if V.askExpired(v.spotAsk) then V.spotAnswer(v, player, "go") end
        return "spot"
    end
    local b = fn(ALifeLLMTalk, "nbOf") and ALifeLLMTalk.nbOf(v.scout.gid) or nil
    if V.strongGroup(b) then
        V.report(v, base)
        v.causes = {}
        return V.leave(v, record, player, base, V.pick(V.LEAVE_LINES))
    end
    return V.join(v, record, player, base)
end
local oldJoin = V.onJoin
V.onJoin = function(v, record, player, base)
    if oldJoin then oldJoin(v, record, player, base) end
    if v.scout == nil then return end
    V.bucket("visitHeist")[tostring(record.uid)] = { uid = tostring(record.uid), gid = v.scout.gid, gname = v.scout.gname,
        baseId = base.id, key = v.key, atH = V.hours() + V.num("visitHeistDays") * 24 }
end

----------------------------------------------------------------------------------------------------------------
-- the heist: real things off your stores, into their bag, and they walk home
----------------------------------------------------------------------------------------------------------------
local function takeFrom(base, shell, want)
    local ST = ALifeSteward
    if not (type(ST) == "table" and fn(ST, "storesOf")) or shell == nil then return {} end
    local taken = {}
    local ok, list = pcall(ST.storesOf, base)
    if not ok then return taken end
    local bag = nil
    pcall(function() bag = shell:getInventory() end)
    if bag == nil then return taken end
    -- meds, food, ammo first (like any thief: ALifeBrainLaw); whatever else only if that is all there is
    local WORTH = { Food = true, Ammo = true, FirstAid = true }
    local function wanted(it)
        local ok, c = pcall(function() return it:getDisplayCategory() end)
        return ok and WORTH[tostring(c)] == true
    end
    for pass = 1, 2 do for _, s in ipairs(list or {}) do
        if #taken >= want then break end
        pcall(function()
            local sq = getCell():getGridSquare(math.floor(s.x), math.floor(s.y), math.floor(s.z or 0))
            if sq == nil then return end
            local objs = sq:getObjects()
            for i = 0, objs:size() - 1 do
                local o = objs:get(i)
                for c = 0, (o:getContainerCount() or 0) - 1 do
                    local inv = o:getContainerByIndex(c)
                    local items = inv:getItems()
                    for k = items:size() - 1, 0, -1 do
                        if #taken >= want then return end
                        local it = items:get(k)
                        if pass == 2 or wanted(it) then
                            inv:Remove(it)
                            if ALifeSide.server() and type(sendRemoveItemFromContainer) == "function" then sendRemoveItemFromContainer(inv, it) end
                            bag:AddItem(it)
                            taken[#taken + 1] = it:getFullType()
                        end
                    end
                end
            end
        end)
    end end
    return taken
end
V.takeFrom = takeFrom
function V.heist(row)
    local uid = row.uid
    local record, shell = V.rec(uid), V.shell(uid)
    if record == nil or record.lifecycle == "dead" then V.bucket("visitHeist")[uid] = nil; return "dead" end
    local base = nil
    pcall(function() base = V.J().BaseAreas.base(row.baseId) end)
    if base == nil or shell == nil then return "wait" end
    local taken = takeFrom(base, shell, 3 + V.roll(3))
    if #taken == 0 then return "wait" end
    for _, t in ipairs(taken) do
        if fn(ALifeGivenKeep, "note") then pcall(ALifeGivenKeep.note, uid, t, 1) end
    end
    V.bucket("visitHeist")[uid] = nil
    V.bucket("visitStolen")[uid] = { uid = uid, key = row.key, who = V.first(record), gid = row.gid, gname = row.gname, n = #taken, h = V.hours(), baseId = row.baseId }
    local M = ALifeLLMTalk
    -- M.baseLeave only marks a settler "away" and drops their hold order and resident claim: they stay on the roster and
    -- in Jeem's residents. So they are taken out for good: Jeem's own "one resident leaves of their own accord" (no grudge,
    -- no letter), our roster rows, then the visit's chip and markers through V.finish.
    local owner = V.ownerOnline(row) -- the player this scout joined (row.key)
    if fn(M, "baseLeave") then pcall(M.baseLeave, uid, owner, "slipping away") end
    local Rs = V.J() and V.J().Residents or nil
    local fresh = V.rec(uid)
    if fn(Rs, "leaveOnTheirOwn") and fresh ~= nil then pcall(Rs.leaveOnTheirOwn, fresh, "slipped away") end
    if fn(ALifeTalkPatch, "baseDrop") then pcall(ALifeTalkPatch.baseDrop, uid, "slipped away") end
    if fn(M, "bucket") then pcall(function() M.bucket("settlers")[uid] = nil end) end
    V.finish({ uid = uid, key = row.key, baseId = row.baseId, scout = { gid = row.gid, gname = row.gname } }, "slipped")
    local b = fn(M, "nbOf") and M.nbOf(row.gid) or nil
    if b ~= nil and b.x ~= nil and fn(M, "lvSend") then pcall(M.lvSend, uid, { tx = b.x, ty = b.y, tag = "visitHome" }) end
    return "gone"
end
function V.heistHour()
    if not V.night() then return end
    local h = V.hours()
    local due = {}
    for _, row in pairs(V.bucket("visitHeist")) do if h >= (tonumber(row.atH) or 0) then due[#due + 1] = row end end
    for _, row in ipairs(due) do pcall(V.heist, row) end
end
if Events ~= nil and Events.EveryHours ~= nil then Events.EveryHours.Add(V.heistHour) end

-- theft noticed: a roll per resident per day, the steward weighs most
function V.noticeChance(base, player)
    local people = V.residentsAt(base)
    local n = #people
    local pct = V.num("visitTheftNotice")
    if V.set("visitTheftPerHead") == false then n = math.min(1, n) end
    local none = 1
    local steward = nil
    if type(ALifeSteward) == "table" and fn(ALifeSteward, "who") then pcall(function() steward = ALifeSteward.who(player) end) end
    for i = 1, n do
        local p = pct
        if steward ~= nil and tostring(people[i].uid) == tostring(steward) then p = pct * V.num("visitTheftStewardMult") end
        none = none * (1 - math.min(100, p) / 100)
    end
    return math.floor((1 - none) * 100 + 0.5), steward
end
-- a Brain 6 case on your camp's book; the thief is already gone
function V.openCase(row)
    local B = BR()
    if not (B and fn(B, "lawOf") and fn(B, "youRec")) then return false end
    local ok = pcall(function()
        local L = B.lawOf(B.youRec())
        L.seq = (tonumber(L.seq) or 0) + 1
        L.cases = L.cases or {}
        L.cases[#L.cases + 1] = { id = "you:" .. L.seq, k = "theft", who = row.uid, whoN = row.who, h = V.hours(), truth = true, found = true }
        while #L.cases > 4 do table.remove(L.cases, 1) end
    end)
    return ok
end
function V.theftDay()
    local store = V.bucket("visitStolen")
    for uid, row in pairs(store) do
        local base = nil
        pcall(function() base = V.J().BaseAreas.base(row.baseId) end)
        local owner = base ~= nil and V.ownerOnline(row, base) or nil
        if base == nil then store[uid] = nil
        elseif owner == nil then -- nobody of that base online: the next day's roll
        elseif V.chance(V.noticeChance(base, owner)) then
            store[uid] = nil
            V.openCase(row)
            if fn(ALifeChronicle, "add") then pcall(ALifeChronicle.add, { k = "other", who = row.who, what = "Things went missing from the stores. " .. tostring(row.who) .. " took them." }) end
            V.tell(owner, "Things are missing from the stores. " .. tostring(row.who) .. " took them" ..
                (row.gname and (" and went back to " .. tostring(row.gname)) or "") .. ".", true)
        end
    end
end
if Events ~= nil and Events.EveryDays ~= nil then Events.EveryDays.Add(V.theftDay) end

----------------------------------------------------------------------------------------------------------------
-- walk-ins (G1): real people turn up, weighted by how you look
----------------------------------------------------------------------------------------------------------------
function V.walkInPct(player, base)
    local pct = V.num("visitWalkInChance")
    if pct <= 0 then return 0 end
    local heads = 0
    pcall(function() heads = V.J().Residents.headcount(base.id) end)
    pct = pct * (1 + math.min(10, heads) * 0.1)
    local NN = ALifeNewsName -- people have a name for you on the radio
    if type(NN) == "table" and fn(NN, "store") and fn(NN, "keyOf") then
        pcall(function() local e = NN.store()[NN.keyOf(player)]; if e ~= nil and e.name ~= nil then pct = pct * 1.2 end end)
    end
    local noise = V.bucket("visitNoise").h -- gunshots and the like round your base
    if noise and V.hours() - noise < 24 then pct = pct * 1.2 end
    local M = ALifeLLMTalk -- smoke: someone cooks there
    if fn(M, "cpWithRole") then
        pcall(function() local c = M.cpWithRole("cook", player); if c and c[1] ~= nil then pct = pct * 1.15 end end)
    end
    local seen = V.bucket("visitSeen") -- walls seen from the road: looked once a day
    local day = math.floor(V.hours() / 24)
    if seen.day ~= day or seen.base ~= base.id then seen.day, seen.base, seen.walls = day, base.id, V.truth.walls(base) == true end
    if seen.walls then pct = pct * 1.2 end
    pcall(function() -- seen from the road: lights
        local a = V.areas(base)[1]
        local sq = getCell():getGridSquare(math.floor((a.x1 + a.x2) / 2), math.floor((a.y1 + a.y2) / 2), 0)
        if sq and sq:haveElectricity() then pct = pct * 1.2 end
    end)
    local call = V.bucket("visitRadio").h
    if V.set("visitRadioCalls") ~= false and call and V.hours() - call < 24 then pct = pct * 1.5 end
    return math.min(90, pct)
end
-- your broadcasts count (the walkie / ham calls: any player call stamps this)
function V.heardCall() V.bucket("visitRadio").h = V.hours() end
-- who could turn up: loaded or not, not yours, not hostile to you, not too far; hardship first
function V.candidate(player, base, scoutOnly)
    local bx, by = V.arrivalSpot(base)
    if bx == nil then return nil end
    local best, bs, hard = nil, -1, 0
    pcall(function()
        ProjectALife.ActorRegistry.each(function(r)
            if type(r) ~= "table" or r.lifecycle == "dead" then return end
            local m = type(r.memory) == "table" and r.memory or {}
            if m.jimmyResident ~= nil or m.walkWithPlayer ~= nil or V.visits()[tostring(r.uid)] then return end
            local x, y = V.posOf(r.uid, r)
            if x == nil or (x - bx) ^ 2 + (y - by) ^ 2 > 600 * 600 then return end
            local stance = "neutral"
            pcall(function() stance = ProjectALife.Talk.stance(r, player) end)
            if stance == "hostile" then return end
            local scout = V.asScout(r)
            if scoutOnly ~= nil and (scout ~= nil) ~= scoutOnly then return end
            local score = V.roll(20)
            local needs = {}
            pcall(function() needs = V.J().Needs.needs(m) or {} end)
            local hp = tonumber(m.health) or 100
            if hp <= 1.5 then hp = hp * 100 end
            if (tonumber(needs.hunger) or 0) >= 40 then score = score + 20 end
            if hp < 60 then score = score + 20 end
            if (tonumber(needs.hunger) or 0) >= 40 or hp < 60 then hard = hard + 1 end
            if score > bs then best, bs = r, score end
        end)
    end)
    return best, hard
end
function V.walkIn(player, record, base)
    if record == nil or V.full() then return false end
    local sh = V.shell(record.uid)
    local sent = false
    if sh ~= nil then sent = RC.sendVisit(record, sh, player, base)
    else
        local x, y = V.arrivalSpot(base, V.posOf(record.uid, record))
        local M = ALifeLLMTalk
        local ok, done = pcall(M.lvSend, tostring(record.uid), { tx = x, ty = y, final = { x = x, y = y, z = 0 }, tag = "visit" })
        if ok and done then
            local hx, hy = V.posOf(record.uid, record)
            V.visits()[tostring(record.uid)] = { uid = record.uid, baseId = base.id, key = ALifeBonds and ALifeBonds.keyOf(player) or nil,
                x = x, y = y, startH = V.hours(), others = {}, homeX = hx, homeY = hy, phase = "walking", scout = V.asScout(record) }
            sent = true
        end
    end
    local v = V.visits()[tostring(record.uid)]
    if v ~= nil then v.walkIn = true end
    return sent
end
function V.walkInHour()
    if V.set("visitWalkIns") == false or not V.on() or V.full() then return end
    local t = 12
    pcall(function() t = getGameTime():getTimeOfDay() end)
    if t < 7 or t > 17 then return end
    local player, base = V.pickOwner("walkIn")
    if player == nil or base == nil then return end
    -- a hostile group that knows little about you sends someone to look
    if V.set("visitScouts") ~= false and V.roll(1000) < V.num("visitScoutChance") * 1000 / 100 / 11 then
        if V.walkIn(player, (V.candidate(player, base, true)), base) then return end
    end
    -- the day's chance spread over its daylight hours; more people going hungry or hurt nearby, more knock
    local who, hard = V.candidate(player, base)
    local pct = V.walkInPct(player, base) * (1 + math.min(5, hard or 0) * 0.05)
    if V.roll(1000) < pct * 1000 / 100 / 11 then V.walkIn(player, who, base) end
end

-- what is heard and killed round your base (events only; the box is refreshed once an hour)
function V.refreshBox()
    V.box = nil
    local player, base = V.pickOwner("box")
    if player == nil then return end
    pcall(function()
        local a = base and V.areas(base)[1]
        if a and a.x1 then V.box = { x1 = a.x1 - 30, y1 = a.y1 - 30, x2 = a.x2 + 30, y2 = a.y2 + 30 } end
    end)
end
local function inBox(x, y) local b = V.box; return b ~= nil and x ~= nil and x >= b.x1 and x <= b.x2 and y >= b.y1 and y <= b.y2 end
function V.onZombieDead(z)
    if V.box == nil or z == nil then return end
    if not inBox(z:getX(), z:getY()) then return end
    local k = V.bucket("visitKills")
    local day = math.floor(V.hours() / 24)
    if k.day ~= day then k.prev = (k.day == day - 1) and k.n or 0; k.day, k.n = day, 0 end
    k.n = k.n + 1
end
function V.onSound(x, y, z, radius)
    if V.box == nil or (tonumber(radius) or 0) < 30 or not inBox(x, y) then return end
    V.bucket("visitNoise").h = V.hours()
end
if Events ~= nil and Events.EveryHours ~= nil then Events.EveryHours.Add(V.refreshBox) end
if Events ~= nil and Events.OnZombieDead ~= nil then Events.OnZombieDead.Add(V.onZombieDead) end
if Events ~= nil and Events.OnWorldSound ~= nil then Events.OnWorldSound.Add(V.onSound) end
if Events ~= nil and Events.EveryHours ~= nil then Events.EveryHours.Add(V.walkInHour) end

-- admin / testing (G25): send the nearest eligible person now
function V.adminSend(player, scout)
    local base = nil
    pcall(function() base = RC.baseFor(player, nil, nil) end)
    if base == nil then return false, "no base" end
    local px, py = nil, nil
    pcall(function() px, py = player:getX(), player:getY() end)
    local best, bd = nil, 1e18
    pcall(function()
        ProjectALife.ActorRegistry.each(function(r)
            local m = type(r) == "table" and r.memory or nil
            if type(r) ~= "table" or r.lifecycle == "dead" or (m and m.jimmyResident) or V.visits()[tostring(r.uid)] then return end
            local x, y = V.posOf(r.uid, r)
            if x and (x - px) ^ 2 + (y - py) ^ 2 < bd then best, bd = r, (x - px) ^ 2 + (y - py) ^ 2 end
        end)
    end)
    if best == nil then return false, "nobody to send" end
    if not V.walkIn(player, best, base) then return false, "couldn't send them" end
    return true, V.name(best) .. " is coming to " .. tostring(base.name)
end
if Events ~= nil and Events.OnGameStart ~= nil then
    Events.OnGameStart.Add(function()
        if type(ALifeAdmin) == "table" and ALifeAdmin.acts then
            ALifeAdmin.acts.visit = function(player) local ok, text = V.adminSend(player); return ok, text end
        end
        -- your radio calls are heard further than your fence (G1)
        for _, name in ipairs({ "walkieCall", "radioFirstCall" }) do
            local f = type(ALifeCmd.server) == "table" and ALifeCmd.server[name] or nil
            if f ~= nil then ALifeCmd.server[name] = function(...) V.heardCall(); return f(...) end end
        end
        print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": visits (hosting, questions, scouts, walk-ins)")
    end)
end
print(TAG .. " loaded")
return V
