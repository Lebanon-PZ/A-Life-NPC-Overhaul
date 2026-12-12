-- A-Life NPC Overhaul pre-1.0: THE STEWARD (docs/PLAN-STEWARD.md H1). World side (SP / MP server).
-- The camp makes its own work. One of your people keeps the camp's books: a camp role ("steward", Work tab, talk),
-- one person. Nobody named: the camp picks the best fit (steady, orderly people first, then farm and build know-how),
-- letter "X keeps the camp's books now". Camp of one, or everyone says no: nothing runs by itself (said once).
--   * THE LEDGER (real counts only, from Jeem's stores while their squares are loaded, else the last count): food days,
--     water, firewood, meds, ammo, seeds per crop, petrol, beds left, how full each kind of store is, missing tools.
--     Never shown as numbers: spoken as cues ("we're low on seed", "two weeks of food, maybe").
--   * THE PASS: once a day at stewardHour (and after big events: base founded, a store full, a trip back) the Steward
--     reads the ledger, picks up to stewardProjects things to do and starts them. The projects themselves live in the
--     other Steward files (layout, storage, farm, water, runs, food, walls, winter, foraging); each registers here.
--   * WHO THEY ARE SHOWS: skill = how far ahead they look (stewardLookBase + skill) and how often they miss a need
--     (stewardMissPct, less with skill; a miss is spoken later: "we forgot the water"). Cautious ones keep more food
--     back and send fewer people; greedy ones hoard; idle ones take on fewer projects.
--   * THE DIAL (One Brain's, Work tab): Off = the Steward only talks. Advisor = work in the base just happens; anything
--     that sends people out is a card first. Run it = everything goes, you're told after.
--   * ONE REPORT a day (letter), not one letter per thing. The big ones go in the chronicle.
-- MP: world side; one shared co-op camp (like camp roles); cards go to the camp's player.
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeSteward")
if ALifeCampKit == nil then require "ALifeNPCOverhaul/ALifeCampKit" end
local K = ALifeCampKit
ALifeSteward = ALifeSteward or {}
local ST = ALifeSteward
local TAG = "[ALifeSteward]"
ST.VERSION = ALifeSide.MOD_VERSION
ST.DEFAULTS = {
    stewardOn = true,        -- the camp keeps its own books (a Steward makes work)
    stewardHour = 6,         -- hour of the day the Steward looks over the books
    stewardProjects = 3,     -- things the Steward starts in one pass
    stewardLookBase = 7,     -- days ahead an unskilled Steward looks (skill adds up to 5)
    stewardMissPct = 15,     -- chance an unskilled Steward misses a need in a pass (percent; skill lowers it)
    stewardReport = true,    -- one camp report letter a day
    stewardAutoPick = true,  -- nobody named: the camp picks its own Steward
    stewardFoodPerDay = 1,   -- food items a person eats a day (only used when Jeem can't say)
    stewardWaterPerDay = 2,  -- litres of water a person drinks a day
    stewardWoodPerDay = 6,   -- weight of fire fuel the camp burns a day in the cold months
}
K.reg(ST.DEFAULTS, {
    { "stewardOn", "Steward: the camp keeps its own books and makes its own work" },
    { "stewardHour", "Steward: hour of the day they go over the books", { 4, 6, 8, 12 } },
    { "stewardProjects", "Steward: things they start in one day", { 1, 2, 3, 5 } },
    { "stewardLookBase", "Steward: days ahead an unskilled Steward plans for", { 3, 7, 10, 14 } },
    { "stewardMissPct", "Steward: chance an unskilled Steward misses something (percent)", { 0, 5, 15, 30 } },
    { "stewardReport", "Steward: one camp report letter a day" },
    { "stewardAutoPick", "Steward: nobody named, the camp picks its own" },
    { "stewardFoodPerDay", "Steward: food items a person eats a day (when Jeem can't say)", { 1, 2, 3 } },
    { "stewardWaterPerDay", "Steward: litres of water a person drinks a day", { 1, 2, 3, 4 } },
    { "stewardWoodPerDay", "Steward: fire fuel (by weight) the camp burns a cold day", { 3, 6, 10, 15 } },
}, "Your camp and base")
local function set(k) return K.set(ST.DEFAULTS, k) end
local function num(k) return K.num(ST.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
local function J() return type(ProjectALifeJimmy) == "table" and ProjectALifeJimmy or nil end
local function JB() local j = J(); return j and type(j.BaseAreas) == "table" and j.BaseAreas or nil end
local function JS() local j = J(); local r = j and j.Residents or nil; return r and type(r.stores) == "table" and r.stores or nil end
ST.stats = ST.stats or { passes = 0, picked = 0, projects = 0, missed = 0, asked = 0, sent = 0, events = 0 }
function ST.on() return set("stewardOn") ~= false end
ST.set, ST.num = set, num

----------------------------------------------------------------------------------------------------------------
-- saved state (bucket "steward": shared to MP clients with the camp copy)
----------------------------------------------------------------------------------------------------------------
function ST.data()
    local d = K.bucket("steward")
    for _, k in ipairs({ "tiles", "ledger", "said", "missed", "report", "marks", "dont", "private", "plans", "asked", "cool", "given" }) do
        if type(d[k]) ~= "table" then d[k] = {} end
    end
    return d
end

----------------------------------------------------------------------------------------------------------------
-- the role (both sides at load: the radial and the Work tab read M.cpRoles)
----------------------------------------------------------------------------------------------------------------
ST.ROLE = { label = "Steward",
    bg = { officer_mil = 0.8, nco = 0.9, prepper = 1, granny = 0.8, homemaker = 0.8, pharmacist = 0.7, detective = 0.6, farmer = 0.6,
        trucker = 0.4, factory = 0.4, sergeant_law = 0.6, chaplain = 0.5, dad = 0.4, grandpa = 0.6 },
    lens = { disciplined = 0.6, calm = 0.4, curious = 0.2, greedy = 0.1, volatile = -0.5, unhinged = -0.5 },
    words = "you're our steward|you are our steward|be our steward|you keep the books|keep the books for us|you're in charge of supplies|you run the stores|you're the steward",
    lines = { good = "I'll keep the books. Nobody goes hungry on my watch.", ok = "Alright. I'll keep track of what we've got and what we need.",
        poor = "Counting cans and planning ahead? ...I'll give it a go.", refuse = "Keep track of everyone's stuff? No. Find someone else." } }
ST.NEEDS_WORDS = "what do we need|what are we short on|what are we low on|how are our supplies|how are we doing on supplies|what's the camp short of|how are the stores"
function ST.addRole()
    local M = K.M()
    if M == nil or type(M.cpRoles) ~= "table" then return false end
    local have = false
    for _, r in ipairs(M.cpRoles) do if r.id == "steward" then have = true end end
    if not have then table.insert(M.cpRoles, { id = "steward", label = ST.ROLE.label }) end
    if type(M.cpRoleLabel) == "table" then M.cpRoleLabel.steward = ST.ROLE.label end
    if type(M.cpRoleBg) == "table" then M.cpRoleBg.steward = ST.ROLE.bg end
    if type(M.cpRoleLens) == "table" then M.cpRoleLens.steward = ST.ROLE.lens end
    if type(M.cpIntents) == "table" and not ST._intents then
        ST._intents = true
        table.insert(M.cpIntents, { id = "CAMP_ROLE_STEWARD", kind = "role_steward", patterns = ST.ROLE.words })
        table.insert(M.cpIntents, { id = "CAMP_STEWARD_NEEDS", kind = "steward_needs", patterns = ST.NEEDS_WORDS })
    end
    return true
end
pcall(ST.addRole)

-- jobs the Steward handed out (uid -> { job, day }): the camp brain leaves these people on them for GIVEN_DAYS days.
-- Writes happen world side (the Steward's hand-outs run there). Pruned in the daily pass.
ST.GIVEN_DAYS = 2
function ST.gave(uid, job)
    if uid == nil or type(job) ~= "string" then return end
    ST.data().given[tostring(uid)] = { job = job, day = K.day() }
end
-- true while uid still does the job the Steward gave them, within GIVEN_DAYS (a table read per call)
function ST.keepsGiven(uid, cur)
    local row = ST.data().given[tostring(uid)]
    return type(row) == "table" and row.job == cur and (K.day() - (tonumber(row.day) or -99)) <= ST.GIVEN_DAYS
end

-- the Steward now (uid) or nil: whoever at camp holds the role
function ST.people(player)
    if fn(ALifeWork, "people") then local ok, l = pcall(ALifeWork.people, player); if ok and type(l) == "table" then return l end end
    return K.people(player)
end
function ST.who(player)
    for _, uid in ipairs(ST.people(player)) do if K.roleOf(uid) == "steward" then return tostring(uid) end end
    return nil
end
-- skill 0..10 (the role's fit: who they were and are, plus time in the role)
function ST.skill(uid)
    local M = K.M()
    local f = 1
    if M and fn(M, "cpFit") then local ok, v = pcall(M.cpFit, uid, "steward"); if ok and tonumber(v) then f = tonumber(v) end end
    return K.clamp(math.floor((f - 0.3) / 1.3 * 10 + 0.5), 0, 10)
end
-- nature: cautious / greedy / idle (from the persona lens)
function ST.nature(uid)
    local l = K.lens(uid)
    local function v(k) return tonumber(l[k]) or 0 end
    return { cautious = v("fearful") + v("paranoid") >= 0.4, greedy = v("greedy") >= 0.3,
        idle = v("disciplined") <= 0.05 and (v("gloomy") >= 0.3 or v("cheerful") >= 0.5) }
end
function ST.look(uid) return num("stewardLookBase") + math.floor(ST.skill(uid) / 2) end
function ST.missPct(uid) return K.clamp(num("stewardMissPct") * (1.5 - ST.skill(uid) / 10), 0, 90) end

----------------------------------------------------------------------------------------------------------------
-- the camp's base (Jeem) and its store tiles
----------------------------------------------------------------------------------------------------------------
function ST.base(player)
    if fn(ALifeCamp, "base") then local ok, b = pcall(ALifeCamp.base, player); if ok and type(b) == "table" then return b end end
    return nil
end
function ST.storesOf(base, kind)
    local B = JB()
    if base == nil or not fn(B, "storesOf") then return {} end
    local ok, l = pcall(B.storesOf, base, kind)
    return ok and type(l) == "table" and l or {}
end
function ST.areasOf(base)
    local B = JB()
    if base == nil or not fn(B, "areasOf") then return {} end
    local ok, l = pcall(B.areasOf, base.id)
    return ok and type(l) == "table" and l or {}
end
-- the base's outline (grounds, else every area): x1, y1, x2, y2
function ST.box(base)
    local x1, y1, x2, y2 = nil, nil, nil, nil
    for _, a in ipairs(ST.areasOf(base)) do
        if a.role == "grounds" then return { x1 = a.x1, y1 = a.y1, x2 = a.x2, y2 = a.y2 } end
        x1 = x1 and math.min(x1, a.x1) or a.x1; y1 = y1 and math.min(y1, a.y1) or a.y1
        x2 = x2 and math.max(x2, a.x2) or a.x2; y2 = y2 and math.max(y2, a.y2) or a.y2
    end
    if x1 == nil then return nil end
    return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end
function ST.sq(x, y, z) local s = nil; pcall(function() s = getCell():getGridSquare(math.floor(x), math.floor(y), math.floor(z or 0)) end); return s end
-- the containers on a tile, or nil when its square isn't loaded here (Jeem's S.tileContainers)
function ST.tileContainers(x, y, z)
    local S = JS()
    if fn(S, "tileContainers") then local ok, l = pcall(S.tileContainers, x, y, z); if ok then return l end; return nil end
    local sq = ST.sq(x, y, z)
    if sq == nil then return nil end
    local out = {}
    pcall(function()
        local objs = sq:getObjects()
        for i = 0, objs:size() - 1 do
            local o = objs:get(i)
            for c = 0, o:getContainerCount() - 1 do out[#out + 1] = o:getContainerByIndex(c) end
        end
    end)
    return out
end
-- a near-player check (Jeem's rule: nobody fiddles with a container a player stands at)
function ST.playerNear(x, y, tiles)
    tiles = tiles or 3
    for _, p in ipairs(ALifeSide.online()) do
        local px, py = K.pos(p)
        if px and math.abs(px - x) <= tiles and math.abs(py - y) <= tiles then return true end
    end
    return false
end

----------------------------------------------------------------------------------------------------------------
-- the ledger: a tile's count (what the Steward cares about), kept per tile; an unloaded tile keeps its last count
----------------------------------------------------------------------------------------------------------------
ST.TOOLS = { saw = "SAW", hammer = "HAMMER", shovel = "DIG_PLOW", axe = "CHOP_TREE" }
local seedMap = nil
-- seed item -> crop (vanilla farming_vegetableconf.props[crop].seedName; server / SP global)
function ST.seedMap()
    if seedMap ~= nil then return seedMap end
    local m = {}
    pcall(function()
        for crop, p in pairs(farming_vegetableconf.props) do if type(p) == "table" and type(p.seedName) == "string" then m[p.seedName] = crop end end
    end)
    local any = false
    for _ in pairs(m) do any = true; break end
    if any then seedMap = m end
    return m
end
-- tag names resolved once per session (first use): a name 42.21's ItemTag lacks is logged once and that check is skipped,
-- so hasTag never gets nil (Java would log a stack trace for every item in every container)
local tagCache = nil
local function resolveTags()
    local t = {}
    local names = { "IS_FIRE_FUEL" }
    for _, tag in pairs(ST.TOOLS) do names[#names + 1] = tag end
    for _, tag in ipairs(names) do
        local v = nil
        pcall(function() v = ItemTag[tag] end)
        if v ~= nil then t[tag] = v else log("item tag " .. tag .. " is missing in this game version: that check is skipped") end
    end
    return t
end
local function tagged(item, tag)
    if tagCache == nil then tagCache = resolveTags() end
    local v = tagCache[tag]
    if v == nil then return false end
    local ok, yes = pcall(function() return item:hasTag(v) end)
    return ok and yes == true
end
local function fluid(item)
    local fc = nil
    pcall(function() fc = item:getFluidContainer() end)
    if fc == nil then return nil end
    local water, petrol, amt = false, false, 0
    pcall(function() amt = tonumber(fc:getAmount()) or 0 end)
    pcall(function() water = fc:contains(Fluid.Water) end)
    pcall(function() petrol = fc:contains(Fluid.Petrol) end)
    return amt, water == true, petrol == true
end
-- item types other Steward files want counted by name (planks, nails, sheet metal ...): ST.watch({ fullType, ... })
ST.WATCH = ST.WATCH or {}
function ST.watch(types) for _, t in ipairs(type(types) == "table" and types or {}) do ST.WATCH[tostring(t)] = true end end
-- one item into a count
function ST.countItem(c, item)
    local full = ""
    pcall(function() full = tostring(item:getFullType() or "") end)
    if ST.WATCH[full] then c.items[full] = (c.items[full] or 0) + 1 end
    local amt, water, petrol = fluid(item)
    if amt and amt > 0 then
        if water then c.water = c.water + amt end
        if petrol then c.petrol = c.petrol + amt end
    end
    if string.find(full, "WateringCan", 1, true) then c.tools.wateringcan = true end
    local crop = ST.seedMap()[full]
    if crop then c.seeds[crop] = (c.seeds[crop] or 0) + 1
    elseif string.find(full, "BagSeed", 1, true) then
        local stem = string.match(full, "%.(.-)BagSeed")
        if stem then c.packets[stem] = (c.packets[stem] or 0) + 1 end
    end
    if tagged(item, "IS_FIRE_FUEL") then local w = 0; pcall(function() w = tonumber(item:getActualWeight()) or 0 end); c.wood = c.wood + w end
    for k, tag in pairs(ST.TOOLS) do if not c.tools[k] and tagged(item, tag) then c.tools[k] = true end end
    local isFood = false
    pcall(function() isFood = item:IsFood() == true end)
    if isFood then
        c.food = c.food + 1
        local rotten, fresh = false, true
        pcall(function() rotten = item:isRotten() == true end)
        pcall(function() fresh = item:isFresh() ~= false end)
        if rotten then c.rotten = (c.rotten or 0) + 1 elseif not fresh then c.stale = (c.stale or 0) + 1 end
    end
    local cat = ""
    pcall(function() cat = string.lower(tostring(item:getDisplayCategory() or "")) end)
    if cat == "firstaid" or cat == "medical" then c.meds = c.meds + 1 end
end
function ST.newCount() return { water = 0, petrol = 0, wood = 0, food = 0, meds = 0, seeds = {}, packets = {}, tools = {}, items = {}, fill = 0, cap = 0 } end
-- count one store tile now (nil when not loaded)
function ST.countTile(x, y, z)
    local list = ST.tileContainers(x, y, z)
    if list == nil then return nil end
    local c = ST.newCount()
    for _, inv in ipairs(list) do
        pcall(function()
            c.cap = c.cap + (tonumber(inv:getCapacity()) or 0)
            c.fill = c.fill + (tonumber(inv:getCapacityWeight()) or 0)
            local items = inv:getItems()
            for i = 0, items:size() - 1 do ST.countItem(c, items:get(i)) end
        end)
    end
    return c
end
local function tkey(x, y, z) return math.floor(x) .. "," .. math.floor(y) .. "," .. math.floor(z or 0) end
ST.tkey = tkey
-- read the camp: the plain ledger table (also the MP view)
function ST.read(player, base)
    local d = ST.data()
    base = base or ST.base(player)
    local L = { at = K.hours(), people = #ST.people(player), base = base and base.id or nil, stores = {}, seeds = {}, packets = {}, tools = {}, items = {},
        water = 0, petrol = 0, wood = 0, meds = 0, food = 0, counted = true }
    if base == nil then L.counted = false; d.ledger = L; return L end
    local seen = {}
    for _, st in ipairs(ST.storesOf(base)) do
        local key = tkey(st.x, st.y, st.z)
        seen[key] = true
        local c = ST.countTile(st.x, st.y, st.z)
        if c ~= nil then c.at = K.hours(); d.tiles[key] = c else c = d.tiles[key] end
        if type(c) ~= "table" then L.counted = false
        else
            L.water, L.petrol, L.wood, L.meds, L.food = L.water + c.water, L.petrol + c.petrol, L.wood + c.wood, L.meds + c.meds, L.food + c.food
            L.rotten, L.stale = (L.rotten or 0) + (tonumber(c.rotten) or 0), (L.stale or 0) + (tonumber(c.stale) or 0)
            for k, n in pairs(c.seeds or {}) do L.seeds[k] = (L.seeds[k] or 0) + n end
            for k, n in pairs(c.packets or {}) do L.packets[k] = (L.packets[k] or 0) + n end
            for k in pairs(c.tools or {}) do L.tools[k] = true end
            for k, n in pairs(c.items or {}) do L.items[k] = (L.items[k] or 0) + n end
            for kind, on in pairs(type(st.kinds) == "table" and st.kinds or {}) do
                if on then
                    local s = L.stores[kind] or { tiles = 0, fill = 0, cap = 0 }
                    s.tiles, s.fill, s.cap = s.tiles + 1, s.fill + (tonumber(c.fill) or 0), s.cap + (tonumber(c.cap) or 0)
                    L.stores[kind] = s
                end
            end
        end
    end
    for key in pairs(d.tiles) do if not seen[key] then d.tiles[key] = nil end end
    for _, s in pairs(L.stores) do s.pct = s.cap > 0 and math.floor(s.fill / s.cap * 100) or 0 end
    local n = math.max(1, L.people)
    -- food days: Jeem's own count and eating rate when it has one (ALifeCampVote.foodDays), else ours
    local fd = nil
    if fn(ALifeCampVote, "foodDays") then local ok, v = pcall(ALifeCampVote.foodDays, base, n); if ok and tonumber(v) then fd = tonumber(v) end end
    L.foodDays = fd or (L.food / math.max(0.1, num("stewardFoodPerDay") * n))
    L.waterDays = L.water / math.max(0.1, num("stewardWaterPerDay") * n)
    L.woodDays = L.wood / math.max(0.1, num("stewardWoodPerDay"))
    if fn(ALifeCampVote, "bedsLeft") then local ok, v = pcall(ALifeCampVote.bedsLeft, base); if ok then L.bedsLeft = tonumber(v) end end
    for _, f in ipairs(ST.readers) do pcall(f, L, base, player) end -- other Steward files add what they count (wall gaps ...)
    d.ledger = L
    return L
end
ST.readers = ST.readers or {}
function ST.addReader(f) for _, g in ipairs(ST.readers) do if g == f then return end end; ST.readers[#ST.readers + 1] = f end

-- the ledger as cues (never numbers). Returns { { k, sev 0..3, word } } worst first.
function ST.cues(L, look)
    local out = {}
    if type(L) ~= "table" then return out end
    look = look or num("stewardLookBase")
    local function add(k, sev, word) if sev > 0 then out[#out + 1] = { k = k, sev = sev, word = word } end end
    local function days(v, what)
        if v == nil then return 0, nil end
        if v <= 0 then return 3, "we're out of " .. what
        elseif v < 1 then return 3, "we've only a day of " .. what .. " left"
        elseif v < look / 3 then return 2, "we're nearly out of " .. what
        elseif v < look then return 1, "we're getting low on " .. what end
        return 0, nil
    end
    local s, w = days(L.foodDays, "food"); add("food", s, w)
    s, w = days(L.waterDays, "water"); add("water", s, w)
    if L.cold then s, w = days(L.woodDays, "firewood"); add("wood", s, w) end
    local anySeed = false
    for _, n in pairs(L.seeds or {}) do if n > 0 then anySeed = true end end
    for _, n in pairs(L.packets or {}) do if n > 0 then anySeed = true end end
    if not anySeed then add("seeds", 1, "we've got no seed to plant") end
    if (L.meds or 0) == 0 then add("meds", 2, "there's nothing in the medicine cabinet") end
    for k, word in pairs({ saw = "a saw", hammer = "a hammer", shovel = "a shovel", axe = "an axe" }) do
        if not (L.tools or {})[k] then add("tool_" .. k, 1, "nobody can find " .. word) end
    end
    if L.bedsLeft ~= nil and L.bedsLeft < 0 then add("beds", 2, "not everyone has a bed") end
    for kind, st in pairs(L.stores or {}) do if (st.pct or 0) >= 90 then add("full_" .. kind, 1, "the " .. kind .. " store is packed full") end end
    if (L.gaps or 0) > 0 then add("walls", 1, "there are holes in the fence") end
    table.sort(out, function(a, b) if a.sev ~= b.sev then return a.sev > b.sev end return a.k < b.k end)
    return out
end
-- food days as words ("two weeks of food, maybe")
function ST.foodWord(days, items)
    days = tonumber(days)
    if days == nil then return "no idea how much food we've got" end
    if days <= 0 or items == 0 then return "no food left" elseif days < 1 then return "barely a day of food" elseif days < 3 then return "a couple of days of food" elseif days < 6 then return "food for the week, just"
    elseif days < 12 then return "a week or so of food" elseif days < 25 then return "two weeks of food, maybe" end
    return "plenty of food put by"
end
-- the Steward's spoken summary
function ST.speak(L, look)
    local c = ST.cues(L, look)
    local parts = { ST.foodWord(L and L.foodDays, L and L.food) }
    for i = 1, math.min(3, #c) do if c[i].k ~= "food" then parts[#parts + 1] = c[i].word end end
    if #parts == 1 and #c == 0 then parts[#parts + 1] = "nothing we can't handle" end
    local s = table.concat(parts, ", ")
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2) .. "."
end

----------------------------------------------------------------------------------------------------------------
-- projects: the other Steward files register here
-- def = { id, label, cue (the ledger cue it answers: food, water, wood, seeds ...), setting (key, on unless false),
--         out (sends people out: dial rule), need(ctx) -> score 0 none .. 3 dire,
--         run(ctx) -> report line | nil (nothing done), ask(ctx) -> card text (out projects on Advisor) }
----------------------------------------------------------------------------------------------------------------
ST.projects = ST.projects or {}
function ST.addProject(def)
    if type(def) ~= "table" or type(def.id) ~= "string" then return false end
    for i, p in ipairs(ST.projects) do if p.id == def.id then ST.projects[i] = def; return true end end
    ST.projects[#ST.projects + 1] = def
    return true
end
-- One Brain's dial: 0 Off, 1 Advisor, 2 Run it
function ST.dial()
    local BR = ALifeBrain
    if type(BR) == "table" and fn(BR, "youDial") then local ok, v = pcall(BR.youDial); if ok and tonumber(v) then return tonumber(v) end end
    return 1
end
-- may this project send people out now? "go" | "ask" | "no"
function ST.mayGo()
    local dial = ST.dial()
    if dial >= 2 then return "go" elseif dial == 1 then return "ask" end
    return "no"
end
function ST.report(line)
    if line == nil or line == "" then return end
    local d = ST.data()
    d.report[#d.report + 1] = tostring(line) -- (kept until the next daily letter)
    while #d.report > 12 do table.remove(d.report, 1) end
end
-- an Advisor card for an out project: yes runs it (once), no / later remembered for the day
function ST.ask(ctx, p)
    local d = ST.data()
    local key = p.id .. ":" .. K.day()
    if d.asked[key] then return false end
    d.asked[key] = true
    local text = fn(p, "ask") and p.ask(ctx) or nil
    if text == nil then return false end
    ST.stats.asked = ST.stats.asked + 1
    local name = K.first(ctx.uid)
    local function yes()
        local c = ST.context(K.player())
        if c == nil then return end
        local ok, line = pcall(p.run, c, true)
        if ok and line then ST.stats.sent = ST.stats.sent + 1; K.letter(line, 200, 200, 150) end
    end
    K.card({ id = "steward:" .. key, title = name .. " has an idea", default = 2, text = text,
        choices = { { label = "Do it", fn = yes }, { label = "Not now", fn = function() end } } }, ctx.player)
    return true
end

-- what a pass knows (nil: no camp, no Steward)
function ST.context(player)
    local base = ST.base(player)
    if base == nil then return nil end
    local uid = ST.who(player)
    if uid == nil then return nil end
    local L = ST.read(player, base)
    local d = ST.data()
    return { player = player, base = base, uid = uid, L = L, look = ST.look(uid), skill = ST.skill(uid), nature = ST.nature(uid),
        dial = ST.dial(), data = d, day = K.day(), hours = K.hours() }
end
-- one pass. why: "daily" | an event. Returns projects started.
function ST.pass(player, why)
    if not ST.on() then return 0 end
    local ctx = ST.context(player)
    if ctx == nil then return 0 end
    ST.stats.passes = ST.stats.passes + 1
    local d = ctx.data
    -- what they need, minus what they miss (spoken when it bites later)
    local cands = {}
    for _, p in ipairs(ST.projects) do
        if p.setting == nil or set(p.setting) ~= false then
            local ok, score = pcall(p.need, ctx)
            score = ok and tonumber(score) or 0
            if score > 0 then
                if why == "daily" and K.chance(ST.missPct(ctx.uid)) and score < 3 then
                    ST.stats.missed = ST.stats.missed + 1
                    d.missed[p.cue or p.id] = d.missed[p.cue or p.id] or ctx.day -- (the first day it was missed)
                else
                    cands[#cands + 1] = { p = p, s = score }
                end
            end
        end
    end
    table.sort(cands, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.p.id < b.p.id end)
    local cap = math.max(1, num("stewardProjects") - (ctx.nature.idle and 1 or 0))
    if why ~= "daily" then cap = 1 end
    local started = 0
    for _, c in ipairs(cands) do
        if started >= cap then break end
        local p = c.p
        local line = nil
        if ctx.dial <= 0 then
            -- Off: only talks
        elseif p.out then
            local may = ST.mayGo()
            if may == "go" then
                local ok, l = pcall(p.run, ctx, true); line = ok and l or nil
                if line then ST.stats.sent = ST.stats.sent + 1 end
            elseif may == "ask" then
                if ST.ask(ctx, p) then started = started + 1 end
            end
        else
            local ok, l = pcall(p.run, ctx, false)
            if not ok then log(p.id .. " failed: " .. tostring(l)) end
            line = ok and l or nil
        end
        if line then
            started = started + 1
            ST.stats.projects = ST.stats.projects + 1
            ST.report(line)
            -- a need they missed before and only now got to: said out loud
            local mk = p.cue or p.id
            if d.missed[mk] and d.missed[mk] < ctx.day then
                ST.report(K.first(ctx.uid) .. ": \"We should have seen to that sooner.\"")
                d.missed[mk] = nil
            end
        end
    end
    -- a missed need that turned dire: spoken ("we forgot the water")
    for _, c in ipairs(ST.cues(ctx.L, ctx.look)) do
        if c.sev >= 3 and d.missed[c.k] and d.missed[c.k] < ctx.day then
            K.say(ctx.uid, "We forgot the " .. c.k .. ". That's on me.")
            ST.report(K.first(ctx.uid) .. " forgot about the " .. c.k .. " and it caught up with us.")
            d.missed[c.k] = nil
        end
    end
    return started
end

-- the daily letter: the Steward's summary + what was started today
function ST.sendReport(player)
    if set("stewardReport") == false then return false end
    local d = ST.data()
    local uid = ST.who(player)
    if uid == nil then return false end
    local L = d.ledger
    local text = K.first(uid) .. " went over the books. " .. ST.speak(L, ST.look(uid))
    if #d.report > 0 then text = text .. " " .. table.concat(d.report, " ") end
    d.lastReport, d.report = d.report, {}
    return K.letter(text, 210, 200, 150)
end

----------------------------------------------------------------------------------------------------------------
-- picking a Steward
----------------------------------------------------------------------------------------------------------------
function ST.score(uid, player)
    local M = K.M()
    local s = 0
    if M and fn(M, "cpFit") then
        local ok, f = pcall(M.cpFit, uid, "steward"); s = s + (ok and tonumber(f) or 1)
        local ok2, g = pcall(M.cpFit, uid, "farmer"); s = s + 0.15 * (ok2 and tonumber(g) or 1)
        local ok3, h = pcall(M.cpFit, uid, "builder"); s = s + 0.15 * (ok3 and tonumber(h) or 1)
    end
    local v = nil -- the bond with you (-100..100) tips a close call
    pcall(function() v = tonumber((K.PA().NpcOpinion.valueOf(K.rec(uid), player))) end)
    s = s + 0.002 * (v or 0)
    return s
end
-- nobody keeps the books: pick one. Returns uid or nil, why
function ST.autoPick(player)
    if set("stewardAutoPick") == false then return nil, "off" end
    local d = ST.data()
    if d.vacated then return nil, "vacated" end
    local people = ST.people(player)
    if #people < 2 then
        if not d.saidSmall then d.saidSmall = true; K.letter("With so few of you, nobody keeps the camp's books. You do it all yourself for now.", 200, 200, 150) end
        return nil, "small"
    end
    local locks = fn(ALifeWork, "data") and ALifeWork.data().lock or {}
    local list = {}
    for _, uid in ipairs(people) do
        local cur = K.roleOf(uid)
        if locks[uid] == nil and cur ~= "guard" and cur ~= "medic" then list[#list + 1] = { uid = uid, s = ST.score(uid, player) } end
    end
    table.sort(list, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.uid < b.uid end)
    for i = 1, math.min(3, #list) do
        local uid = list[i].uid
        local ok, took = false, false
        if fn(ALifeWork, "give") then
            local okc, r1, r2 = pcall(ALifeWork.give, uid, "steward", player); ok, took = okc, okc and r1 == true
        else
            local M = K.M()
            if M and fn(M, "cpSetRole") then local okc, _, t = pcall(M.cpSetRole, uid, "steward", player); ok, took = okc, okc and t ~= false end
        end
        if ok and took then
            ST.stats.picked = ST.stats.picked + 1
            d.uid, d.saidNone = uid, nil
            K.letter(K.first(uid) .. " keeps the camp's books now. Swap them in the Work tab if you'd rather someone else did.", 210, 200, 150)
            K.chron(K.first(uid) .. " became the camp's steward", uid)
            return uid
        end
    end
    if not d.saidNone then d.saidNone = true; K.letter("Nobody wants to keep the camp's books. Nothing gets planned unless you do it, or name a Steward in the Work tab.", 200, 180, 140) end
    return nil, "refused"
end

----------------------------------------------------------------------------------------------------------------
-- wiring: one Steward, lines, the Work tab, talk
----------------------------------------------------------------------------------------------------------------
function ST.install()
    pcall(ST.addRole)
    local M = K.M()
    if M == nil then return false end
    K.wrap(M, "cpSetRole", "steward:role", function(orig)
        return function(uid, role, player, ...)
            uid = tostring(uid)
            local wasSteward = K.roleOf(uid) == "steward"
            local line, took = orig(uid, role, player, ...)
            if role == "steward" then
                if took == false then return ST.ROLE.lines.refuse, false end
                local d = ST.data()
                -- one Steward: whoever held it goes back to general
                for _, other in ipairs(ST.people(player)) do
                    if other ~= uid and K.roleOf(other) == "steward" then pcall(orig, other, "general", player) end
                end
                d.uid, d.vacated, d.saidNone = uid, nil, nil
                local f = 1
                if fn(M, "cpFit") then local ok, v = pcall(M.cpFit, uid, "steward"); if ok and tonumber(v) then f = tonumber(v) end end
                return (f >= 1.2 and ST.ROLE.lines.good) or (f >= 0.8 and ST.ROLE.lines.ok) or ST.ROLE.lines.poor, took
            end
            if wasSteward and took ~= false then
                local d = ST.data()
                if d.uid == uid then d.uid, d.vacated = nil, true end -- you took the books off them: no auto pick until you name one
            end
            return line, took
        end
    end)
    -- talk: "what do we need?"
    K.wrap(M, "cpOrder", "steward:talk", function(orig)
        return function(kind, record, player, ...)
            if kind ~= "steward_needs" then return orig(kind, record, player, ...) end
            local uid = type(record) == "table" and tostring(record.uid) or nil
            local s = ST.who(player)
            if s == nil then return "Nobody's keeping track. Somebody should." end
            if uid ~= s then return "Ask " .. K.first(s) .. ", they keep the books." end
            local L = ST.data().ledger
            if type(L) ~= "table" or L.at == nil then L = ST.read(player) end
            return ST.speak(L, ST.look(s))
        end
    end)
    -- the Work tab: one Steward. The auto pass never hands out the books on its own (the camp picks, below);
    -- the tab's order or a priority you set for it still works.
    if type(ALifeWork) == "table" then
        K.wrap(ALifeWork, "can", "steward:can", function(orig)
            return function(uid, w, ...)
                if type(w) == "table" and w.id == "steward" then
                    local s = ST.who(K.player())
                    if s ~= nil and s ~= tostring(uid) then return false, "taken" end
                end
                return orig(uid, w, ...)
            end
        end)
        K.wrap(ALifeWork, "choices", "steward:choices", function(orig)
            return function(uid, brain, ...)
                local list = orig(uid, brain, ...)
                if ALifeWork.prio(uid, "steward") ~= nil then return list end
                local out = {}
                for _, c in ipairs(list) do if c.id ~= "steward" then out[#out + 1] = c end end
                return out
            end
        end)
        if type(ALifeWork.WHY) == "table" then ALifeWork.WHY.taken = ALifeWork.WHY.taken or "Someone else already keeps the books." end
    end
    -- AI talk: the Steward knows the books
    if not ST._extra then
        ST._extra = true
        K.addExtra(function(req, player, listener)
            if not ST.on() then return nil end
            local uid = listener and listener.record and tostring(listener.record.uid) or nil
            if uid == nil or uid ~= ST.who(player) then return nil end
            local L = ST.data().ledger
            return "You keep the camp's books. As you see it: " .. ST.speak(L, ST.look(uid))
        end)
    end
    return true
end

-- events: a big change asks for a short pass on the next beat (one an hour at most)
function ST.poke(why)
    local d = ST.data()
    d.poke = tostring(why or "event")
end
-- Journal 2: you said "see to it" on the Camp tab's ask: a short pass on the next beat (MP: runs on the server)
K.act("stewardPoke", function(player, why) ST.poke(type(why) == "string" and string.sub(why, 1, 40) or "asked"); return true end)
function ST.hourly(player, h)
    if not ST.on() then return end
    local d = ST.data()
    if ST.base(player) == nil then return end
    local uid = ST.who(player)
    if uid == nil then
        if d.uid ~= nil then d.uid = nil end -- the Steward left or died: pick again
        uid = ST.autoPick(player)
        if uid == nil then return end
    end
    local hod = K.hourOfDay()
    local day = K.day()
    if d.day ~= day and hod >= num("stewardHour") then
        d.day = day
        local ok, err = pcall(ST.pass, player, "daily")
        if not ok then log("pass failed: " .. tostring(err)) end
        pcall(ST.sendReport, player)
        d.poke = nil
        -- old asks
        for k, row in pairs(d.given) do if type(row) ~= "table" or (day - (tonumber(row.day) or -99)) > ST.GIVEN_DAYS then d.given[k] = nil end end
        for k in pairs(d.asked) do local dd = tonumber(string.match(k, ":(%d+)$")); if dd and dd < day - 1 then d.asked[k] = nil end end
    elseif d.poke ~= nil then
        local why = d.poke
        d.poke = nil
        ST.stats.events = ST.stats.events + 1
        pcall(ST.pass, player, why)
    end
end
K.hourly(TAG, function(p, h) ST.hourly(p, h) end)

-- the MP view (plain table): who, their words, today's report
function ST.view(player)
    local d = ST.data()
    local uid = ST.who(player)
    return { uid = uid, name = uid and K.first(uid) or nil, words = uid and ST.speak(d.ledger, ST.look(uid)) or nil,
        report = d.lastReport or {} }
end

pcall(ST.install)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        pcall(ST.install)
        log("ready v" .. ST.VERSION .. ": the camp keeps its own books (" .. (ST.on() and "on" or "off") .. ", " .. #ST.projects
            .. " kinds of work, pass at " .. num("stewardHour") .. ":00)")
    end)
end
return ST
