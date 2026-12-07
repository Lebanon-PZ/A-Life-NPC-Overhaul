-- A-Life NPC Overhaul pre-1.0: SCAVENGE BY NEED (docs/PLAN-STEWARD.md H6). World side.
-- What the camp is short of sends people out, on Jeem's own scavenging trip (Missions.startAs as the camp: they walk
-- out, become an off-screen A-Life squad, can be hurt or killed, come back as the same people; ALifeExpeditions makes
-- the haul honest).
--   * WHAT: the worst shortage the ledger cues: food, medicine, tools (no saw / hammer / axe / shovel).
--   * WHERE: the unlooted building near the base whose rooms fit the need best (ALifeDerelict.expected: a kitchen for
--     food, a bathroom for medicine, a garage or shed for tools), nearest first; buildings already picked over or
--     visited by a player never count, so as the near ones run dry the trips go farther (out to stewardRunTiles).
--     A trip off the map (A-Life's squad list full) loots exactly that building and its neighbours; a squad trip brings
--     what the squad really carried (A-Life decides where a squad walks: Jeem's scavenge takes no destination).
--   * WHO: people who'd go (the caravan rule: not hurt, not scared, willing: One Brain's youCrew), never the last guard,
--     never the Steward. Party size by the trip's cost against the dead (Brain 5 tripCost): no-go when the chance of
--     losing someone is past stewardRunRisk. A cautious Steward sends fewer and turns back sooner.
--   * THE DIAL: Run it = they go, told after. Advisor = a card first. Off = nobody goes.
-- Seeds and petrol are said, not fetched: A-Life's loot list has no seed, and petrol comes from cars (your siphon order).
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardRuns")
require "ALifeNPCOverhaul/ALifeSteward"
local ST = ALifeSteward
local K = ALifeCampKit
if type(ST) ~= "table" then return end
ALifeStewardRuns = ALifeStewardRuns or {}
local SR = ALifeStewardRuns
local TAG = "[ALifeStewardRuns]"
SR.VERSION = ALifeSide.MOD_VERSION
SR.DEFAULTS = {
    stewardScavenge = true,  -- the Steward sends people out for what the camp is short of
    stewardRunMax = 3,       -- most people on one run
    stewardRunRisk = 15,     -- percent chance of losing someone past which nobody goes
    stewardRunTiles = 400,   -- how far out they look for a building
    stewardRunGapH = 24,     -- game hours between runs
}
K.reg(SR.DEFAULTS, {
    { "stewardScavenge", "Steward: sends people out for what the camp is short of" },
    { "stewardRunMax", "Steward: most people on one run", { 1, 2, 3, 4 } },
    { "stewardRunRisk", "Steward: chance of losing someone past which nobody goes (percent)", { 5, 15, 30, 50 } },
    { "stewardRunTiles", "Steward: how far out they look for a building (tiles)", { 150, 400, 800 } },
    { "stewardRunGapH", "Steward: game hours between runs", { 12, 24, 48 } },
}, "Your camp and base")
local function set(k) return K.set(SR.DEFAULTS, k) end
local function num(k) return K.num(SR.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
SR.stats = SR.stats or { sent = 0, asked = 0, nogo = 0, nobody = 0, dry = 0, looted = 0, back = 0 }
local function Ms() local J = ProjectALifeJimmy; return type(J) == "table" and type(J.Residents) == "table" and type(J.Residents.missions) == "table" and J.Residents.missions or nil end
local function D() return type(ALifeDerelict) == "table" and ALifeDerelict or nil end

-- the cue -> what to look for (ALifeDerelict's loot kinds) and how they say it
SR.AIMS = { food = { kind = "food", word = "food" }, meds = { kind = "med", word = "medicine" },
    tool_saw = { kind = "tools", word = "tools" }, tool_hammer = { kind = "tools", word = "tools" },
    tool_axe = { kind = "tools", word = "tools" }, tool_shovel = { kind = "tools", word = "tools" } }
function SR.data()
    local d = ST.data()
    d.runs = type(d.runs) == "table" and d.runs or {}
    return d
end
-- the shortage worth a run: aim, severity
function SR.aim(ctx)
    for _, c in ipairs(ST.cues(ctx.L, ctx.look)) do
        local a = SR.AIMS[c.k]
        if a then return a, c.sev, c.k end
    end
    return nil, 0
end
-- a run of ours still out?
function SR.out()
    local ms = Ms()
    local list = nil
    pcall(function() list = ms.data().list end)
    for id in pairs(SR.data().runs) do
        if type(list) == "table" and list[id] ~= nil then return id end
        SR.data().runs[id] = nil
    end
    return nil
end

-- the building that fits best: { x, y, def, dir } or nil (the area is dry)
function SR.dirWord(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    local ew = dx >= 0 and "east" or "west"
    local ns = dy >= 0 and "south" or "north" -- (y grows to the south on the map)
    if ax > 2 * ay then return ew elseif ay > 2 * ax then return ns end
    return ns .. "-" .. ew
end
function SR.target(base, kind)
    local d = D()
    local box = ST.box(base)
    if d == nil or box == nil or not fn(d, "findNear") then return nil end
    local cx, cy = math.floor((box.x1 + box.x2) / 2), math.floor((box.y1 + box.y2) / 2)
    local far = math.max(60, num("stewardRunTiles"))
    local radii = {}
    for r = 40, far, 40 do radii[#radii + 1] = r end
    local defs = d.findNear(cx, cy, 12, radii, 12)
    local best, bs = nil, nil
    for _, def in ipairs(defs) do
        local x, y = nil, nil
        pcall(function() x, y = def:getX(), def:getY() end)
        -- (not our own base)
        if x and not (x >= box.x1 and x <= box.x2 and y >= box.y1 and y <= box.y2) then
            local want = 0
            pcall(function() want = tonumber(d.expected(def)[kind]) or 0 end)
            if want > 0 then
                local dist = math.sqrt(K.d2(x, y, cx, cy))
                local s = want / (1 + dist / 100)
                if bs == nil or s > bs then best, bs = { x = x, y = y, def = def, dist = dist, dir = SR.dirWord(x - cx, y - cy) }, s end
            end
        end
    end
    return best
end
-- how many go and the chance per person of not coming back (Brain 5's trip cost), or nil when no number fits
function SR.party(ctx, dist)
    local BR = ALifeBrain
    local maxN = math.max(1, num("stewardRunMax"))
    if ctx.nature and ctx.nature.cautious then maxN = math.max(1, maxN - 1) end
    local limit = num("stewardRunRisk") / 100
    for n = math.min(2, maxN), maxN do
        local per = 0
        if type(BR) == "table" and fn(BR, "tripCost") and fn(BR, "youRec") then
            local ok, _, p = pcall(BR.tripCost, BR.youRec(), dist * 2, n, "scout")
            if ok and tonumber(p) then per = tonumber(p) end
        end
        if per <= limit then return n, per end
    end
    return nil
end
-- who goes: willing (youCrew), never the Steward, never the last guard
function SR.crew(ctx, n)
    local BR = ALifeBrain
    local cands, said = {}, {}
    if type(BR) == "table" and fn(BR, "youCrew") then
        local ok, c, s = pcall(BR.youCrew, n + 3, nil, ctx.player)
        if ok then cands, said = c or {}, s or {} end
    end
    local guards = 0
    for _, uid in ipairs(ST.people(ctx.player)) do if K.roleOf(uid) == "guard" then guards = guards + 1 end end
    local out = {}
    for _, uid in ipairs(cands) do
        if #out >= n then break end
        local isGuard = K.roleOf(uid) == "guard"
        if uid ~= ctx.uid and not (isGuard and guards <= 1) then
            out[#out + 1] = uid
            if isGuard then guards = guards - 1 end
        end
    end
    return out, said
end
local function names(list)
    local n = {}
    for _, uid in ipairs(list) do n[#n + 1] = K.first(uid) end
    if #n <= 1 then return n[1] or "nobody" end
    return table.concat(n, ", ", 1, #n - 1) .. " and " .. n[#n]
end
-- the plan for a run now: { aim, t, n, per, crew } or nil, why-line
function SR.plan(ctx)
    local aim = SR.aim(ctx)
    if aim == nil then return nil end
    local t = SR.target(ctx.base, aim.kind)
    if t == nil then SR.stats.dry = SR.stats.dry + 1; return nil, "Nothing left near here worth a run for " .. aim.word .. "." end
    local n, per = SR.party(ctx, t.dist)
    if n == nil then SR.stats.nogo = SR.stats.nogo + 1; return nil, "We need " .. aim.word .. ", but it's too dangerous out there to send anyone." end
    local crew, said = SR.crew(ctx, n)
    if #crew == 0 then SR.stats.nobody = SR.stats.nobody + 1; return nil, "We need " .. aim.word .. ", but nobody's fit to go." .. (#said > 0 and (" " .. said[1]) or "") end
    return { aim = aim, t = t, n = #crew, per = per, crew = crew }
end
local function riskWord(per) if per >= 0.1 then return "Risky." elseif per >= 0.03 then return "Some risk." end return "Shouldn't be too bad." end
function SR.run(ctx)
    local p, why = SR.plan(ctx)
    if p == nil then return why end
    local ms = Ms()
    if not fn(ms, "startAs") then return nil end
    local who = fn(ALifeCamp, "who") and ALifeCamp.who(ctx.player) or nil
    if who == nil then return nil end
    local ok, id, err = pcall(ms.startAs, who, "scavenge", p.crew, { baseId = ctx.base.id })
    if not ok or id == nil then log("Jeem refused the run: " .. tostring(ok and err or id)); return nil end
    pcall(function()
        local m = ms.data().list[id]
        m.stewardAim = { x = p.t.x, y = p.t.y, kind = p.aim.kind, word = p.aim.word }
    end)
    SR.data().runs[id] = { kind = p.aim.kind, h = K.hours() }
    SR.data().lastRun = K.hours()
    SR.stats.sent = SR.stats.sent + 1
    K.chron("The camp sent " .. names(p.crew) .. " out for " .. p.aim.word, p.crew[1])
    return "Sent " .. names(p.crew) .. " out " .. p.t.dir .. " for " .. p.aim.word .. "."
end
function SR.ask(ctx)
    local p, why = SR.plan(ctx)
    if p == nil then if why then ST.report(why) end; return nil end
    SR.stats.asked = SR.stats.asked + 1
    return K.first(ctx.uid) .. " wants " .. names(p.crew) .. " to go " .. p.t.dir .. " for " .. p.aim.word .. ". " .. riskWord(p.per or 0)
end
ST.addProject({ id = "scavenge", label = "Send people out for what we're short of", setting = "stewardScavenge", out = true, cue = "food",
    need = function(ctx)
        if SR.out() ~= nil then return 0 end
        if K.hours() - (tonumber(SR.data().lastRun) or -1e9) < num("stewardRunGapH") then return 0 end
        local aim, sev = SR.aim(ctx)
        if aim == nil then return 0 end
        return sev
    end,
    run = function(ctx) return SR.run(ctx) end,
    ask = function(ctx) return SR.ask(ctx) end })

-- an off-map trip loots the Steward's pick (ALifeExpeditions.abstractHaul calls this): that building and the next
-- fitting ones near it, one per person back, nearest first; they become derelict as any looted building does
function SR.lootAim(m, back)
    local d = D()
    local aim = m.stewardAim
    if d == nil or type(aim) ~= "table" or not fn(d, "findNear") then return nil end
    local defs = d.findNear(aim.x, aim.y, back * 3, { 0, 20, 40, 60 }, 8)
    table.sort(defs, function(a, b)
        local wa, wb = 0, 0
        pcall(function() wa = tonumber(d.expected(a)[aim.kind]) or 0 end)
        pcall(function() wb = tonumber(d.expected(b)[aim.kind]) or 0 end)
        return wa > wb
    end)
    local types, n = {}, 0
    for i = 1, math.min(back, #defs) do
        for _, t in ipairs(d.haul(defs[i])) do types[#types + 1] = t end
        d.mark(defs[i], "player")
        n = n + 1
    end
    SR.stats.looted = SR.stats.looted + n
    return types, n
end
-- home again: a short pass (the ledger changed)
function SR.onHaul(m, haul)
    if type(m) ~= "table" or SR.data().runs[m.id] == nil then return end
    SR.data().runs[m.id] = nil
    SR.stats.back = SR.stats.back + 1
    local word = (type(m.stewardAim) == "table" and m.stewardAim.word) or "supplies"
    local n = type(haul) == "table" and #haul or 0
    ST.report(n == 0 and ("The run for " .. word .. " came back empty-handed.") or (n < 6 and ("The run for " .. word .. " brought back a little.") or ("The run for " .. word .. " came back loaded.")))
    ST.poke("trip")
end
function SR.install()
    if type(ALifeExpeditions) ~= "table" then return false end
    ALifeExpeditions.hauls = ALifeExpeditions.hauls or {}
    for _, f in ipairs(ALifeExpeditions.hauls) do if f == SR.onHaul then return true end end
    table.insert(ALifeExpeditions.hauls, SR.onHaul)
    return true
end
pcall(SR.install)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        pcall(SR.install)
        log("ready v" .. SR.VERSION .. ": scavenge by need (" .. (set("stewardScavenge") ~= false and "on" or "off") .. ", Jeem missions " .. (Ms() and "found" or "not here") .. ")")
    end)
end
return SR
