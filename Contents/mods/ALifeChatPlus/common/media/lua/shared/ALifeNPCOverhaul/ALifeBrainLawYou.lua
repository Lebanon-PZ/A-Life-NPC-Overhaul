-- A-Life NPC Overhaul pre-1.0: BRAIN 6, YOU UNDER THEIR LAW (docs/PLAN-BRAIN-6.md L4, K2 leniency hook).
-- Caught taking from a group's stores (M.nbOnTake already sees it and hits your standing): a second offence inside
-- lawYouForgetDays, or one big take (three grabs within the hour), opens a case on you. A card (primary: popup +
-- pause) says what's at stake:
--   pay it back     the same worth from your pack goes into their stores (food, medicine, ammo; real items)
--   talk your way out  a check from their standing with you and their beliefs (mercy helps, blood doesn't)
--   refuse          standing crashes, a grudge: their people come for you through the existing paths (Dynamics, the
--                   brain's war); a "strong lead + blood" group with people at hand tries to take you (ALifeCapture)
-- Their tenets set how hard (mercy: a warning first; blood / strong lead: one offence is enough). Kingmaker (K2) can
-- make a group go easy on you (a warning, never capture) or hard ("the stranger who props up our enemy").
-- Your camp is never tried by NPC law (your camp's law is votes + your Democracy laws).
-- MP: world side. The card goes to the player who took (ALifeSide.outCard); the answer comes back through its choices
-- (ALifeOut) or the ALifeCmd name "lawAnswer" { id = case id, choice = "pay" | "talk" | "refuse" } (validated).
require "ALifeNPCOverhaul/ALifeBrain"
require "ALifeNPCOverhaul/ALifeCmd"
pcall(require, "ALifeNPCOverhaul/ALifeBrainLaw")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" or type(BR.lawOf) ~= "function" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeBrainLawYou]"
local letter -- (defined below)
BR.lawYouStats = BR.lawYouStats or { offences = 0, cases = 0, warned = 0, paid = 0, talked = 0, talkFailed = 0, refused = 0, taken = 0 }
local LY = BR.lawYouStats
BR.defaults({ lawYouCaseH = 48 }) -- hours an open case waits for your answer (same as a card's lifetime) before it lapses
BR.addRows({ { "lawYouCaseH", "Law: hours you have to answer a group that caught you, before it lapses as refused", { 24, 48, 96 } } })
BR.LAW_CHOICES = { pay = true, talk = true, refuse = true }
-- your deed -> the tenet it breaks (on their land, seen)
BR.DEED_BREAKS = { murder = "mercy", spared = "taken", prisoner = "free", forced_labor = "free", robbery = "share" }

function BR.lawYouOn() return BR.lawOn() and BR.flag("lawOnYou") end
local function keyOf(player) local k = nil; pcall(function() k = ALifeSide.keyOf(player) end); return tostring(k or "you") end
-- per group, per player: { offences = { h, ... }, case = { id, h, big, open } }
function BR.lawYouRow(b, player)
    local L = BR.lawOf(b)
    if type(L.you) ~= "table" then L.you = {} end
    local k = keyOf(player)
    local r = L.you[k]
    if type(r) ~= "table" then r = { offences = {} }; L.you[k] = r end
    if type(r.offences) ~= "table" then r.offences = {} end
    return r
end
-- how hard this group is on you: "easy" (mercy, or the side you back), "hard" (blood / strong lead, or you prop up
-- their enemy), or "normal". Kingmaker sets BR.kmLawMode(b, player) -> "easy" | "hard" | nil.
function BR.lawYouMode(b, player)
    if fn(BR, "kmLawMode") then local ok, m = pcall(BR.kmLawMode, b, player); if ok and (m == "easy" or m == "hard") then return m end end
    if BR.tenetHeld(b, "blood") or BR.lawHarsh(b) then return "hard" end
    if BR.tenetHeld(b, "mercy") then return "easy" end
    return "normal"
end
-- an offence on their land: returns "warned", "case" or nil
function BR.lawYouOffence(b, player, h, kind)
    if not BR.lawYouOn() or type(b) ~= "table" or b.status ~= "active" or b.isCamp or b.id == "you" then return nil end
    h = h or hours()
    LY.offences = LY.offences + 1
    local row = BR.lawYouRow(b, player)
    local keep = {}
    local forget = BR.num("lawYouForgetDays") * 24
    for _, t in ipairs(row.offences) do if h - (tonumber(t) or -1e9) < forget then keep[#keep + 1] = t end end
    keep[#keep + 1] = h
    while #keep > 8 do table.remove(keep, 1) end
    row.offences = keep
    if type(row.case) == "table" and row.case.open then
        if row.case.openedAt == nil then row.case.openedAt = h end
        if BR.lawYouLapsed(row.case, h) then BR.lawYouLapse(b, player, row, row.case, h) else return "open" end
    end
    local hour = 0
    for _, t in ipairs(keep) do if h - t <= 1 then hour = hour + 1 end end
    local mode = BR.lawYouMode(b, player)
    local need = ({ easy = 3, normal = 2, hard = 1 })[mode] or 2
    local big = hour >= 3
    if #keep < need and not big then LY.warned = LY.warned + 1; return "warned" end
    if mode == "easy" and fn(BR, "kmLawMode") then
        local ok, km = pcall(BR.kmLawMode, b, player)
        if ok and km == "easy" and not big then LY.warned = LY.warned + 1; BR.event(b, "They let it go - the newcomer stands with them", "law"); return "warned" end
    end
    return BR.lawYouOpen(b, player, h, kind or "theft", big, mode)
end

-- the card (the same card id every time, so the moments UI shows it once)
local function whatOf(c) return c.k == "tenet" and "breaking their ways on their land" or (c.big and "cleaning out their stores" or "taking from their stores again") end
local function cardFor(b, player, c)
    local id = c.id
    local lead = tostring(b.leaderName or "Their leader")
    local stake = c.mode == "hard" and "They don't let this go. Refuse, and they'll come for you - they might try to take you." or
        (c.mode == "easy" and "They'd rather settle it than make an enemy of you." or "Refuse, and they won't forget it.")
    local function answer(choice)
        local res, why = BR.lawAnswer(player, { id = id, choice = choice })
        if res == nil then BR.lawYouTell(player, why) end
    end
    -- default = 2, "Talk your way out": a card answered for you (moments on auto, no card UI) never takes items or ends in capture
    return { id = "lawYou:" .. id, title = tostring(b.name) .. " wants a word",
        text = lead .. " stops you. You were seen " .. whatOf(c) .. ". <LINE> <LINE> " .. stake,
        default = 2,
        choices = {
            { label = "Pay it back", fn = function() answer("pay") end },
            { label = "Talk your way out", fn = function() answer("talk") end },
            { label = "Refuse", fn = function() answer("refuse") end },
        } }
end
local function showCard(b, player, c)
    local shown = false
    if ALifeSide.canOutCard() then local ok, r = pcall(ALifeSide.outCard, player, cardFor(b, player, c)); shown = ok and r end
    return shown
end
-- a short line for a player whose pick came too late: "That's already settled." / "They've moved on."
BR.LAW_WHY = { closed = "That's already settled.", bad = "That's already settled.", gone = "They've moved on." }
function BR.lawYouTell(player, why)
    local text = BR.LAW_WHY[tostring(why)]
    if text and fn(ALifeSide, "outToast") then pcall(ALifeSide.outToast, player, text) end
end
function BR.lawYouOpen(b, player, h, kind, big, mode)
    local row = BR.lawYouRow(b, player)
    local L = BR.lawOf(b)
    L.seq = L.seq + 1
    local id = tostring(b.id) .. ":you" .. L.seq
    row.case = { id = id, h = h, openedAt = h, k = kind, big = big == true, open = true, mode = mode }
    LY.cases = LY.cases + 1
    BR.event(b, "They caught the newcomer " .. whatOf(row.case) .. " and want it settled", "law")
    local card = cardFor(b, player, row.case)
    local shown = false
    if ALifeSide.canOutCard() then local ok, r = pcall(ALifeSide.outCard, player, card); shown = ok and r end
    return "case", card, shown
end

-- a case nobody answered inside lawYouCaseH hours lapses like a failed talk: the same standing hit, a short letter, no capture
function BR.lawYouLapsed(c, now)
    local at = tonumber(c.openedAt)
    return at ~= nil and (tonumber(now) or hours()) - at >= BR.num("lawYouCaseH")
end
local function dropCard(cid, key)
    local O = ALifeOut
    if type(O) ~= "table" or type(O.cards) ~= "table" then return end
    local gone = {}
    for id, r in pairs(O.cards) do
        if type(r) == "table" and type(r.card) == "table" and r.card.id == cid and (key == nil or tostring(r.key) == tostring(key)) then gone[#gone + 1] = id end
    end
    for _, id in ipairs(gone) do O.cards[id] = nil end
end
local function cardPending(cid, key)
    local O = ALifeOut
    if type(O) ~= "table" or type(O.cards) ~= "table" then return false end
    for _, r in pairs(O.cards) do
        if type(r) == "table" and type(r.card) == "table" and r.card.id == cid and tostring(r.key) == tostring(key) then return true end
    end
    return false
end
local function nameOf(player) local n = nil; pcall(function() n = player:getUsername() end); return tostring(n or "a player") end
function BR.lawYouLapse(b, player, row, c, now)
    c.open = false
    c.answer, c.ah = "lapsed", tonumber(now) or hours()
    dropCard("lawYou:" .. tostring(c.id), nil)
    LY.lapsed = (LY.lapsed or 0) + 1
    if fn(M, "nbRep") then pcall(M.nbRep, b, -8, "The newcomer never answered for what they took") end
    BR.event(b, "The newcomer never answered for what they took", "law")
    print(TAG .. " case " .. tostring(c.id) .. " lapsed for " .. (player ~= nil and nameOf(player) or "an absent player"))
    if player ~= nil then letter(player, "You never answered " .. tostring(b.name) .. ". They won't forget it.", true) end
end

-- pay back: up to 2 (3 for a big take) food / medicine / ammo items from your pack go into their stores
local GOOD = { food = true, meds = true, ammo = true, water = true }
function BR.lawYouPay(b, player, n)
    local inv = nil
    pcall(function() inv = player:getInventory() end)
    if inv == nil then return 0 end
    local pick = {}
    pcall(function()
        local items = inv:getItems()
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            local t = it and it:getFullType() or nil
            local kd = t and fn(M, "nbKindOf") and M.nbKindOf(t) or "other"
            local worn = false
            pcall(function() worn = it:isEquipped() end)
            if t and GOOD[kd] and not worn then pick[#pick + 1] = { it = it, t = t } end
            if #pick >= n then return end
        end
    end)
    local list = fn(M, "nbStashList") and fn(M, "nbHavenOf") and M.nbStashList(M.nbHavenOf(b), true) or nil
    local moved = 0
    for _, x in ipairs(pick) do
        local ok = pcall(function() inv:Remove(x.it) end)
        if ok then
            if ALifeSide.server() and type(sendRemoveItemFromContainer) == "function" then pcall(sendRemoveItemFromContainer, inv, x.it) end
            if type(list) == "table" then list[#list + 1] = { type = x.t } end
            moved = moved + 1
        end
    end
    if moved > 0 and fn(M, "nbFoodSync") then pcall(M.nbFoodSync, b, M.nbHavenOf(b)) end
    return moved
end
-- talking your way out: their standing with you + their beliefs (mercy helps, blood and the strong lead don't)
function BR.lawYouTalkChance(b, player)
    local c = 0.35 + ((tonumber(b.rep) or 50) - 50) / 100
    if BR.tenetHeld(b, "mercy") then c = c + 0.2 end
    if BR.tenetHeld(b, "blood") then c = c - 0.2 end
    if BR.tenetHeld(b, "strong") then c = c - 0.1 end
    local mode = BR.lawYouMode(b, player)
    if mode == "easy" then c = c + 0.2 elseif mode == "hard" then c = c - 0.15 end
    return clamp(c, 0.05, 0.9)
end
function letter(player, text, bad)
    if fn(ALifeSide, "outLetter") and ALifeSide.server() then pcall(ALifeSide.outLetter, player, text, nil, nil, nil, bad == true); return end
    if type(ALifeLetter) == "function" then pcall(ALifeLetter, player, text) end
end
-- refusing a hard group with people at hand: they try to take you (existing capture, if on)
function BR.lawYouTake(b, player)
    local C = ALifeCapture
    if type(C) ~= "table" or not fn(C, "take") or (fn(C, "on") and not C.on()) then return false end
    local px, py = K.pos(player)
    if px == nil or not fn(BR, "people") then return false end
    local crew = {}
    for _, p in ipairs((BR.people(b))) do
        if p.loaded then
            local x, y = K.pos(K.shell(p.uid))
            if x and BR.d2(x, y, px, py) <= 30 * 30 then crew[#crew + 1] = p.r end
        end
    end
    if #crew == 0 then return false end
    local ok, s = pcall(C.take, player, crew, "work", "law")
    return ok and s ~= nil
end
-- the answer (card choice, or ALifeCmd "lawAnswer"): { id, choice }
function BR.lawAnswer(player, a)
    if type(a) ~= "table" or type(a.id) ~= "string" or not BR.LAW_CHOICES[a.choice] then return nil, "bad" end
    local bid = string.match(a.id, "^(.-):you%d+$")
    local b = bid and fn(M, "nbOf") and M.nbOf(bid) or nil
    if b == nil or b.status ~= "active" then return nil, "gone" end
    local row = BR.lawYouRow(b, player)
    local c = row.case
    if type(c) ~= "table" or c.id ~= a.id or not c.open then return nil, "closed" end
    c.open = false
    c.answer, c.ah = a.choice, hours()
    local name = tostring(b.name)
    if a.choice == "pay" then
        local n = BR.lawYouPay(b, player, c.big and 3 or 2)
        if n > 0 then
            LY.paid = LY.paid + 1
            row.offences = {}
            if fn(M, "nbRep") then pcall(M.nbRep, b, 3, nil) end
            BR.event(b, "The newcomer paid back what they took", "law")
            letter(player, name .. " took it back from your pack. It's settled.")
            return "paid", n
        end
        -- nothing worth giving: they hear you out instead
        a = { id = a.id, choice = "talk" }
    end
    if a.choice == "talk" then
        local ch = BR.lawYouTalkChance(b, player)
        if BR.roll(a.id .. "#talk") < ch then
            LY.talked = LY.talked + 1
            BR.event(b, "The newcomer talked their way out of it", "law")
            letter(player, name .. " let it go. This time.")
            return "talked"
        end
        LY.talkFailed = LY.talkFailed + 1
        if fn(M, "nbRep") then pcall(M.nbRep, b, -8, "The newcomer tried to talk their way out of stealing from them") end
        letter(player, name .. " didn't buy it. They won't forget.", true)
        return "talkFailed"
    end
    -- refuse
    LY.refused = LY.refused + 1
    if fn(M, "nbRep") then pcall(M.nbRep, b, -25, "The newcomer refused to answer for what they took") end
    if fn(BR, "grudge") then pcall(BR.grudge, b, "you", 30, "stole from them and refused to answer for it") end
    local s = BR.of(b)
    if s then s.provoked = hours() end
    local taken = false
    local km = nil
    if fn(BR, "kmLawMode") then local okK, v = pcall(BR.kmLawMode, b, player); if okK then km = v end end
    if c.mode == "hard" and km ~= "easy" then taken = BR.lawYouTake(b, player) end
    if taken then LY.taken = LY.taken + 1 end
    letter(player, taken and (name .. " won't let you walk away from this.") or (name .. " will remember that. Their people will come for you."), true)
    return taken and "taken" or "refused"
end

-- the player behind a key: online in MP, you in single player
local function playerOf(key)
    if not ALifeSide.mpServer() then return ALifeSide.you() end
    for _, p in ipairs(ALifeSide.online()) do if keyOf(p) == tostring(key) then return p end end
    return nil
end
-- every open case: fn(b, row, case, key)
local function eachOpen(fnc)
    local store = fn(M, "nbStore") and M.nbStore() or nil
    for _, b in pairs(type(store) == "table" and type(store.byId) == "table" and store.byId or {}) do
        local you = type(b) == "table" and type(b.brain) == "table" and type(b.brain.law) == "table" and b.brain.law.you or nil
        if type(you) == "table" then
            for key, row in pairs(you) do
                if type(row) == "table" and type(row.case) == "table" and row.case.open then
                    if fnc(b, row, row.case, key) == false then return end
                end
            end
        end
    end
end
-- hourly: lapse old cases, stamp old ones that have no time yet, re-send a card the server lost (MP). At most 50 cases a pass,
-- with a cursor. Nothing printed when there is nothing to do. now: world hours (a test passes it in).
BR.LAW_SWEEP_MAX = 50
local sweepSkip = 0
function BR.lawYouSweep(now)
    if not BR.lawYouOn() then return 0 end
    now = tonumber(now) or hours()
    local i, done = 0, 0
    local stopped = false
    eachOpen(function(b, row, c, key)
        i = i + 1
        if i <= sweepSkip then return true end
        if done >= BR.LAW_SWEEP_MAX then stopped = true; return false end
        done = done + 1
        local player = playerOf(key)
        if b.status ~= "active" then c.open = false; dropCard("lawYou:" .. tostring(c.id), nil); return true end -- the camp is gone: closed quietly
        if player ~= nil then
            local dead = false
            pcall(function() dead = player:isDead() == true end)
            if dead then c.open = false; dropCard("lawYou:" .. tostring(c.id), nil); return true end -- you died: closed quietly
        end
        if c.openedAt == nil then c.openedAt = now end -- a case from before the time limit: a full limit from now
        if BR.lawYouLapsed(c, now) then BR.lawYouLapse(b, player, row, c, now); return true end
        if player ~= nil and ALifeSide.mpServer() and not cardPending("lawYou:" .. tostring(c.id), key) then
            if showCard(b, player, c) then print(TAG .. " re-sent card " .. tostring(c.id)) end
        end
        return true
    end)
    sweepSkip = stopped and (sweepSkip + done) or 0
    return done
end
-- the client asks once after game start: show this player's open cards again (same card id; the moments UI keeps one)
function BR.lawYouSync(player)
    local key = keyOf(player)
    local n = 0
    eachOpen(function(b, row, c, k)
        if k ~= key then return true end -- only this player's own cases
        if b.status ~= "active" then return true end
        if c.openedAt == nil then c.openedAt = hours() end
        if BR.lawYouLapsed(c, hours()) then BR.lawYouLapse(b, player, row, c, hours()); return true end
        dropCard("lawYou:" .. tostring(c.id), key)
        if showCard(b, player, c) then n = n + 1; print(TAG .. " re-sent card " .. tostring(c.id)) end
        return true
    end)
    return n
end

local function install()
    local ok = K.wrap(M, "nbOnTake", "LawYouTake", function(orig) return function(player, container, ...)
        local r = orig(player, container, ...)
        -- world side only (unverified on 42.21 MP: whether the transfer action's perform also runs on the server;
        -- an MP client's copy of the groups is not the real one, so it never opens a case)
        if r == true and BR.lawYouOn() and player ~= nil and ALifeSide.world() then
            pcall(function()
                local b = fn(M, "nbAtPlayer") and M.nbAtPlayer(player) or nil
                if b and (tonumber(b.theftH) or -1) >= hours() - 0.01 then BR.lawYouOffence(b, player, hours(), "theft") end
            end)
        end
        return r
    end end)
    -- breaking their ways on their land, seen by witnesses (lighter: a warning first unless they're hard)
    K.wrap(M, "valWitnessed", "LawYouWays", function(orig) return function(deed, player, exclude, at, ...)
        local n = orig(deed, player, exclude, at, ...)
        if (tonumber(n) or 0) > 0 and BR.lawYouOn() and player ~= nil and ALifeSide.world() then
            pcall(function()
                local b = fn(M, "nbAtPlayer") and M.nbAtPlayer(player) or nil
                local against = b and BR.DEED_BREAKS[deed] or nil
                if against and BR.tenetHeld(b, against) then BR.lawYouOffence(b, player, hours(), "tenet") end
            end)
        end
        return n
    end end)
    if fn(ALifeCmd, "onServer") and not BR._lawAnswerCmd then
        BR._lawAnswerCmd = true
        ALifeCmd.onServer("lawAnswer", function(player, a)
            if type(a) ~= "table" then return end
            local res, why = BR.lawAnswer(player, { id = type(a.id) == "string" and a.id or nil, choice = type(a.choice) == "string" and a.choice or nil })
            if fn(ALifeCmd, "reply") then ALifeCmd.reply(player, "lawResult", { id = type(a.id) == "string" and a.id or nil, res = res, why = why }) end
        end)
    end
    if fn(ALifeCmd, "onServer") and not BR._lawSyncCmd then
        BR._lawSyncCmd = true
        ALifeCmd.onServer("lawSync", function(player, a)
            if type(ALifePolicy) == "table" and type(ALifePolicy.cooldown) == "function" and not ALifePolicy.cooldown(player, "lawSync", 5000) then return end
            pcall(BR.lawYouSync, player)
        end)
    end
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainLawYou")
    if type(Events) == "table" and Events.EveryHours then
        Events.EveryHours.Add(function() local ok, err = pcall(BR.lawYouSweep); if not ok then print(TAG .. " sweep error: " .. tostring(err)) end end)
    end
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": their law on you " .. (BR.lawYouOn() and "on" or "off") .. ", forget after "
                .. BR.num("lawYouForgetDays") .. " days, your camp never tried")
        end)
    end
end
