-- A-Life NPC Overhaul pre-1.0: BRAIN 6, IDEAS (docs/PLAN-BRAIN-6.md I1-I3). What a group believes.
--  I1 tenets: each group holds up to 6 tenets from opposed pairs (share it all / each keeps their own ...), each with a
--     hidden strength 0-100 (never shown, rule 6). The creed (open / wary / closed / raiders / faithful / traders) is a
--     label derived from the held tenets; every reader of d.creed keeps working. Old saves get tenets that reproduce
--     their creed (and the brain's weights bend only by how far tenets moved since: nothing changes on day one).
--     Directive's creed drifts (attacks harden, hunger turns raider, good times soften) become pressure on tenets.
--  I2 spread: trade visits, newcomers, splits, merges, the radio and your deeds push tenets (ALifeBrainIdeasSpread).
--  I3 schism: members leaning against a strong tenet; the leader tolerates, argues or purges (ALifeBrainIdeasSpread).
-- Work: once a game day per group, inside Directive's day (M.dirPolitics). Nothing on OnTick, no scans.
-- Brain off (or brainIdeas off): every wrap passes straight through = Directive as before.
require "ALifeNPCOverhaul/ALifeBrain"
pcall(require, "ALifeNPCOverhaul/ALifeBrainMind")
if ALifeCampKit == nil then pcall(require, "ALifeNPCOverhaul/ALifeCampKit") end
local BR = ALifeBrain
local M = BR and BR.M
local K = ALifeCampKit
if type(BR) ~= "table" or type(M) ~= "table" or type(K) ~= "table" then return end
local fn, hours, clamp = BR.fn, BR.hours, BR.clamp
local TAG = "[ALifeBrainIdeas]"

BR.defaults({
    brainIdeas = true,   -- groups hold beliefs (tenets) that travel with people and shape what they do
    ideaWeight = 100,    -- percent: how hard tenets bend the brain
    ideaSpread = 100,    -- percent: how much a contact pushes another group's beliefs
    ideaAdopt = 65,      -- a belief this strong is taken up
    ideaDrop = 20,       -- a belief this weak is let go
    ideaRadio = true,    -- preachers and hope on the air push faith and "help is coming"
    ideaYourDeeds = true, -- what witnesses saw you do pushes the matching beliefs in their group
    ideaYourCamp = true, -- your residents carry ideas (mood, law votes, asks)
    ideaCampMood = 100,  -- percent: how much a camp law that fights a resident's idea hurts their mood
    ideaCampAsk = 3,     -- residents who hold an idea before one asks you for a vote
})
BR.addRows({
    { "brainIdeas", "Ideas: groups hold beliefs that travel with people (off = creeds as before)" },
    { "ideaWeight", "Ideas: how hard beliefs bend what a group does (percent)", { 50, 100, 150 } },
    { "ideaSpread", "Ideas: how much contact spreads beliefs (percent)", { 50, 100, 200 } },
    { "ideaAdopt", "Ideas: how strong a belief must grow before a group takes it up", { 55, 65, 75 } },
    { "ideaDrop", "Ideas: how weak a belief gets before a group lets it go", { 10, 20, 30 } },
    { "ideaRadio", "Ideas: preachers and hope on the radio spread faith" },
    { "ideaYourDeeds", "Ideas: what people see you do spreads beliefs" },
    { "ideaYourCamp", "Ideas: your residents carry ideas (mood, law votes, they ask for votes)" },
    { "ideaCampMood", "Ideas: how much a camp law against a resident's belief hurts their mood (percent)", { 0, 50, 100, 200 } },
    { "ideaCampAsk", "Ideas: residents sharing a belief before one asks you for a vote", { 2, 3, 5 } },
})

----------------------------------------------------------------------------------------------------------------
-- the tenets (opposed pairs). w = brain weight bends at full swing; lens = who takes to it (uptake)
-- words: belief = for the AI ("you believe ..."), say = a member's own words, heard = what you hear about them
----------------------------------------------------------------------------------------------------------------
BR.TENETS = {
    share = { pair = "own", w = { kindness = 0.3, greed = -0.2 }, lens = { kind = 0.7, generous = 0.5 },
        belief = "food and supplies belong to everyone", say = "What we find, we share. Nobody eats while someone else starves.", heard = "They say nobody owns food there" },
    own = { pair = "share", w = { greed = 0.3, kindness = -0.1 }, lens = { greedy = 1.0 },
        belief = "what someone finds is theirs to keep", say = "I found it, I keep it. Everyone pulls their own weight.", heard = "They say everyone keeps their own there" },
    takein = { pair = "trouble", w = { kindness = 0.3, caution = -0.2 }, lens = { kind = 0.8 },
        belief = "strangers in need should be taken in", say = "Anyone who comes to the gate hungry gets fed. That's who we are.", heard = "They take people in" },
    trouble = { pair = "takein", w = { caution = 0.3, kindness = -0.2, fear = 0.1 }, lens = { paranoid = 1.0, fearful = 0.5 },
        belief = "strangers are trouble until proven otherwise", say = "Every stranger is trouble until they prove they're not.", heard = "They don't trust strangers" },
    strong = { pair = "say", w = { ambition = 0.2, pride = 0.2, loyalty = -0.1 }, lens = { proud = 0.7, mean = 0.3 },
        belief = "the strong lead and the rest follow", say = "Someone has to make the hard calls. The strong lead.", heard = "They say the strong lead" },
    say = { pair = "strong", w = { loyalty = 0.3, ambition = -0.1 }, lens = { calm = 0.5, kind = 0.3 },
        belief = "everyone gets a say in what the group does", say = "Nobody decides for the rest of us. Everyone gets a say.", heard = "Everyone gets a say there" },
    mercy = { pair = "blood", w = { aggression = -0.3, kindness = 0.1 }, lens = { kind = 1.0, calm = 0.3 },
        belief = "you show mercy to the beaten", say = "You don't kill someone who's already beaten. That's how you stay human.", heard = "They show mercy" },
    blood = { pair = "mercy", w = { aggression = 0.3, pride = 0.1 }, lens = { mean = 1.0, volatile = 0.5 },
        belief = "blood pays for blood", say = "Someone hurts us, we hurt them back. Blood for blood.", heard = "They say blood pays for blood" },
    faith = { pair = "us", w = { faith = 0.4 }, lens = { devout = 1.0 },
        belief = "the dead are a judgment and faith will see you through", say = "The dead are a judgment. We were spared for a reason.", heard = "They're believers" },
    us = { pair = "faith", w = { faith = -0.3 }, lens = { calm = 0.2 },
        belief = "there's nothing out there but us", say = "Nobody up there is coming to help. There's just us.", heard = "They've no use for preachers" },
    roots = { pair = "move", w = { caution = 0.2 }, lens = { calm = 0.4, disciplined = 0.3 },
        belief = "you put down roots and hold your ground", say = "We've got walls, we've got a garden. This is home.", heard = "They've put down roots" },
    move = { pair = "roots", w = { caution = -0.2, ambition = 0.1 }, lens = { volatile = 0.4, brave = 0.3 },
        belief = "staying put gets you killed; keep moving", say = "Stay in one place too long and the dead find you.", heard = "They don't stay anywhere long" },
    anyone = { pair = "ours", w = { greed = 0.2, kindness = 0.1 }, lens = { greedy = 0.5 },
        belief = "you trade with anyone who has something worth trading", say = "Anyone with something to trade is a friend for the afternoon.", heard = "They'll trade with anyone" },
    ours = { pair = "anyone", w = { kindness = -0.1, caution = 0.1 }, lens = { paranoid = 0.4, loyal = 0.4 },
        belief = "you keep to your own people", say = "We look after our own. Outsiders look after theirs.", heard = "They keep to their own" },
    free = { pair = "taken", w = { kindness = 0.2 }, lens = { kind = 0.6 },
        belief = "nobody should be kept in chains", say = "Nobody gets chained up. Not here. Not ever.", heard = "They won't keep captives" },
    taken = { pair = "free", dark = true, w = { greed = 0.2, kindness = -0.2 }, lens = { mean = 0.6, greedy = 0.4 },
        belief = "the taken work for their keep", say = "Prisoners work. That's the price of staying alive.", heard = "They make captives work" },
    coming = { pair = "nobody", w = { fear = -0.2 }, lens = { devout = 0.4 },
        belief = "help is coming, someone out there will put things right", say = "Someone's out there. The army, someone. Help is coming.", heard = "They think help is coming" },
    nobody = { pair = "coming", w = { caution = 0.2 }, lens = { paranoid = 0.3, calm = 0.2 },
        belief = "nobody is coming to save anyone", say = "Nobody's coming. Stop listening for helicopters.", heard = "They know nobody's coming" },
}
BR.TENET_ORDER = { "share", "own", "takein", "trouble", "strong", "say", "mercy", "blood", "faith", "us", "roots", "move", "anyone", "ours", "free", "taken", "coming", "nobody" }
BR.IDEA_MAX = 6

-- seeds per creed: held tenets (>= adopt) and leanings (< adopt). Old saves reproduce their creed exactly.
BR.IDEA_SEED = {
    open = { takein = 75, share = 72, mercy = 66, anyone = 50, roots = 50 },
    wary = { roots = 70, trouble = 50, own = 45, ours = 45 },
    closed = { trouble = 80, ours = 72, roots = 70, own = 50 },
    raiders = { strong = 78, blood = 76, own = 70, move = 45, trouble = 45 },
    faithful = { faith = 82, mercy = 68, share = 66, coming = 50, takein = 50 },
    traders = { anyone = 80, own = 66, move = 50, roots = 45 },
}
-- the creed a set of held tenets reads as (needs all of its signature held); highest score wins
BR.CREED_SIG = {
    { creed = "faithful", need = { "faith" } },
    { creed = "raiders", need = { "blood", "strong" }, bonus = 10 },
    { creed = "open", need = { "takein", "share" } },
    { creed = "traders", need = { "anyone" } },
    { creed = "closed", need = { "trouble", "ours" } },
    { creed = "closed", need = { "trouble", "own" } },
}

function BR.ideasOn() return BR.on() and BR.flag("brainIdeas") end
local function dark() return type(M.settings) == "table" and M.settings.darkContent == true end
function BR.tenetOk(t) local d = BR.TENETS[t]; return d ~= nil and (not d.dark or dark()) end

-- derive the creed label from held tenets (pure)
function BR.creedFrom(held, s)
    local best, bv = "wary", 0
    for _, c in ipairs(BR.CREED_SIG) do
        local all, sum = true, 0
        for _, t in ipairs(c.need) do
            if not held[t] then all = false; break end
            sum = sum + (tonumber(s and s[t]) or 65)
        end
        if all then
            local v = sum / #c.need + (c.bonus or 0)
            if v > bv then best, bv = c.creed, v end
        end
    end
    return best
end

-- seed a group's tenets from its creed + rule + the lens of the voices that count
function BR.ideaSeed(b, creed)
    local d = type(b.dir) == "table" and b.dir or {}
    creed = creed or d.creed or "wary"
    local s = {}
    for _, t in ipairs(BR.TENET_ORDER) do s[t] = 30 end
    local adoptAt = BR.num("ideaAdopt")
    for t, v in pairs(BR.IDEA_SEED[creed] or BR.IDEA_SEED.wary) do
        if v >= 65 then v = math.min(100, math.max(v, adoptAt + 2)) else v = math.min(v, adoptAt - 3) end
        s[t] = v
    end
    -- how they run things
    local rl = math.min(55, adoptAt - 3)
    if d.rule == "leader" and s.strong < rl then s.strong = rl elseif d.rule == "vote" and s.say < rl then s.say = rl elseif d.rule == "faith" and s.faith < rl then s.faith = rl end
    -- who they are (a small lean, never across the line: the creed stays what it was)
    local L = {}
    pcall(function() L = BR.groupLens(b) or {} end)
    local lim = adoptAt - 3
    for _, t in ipairs(BR.TENET_ORDER) do
        local fit = 0
        for trait, k in pairs(BR.TENETS[t].lens or {}) do fit = fit + (tonumber(L[trait]) or 0) * k end
        if fit > 0 and s[t] < lim then s[t] = math.min(lim, s[t] + math.floor(math.min(1, fit) * 12)) end
    end
    if not dark() then s.taken = 0 end
    local held, n = {}, 0
    for _, t in ipairs(BR.TENET_ORDER) do if s[t] >= adoptAt and BR.tenetOk(t) then held[t] = true; n = n + 1 end end
    local base = {}
    for k, v in pairs(s) do base[k] = v end
    return { s = s, held = held, base = base, creed = creed, seedH = hours() }
end

-- a group's ideas (seeded once; re-seeded when someone else changed the creed: brain off for a while, an admin)
function BR.ideasOf(b)
    if type(b) ~= "table" then return nil end
    local st = BR.of(b)
    local I = st.ideas
    if type(I) ~= "table" or type(I.s) ~= "table" or type(I.held) ~= "table" then
        I = BR.ideaSeed(b); st.ideas = I
    end
    if type(I.base) ~= "table" then I.base = {}; for k, v in pairs(I.s) do I.base[k] = v end end
    if type(I.log) ~= "table" then I.log = {} end
    return I
end
function BR.tenetStr(b, t) local I = BR.ideasOf(b); return I and tonumber(I.s[t]) or 0 end
function BR.tenetHeld(b, t) local I = BR.ideasOf(b); return I ~= nil and I.held[t] == true end
-- held tenets, strongest first (n at most)
function BR.topTenets(b, n)
    local I = BR.ideasOf(b)
    if I == nil then return {} end
    local out = {}
    for _, t in ipairs(BR.TENET_ORDER) do if I.held[t] and BR.tenetOk(t) then out[#out + 1] = t end end
    table.sort(out, function(a, c) local x, y = tonumber(I.s[a]) or 0, tonumber(I.s[c]) or 0; if x ~= y then return x > y end return a < c end)
    while n and #out > n do table.remove(out) end
    return out
end
function BR.heldCount(I) local n = 0; for t, v in pairs(I.held) do if v then n = n + 1 end end; return n end

-- how well a push lands on this group: lens fit (of the voices that count: leader alone under a leader, everyone
-- under a vote) x hardship (hunger opens doors to "keep your own" and "blood", attacks to "trouble")
function BR.ideaUptake(b, t, h)
    local d = BR.TENETS[t]
    if d == nil then return 0 end
    local L = {}
    pcall(function() L = BR.groupLens(b) or {} end)
    local fit = 0
    for trait, k in pairs(d.lens or {}) do fit = fit + (tonumber(L[trait]) or 0) * k end
    local opp = BR.TENETS[d.pair]
    for trait, k in pairs(opp and opp.lens or {}) do fit = fit - (tonumber(L[trait]) or 0) * k * 0.5 end
    local u = clamp(1 + fit, 0.3, 2)
    h = h or hours()
    local hungry = (tonumber(b.starveH) or 0) >= 24 or BR.foodDays(b) < 1
    local hit = type(b.lastAttack) == "table" and h - (tonumber(b.lastAttack.h) or -1e9) < 168
    if hungry and (t == "own" or t == "blood" or t == "taken" or t == "move") then u = u * 1.5 end
    if hit and (t == "trouble" or t == "blood" or t == "strong" or t == "ours") then u = u * 1.5 end
    if hungry and (t == "share" or t == "takein") then u = u * 0.7 end
    return u
end

-- push a tenet (and pull its opposite): amt in strength points before uptake / spread
BR.ideaStats = BR.ideaStats or { pushes = 0, adopted = 0, dropped = 0, flips = 0, days = 0, ms = 0 }
function BR.ideaPush(b, t, amt, why, opts)
    if not BR.ideasOn() or type(b) ~= "table" or not BR.tenetOk(t) then return 0 end
    local I = BR.ideasOf(b)
    if I == nil then return 0 end
    amt = tonumber(amt) or 0
    if not (opts and opts.raw) then amt = amt * BR.num("ideaSpread") / 100 * (amt > 0 and BR.ideaUptake(b, t) or 1) end
    if amt == 0 then return 0 end
    local p = BR.TENETS[t].pair
    I.s[t] = clamp((tonumber(I.s[t]) or 0) + amt, 0, 100)
    if p then I.s[p] = clamp((tonumber(I.s[p]) or 0) - amt * 0.6, 0, 100) end
    BR.ideaStats.pushes = BR.ideaStats.pushes + 1
    if why and math.abs(amt) >= 4 then
        I.log[#I.log + 1] = { t = t, a = math.floor(amt + 0.5), why = tostring(why), h = hours() }
        while #I.log > 8 do table.remove(I.log, 1) end
    end
    return amt
end

-- words
function BR.tenetBelief(t) local d = BR.TENETS[t]; return d and d.belief or nil end
function BR.tenetHeard(t) local d = BR.TENETS[t]; return d and d.heard or nil end
function BR.tenetSay(t) local d = BR.TENETS[t]; return d and d.say or nil end
-- "Ridge Farm shares everything and takes people in" (K1, cards): the strongest two, plain
BR.TENET_THEY = { share = "shares everything", own = "says everyone keeps their own", takein = "takes people in", trouble = "doesn't trust strangers",
    strong = "says the strong lead", say = "gives everyone a say", mercy = "shows mercy", blood = "says blood pays for blood",
    faith = "trusts in faith", us = "trusts nobody but themselves", roots = "holds its ground", move = "keeps moving",
    anyone = "trades with anyone", ours = "keeps to its own", free = "won't keep captives", taken = "keeps captives working",
    coming = "believes help is coming", nobody = "knows nobody is coming" }
function BR.waysWords(b, n)
    local top = BR.topTenets(b, n or 2)
    if #top == 0 then return nil end
    local parts = {}
    for _, t in ipairs(top) do parts[#parts + 1] = BR.TENET_THEY[t] or t end
    if #parts == 1 then return parts[1] end
    return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

----------------------------------------------------------------------------------------------------------------
-- people: carried ideas (<= 3, saved on the person when they leave a group) and leans (computed, never stored)
-- store: global ModData "ALifeChatPlus_Ideas" (world side) { people = { [uid] = { c = { t, ... }, from, fromN, why, h } } }
----------------------------------------------------------------------------------------------------------------
function BR.ideaStore()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_Ideas") end
    if type(d) ~= "table" then BR._ideaMem = BR._ideaMem or {}; d = BR._ideaMem end
    if type(d.people) ~= "table" then d.people = {} end
    return d
end
function BR.carried(uid)
    local row = uid and BR.ideaStore().people[tostring(uid)] or nil
    return type(row) == "table" and type(row.c) == "table" and row.c or {}
end
function BR.carryRow(uid) local row = uid and BR.ideaStore().people[tostring(uid)] or nil; return type(row) == "table" and row or nil end
-- the person leaves a group (exile, split, desertion, a fallen base): they carry its strongest ideas
function BR.carry(uid, tenets, from, why)
    if uid == nil or type(tenets) ~= "table" then return nil end
    local st = BR.ideaStore().people
    local c = {}
    for _, t in ipairs(tenets) do if BR.TENETS[t] and #c < 3 then c[#c + 1] = t end end
    for _, t in ipairs(BR.carried(uid)) do
        local dup, opp = false, false
        for _, x in ipairs(c) do if x == t then dup = true end; if BR.TENETS[x] and BR.TENETS[x].pair == t then opp = true end end
        if not dup and not opp and #c < 3 then c[#c + 1] = t end
    end
    local fb = from and fn(M, "nbOf") and M.nbOf(from) or nil
    st[tostring(uid)] = { c = c, from = from, fromN = fb and fb.name or nil, why = why, h = hours() }
    -- bounded: oldest rows go first
    local keys = BR.sortedKeys(st)
    if #keys > 300 then
        local oldK, oldH = nil, 1e12
        for _, k in ipairs(keys) do local r = st[k]; if type(r) == "table" and (tonumber(r.h) or 0) < oldH then oldK, oldH = k, tonumber(r.h) or 0 end end
        if oldK then st[oldK] = nil end
    end
    return c
end
-- how much this person leans toward a tenet (-1..1.5): their nature, and what they carry
function BR.lean(uid, t)
    local d = BR.TENETS[t]
    if d == nil then return 0 end
    local l = {}
    if fn(M, "lens") then local ok, x = pcall(M.lens, tostring(uid)); if ok and type(x) == "table" then l = x end end
    local v = 0
    for trait, k in pairs(d.lens or {}) do v = v + (tonumber(l[trait]) or 0) * k end
    local opp = BR.TENETS[d.pair]
    for trait, k in pairs(opp and opp.lens or {}) do v = v - (tonumber(l[trait]) or 0) * k * 0.5 end
    for _, x in ipairs(BR.carried(uid)) do if x == t then v = v + 0.6 elseif x == d.pair then v = v - 0.6 end end
    return clamp(v, -1, 1.5)
end

----------------------------------------------------------------------------------------------------------------
-- the week: one adopt or drop at most, the creed label follows the held tenets
----------------------------------------------------------------------------------------------------------------
local FLIP_WORDS = {
    open = "%s have opened their doors - they share what they have and take people in now",
    wary = "%s have grown wary of strangers",
    closed = "%s have closed themselves off from outsiders",
    raiders = "%s have turned hard - the strong lead them now, and they take what they need",
    faithful = "%s have turned to faith",
    traders = "%s will trade with anyone now",
}
BR.IDEA_FLIP_WORDS = FLIP_WORDS
function BR.ideaWeek(b, h)
    local I = BR.ideasOf(b)
    if I == nil then return nil end
    local week = math.floor(h / 168)
    if I.week == week then return nil end
    I.week = week
    local adopt, drop = BR.num("ideaAdopt"), BR.num("ideaDrop")
    local change = nil
    -- a held belief gone weak, or its opposite now held: let it go (weakest first)
    local weakT, weakV = nil, 1e9
    for _, t in ipairs(BR.TENET_ORDER) do
        if I.held[t] then
            local v = tonumber(I.s[t]) or 0
            if not BR.tenetOk(t) then v = -1 end
            if v < drop and v < weakV then weakT, weakV = t, v end
        end
    end
    if weakT then I.held[weakT] = nil; change = { k = "drop", t = weakT }; BR.ideaStats.dropped = BR.ideaStats.dropped + 1
    else
        -- the strongest unheld belief over the line is taken up (its opposite goes with it)
        local bestT, bestV = nil, -1
        for _, t in ipairs(BR.TENET_ORDER) do
            local v = tonumber(I.s[t]) or 0
            if not I.held[t] and BR.tenetOk(t) and v >= adopt and v > bestV then bestT, bestV = t, v end
        end
        if bestT then
            local p = BR.TENETS[bestT].pair
            if p and I.held[p] then I.held[p] = nil end
            if BR.heldCount(I) >= BR.IDEA_MAX then
                local lowT, lowV = nil, 1e9
                for t, on in pairs(I.held) do if on and (tonumber(I.s[t]) or 0) < lowV then lowT, lowV = t, tonumber(I.s[t]) or 0 end end
                if lowT and lowV < bestV then I.held[lowT] = nil else bestT = nil end
            end
            if bestT then I.held[bestT] = true; change = { k = "adopt", t = bestT }; BR.ideaStats.adopted = BR.ideaStats.adopted + 1 end
        end
    end
    if change then BR.ideaDerive(b, h, change) end
    return change
end
-- set d.creed from the held tenets; a flip is news
function BR.ideaDerive(b, h, change)
    local I = BR.ideasOf(b)
    local d = type(b.dir) == "table" and b.dir or nil
    if I == nil or d == nil then return nil end
    local c = BR.creedFrom(I.held, I.s)
    if change and change.k == "adopt" then BR.event(b, "More and more of them believe " .. tostring(BR.tenetBelief(change.t)), "ideas")
    elseif change and change.k == "drop" then BR.event(b, "Fewer of them believe " .. tostring(BR.tenetBelief(change.t)) .. " these days", "ideas") end
    if c ~= d.creed then
        local was = d.creed
        d.creed = c
        I.creed = c
        BR.ideaStats.flips = BR.ideaStats.flips + 1
        local text = string.format(FLIP_WORDS[c] or "%s have changed their ways", tostring(b.name or "A group"))
        BR.event(b, text, "creed")
        if fn(BR, "worldAdd") then pcall(BR.worldAdd, { k = "ways", text = text, x = b.x, y = b.y, ids = { b.id } }) end
        if fn(BR, "nearLetter") then pcall(BR.nearLetter, b.x, b.y, BR.num("knowRadioTiles"), "Word came: " .. text .. ".", false) end -- V2.4: big news only
        BR.log(tostring(b.name) .. ": creed " .. tostring(was) .. " -> " .. c .. " (ideas)")
        return c
    end
    I.creed = c
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- the day (inside Directive's day): Directive's drifts as pressure, hardship, "help is coming", then the week
----------------------------------------------------------------------------------------------------------------
BR.ideaDayHooks = BR.ideaDayHooks or {} -- f(b, h, I) from the spread / law files (same daily pass)
function BR.ideaDay(b, h)
    local I = BR.ideasOf(b)
    if I == nil then return end
    local day = math.floor(h / 24)
    if I.day == day then return end
    I.day = day
    BR.ideaStats.days = BR.ideaStats.days + 1
    if (tonumber(b.crewN) or 0) < 2 then return end -- a lone survivor only carries ideas
    -- hardship leans, small and daily
    if (tonumber(b.starveH) or 0) >= 24 then BR.ideaPush(b, "own", 1.5, nil); BR.ideaPush(b, "move", 0.5, nil) end
    if type(b.lastAttack) == "table" and h - (tonumber(b.lastAttack.h) or -1e9) < 24 then BR.ideaPush(b, "trouble", 2, nil) end
    -- "help is coming" keeps spirits from the floor (a nudge, not a rescue: Brain 3 / 5 stances still decide)
    if I.held.coming and (tonumber(b.morale) or 50) < 30 then b.morale = (tonumber(b.morale) or 0) + 1 end
    if I.held.nobody and (tonumber(b.morale) or 50) > 75 then b.morale = (tonumber(b.morale) or 0) - 0.5 end
    for _, f in ipairs(BR.ideaDayHooks) do local ok, err = pcall(f, b, h, I); if not ok then BR.log("idea day hook: " .. tostring(err)) end end
    BR.ideaWeek(b, h)
end

-- Directive's creed drifts -> pressure (one owner of the creed while ideas run)
local DRIFT = {
    wary = { trouble = 14, takein = -6 },                    -- after attacks they stopped trusting strangers
    closed = { trouble = 14, ours = 10 },                    -- they closed the gates
    raiders = { blood = 12, strong = 10, own = 10, share = -6 }, -- starving: take what they need
    open = { takein = 12, trouble = -6, share = 4 },         -- good times: let people in again
}
function BR.ideaDrift(b, from, to)
    local p = DRIFT[to]
    if p == nil then return end
    for t, v in pairs(p) do if v > 0 then BR.ideaPush(b, t, v, "drift:" .. tostring(from) .. ">" .. tostring(to)) else BR.ideaPush(b, BR.TENETS[t].pair, -v, nil) end end
end

----------------------------------------------------------------------------------------------------------------
-- the brain's weights: tenets bend them by how far they moved since the seed (day one: no change)
----------------------------------------------------------------------------------------------------------------
function BR.ideaBend(b, w)
    local I = BR.ideasOf(b)
    if I == nil then return w end
    local k = BR.num("ideaWeight") / 100 * 2
    for _, t in ipairs(BR.TENET_ORDER) do
        local dv = ((tonumber(I.s[t]) or 0) - (tonumber(I.base[t]) or 0)) / 100
        if dv ~= 0 then for key, bend in pairs(BR.TENETS[t].w or {}) do if w[key] then w[key] = clamp(w[key] + bend * dv * k, 0, 2) end end end
    end
    return w
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    local ok = true
    -- the day: Directive's politics (creed drifts muted into pressure), then our pass
    ok = K.wrap(M, "dirPolitics", "BrainIdeasDay", function(orig) return function(b, h, ...)
        if not (BR.ideasOn() and BR.runs(b) and type(b.dir) == "table") then return orig(b, h, ...) end
        BR.ideasOf(b)
        local d = b.dir
        local before = d.creed
        -- someone else moved the creed (brain was off, Bands, an admin): re-seed to match, keep the seed honest
        local I = BR.ideasOf(b)
        if I.creed ~= nil and I.creed ~= before and BR.creedFrom(I.held, I.s) ~= before then BR.of(b).ideas = BR.ideaSeed(b, before) end
        BR._ideaMute = true
        local okP, r = pcall(orig, b, h, ...)
        BR._ideaMute = nil
        if d.creed ~= before then
            local to = d.creed
            d.creed = before
            pcall(BR.ideaDrift, b, before, to)
        end
        local okD, err = pcall(BR.ideaDay, b, h)
        if not okD then BR.log("ideas day failed for " .. tostring(b.name) .. ": " .. tostring(err)) end
        if not okP then BR.log("politics failed for " .. tostring(b.name) .. ": " .. tostring(r)); return nil end
        return r
    end end) and ok
    -- Directive's own creed lines are swallowed while ideas own the creed (ours say what really changed)
    ok = K.wrap(M, "nbEvent", "BrainIdeasMute", function(orig) return function(b, text, kind, ...)
        if BR._ideaMute and kind == "creed" then return nil end
        return orig(b, text, kind, ...)
    end end) and ok
    -- weights
    ok = K.wrap(BR, "weightsFor", "BrainIdeasWeights", function(orig) return function(b, ...)
        local w, disc, rnd = orig(b, ...)
        if BR.ideasOn() and type(w) == "table" and BR.runs(b) and not b.isCamp then pcall(BR.ideaBend, b, w) end
        return w, disc, rnd
    end end) and ok
    -- the AI's picture: what they believe
    K.wrap(BR, "why", "BrainIdeasWhy", function(orig) return function(b, h, ...)
        local w = orig(b, h, ...)
        if w and BR.ideasOn() and BR.runs(b) and not b.isCamp then
            local top = BR.topTenets(b, 2)
            if #top > 0 then
                local parts = {}
                for _, t in ipairs(top) do parts[#parts + 1] = BR.tenetBelief(t) end
                w = w .. "; they believe " .. table.concat(parts, ", and ")
            end
        end
        return w
    end end)
    return ok
end
BR.installers[#BR.installers + 1] = install
pcall(install)
do
    local Events = ALifeSide.hooks("world", "ALifeBrainIdeas")
    if type(Events) == "table" and Events.OnGameStart then
        Events.OnGameStart.Add(function()
            pcall(install)
            local n = 0
            if fn(M, "nbActive") then for _, b in ipairs(M.nbActive()) do if type(b.brain) == "table" and type(b.brain.ideas) == "table" then n = n + 1 end end end
            print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": ideas " .. (BR.ideasOn() and "on" or "off") .. ", " .. n .. " groups with beliefs, adopt "
                .. BR.num("ideaAdopt") .. ", drop " .. BR.num("ideaDrop"))
        end)
    end
end
