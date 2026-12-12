-- A-Life NPC Overhaul pre-1.0: LEDGE GUARD ("my dudes keep falling off platforms, 30 broken legs").
-- Source read (42.21 jar): IsoGameCharacter.updateFalling drops anyone standing on a square with no floor, and DoLand
-- rolls the leg damage. zombie.pathfind never plans a drop, so the falls are NPCs leaving the planned path (straight
-- steer after a path failure, a repath, a position write) and stepping onto open air on an upper level.
-- This looks one stride ahead of every moving A-Life NPC above ground. If the square ahead has no floor (and is not
-- stairs), the move is cancelled the same way A-Life cancels its own (PathFindBehavior2 cancel + setPath2(nil) + not moving),
-- BEFORE the step off. A-Life then gives them a new order as usual. Deliberate climbs (isClimbing) are left alone.
-- Verified calls: IsoGridSquare:TreatAsSolidFloor / HasStairs (vanilla DebugChunkState + PolygonalMap2), getGridSquare,
-- IsoGameCharacter getForwardDirectionX/Y, isMoving, isClimbing, isDead, getPathFindBehavior2, setPath2, setMoving.
-- All numbers are player settings (ledgeGuard, ledgeLookTiles, ledgeCheckMs).
-- Dec 12 fix ("still falling"): the guard ran inside AA_Tick's round-robin (53 handlers, 3-12 a frame), so on a busy
-- or slow PC it looked every 0.3-1 s instead of every 150 ms and a running NPC was past the edge before it looked.
-- Now: the zombie-list scan (the costly part) runs every ledgeScanMs (500 ms) and only lists A-Life people above
-- ground; a cheap check runs EVERY FRAME on that short list only (usually 0-5 people). Plus three more pieces:
--   * cancel A-Life's own move action too, and hold that person ~2.5 s, so the same straight steer doesn't restart;
--   * safety net: someone already standing over open air (not climbing) is put back on their last floor square
--     the same frame, before the engine's fall runs;
--   * safeSpot(): every target the patch sends people to above ground (follow, approach, hold, warp) is moved to
--     the nearest square with a floor. Those targets were never checked, so following you near a roof edge sent
--     them to a square of open air.
-- Call rate: scan = 1 zombie-list pass / 500 ms (was 1 / 150 ms); frame check = 1 getGridSquare per upstairs
-- A-Life person per frame; safeSpot only when a new move is issued (at most once / 1.5 s per owned NPC), above ground only.
require "ALifeNPCOverhaul/AA_Side"
-- world logic (moves NPCs): the one side switch. Tick only where the world runs (SP / server), never on an MP client.
local Events, ALifeHealth = ALifeSide.hooks("world", "ALifeLedgeGuard")
ALifeLedgeGuard = ALifeLedgeGuard or {}
local L = ALifeLedgeGuard
local TAG = "[ALifeLedgeGuard]"
L.VERSION = ALifeSide.MOD_VERSION
L.DEFAULTS = {
    ledgeGuard = true,     -- stop NPCs before they step onto a square with no floor
    ledgeLookTiles = 1.0,  -- how far ahead (tiles) they look
    ledgeCheckMs = 150,    -- how often (ms) the guard looks ahead (now on its own frame hook, not the round-robin)
    ledgeScanMs = 500,     -- how often (ms) the zombie list is scanned for A-Life people above ground
    ledgeHoldMs = 2500,    -- after an edge stop: how long the patch waits before sending them anywhere again
}
L.KEYS = { "ledgeGuard", "ledgeLookTiles", "ledgeCheckMs", "ledgeScanMs", "ledgeHoldMs" }
L.metrics = L.metrics or { checks = 0, stops = 0, errors = 0, saves = 0, retargets = 0 }
L.holdUntil = L.holdUntil or {}
L.up = L.up or {}       -- uid -> shell: A-Life people above ground (refreshed by the scan)
L.safe = L.safe or {}   -- uid -> { x, y, z }: last floor square they stood on above ground

local function log(msg) print(TAG .. " " .. tostring(msg)) end
local function num(v, d) v = tonumber(v); if v == nil or v ~= v then return d end return v end
local function nowMs() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end

-- settings: keys go in fileKeys at LOAD time or they reset on restart
pcall(function() require "ALifeLLMTalk/ALifeLLMTalk_Main" end)
local function register()
    local m = ALifeLLMTalk
    if type(m) ~= "table" then return end
    m.settings = type(m.settings) == "table" and m.settings or {}
    m.fileKeys = type(m.fileKeys) == "table" and m.fileKeys or nil
    for _, k in ipairs(L.KEYS) do
        if m.settings[k] == nil then m.settings[k] = L.DEFAULTS[k] end
        if m.fileKeys ~= nil then
            local have = false
            for _, x in ipairs(m.fileKeys) do if x == k then have = true end end
            if not have then m.fileKeys[#m.fileKeys + 1] = k end
        end
    end
end
register()

function L.setting(key)
    local m = ALifeLLMTalk
    local v = nil
    if type(m) == "table" and type(m.settings) == "table" then v = m.settings[key] end
    if v == nil then v = L.DEFAULTS[key] end
    return v
end
function L.on() return L.setting("ledgeGuard") ~= false end

local function openAir(sq)
    if sq == nil then return false end
    if type(sq.TreatAsSolidFloor) ~= "function" then return false end
    if sq:TreatAsSolidFloor() then return false end
    if type(sq.HasStairs) == "function" and sq:HasStairs() then return false end
    -- Dec 12: the opening at the top of a staircase has no floor of its own; the stairs are one level down.
    -- Without this, the guard stopped (and the safety net would push back) anyone heading downstairs.
    local below = nil
    pcall(function() below = getCell():getGridSquare(sq:getX(), sq:getY(), sq:getZ() - 1) end)
    if below ~= nil and type(below.HasStairs) == "function" and below:HasStairs() then return false end
    return true
end

-- a square a body can stand on above ground: a floor or stairs, and nothing solid in it
local function standable(sq)
    if sq == nil or openAir(sq) then return false end
    local free = true
    pcall(function() free = sq:isFree(false) == true end)
    return free
end
L.standable = standable

-- the nearest square with a floor to (x, y, z), within maxR tiles. Ground level is returned as is.
-- Returns nil when there is none (the caller should not send anyone there).
function L.safeSpot(x, y, z, maxR)
    x, y = math.floor(num(x, 0)), math.floor(num(y, 0))
    z = math.floor(num(z, 0) + 0.05)
    if z <= 0 or not L.on() then return x, y, z end
    local cell = getCell()
    if cell == nil then return x, y, z end
    for r = 0, maxR or 3 do
        for dx = -r, r do
            for dy = -r, r do
                if math.max(math.abs(dx), math.abs(dy)) == r then
                    local sq = cell:getGridSquare(x + dx, y + dy, z)
                    if standable(sq) then
                        if r > 0 then L.metrics.retargets = L.metrics.retargets + 1 end
                        return x + dx, y + dy, z
                    end
                end
            end
        end
    end
    return nil
end

-- the patch asks this before giving a new move order (true for ledgeHoldMs after an edge stop)
function L.holding(uid) return num(L.holdUntil[tostring(uid)], 0) > nowMs() end

-- true when the square one stride ahead of the NPC (same level) is open air.
-- Looks along the way they FACE and along the way they really MOVED since the last look (dx, dy): a body steered
-- straight (no path) or turning at a corner moves a different way than it faces. A fast mover looks further.
function L.ledgeAhead(shell, dx, dy)
    local z = math.floor(num(shell:getZ(), 0) + 0.05)
    if z <= 0 then return false end
    local cell = getCell()
    if cell == nil then return false end
    local x, y = shell:getX(), shell:getY()
    local here = cell:getGridSquare(math.floor(x), math.floor(y), z)
    if here == nil or openAir(here) then return false end -- not on a floor: already falling or unloaded, not ours to stop
    local look = math.max(0.3, num(L.setting("ledgeLookTiles"), 1.0))
    local dirs = {}
    local fx, fy = num(shell:getForwardDirectionX(), 0), num(shell:getForwardDirectionY(), 0)
    local len = math.sqrt(fx * fx + fy * fy)
    if len >= 0.01 then dirs[#dirs + 1] = { fx / len, fy / len, look } end
    dx, dy = num(dx, 0), num(dy, 0)
    local moved = math.sqrt(dx * dx + dy * dy)
    if moved >= 0.02 then dirs[#dirs + 1] = { dx / moved, dy / moved, math.max(look, moved * 3) } end
    for _, d in ipairs(dirs) do
        for _, k in ipairs({ 0.5, 1.0 }) do
            local sq = cell:getGridSquare(math.floor(x + d[1] * d[3] * k), math.floor(y + d[2] * d[3] * k), z)
            if sq ~= nil and openAir(sq) then return true, sq end
        end
    end
    return false
end

-- what the NPC was doing when it went over (for the console + the video people send)
local function doing(shell, data)
    local t = {}
    pcall(function() t[#t + 1] = "moving=" .. tostring(shell:isMoving()) end)
    pcall(function() t[#t + 1] = "climbing=" .. tostring(shell:isClimbing()) end)
    pcall(function() t[#t + 1] = "pathActive=" .. tostring(data.ProjectALifePathActive) end)
    pcall(function() if data.ProjectALifeInjured ~= nil then t[#t + 1] = "injured=" .. tostring(data.ProjectALifeInjured) end end)
    pcall(function()
        local line = ALifeLLMTalk and ALifeLLMTalk.activityLine and ALifeLLMTalk.activityLine(data.ProjectALifeUID)
        if line then t[#t + 1] = "activity=" .. tostring(line) end
    end)
    pcall(function()
        local W = ProjectALife and ProjectALife.ActorRegistry
        local rec = W and W.read and W.read(data.ProjectALifeUID)
        if type(rec) == "table" then
            if rec.activity ~= nil then t[#t + 1] = "alife=" .. tostring(rec.activity) end
            if type(rec.memory) == "table" and rec.memory.orderedTo ~= nil then t[#t + 1] = "ordered" end
        end
    end)
    return table.concat(t, " ")
end

function L.stop(shell)
    -- A-Life's own move action: cancelled too, or its next step steers the same way again
    pcall(function()
        local data = shell:getModData()
        local uid = type(data) == "table" and data.ProjectALifeUID or nil
        if type(uid) ~= "string" then return end
        L.holdUntil[uid] = nowMs() + math.max(500, num(L.setting("ledgeHoldMs"), 2500))
        local pa = ProjectALife
        local rec = pa and pa.ActorRegistry and pa.ActorRegistry.read and pa.ActorRegistry.read(uid)
        if type(rec) == "table" and pa.ActionLedger and type(pa.ActionLedger.cancelActor) == "function" then
            pa.ActionLedger.cancelActor(uid, rec.generation, "ledge_guard")
        end
    end)
    pcall(function()
        local behavior = shell:getPathFindBehavior2()
        if behavior ~= nil then behavior:cancel() end
    end)
    pcall(function() shell:setPath2(nil) end)
    pcall(function() shell:setMoving(false) end)
    pcall(function() shell:setVariable("bMoving", false) end)
    pcall(function() shell:setVariable("bPathfind", false) end)
    pcall(function()
        local data = shell:getModData()
        if type(data) == "table" then data.ProjectALifePathActive = nil end
    end)
end

-- safety net: over open air above ground and not climbing -> back on the last floor square, fall cleared
function L.catch(shell, uid)
    local s = L.safe[uid]
    if s == nil then -- never stood on a floor up here (warped / spawned onto air): the nearest floor square
        local x, y, z = shell:getX(), shell:getY(), shell:getZ()
        local sx, sy, sz = L.safeSpot(x, y, z, 3)
        if sx == nil then return false end
        s = { x = sx + 0.5, y = sy + 0.5, z = sz }
    end
    L.stop(shell)
    if ALifeMove and ALifeMove.body then ALifeMove.body(shell, s.x, s.y, s.z)
    else pcall(function() shell:setX(s.x); shell:setY(s.y); shell:setZ(s.z); shell:setLx(s.x); shell:setLy(s.y); shell:setLz(s.z) end) end
    pcall(function() shell:setFallTime(0) end) -- not verified on 42.21: pcall, so a missing method costs nothing
    L.metrics.saves = L.metrics.saves + 1
    if L.metrics.saves <= 20 or L.metrics.saves % 50 == 0 then
        log(string.format("caught %s over open air, put back at (%s,%s,z%d) #%d", uid, ALifeFmtDec(s.x, 1), ALifeFmtDec(s.y, 1), s.z, L.metrics.saves))
    end
    return true
end

-- every frame, only for the short list of A-Life people above ground
function L.frame()
    if not L.on() or ALifeSide.client() then return end
    local any = false -- Kahlua has no next(): plain loop, stops at the first entry
    for _ in pairs(L.up) do any = true; break end
    if not any then return end
    local cell = getCell()
    if cell == nil then return end
    local now = nowMs()
    local lookNow = now >= num(L.nextLookMs, 0)
    if lookNow then L.nextLookMs = now + math.max(16, num(L.setting("ledgeCheckMs"), 150)) end
    for uid, shell in pairs(L.up) do
        local ok, err = pcall(function()
            if shell:isDead() then L.up[uid] = nil; return end
            local x, y, z = shell:getX(), shell:getY(), shell:getZ()
            if z < 0.95 then return end
            local zi = math.floor(z + 0.05)
            local here = cell:getGridSquare(math.floor(x), math.floor(y), zi)
            if here == nil then return end -- unloaded: not ours
            if shell:isClimbing() then return end -- deliberate (window, fence, rope): left alone
            if openAir(here) then
                L.catch(shell, uid)
                return
            end
            local s = L.safe[uid]
            if s == nil or s.x ~= math.floor(x) + 0.5 or s.y ~= math.floor(y) + 0.5 or s.z ~= zi then
                L.safe[uid] = { x = math.floor(x) + 0.5, y = math.floor(y) + 0.5, z = zi }
            end
        end)
        if not ok then
            L.metrics.errors = L.metrics.errors + 1
            if not L.errLogged then L.errLogged = true; log("frame error (once): " .. tostring(err)) end
        end
    end
    if lookNow then L.look() end
end

-- the scan: who is above ground (the costly zombie-list pass, every ledgeScanMs). Also logs falls it missed.
function L.tick()
    if not L.on() then return end
    if ALifeSide.client() then return end
    local now = nowMs()
    if now < num(L.nextMs, 0) then return end
    L.nextMs = now + math.max(150, num(L.setting("ledgeScanMs"), 500))
    L.up = {}
    local cell = getCell()
    local list = cell ~= nil and cell.getZombieList ~= nil and cell:getZombieList() or nil
    if list == nil then return end
    L.gen = (L.gen or 0) + 1
    L.last = L.last or {}
    for i = 0, list:size() - 1 do
        local shell = list:get(i)
        local ok, err = pcall(function()
            if shell == nil or shell:isDead() then return end
            local data = shell:getModData()
            if type(data) ~= "table" or type(data.ProjectALifeUID) ~= "string" then return end -- A-Life people only
            local uid = data.ProjectALifeUID
            local x, y, z = shell:getX(), shell:getY(), shell:getZ()
            local prev = L.last[uid]
            L.last[uid] = { x = x, y = y, z = z, gen = L.gen, fellAt = prev and prev.fellAt or nil }
            local dx, dy = 0, 0
            if prev ~= nil and prev.gen == L.gen - 1 then
                dx, dy = x - prev.x, y - prev.y
                if dx * dx + dy * dy > 400 then dx, dy = 0, 0 end -- a teleport is not a step
                -- fell: lost height over a square that has no floor (stairs and ladders are not falls)
                if z < prev.z - 0.3 and prev.z >= 0.95 and (prev.fellAt == nil or now - prev.fellAt > 4000) then
                    local pz = math.floor(prev.z + 0.05)
                    local sq = cell:getGridSquare(math.floor(prev.x), math.floor(prev.y), pz)
                    local sq2 = cell:getGridSquare(math.floor(x), math.floor(y), pz)
                    if (sq ~= nil and openAir(sq)) or (sq2 ~= nil and openAir(sq2)) then
                        L.last[uid].fellAt = now
                        L.metrics.falls = (L.metrics.falls or 0) + 1
                        log(string.format("FELL %s from z%d at (%s,%s) to z%s: %s | falls so far %d, edge stops %d", uid, pz,
                            ALifeFmtDec(prev.x, 1), ALifeFmtDec(prev.y, 1), ALifeFmtDec(z, 1), doing(shell, data), L.metrics.falls, L.metrics.stops))
                    end
                end
            end
            if z < 0.95 then L.safe[uid] = nil; return end
            L.up[uid] = shell
        end)
        if not ok then
            L.metrics.errors = L.metrics.errors + 1
            if not L.errLogged then L.errLogged = true; log("check error (once): " .. tostring(err)) end
        end
    end
    -- forget people not seen this look (unloaded, dead, gone)
    local gone = {}
    for uid, p in pairs(L.last) do if p.gen ~= L.gen then gone[#gone + 1] = uid end end
    for _, uid in ipairs(gone) do L.last[uid] = nil; L.safe[uid] = nil; L.holdUntil[uid] = nil end
end

-- look one stride ahead for everyone above ground (every ledgeCheckMs, from the frame hook)
function L.look()
    local cell = getCell()
    if cell == nil then return end
    L.ahead = L.ahead or {}
    for uid, shell in pairs(L.up) do
        local ok, err = pcall(function()
            local x, y, z = shell:getX(), shell:getY(), shell:getZ()
            local prev = L.ahead[uid]
            L.ahead[uid] = { x = x, y = y }
            if z < 0.95 then return end
            local dx, dy = 0, 0
            if prev ~= nil then
                dx, dy = x - prev.x, y - prev.y
                if dx * dx + dy * dy > 400 then dx, dy = 0, 0 end
            end
            -- moving by the game's word, or by the position (a body steered straight is not always "moving")
            local stepped = dx * dx + dy * dy >= 0.0004
            if shell:isClimbing() or not (shell:isMoving() or stepped) then return end
            L.metrics.checks = L.metrics.checks + 1
            local ledge, sq = L.ledgeAhead(shell, dx, dy)
            if ledge then
                L.stop(shell)
                L.metrics.stops = L.metrics.stops + 1
                if L.metrics.stops <= 20 or L.metrics.stops % 50 == 0 then
                    log(string.format("stopped %s at the edge (%s,%s,z%d) #%d", uid, ALifeFmtDec(shell:getX(), 1), ALifeFmtDec(shell:getY(), 1), -- pre-1.0: no %.1f (Kahlua throws)
                        math.floor(shell:getZ() + 0.05), L.metrics.stops))
                end
            end
        end)
        if not ok then
            L.metrics.errors = L.metrics.errors + 1
            if not L.errLogged then L.errLogged = true; log("look error (once): " .. tostring(err)) end
        end
    end
    for uid in pairs(L.ahead) do if L.up[uid] == nil then L.ahead[uid] = nil end end
end

if type(Events) == "table" then
    ALifeHealth.tickAdd("ledgeGuard", L.tick) -- the scan only; side switch: skipped on an MP client (was added there, then bailed each tick)
    -- the edge check gets its own frame hook: inside the round-robin it ran far too rarely to catch a step
    if Events.OnTick ~= nil then ALifeHealth.add(Events.OnTick, "ledge guard (frame)", L.frame) end
    local function start()
        register()
        if not L.said then
            L.said = true
            log("ready v" .. L.VERSION .. ": ledge guard (" .. (L.on() and "on" or "off") .. ")")
        end
    end
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(start) end -- world mode: OnServerStarted on a server
end
