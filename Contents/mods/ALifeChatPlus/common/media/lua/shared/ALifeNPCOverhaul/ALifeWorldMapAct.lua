-- A-Life NPC Overhaul pre-1.0: THE WORLD ON YOUR MAP, what you can DO (docs/PLAN-WORLD-MAP.md W4-W6, W10, W11, W18).
--   W4  send a scout: one of your people (two with "never alone") walks to a group you know (the brain's scout run:
--       real road, real risk, real time); back home = a sharp look, lies found out, marks fixed. Lost = a mark.
--   W5  orders per group: avoid them / trade with them / keep them out / hit them on sight. Your camp brain's trade
--       and war choices follow them; the gate guard turns a kept-out group away. (Companions attacking on sight: no
--       verified A-Life hook, so "hit on sight" only frees your camp brain to go after them.)
--   W6  pins: your own named places (the named places store, which already writes them on your map).
--   W10 ask anyone "what's happening around here?": they tell you a few things THEY know (their group's beliefs, the
--       wars they know). Traders sell what they know; you pay from your trading post (real items).
--   W11 tell or sell a group what you know about another (where they live). The brain acts on it. If the other group
--       finds out who told (a daily chance), they hold it against you.
--   W18 NPCs know the map: the AI prompt gets what the person you're talking to has heard (req.worldNews, bridge
--       0.8.14); without AI, the ask gives a stock answer built from the same facts.
-- World side (server in MP); the client sends ALifeCmd asks and gets replies.
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("world", "ALifeWorldMapAct")
pcall(require, "ALifeNPCOverhaul/ALifeWorldMap")
local M = ALifeLLMTalk
local K = ALifeCampKit
local WL = ALifeWorldMap
if type(M) ~= "table" or type(K) ~= "table" or type(WL) ~= "table" then return end
local TAG = "[ALifeWorldMapAct]"
local fn, d2 = K.fn, K.d2
local function hours() return K.hours() end
local function BRx() return type(ALifeBrain) == "table" and ALifeBrain or nil end

WL.ACT_DEFAULTS = {
    wlScouts = true,     -- send a scout from the World window
    wlOrders = true,     -- orders per group (avoid / trade / keep out / hit on sight)
    wlPins = true,       -- pin and name places from the map
    wlAsk = true,        -- ask anyone what's happening around here
    wlBuyInfo = true,    -- traders sell what they know
    wlPrice = 2,         -- food items (from your trading post) per thing a trader tells you
    wlSell = true,       -- tell or sell a group what you know about another
    wlBlame = 15,        -- percent a day: the group you told on finds out it was you
}
K.reg(WL.ACT_DEFAULTS, {
    { "wlScouts", "World map: send a scout to a group from the World window" },
    { "wlOrders", "World map: orders per group (avoid, trade, keep out, hit on sight)" },
    { "wlPins", "World map: pin and name places on the map" },
    { "wlAsk", "World map: ask anyone what's happening around here" },
    { "wlBuyInfo", "World map: traders sell what they know" },
    { "wlPrice", "World map: food items a trader asks per thing they tell you", { 1, 2, 3, 5 } },
    { "wlSell", "World map: tell or sell a group what you know about another" },
    { "wlBlame", "World map: daily chance the group you told on finds out it was you (percent)", { 0, 5, 15, 30 } },
}, "Groups, trade and the world")
local function aset(k) return K.set(WL.ACT_DEFAULTS, k) end
local function anum(k) return K.num(WL.ACT_DEFAULTS, k) end
local function aflag(k) return aset(k) ~= false end
WL.astats = WL.astats or { scouts = 0, orders = 0, pins = 0, asked = 0, bought = 0, told = 0, sold = 0, blamed = 0, gate = 0, verdicts = 0 }
local S = WL.astats

----------------------------------------------------------------------------------------------------------------
-- who may do what (Stage 9 item 2). Every check is world side, once per command (one click). Single player passes all.
----------------------------------------------------------------------------------------------------------------
WL.NEAR_TILES = 6        -- "near": the player stands this close to the NPC's live body
WL.RATE_MS = 250         -- one call per player per command (real time); extra calls are dropped. wlSeen / wlErased are exempt
local refusedAt, errLogged = {}, {}
local function pname(player)
    local n = nil
    pcall(function() n = player:getUsername() end)
    return tostring(n or WL.keyOf(player))
end
local function campOk(player)
    if ALifeSide.sp() then return true end
    local B = BRx()
    if B and fn(B, "isCampPlayer") then local ok, yes = pcall(B.isCampPlayer, player); return ok and yes == true end
    return false
end
-- a manager of the camp's base: Jeem's canManage (through the camp vote's one check), or an admin. Without Jeem on a server: no
local function manageOk(player)
    if ALifeSide.sp() then return true end
    local base = nil
    if type(ALifeCamp) == "table" and fn(ALifeCamp, "base") then local ok, b = pcall(ALifeCamp.base, player); if ok then base = b end end
    local V = ALifeCampVote
    if base ~= nil and type(V) == "table" and fn(V, "canManage") then
        local ok, yes = pcall(V.canManage, player, base)
        if ok and yes == true then return true end
    end
    local admin = false
    pcall(function() admin = ALifeSide.isAdmin(player) == true end)
    return admin
end
-- need: "camp" | "manage" | "near" (args.uid: a person with a record, standing within NEAR_TILES). Returns ok, why (a short line)
function WL.canAct(player, need, args)
    if player == nil then return false, "Nobody asked." end
    if need == "camp" then
        if campOk(player) then return true end
        return false, "Only people in the camp can do that."
    elseif need == "manage" then
        if manageOk(player) then return true end
        return false, "Only the camp's leaders can give orders."
    elseif need == "near" then
        local uid = type(args) == "table" and args.uid ~= nil and tostring(args.uid) or nil
        if uid == nil or K.rec(uid) == nil then return false, "Nobody by that name." end
        if ALifeSide.sp() then return true end
        local ok, yes = false, false
        if type(ALifePolicy) == "table" and fn(ALifePolicy, "near") then ok, yes = pcall(ALifePolicy.near, player, uid, WL.NEAR_TILES) end
        if ok and yes == true then return true end
        return false, "Stand next to them first."
    end
    return false, "Not allowed."
end
-- a refusal: the player gets a short toast; the log gets one line per player per command per 10 game minutes
local function deny(player, name, why)
    local key = pname(player) .. ":" .. name
    local h = K.hours()
    if refusedAt[key] == nil or h - refusedAt[key] >= 1 / 6 then
        refusedAt[key] = h
        print(TAG .. " " .. name .. " refused for " .. pname(player) .. ": " .. tostring(why))
    end
    if type(ALifeCmd) == "table" and fn(ALifeCmd, "reply") then pcall(ALifeCmd.reply, player, "wlDone", { ok = false, why = tostring(why), words = tostring(why) }) end
    return false
end
-- every handler body runs inside this: rate limit, pcall, never a rethrow (an error would switch the command off for everyone)
local function guarded(name, body)
    return function(player, args)
        if type(ALifePolicy) == "table" and fn(ALifePolicy, "cooldown") then
            local okc, pass = pcall(ALifePolicy.cooldown, player, "wl:" .. name, WL.RATE_MS)
            if okc and pass == false then return end
        end
        local ok, err = pcall(body, player, type(args) == "table" and args or {})
        if not ok then
            if not errLogged[name] then errLogged[name] = true; print(TAG .. " " .. name .. " error (logged once): " .. tostring(err)) end
            if type(ALifeCmd) == "table" and fn(ALifeCmd, "reply") then pcall(ALifeCmd.reply, player, "wlDone", { ok = false, why = "error", words = "That didn't work." }) end
        end
    end
end
local function reply(player, name, payload) if type(ALifeCmd) == "table" and fn(ALifeCmd, "reply") then pcall(ALifeCmd.reply, player, name, payload) end end
local function cb() local B = BRx(); if B and fn(B, "youRec") then local ok, r = pcall(B.youRec); if ok then return r end end; return nil end
local function rec(uid) return K.rec(uid) end
local function baseOfUid(uid) if fn(M, "nbOfMember") then local ok, b = pcall(M.nbOfMember, tostring(uid)); if ok then return b end end; return nil end
local function isMine(player, uid)
    for _, u in ipairs(K.people(player) or {}) do if tostring(u) == tostring(uid) then return true end end
    return false
end

----------------------------------------------------------------------------------------------------------------
-- W4 scouts
----------------------------------------------------------------------------------------------------------------
function WL.scout(player, args)
    local B = BRx()
    if not aflag("wlScouts") or type(args) ~= "table" or args.g == nil then return false, "Scouting is off." end
    local g = tostring(args.g)
    if not (B and fn(B, "launch") and fn(B, "base")) then return false, "Nobody can be sent out right now." end
    if B.base(g) == nil then return false, "Nobody knows the way there now." end
    local c = cb()
    if c == nil then return false, "You have no camp to send anyone from." end
    local want = 1
    if fn(B, "youOrder") and B.youOrder("neverAlone") then want = 2 end
    local people = {}
    local pick = args.uid and tostring(args.uid) or nil
    if pick and isMine(player, pick) and K.home(pick, player) then people[1] = pick end
    for _, uid in ipairs(K.people(player) or {}) do
        if #people >= want then break end
        local r = rec(uid)
        local m = r and type(r.memory) == "table" and r.memory or {}
        if tostring(uid) ~= pick and K.home(uid, player) and m.alcpRun == nil then people[#people + 1] = tostring(uid) end
    end
    if #people == 0 then return false, "Nobody at camp is free to go." end
    local ok, run, why = pcall(B.launch, c, "scout", g, people, hours(), {})
    if not ok or type(run) ~= "table" then return false, "They couldn't set out (" .. tostring(ok and why or run) .. ")." end
    S.scouts = S.scouts + 1
    local names = {}
    for _, uid in ipairs(people) do names[#names + 1] = K.first(uid) or "someone" end
    return true, table.concat(names, " and ") .. " set out to look at " .. WL.nameOf(g) .. "."
end
-- scouts on their way (for the window): "Mara is scouting the Wolves. Back in about a day."
function WL.scoutsOut(player)
    local T = ALifeTrade
    local out = {}
    for _, run in pairs((T and fn(T, "store")) and T.store().runs or {}) do
        if type(run) == "table" and run.from == "you" and run.kind == "scout" then
            local names = {}
            for _, uid in ipairs(run.crew or {}) do names[#names + 1] = K.first(uid) or "someone" end
            local left = math.max(0, (tonumber(run.arrive) or hours()) - hours()) + (run.state == "home" and 0 or ((tonumber(run.tripH) or 0)))
            local eta = left < 12 and "back later today" or (left < 36 and "back in about a day" or ("back in about " .. math.floor(left / 24 + 0.5) .. " days"))
            out[#out + 1] = table.concat(names, " and ") .. " is scouting " .. WL.nameOf(run.target) .. ". " .. WL.cap(eta) .. "."
        end
    end
    return out
end

----------------------------------------------------------------------------------------------------------------
-- W5 orders per group
----------------------------------------------------------------------------------------------------------------
WL.ORDERS = { avoid = "Avoid", trade = "Trade", keep = "Keep out", hit = "Hit on sight" }
function WL.orders()
    local B = BRx()
    if not (B and fn(B, "youOrders")) then WL._orders = WL._orders or {}; return WL._orders end
    local o = B.youOrders()
    if type(o.groups) ~= "table" then o.groups = {} end
    return o.groups
end
function WL.orderOf(g) if not aflag("wlOrders") or g == nil then return nil end; return WL.orders()[tostring(g)] end
function WL.setOrder(player, args)
    if not aflag("wlOrders") or type(args) ~= "table" or args.g == nil then return false, "Orders are off." end
    local B = BRx()
    if not (B and fn(B, "base")) or B.base(tostring(args.g)) == nil then return false, "Nobody knows that group." end
    local o = tostring(args.o or "")
    if not (WL.ORDERS[o] or o == "" or o == "none") then return false, "That isn't an order." end
    WL.orders()[tostring(args.g)] = WL.ORDERS[o] and o or nil
    S.orders = S.orders + 1
    return true
end
local function said(text) local B = BRx(); if B and fn(B, "youSaid") then pcall(B.youSaid, text) elseif B and fn(B, "youReport") then pcall(B.youReport, text, "brain") end end
function WL.verdict(x)
    local B = BRx()
    if type(x) ~= "table" or not (B and fn(B, "youActOf")) then return nil end
    local act = B.youActOf(x)
    local to = type(x.target) == "table" and x.target.to or nil
    local o = WL.orderOf(to)
    if o == nil then return nil end
    S.verdicts = S.verdicts + 1
    local place = WL.nameOf(to)
    if o == "avoid" and (act == "trade" or act == "war" or act == "tribute") then said("We kept away from " .. place .. ", like you said"); return "drop" end
    if o == "trade" and (act == "war" or act == "tribute") then said("We left " .. place .. " alone: you said to trade with them"); return "drop" end
    if o == "keep" and act == "trade" then said("We didn't deal with " .. place .. ": you said to keep them out"); return "drop" end
    if o == "trade" and act == "trade" then x.orderWhy = "You said to trade with them"; return "go" end
    if o == "hit" and act == "war" then x.orderWhy = "You said to hit them on sight"; return "go" end
    return nil
end
-- the gate: a kept-out group's people are sent away at once
function WL.gateCheck(ev)
    local G = ALifeGateGuard
    if type(ev) ~= "table" or type(G) ~= "table" or not (fn(G, "guardOf") and fn(G, "visitUids") and fn(G, "answer")) then return false end
    local guard, row = G.guardOf(ev.baseId)
    if guard == nil then return false end
    for _, uid in ipairs(G.visitUids(ev.visitId) or {}) do
        local b = baseOfUid(uid)
        if b and WL.orderOf(b.id) == "keep" then
            if G.answer(row, G.visitUids(ev.visitId), false) then
                S.gate = S.gate + 1
                if fn(G, "tell") and fn(G, "base") then pcall(G.tell, row, G.base(ev.baseId), guard, (K.first(guard) or "The guard") .. " sent people from " .. tostring(b.name) .. " away at the gate: you said to keep them out.", { kind = "turned" }) end
                return true
            end
        end
    end
    return false
end

----------------------------------------------------------------------------------------------------------------
-- W6 pins (the named places store; it writes the name on your map itself)
----------------------------------------------------------------------------------------------------------------
WL.PIN_KINDS = { stay = "Stay away", trade = "Trade", loot = "Loot", theirs = "Theirs", note = "Note" }
function WL.pin(player, args)
    if not aflag("wlPins") or type(args) ~= "table" or not tonumber(args.x) or not tonumber(args.y) then return false, "Pins are off." end
    local kind = WL.PIN_KINDS[tostring(args.kind or "note")] and tostring(args.kind or "note") or "note"
    local name = WL.clip(tostring(args.name or ""), 40)
    if name == "" then name = WL.PIN_KINDS[kind] end
    local label = kind == "note" and name or (WL.PIN_KINDS[kind] .. ": " .. name)
    if name == WL.PIN_KINDS[kind] then label = name end
    local pl = nil
    if fn(M, "plAdd") then local ok, r = pcall(M.plAdd, label, tonumber(args.x), tonumber(args.y), 0); if ok then pl = r end end
    local id = "pin:" .. tostring(pl and pl.id or (math.floor(args.x) .. "_" .. math.floor(args.y)))
    WL.mine(player, { id = id, k = "pin", x = args.x, y = args.y, t = label, h = hours(), src = "saw", ink = "you", by = WL.keyOf(player) })
    local f = WL.store().facts[id]
    if f then f.pl = pl and pl.id or nil; f.pk = kind end
    S.pins = S.pins + 1
    return true, "Pinned: " .. label
end
function WL.unpin(player, args)
    if type(args) ~= "table" or args.id == nil then return false, "No such pin." end
    local f = WL.store().facts[tostring(args.id)]
    if f == nil or f.k ~= "pin" then return false, "No such pin." end
    -- audit L1 (MP server only): you can only take off a pin you can see on your own map
    if ALifeSide.mpServer() then local p, key = WL.pdata(player); if not WL.visible(f, p, key) then return false, "No such pin." end end
    -- your own pin, or a manager's say-so (a pin from before owners were kept has no owner: managers only)
    if f.by == nil or tostring(f.by) ~= WL.keyOf(player) then
        local okM, whyM = WL.canAct(player, "manage")
        if not okM then return false, "That's someone else's pin. Only the camp's leaders can take it off." end
    end
    if f.pl and fn(M, "plRemove") then pcall(M.plRemove, f.pl) end
    WL.gone(f.id, "you took the pin off", WL.keyOf(player))
    return true
end
function WL.viewPins(player)
    local p, key = WL.pdata(player)
    local out = {}
    for _, f in pairs(WL.store().facts) do
        if f.k == "pin" and f.gone == nil and WL.visible(f, p, key) then out[#out + 1] = { id = f.id, t = WL.clip(f.t, 60), k = f.pk or "note", x = f.x, y = f.y, n = tonumber(f.n) or 0 } end
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    local res = {}
    for i = 1, math.min(40, #out) do out[i].n = nil; res[i] = out[i] end
    return res
end

----------------------------------------------------------------------------------------------------------------
-- W10 ask anyone / buy from traders
----------------------------------------------------------------------------------------------------------------
-- what a person knows: { { id, k (belief), line } }, best first (their group's beliefs; your own people: your camp's)
local function beliefLine(k, id, h)
    local nm = WL.cap(k.name or WL.nameOf(id))
    local size = WL.sizeWord(k.crew)
    return nm .. " live out there" .. (size and (", " .. size) or "") .. (k.hostile and ", armed" or "") .. " (" .. WL.ageWord(k.h, h) .. ")"
end
function WL.theyKnow(uid, h)
    h = h or hours()
    local B = BRx()
    local b = baseOfUid(uid)
    local out = {}
    if b and B and fn(B, "known") then
        local ok, list = pcall(B.known, b, h)
        for _, k in ipairs(ok and list or {}) do
            if k.id ~= "you" and k.id ~= b.id and tonumber(k.x) then out[#out + 1] = { id = k.id, k = k, line = beliefLine(k, k.id, h) } end
            if #out >= 6 then break end
        end
    end
    return out, b
end
local FIELDS = { "x", "y", "crew", "hostile", "name", "stage", "mood" }
local function teach(id, k, conf, src, via, h)
    local B = BRx()
    local c = cb()
    if not (B and fn(B, "learn") and c) then return false end
    local fields = { via = via }
    for _, f in ipairs(FIELDS) do fields[f] = k[f] end
    if k.lieBy then fields.lieBy = k.lieBy end -- a lie they believed travels on
    pcall(B.learn, c, id, fields, conf, src, h)
    return true
end
-- the player hears it straight from them: on their map now, the camp's when they're back
local function hand(player, ids)
    WL.fromBeliefs(hours())
    local p, key = WL.pdata(player)
    for _, id in ipairs(ids) do
        local f = WL.store().facts["camp:" .. tostring(id)]
        if f then
            p.have[f.id] = hours(); p.seen[f.id] = nil
            if WL.flag("wlContact") and not WL.atCamp(player) and f.pend == nil then f.pend = key end
        end
    end
end
function WL.ask(player, args)
    if not aflag("wlAsk") or type(args) ~= "table" or args.uid == nil then return nil end
    local uid = tostring(args.uid)
    local h = hours()
    local p = WL.pdata(player)
    p.asked = type(p.asked) == "table" and p.asked or {}
    local day = math.floor(h / 24)
    local r = rec(uid)
    local nm = (r and K.first(uid)) or "They"
    -- your own people: what the camp heard (the newest few on your map)
    if isMine(player, uid) then
        local marks = WL.viewMarks(player)
        local lines = {}
        for i = 1, math.min(3, #marks) do if marks[i].k ~= "pin" then lines[#lines + 1] = marks[i].t .. " (" .. marks[i].a .. ")" end end
        if #lines == 0 then return { who = nm, text = "Nothing new. It's been quiet, as far as we know." } end
        return { who = nm, text = "Last we heard: " .. table.concat(lines, ". ") .. "." }
    end
    if p.asked[uid] == day then return { who = nm, text = "I told you what I know." } end
    p.asked[uid] = day
    local list, b = WL.theyKnow(uid, h)
    S.asked = S.asked + 1
    local ids, lines = {}, {}
    for i = 1, math.min(2, #list) do
        teach(list[i].id, list[i].k, 0.4, "told", b and b.id or nil, h)
        ids[#ids + 1] = list[i].id
        lines[#lines + 1] = list[i].line
    end
    if b and fn(M, "wmTell") then pcall(M.wmTell, b, h, "traders") end
    hand(player, ids)
    if #lines == 0 then return { who = nm, text = "Haven't seen much. Just the dead." } end
    return { who = nm, text = "What I hear: " .. table.concat(lines, ". ") .. ". That's all I know." }
end
-- traders: their own group trades, or they're on a trade run
local function isTrader(uid)
    local b = baseOfUid(uid)
    if b and b.trade == "traders" then return true, b end
    local r = rec(uid)
    local m = r and type(r.memory) == "table" and r.memory or {}
    local T = ALifeTrade
    local run = m.alcpRun and T and fn(T, "store") and T.store().runs[m.alcpRun] or nil
    if type(run) == "table" and run.kind ~= "war" and run.kind ~= "scout" then return true, b or (T.base and T.base(run.from)) end
    return false, b
end
function WL.buyList(player, args)
    if not aflag("wlBuyInfo") or type(args) ~= "table" or args.uid == nil then return { offers = {} } end
    local uid = tostring(args.uid)
    local ok = isTrader(uid)
    if not ok then return { who = K.first(uid) or "They", none = "I'm no trader." } end
    local list = WL.theyKnow(uid, hours())
    local have = WL.store().facts
    local offers = {}
    for _, e in ipairs(list) do
        local f = have["camp:" .. tostring(e.id)]
        if f == nil or f.gone ~= nil or (tonumber(f.h) or 0) + 24 < (tonumber(e.k.h) or 0) then
            offers[#offers + 1] = { i = #offers + 1, t = WL.clip("Where " .. WL.cap(e.k.name or WL.nameOf(e.id)) .. " live", 80), cost = anum("wlPrice"), g = e.id }
        end
        if #offers >= 3 then break end
    end
    return { who = K.first(uid) or "They", offers = offers }
end
function WL.buy(player, args)
    if not aflag("wlBuyInfo") or type(args) ~= "table" or args.uid == nil or args.g == nil then return false, "Nothing to buy." end
    local uid = tostring(args.uid)
    local ok, b = isTrader(uid)
    if not ok then return false, "They're no trader." end
    local list = WL.theyKnow(uid, hours())
    local pick = nil
    for _, e in ipairs(list) do if tostring(e.id) == tostring(args.g) then pick = e end end
    if pick == nil then return false, "They don't know that any more." end
    local T = ALifeTrade
    if not (T and fn(T, "postTake")) then return false, "You have no trading post to pay from." end
    -- a trader with a home gets paid into their stash: if there's none to pay into, take nothing and teach nothing
    local stash = nil
    if b then
        if not (fn(M, "nbStashList") and fn(M, "nbHavenOf")) then return false, "They can't take payment here." end
        local okS, st = pcall(function() return M.nbStashList(M.nbHavenOf(b), true) end)
        if not okS or type(st) ~= "table" then return false, "They can't take payment here." end
        stash = st
    end
    local okT, items = pcall(T.postTake, "food", anum("wlPrice"))
    if not okT or type(items) ~= "table" or #items == 0 then return false, "Nothing at your trading post to pay with (they take food)." end
    if stash then for _, t in ipairs(items) do stash[#stash + 1] = t end end
    teach(pick.id, pick.k, 0.6, "traders", b and b.id or nil, hours())
    hand(player, { pick.id })
    S.bought = S.bought + 1
    return true, "Paid " .. #items .. " food. " .. pick.line .. "."
end

----------------------------------------------------------------------------------------------------------------
-- W11 tell / sell what you know
----------------------------------------------------------------------------------------------------------------
local function canReach(player, b, uid)
    -- audit H6: on an MP server, "talking to one of them" needs that person to be standing near you
    local talking = uid ~= nil and (not ALifeSide.mpServer() or (type(ALifePolicy) == "table" and ALifePolicy.near(player, uid, ALifePolicy.NEAR)))
    if talking then local mb = baseOfUid(uid); if mb and mb.id == b.id then return true end end
    return WL.heard(b.x, b.y)
end
function WL.tellList(player, args)
    if type(args) == "table" and args.to == nil and args.uid ~= nil then local mb = baseOfUid(args.uid); if mb then args.to = mb.id end end
    if not aflag("wlSell") or type(args) ~= "table" or args.to == nil then return { none = "They don't belong to any group you could tell things to." } end
    if args.uid ~= nil and K.rec(tostring(args.uid)) == nil then return { none = "They don't belong to any group you could tell things to." } end
    local B = BRx()
    local b = B and fn(B, "base") and B.base(tostring(args.to)) or nil
    if b == nil then return { none = "You don't know where to find them." } end
    if not canReach(player, b, args.uid) then return { none = "They're out of radio reach. Talk to one of them." } end
    local p, key = WL.pdata(player)
    local out = {}
    for _, f in pairs(WL.store().facts) do
        if f.gone == nil and f.k == "camp" and f.g and f.g ~= tostring(args.to) and WL.visible(f, p, key) then
            out[#out + 1] = { id = f.id, t = WL.clip(f.t, 90) }
            if #out >= 8 then break end
        end
    end
    return { to = tostring(args.to), name = WL.cap(tostring(b.name)), list = out }
end
WL.TELL_COOLDOWN_MS = 5000
function WL.tell(player, args)
    if type(args) == "table" and args.to == nil and args.uid ~= nil then local mb = baseOfUid(args.uid); if mb then args.to = mb.id end end
    local B = BRx()
    if not aflag("wlSell") or type(args) ~= "table" or args.to == nil or args.id == nil or not (B and fn(B, "base") and fn(B, "learn")) then return false, "Nothing to tell." end
    local b = B.base(tostring(args.to))
    if b == nil then return false, "You don't know where to find them." end
    if not canReach(player, b, args.uid) then return false, "They're out of reach." end
    local f = WL.store().facts[tostring(args.id)]
    if f == nil or f.gone ~= nil or f.k ~= "camp" then return false, "You don't know that any more." end
    -- only what is on your own map: you can't pass on (and so learn) what you were never told
    local pd, pkey = WL.pdata(player)
    if not WL.visible(f, pd, pkey) then return false, "You don't know that any more." end
    if args.uid ~= nil and K.rec(tostring(args.uid)) == nil then return false, "Nobody by that name." end
    local c = cb()
    local k = c and type(c.brain) == "table" and type(c.brain.know) == "table" and c.brain.know[tostring(f.g)] or {}
    local fields = { x = f.x, y = f.y, crew = k.crew, hostile = k.hostile, name = k.name, via = "you" }
    pcall(B.learn, b, f.g, fields, 0.7, "you", hours())
    local about = WL.nameOf(f.g)
    local paid = 0
    if args.sell == true then
        local T = ALifeTrade
        if T and fn(T, "takeKind") and fn(T, "postPut") and fn(T, "postBox") and T.postBox() ~= nil then
            local items = T.takeKind(b, "food", anum("wlPrice") * 2)
            if #items > 0 and T.postPut(items) then paid = #items
            elseif #items > 0 and fn(M, "nbStashList") then local st = M.nbStashList(M.nbHavenOf(b), true); if type(st) == "table" then for _, t in ipairs(items) do st[#st + 1] = t end end end
        end
        if paid == 0 then return false, "They'd pay in food at your trading post, and it isn't in reach." end
        S.sold = S.sold + 1
    else
        S.told = S.told + 1
    end
    if fn(M, "nbRep") then pcall(M.nbRep, b, 3, "You told them where " .. about .. " live") end
    local d = WL.store()
    d.leaks[#d.leaks + 1] = { about = tostring(f.g), to = tostring(b.id), h = hours() }
    while #d.leaks > 20 do table.remove(d.leaks, 1) end
    return true, (paid > 0 and ("They paid " .. paid .. " food into your trading post for it. ") or "") .. WL.cap(tostring(b.name)) .. " know where " .. about .. " live now."
end
-- once a day: a group you told on may find out it was you
function WL.blameDay()
    local B = BRx()
    local d = WL.store()
    local keep = {}
    local h = hours()
    for _, e in ipairs(d.leaks) do
        local about = B and fn(B, "base") and B.base(e.about) or nil
        local to = B and fn(B, "base") and B.base(e.to) or nil
        if about and h - (tonumber(e.h) or h) <= 24 * 14 then
            if anum("wlBlame") > 0 and K.chance(anum("wlBlame")) then
                S.blamed = S.blamed + 1
                if fn(B, "grudge") then pcall(B.grudge, about, "you", 30, "told " .. tostring(to and to.name or "others") .. " where they live") end
                if fn(M, "nbRep") then pcall(M.nbRep, about, -10, "You told " .. tostring(to and to.name or "others") .. " where they live") end
            else keep[#keep + 1] = e end
        end
    end
    d.leaks = keep
end

----------------------------------------------------------------------------------------------------------------
-- W18 what a person has heard (the AI prompt; also the stock answer)
----------------------------------------------------------------------------------------------------------------
function WL.newsFor(player, uid, text)
    if not WL.on() or uid == nil then return nil end
    local h = hours()
    local lines = {}
    if isMine(player, uid) then
        for _, m in ipairs(WL.viewMarks(player)) do if m.k ~= "pin" then lines[#lines + 1] = m.t .. " (" .. m.a .. ", " .. m.s .. ")" end end
    else
        for _, e in ipairs(WL.theyKnow(uid, h)) do lines[#lines + 1] = e.line end
    end
    if #lines == 0 then return nil end
    -- a group named in what you just said goes first
    if type(text) == "string" and text ~= "" then
        local low = string.lower(text)
        table.sort(lines, function(a, b)
            local ha = string.find(low, string.lower(string.match(a, "^(%S+%s?%S*)") or "~"), 1, true) ~= nil
            local hb = string.find(low, string.lower(string.match(b, "^(%S+%s?%S*)") or "~"), 1, true) ~= nil
            if ha ~= hb then return ha end
            return false
        end)
    end
    local out = {}
    for i = 1, math.min(5, #lines) do out[i] = WL.clip(lines[i], 120) end
    return out
end

----------------------------------------------------------------------------------------------------------------
-- commands + wraps
----------------------------------------------------------------------------------------------------------------
local Cmd = ALifeCmd
if type(Cmd) == "table" and fn(Cmd, "onServer") then
    local function done(player, ok, w) reply(player, "wlDone", { ok = ok == true, words = tostring(w or "") }) end
    Cmd.onServer("wlScout", guarded("wlScout", function(player, args)
        local ok, why = WL.canAct(player, "camp", args); if not ok then return deny(player, "wlScout", why) end
        if args.g == nil or type(args.g) == "table" then return deny(player, "wlScout", "Nobody knows the way there now.") end
        local okS, w = WL.scout(player, args); done(player, okS, w)
    end))
    Cmd.onServer("wlOrder", guarded("wlOrder", function(player, args)
        local ok, why = WL.canAct(player, "manage", args); if not ok then return deny(player, "wlOrder", why) end
        local okO, w = WL.setOrder(player, args); if not okO then deny(player, "wlOrder", w) end
    end))
    Cmd.onServer("wlPin", guarded("wlPin", function(player, args)
        local ok, why = WL.canAct(player, "camp", args); if not ok then return deny(player, "wlPin", why) end
        local okP, w = WL.pin(player, args); done(player, okP, w)
    end))
    Cmd.onServer("wlUnpin", guarded("wlUnpin", function(player, args)
        local ok, w = WL.unpin(player, args); if not ok then deny(player, "wlUnpin", w) end
    end))
    Cmd.onServer("wlAsk", guarded("wlAsk", function(player, args)
        local ok, why = WL.canAct(player, "near", args); if not ok then return deny(player, "wlAsk", why) end
        local r = WL.ask(player, args); if r then reply(player, "wlSaid", r) end
    end))
    Cmd.onServer("wlBuyList", guarded("wlBuyList", function(player, args)
        local ok, why = WL.canAct(player, "near", args); if not ok then return deny(player, "wlBuyList", why) end
        reply(player, "wlOffers", WL.buyList(player, args))
    end))
    Cmd.onServer("wlBuy", guarded("wlBuy", function(player, args)
        local ok, why = WL.canAct(player, "camp", args); if not ok then return deny(player, "wlBuy", why) end
        ok, why = WL.canAct(player, "near", args); if not ok then return deny(player, "wlBuy", why) end
        local okB, w = WL.buy(player, args); done(player, okB, w)
    end))
    Cmd.onServer("wlTellList", guarded("wlTellList", function(player, args)
        local ok, why = WL.canAct(player, "camp", args); if not ok then return deny(player, "wlTellList", why) end
        reply(player, "wlTellOpts", WL.tellList(player, args))
    end))
    Cmd.onServer("wlTell", guarded("wlTell", function(player, args)
        local ok, why = WL.canAct(player, "camp", args); if not ok then return deny(player, "wlTell", why) end
        -- audit H6: one tell every few seconds per player (each one is worth reputation); MP server only
        if type(ALifePolicy) == "table" and not ALifePolicy.cooldown(player, "wlTell", WL.TELL_COOLDOWN_MS) then done(player, false, "Give them a moment."); return end
        -- (standing next to them, or in radio reach of their group, is WL.tell's own check: the World window tells over the radio)
        local okT, w = WL.tell(player, args); done(player, okT, w)
    end))
end
local R = ALifeRemote
if type(R) == "table" and fn(R, "view") then
    R.view("wlPins", function(p) return WL.viewPins(p) end, {})
    R.view("wlScouts", function(p) local l = WL.scoutsOut(p); local o = {}; for i = 1, math.min(6, #l) do o[i] = WL.clip(l[i], 120) end; return o end, {})
end
function WL.installAct()
    local B = BRx()
    if B and fn(B, "youOrderVerdict") then
        K.wrap(B, "youOrderVerdict", "WLVerdict", function(orig) return function(c, x, sit, h, ...)
            local v = WL.verdict(x)
            if v == "drop" then return "drop", "order" end
            local a, b = orig(c, x, sit, h, ...)
            if a == nil and v == "go" then return "go", "order" end
            return a, b
        end end)
    end
    local G = ALifeGateGuard
    if type(G) == "table" and fn(G, "onArrived") then
        K.wrap(G, "onArrived", "WLGate", function(orig) return function(ev, ...)
            if WL.gateCheck(ev) then return end
            return orig(ev, ...)
        end end)
    end
    if fn(M, "nbExtras") then
        K.wrap(M, "nbExtras", "WLNews", function(orig) return function(req, player, listener, now, ...)
            local r = orig(req, player, listener, now, ...)
            if type(req) == "table" and type(listener) == "table" and type(listener.record) == "table" then
                local okN, lines = pcall(WL.newsFor, player, listener.record.uid, req.text)
                if okN and type(lines) == "table" then req.worldNews = lines end
            end
            return r
        end end)
    end
    return true
end
pcall(WL.installAct)
if type(Events) == "table" then
    if Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(WL.installAct)
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": scouts " .. (aflag("wlScouts") and "on" or "off") .. ", orders " .. (aflag("wlOrders") and "on" or "off")
                .. ", ask " .. (aflag("wlAsk") and "on" or "off") .. ", sell " .. (aflag("wlSell") and "on" or "off"))
        end)
    end
    if Events.EveryDays then Events.EveryDays.Add(function() local ok, err = pcall(WL.blameDay); if not ok then print(TAG .. " blame error: " .. tostring(err)) end end) end
end
function WL.actPerf()
    return "worldmap act: scouts " .. S.scouts .. ", orders " .. S.orders .. ", pins " .. S.pins .. ", asked " .. S.asked .. ", bought " .. S.bought .. ", told " .. S.told .. ", sold " .. S.sold .. ", blamed " .. S.blamed .. ", gate " .. S.gate
end
