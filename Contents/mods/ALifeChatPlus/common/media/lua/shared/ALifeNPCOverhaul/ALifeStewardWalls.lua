-- A-Life NPC Overhaul pre-1.0: FORTIFY OUR OWN CAMP (docs/PLAN-STEWARD.md H8). World side.
-- The same look NPC groups take at their ground (ALifeWalls: a flood-fill from the yard by the house; walls, fences,
-- gates and windows are barriers, rooms and water are solid) now runs for your camp. A yard closed in but for a few
-- openings: the Steward plans a wooden fence across each opening (ghost plans: you see each one and can cancel it),
-- and a fence gate in one of them when the yard has no way out. Already closed in: nothing. Wide open ground (a wall
-- all round): said, not planned (a whole palisade is your call, the Build tab).
--   * Never on an edge you already planned or built on (a plan on that tile = left alone).
--   * Fence when there are planks, log wall when there are logs and no planks; plans wait for materials like yours.
--   * Unverified: the facing a fence plan gets from the opening (north edge = N, west edge = W, as the build cursor's
--     WNES order). A plan that can't stand there shows stuck in the Build tab.
--   * BOARDING: the main house's ground-floor windows (A-Life's building probe) get boarded the way NPC groups board
--     theirs (A-Life's OutpostBuilder.barricadeWindow, no player needed), as a camp job: a Builder (else anyone without
--     a role) takes stewardBoardPlanks planks and two nails a plank out of the stores for real (vanilla ISBarricadeAction:
--     1 plank + 2 nails a go, a hammer), walks to the window, hammers for stewardBoardSec with vanilla's noise (radius
--     20), then the planks go up. Never the windows of the room you sleep in (your bedroom stays yours).
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardWalls")
require "ALifeNPCOverhaul/ALifeSteward"
require "ALifeNPCOverhaul/ALifeStewardLayout"
require "ALifeNPCOverhaul/ALifeGhostBuild"
local ST, LA, G = ALifeSteward, ALifeStewardLayout, ALifeGhostBuild
local K = ALifeCampKit
if type(ST) ~= "table" or type(LA) ~= "table" then return end
ALifeStewardWalls = ALifeStewardWalls or {}
local SW_ = ALifeStewardWalls
local TAG = "[ALifeStewardWalls]"
SW_.VERSION = ALifeSide.MOD_VERSION
SW_.DEFAULTS = {
    stewardFortify = true,    -- the Steward closes the gaps round the yard (fence plans) and adds a gate
    stewardFortifyDays = 7,   -- days between looks at the fence line
    stewardFortifyMax = 24,   -- most fence plans in one go
    stewardBoard = true,      -- the camp boards up the ground-floor windows
    stewardBoardPlanks = 2,   -- planks on each window (two nails each)
    stewardBoardSec = 8,      -- real seconds of hammering a plank
}
K.reg(SW_.DEFAULTS, {
    { "stewardFortify", "Steward: closes the gaps round the yard with fence plans, and adds a gate" },
    { "stewardFortifyDays", "Steward: days between looks at the fence line", { 3, 7, 14 } },
    { "stewardFortifyMax", "Steward: most fence plans in one go", { 8, 24, 48 } },
    { "stewardBoard", "Steward: the camp boards up the ground-floor windows (planks and nails from the stores)" },
    { "stewardBoardPlanks", "Steward: planks on each window", { 1, 2, 3, 4 } },
    { "stewardBoardSec", "Steward: seconds of hammering a plank", { 4, 8, 15 } },
}, "Your camp and base")
local function set(k) return K.set(SW_.DEFAULTS, k) end
local function num(k) return K.num(SW_.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
SW_.stats = SW_.stats or { looks = 0, closed = 0, open = 0, gaps = 0, plans = 0, gates = 0, skipped = 0 }
local function W() return type(ALifeWalls) == "table" and fn(ALifeWalls, "newScan") and ALifeWalls or nil end

-- the whole look in one go (once a week at most): "closed" | "open" | "partial" | { walls, gate }
function SW_.look(base, read)
    local w = W()
    local main = LA.mainArea(base)
    if w == nil or main == nil then return "partial" end
    local s = w.newScan({ bounds = { x1 = main.x1, y1 = main.y1, x2 = main.x2, y2 = main.y2 } })
    if s == nil then return "partial" end
    local res = nil
    for _ = 1, 2000 do
        res = w.scanTick(nil, s, read)
        if res ~= nil then break end
    end
    if res == nil or res.mode == "partial" then return "partial" end
    if res.mode == "closed" then return "closed" end
    if res.mode ~= "gaps" then return "open" end
    local walls, gate = w.pieces(s.g, res, "S", "you")
    return { walls = walls or {}, gate = gate }
end
local function stock(L, t) return tonumber(type(L) == "table" and type(L.items) == "table" and L.items[t]) or 0 end
function SW_.run(ctx, read)
    local d = ctx.data
    d.walls = type(d.walls) == "table" and d.walls or {}
    local row = d.walls[ctx.base.id]
    if type(row) ~= "table" then row = { plans = {} }; d.walls[ctx.base.id] = row end
    row.plans = type(row.plans) == "table" and row.plans or {}
    row.at = K.day()
    SW_.stats.looks = SW_.stats.looks + 1
    local r = SW_.look(ctx.base, read)
    if r == "partial" then row.at = nil; return nil end
    if r == "closed" then SW_.stats.closed = SW_.stats.closed + 1; ctx.L.gaps = 0; return nil end
    if r == "open" then
        SW_.stats.open = SW_.stats.open + 1
        if not row.saidOpen then row.saidOpen = true; return "The yard's wide open. A wall all the way round is more than we can plan; say the word in the Build tab." end
        return nil
    end
    local n = #r.walls
    if n == 0 and r.gate == nil then return nil end
    ctx.L.gaps = n
    SW_.stats.gaps = SW_.stats.gaps + n
    local planks, logs = stock(ctx.L, "Base.Plank"), stock(ctx.L, "Base.Log")
    local kind = (planks < 2 and logs >= 4) and "logwall" or "fence"
    local box = ST.box(ctx.base)
    local made, gates = 0, 0
    for _, p in ipairs(r.walls) do
        if made >= num("stewardFortifyMax") then break end
        if G.at(p.x, p.y, 0) ~= nil then SW_.stats.skipped = SW_.stats.skipped + 1
        else
            local plan = G.placeAs(ctx.uid, { type = kind, x = p.x, y = p.y, z = 0, nSprite = p.north and 2 or 1, north = p.north }, box)
            if plan then row.plans[plan.id] = true; made = made + 1 end
        end
    end
    if r.gate and G.at(r.gate.x, r.gate.y, 0) == nil then
        local plan = G.placeAs(ctx.uid, { type = "gate", x = r.gate.x, y = r.gate.y, z = 0, nSprite = r.gate.north and 2 or 1, north = r.gate.north }, box)
        if plan then row.plans[plan.id] = true; gates = 1 end
    end
    SW_.stats.plans = SW_.stats.plans + made
    SW_.stats.gates = SW_.stats.gates + gates
    if made + gates == 0 then return nil end
    local word = (made > 0 and ("Planned a " .. (kind == "logwall" and "log wall" or "fence") .. " across the gaps round the yard") or "Planned a gate")
    if made > 0 and gates > 0 then word = word .. ", with a gate" end
    word = word .. "."
    if kind == "fence" and planks < 2 then word = word .. " We'll need planks for it." end
    return word
end
-- plans of ours still waiting
function SW_.pending(base)
    local d = ST.data()
    local row = type(d.walls) == "table" and d.walls[base.id] or nil
    if type(row) ~= "table" or type(row.plans) ~= "table" then return 0 end
    local n = 0
    for id in pairs(row.plans) do if G.byId(id) ~= nil then n = n + 1 else row.plans[id] = nil end end
    return n
end
ST.addProject({ id = "fortify", label = "Close the gaps round the yard", setting = "stewardFortify", cue = "walls",
    need = function(ctx)
        if SW_.pending(ctx.base) > 0 then return 0 end
        local row = type(ctx.data.walls) == "table" and ctx.data.walls[ctx.base.id] or nil
        if type(row) == "table" and row.at and K.day() - row.at < num("stewardFortifyDays") then return 0 end
        return 1
    end,
    run = function(ctx) return SW_.run(ctx) end })
----------------------------------------------------------------------------------------------------------------
-- boarding the ground-floor windows (A-Life's own barricade call; real planks and nails)
----------------------------------------------------------------------------------------------------------------
ST.watch({ "Base.Plank", "Base.Nails" })
local function OB() local pa = ProjectALife; return type(pa) == "table" and type(pa.OutpostBuilder) == "table" and pa.OutpostBuilder or nil end
-- the main house's ground-floor windows not boarded yet, none in your bedroom: { { x, y, north } }
function SW_.windows(base)
    local ob = OB()
    local main = LA.mainArea(base)
    if ob == nil or not fn(ob, "probeBuilding") or main == nil then return nil end
    local out = nil
    pcall(function()
        local sq = ST.sq(math.floor((main.x1 + main.x2) / 2), math.floor((main.y1 + main.y2) / 2), 0)
        local bld = sq and sq:getBuilding() or nil
        local probe = bld and ob.probeBuilding(bld) or nil
        if probe == nil or probe.complete == false then return end
        out = {}
        for _, w in ipairs(probe.windows()) do
            local x, y = w.objectX or w.x, w.objectY or w.y
            if (tonumber(w.z) or 0) == 0 and w.barricaded ~= true and not LA.isPrivate(x, y, 0) then out[#out + 1] = { x = x, y = y, north = w.north } end
        end
    end)
    return out
end
local function storeCount(L, t) return tonumber(type(L) == "table" and type(L.items) == "table" and L.items[t]) or 0 end
function SW_.boardRow(baseId)
    local d = ST.data()
    d.board = type(d.board) == "table" and d.board or {}
    local row = d.board[baseId]
    if type(row) ~= "table" then row = { done = {} }; d.board[baseId] = row end
    row.done = type(row.done) == "table" and row.done or {}
    return row
end
ST.addProject({ id = "board", label = "Board up the windows", setting = "stewardBoard", cue = "walls",
    need = function(ctx)
        local row = SW_.boardRow(ctx.base.id)
        if row.on then return 0 end
        local wins = SW_.windows(ctx.base)
        if wins == nil or #wins == 0 then return 0 end
        return 1
    end,
    run = function(ctx)
        local L = ctx.L
        local per = math.max(1, num("stewardBoardPlanks"))
        if not (L.tools or {}).hammer then return "The windows want boarding, but nobody can find a hammer." end
        if storeCount(L, "Base.Plank") < per or storeCount(L, "Base.Nails") < 2 * per then return "The windows want boarding; we need planks and nails for it." end
        SW_.boardRow(ctx.base.id).on = true
        return "Time to board up the ground-floor windows."
    end })
-- a store container holding a planks and nails, loaded: { x, y, z, inv }
function SW_.supplies(base, planks, nails)
    for _, st in ipairs(ST.storesOf(base)) do
        for _, inv in ipairs(ST.tileContainers(st.x, st.y, st.z) or {}) do
            local p, n = {}, {}
            pcall(function()
                local items = inv:getItems()
                for i = 0, items:size() - 1 do
                    local it = items:get(i)
                    local t = it:getFullType()
                    if t == "Base.Plank" and #p < planks then p[#p + 1] = it elseif t == "Base.Nails" and #n < nails then n[#n + 1] = it end
                end
            end)
            if #p >= planks and #n >= nails then return { x = st.x, y = st.y, z = st.z, inv = inv, p = p, n = n } end
        end
    end
    return nil
end
SW_.claims = SW_.claims or {}
local function boarderOk(uid)
    local r = K.roleOf(uid)
    if r == "builder" then return true end
    if r ~= "general" then return false end
    local M = K.M()
    if M and fn(M, "cpWithRole") then
        local ok, list = pcall(M.cpWithRole, "builder", K.player())
        if ok and type(list) == "table" and #list > 0 then return false end
    end
    return true
end
function SW_.pickBoard(uid, shell, player)
    if not ST.on() or set("stewardBoard") == false or ST.dial() <= 0 or not boarderOk(uid) then return nil end
    local base = ST.base(player)
    if base == nil then return nil end
    local row = SW_.boardRow(base.id)
    if not row.on then return nil end
    local wins = SW_.windows(base)
    if wins == nil then return nil end
    if #wins == 0 then row.on = nil; ST.report("The ground-floor windows are all boarded."); return nil end
    for _, w in ipairs(wins) do
        local key = w.x .. "," .. w.y
        if (SW_.claims[key] == nil or SW_.claims[key] == uid) and not ST.playerNear(w.x, w.y, 3) then
            local per = math.max(1, num("stewardBoardPlanks"))
            local src = SW_.supplies(base, per, 2 * per)
            if src == nil then row.on = nil; ST.report("We ran out of planks or nails boarding the windows."); return nil end
            SW_.claims[key] = uid
            return { key = "sboard:" .. key, win = w, step = "take", src = { x = src.x, y = src.y, z = src.z }, per = per, anim = "search_mid" }
        end
    end
    return nil
end
function SW_.release(j) if j and j.win then SW_.claims[j.win.x .. "," .. j.win.y] = nil end end
function SW_.runBoard(j, uid, shell, player)
    local base = ST.base(player)
    if base == nil then SW_.release(j); return "fail" end
    if j.step == "take" then
        local src = SW_.supplies(base, j.per, 2 * j.per)
        if src == nil then SW_.release(j); return "fail" end
        local took = {}
        for _, it in ipairs(src.p) do if pcall(function() src.inv:Remove(it) end) then took[#took + 1] = "Base.Plank" end end
        for _, it in ipairs(src.n) do if pcall(function() src.inv:Remove(it) end) then took[#took + 1] = "Base.Nails" end end
        j.took, j.from = took, { x = src.x, y = src.y, z = src.z }
        j.step = "board"
        return "next"
    end
    local w = j.win
    local ob = OB()
    local done = false
    if ob and fn(ob, "barricadeWindow") then
        local ok, r = pcall(ob.barricadeWindow, w.x, w.y, 0, j.per, nil, w.north)
        done = ok and r == true
    end
    if not done then
        -- couldn't: the planks and nails go back where they came from
        local back = j.from and ST.tileContainers(j.from.x, j.from.y, j.from.z) or nil
        if back and back[1] then for _, t in ipairs(j.took or {}) do pcall(function() back[1]:AddItem(t) end) end end
        SW_.release(j)
        return "fail"
    end
    pcall(function() addSound(shell, w.x, w.y, 0, 20, 20) end)
    SW_.stats.boarded = (SW_.stats.boarded or 0) + 1
    SW_.release(j)
    return "done"
end
SW_.JOB = { kind = "stewardBoard", order = 7,
    pick = function(uid, shell, player) return SW_.pickBoard(uid, shell, player) end,
    spot = function(j) if j.step == "take" then return j.src end; return { x = j.win.x, y = j.win.y, z = 0 } end,
    ms = function(j) if j.step == "take" then return 1500 end; return math.max(1, num("stewardBoardSec")) * 1000 * (j.per or 1) end,
    run = function(j, uid, shell, player) return SW_.runBoard(j, uid, shell, player) end,
    release = function(j) SW_.release(j) end }
if not SW_._job then SW_._job = K.addJob(SW_.JOB) end

if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        if not SW_._job then SW_._job = K.addJob(SW_.JOB) end
        log("ready v" .. SW_.VERSION .. ": the Steward closes the yard (" .. (set("stewardFortify") ~= false and "on" or "off") .. ", walls look " .. (W() and "found" or "not here") .. ")")
    end)
end
return SW_
