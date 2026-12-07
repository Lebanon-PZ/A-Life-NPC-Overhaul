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
BR.lawYouStats = BR.lawYouStats or { offences = 0, cases = 0, warned = 0, paid = 0, talked = 0, talkFailed = 0, refused = 0, taken = 0 }
local LY = BR.lawYouStats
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
    if type(row.case) == "table" and row.case.open then return "open" end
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

-- the card
function BR.lawYouOpen(b, player, h, kind, big, mode)
    local row = BR.lawYouRow(b, player)
    local L = BR.lawOf(b)
    L.seq = L.seq + 1
    local id = tostring(b.id) .. ":you" .. L.seq
    row.case = { id = id, h = h, k = kind, big = big == true, open = true, mode = mode }
    LY.cases = LY.cases + 1
    local lead = tostring(b.leaderName or "Their leader")
    local stake = mode == "hard" and "They don't let this go. Refuse, and they'll come for you - they might try to take you." or
        (mode == "easy" and "They'd rather settle it than make an enemy of you." or "Refuse, and they won't forget it.")
    local what = kind == "tenet" and "breaking their ways on their land" or (big and "cleaning out their stores" or "taking from their stores again")
    local card = { id = "lawYou:" .. id, title = tostring(b.name) .. " wants a word",
        text = lead .. " stops you. You were seen " .. what .. ". <LINE> <LINE> " .. stake,
        default = 1,
        choices = {
            { label = "Pay it back", fn = function() BR.lawAnswer(player, { id = id, choice = "pay" }) end },
            { label = "Talk your way out", fn = function() BR.lawAnswer(player, { id = id, choice = "talk" }) end },
            { label = "Refuse", fn = function() BR.lawAnswer(player, { id = id, choice = "refuse" }) end },
        } }
    BR.event(b, "They caught the newcomer " .. what .. " and want it settled", "law")
    local shown = false
    if ALifeSide.canOutCard() then local ok, r = pcall(ALifeSide.outCard, player, card); shown = ok and r end
    return "case", card, shown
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
local function letter(player, text, bad)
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
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainLawYou")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": their law on you " .. (BR.lawYouOn() and "on" or "off") .. ", forget after "
                .. BR.num("lawYouForgetDays") .. " days, your camp never tried")
        end)
    end
end
