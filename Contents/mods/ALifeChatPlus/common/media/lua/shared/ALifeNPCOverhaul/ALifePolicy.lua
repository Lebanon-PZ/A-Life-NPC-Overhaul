-- A-Life NPC Overhaul (security audit C1 / H3): WHO MAY DO WHAT FROM THE NETWORK.
-- Only an MP server ever refuses anything here. Single player and the host's own calls never reach these checks
-- (every check starts with ALifeSide.mpServer() and a known sender), so single-player play is unchanged.
--   ALifePolicy.declare(name, kind)    : the policy a network name has ("owner", "self", "admin", "anyone", ...).
--                                        Names with none are listed once at server start (ALifePolicy.undeclared()).
--   ALifePolicy.gate(player, name)     : per-player, per-command rate limit + a sender that keeps sending broken
--                                        commands is ignored for that command name only, for a while. Never switches a feature off for everyone.
--   ALifePolicy.failed(player, name, e): a handler failed on one sender's input: counted for that sender only.
--   ALifePolicy.mayCommand(player, uid, verb) : may this player give this NPC an order (party, place, RTS)?
--   ALifePolicy.settlerMine(player, uid)      : does this settler live at this player's base?
--   ALifePolicy.near(player, uid, tiles)      : is the NPC's body within tiles of the player?
--   ALifePolicy.cooldown(player, name, ms)    : one action per player per name every ms (MP server only)
--   ALifePolicy.knows(player, uid)            : may this player read about this person (M2)?
require "ALifeNPCOverhaul/AA_Side"
ALifePolicy = ALifePolicy or {}
local P = ALifePolicy
P.VERSION = ALifeSide.MOD_VERSION
P.NEAR = 30                -- tiles: ordering an NPC that is nobody's companion needs you to be this close
P.BASE_RADIUS = 60         -- tiles from your base's centre: the same radius M.baseState counts settlers in
P.RATE = { burst = 60, perSec = 30 }        -- most commands
P.RATE_READ = { burst = 400, perSec = 150 } -- window reads / views (a window asks many small reads at once)
P.READ_NAMES = { mread = true, mviewAsk = true, settingsGet = true }
P.FAIL_LIMIT = 20          -- broken commands from one sender inside FAIL_WINDOW_MS ...
P.FAIL_WINDOW_MS = 60000
P.IGNORE_MS = 60000        -- ... = that sender is ignored this long (everyone else is unaffected)
P.kinds = P.kinds or {}
P.metrics = P.metrics or { refused = 0, limited = 0, failed = 0, ignored = 0 }
local buckets, fails = {}, {}
local cooldowns = {}
local lastSweep = 0
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function M() return type(ALifeLLMTalk) == "table" and ALifeLLMTalk or nil end
local function nowMs() if type(getTimestampMs) == "function" then return getTimestampMs() end return os.time() * 1000 end
local function on(player) return player ~= nil and ALifeSide.mpServer() end
local function keyOf(player)
    local k = ALifeSide.keyOf(player)
    if k == nil or k == "sp:0" then -- no key: the username keeps keyless players out of one shared bucket
        local u = nil
        if player ~= nil then pcall(function() u = player:getUsername() end) end
        if u ~= nil and u ~= "" then return "u:" .. tostring(u) end
    end
    return k and tostring(k) or "?"
end

function P.declare(name, kind) if type(name) == "string" then P.kinds[name] = tostring(kind or "anyone") end end
-- per-name checks for window buttons (ALifeRemote.expose -> "mcall") and reads ("mread"). check(player, args): args is
-- the server-side argument list exactly as the function will get it (the sender already put in its slot).
P.calls = P.calls or {}
P.reads = P.reads or {}
function P.guardCall(name, kind, check) P.declare(name, kind); P.calls[name] = check end
function P.guardRead(name, kind, check) P.declare(name, kind); P.reads[name] = check end
local function runCheck(list, player, name, args)
    if not (player ~= nil and ALifeSide.mpServer()) then return true end
    local f = list[name]
    if type(f) ~= "function" then return true end
    local ok, yes = pcall(f, player, args)
    if ok and yes ~= false then return true end
    P.metrics.refused = P.metrics.refused + 1
    if not ok then print("[ALifePolicy] check for '" .. tostring(name) .. "' failed (refused): " .. tostring(yes)) end
    return false
end
function P.callOk(player, name, args) return runCheck(P.calls, player, name, args) end
function P.readOk(player, name, args) return runCheck(P.reads, player, name, args) end
-- names registered with ALifeCmd.onServer / ALifeRemote.expose / ALifeRemote.readable that declare no policy
function P.undeclared()
    local out = {}
    local function scan(t, prefix)
        if type(t) ~= "table" then return end
        for name in pairs(t) do if P.kinds[name] == nil then out[#out + 1] = prefix .. tostring(name) end end
    end
    if type(ALifeCmd) == "table" then scan(ALifeCmd.server, "cmd:") end
    if type(ALifeRemote) == "table" then scan(ALifeRemote.calls, "call:"); scan(ALifeRemote.reads, "read:") end
    table.sort(out)
    return out
end

-- ------------------------------------------------------------------------------- rate limit + bad senders (H3)
local function sweep(now)
    if now - lastSweep < 600000 then return end
    lastSweep = now
    buckets, fails, cooldowns = {}, {}, {}
end
-- rate (optional): { burst, perSec } for this name instead of the default
function P.gate(player, name, rate)
    if not on(player) then return true end
    local now = nowMs()
    sweep(now)
    local who = keyOf(player)
    local f = fails[who]
    local fe = f ~= nil and f[name] or nil
    if fe ~= nil and fe.till ~= nil then -- only this command name is ignored for this sender, not every command
        if now < fe.till then P.metrics.ignored = P.metrics.ignored + 1; return false end
        fe.till = nil; fe.n = 0; fe.from = now
    end
    rate = type(rate) == "table" and rate or (P.READ_NAMES[name] and P.RATE_READ or P.RATE)
    local mine = buckets[who]
    if mine == nil then mine = {}; buckets[who] = mine end
    local b = mine[name]
    if b == nil then b = { n = rate.burst, at = now }; mine[name] = b end
    b.n = math.min(rate.burst, b.n + (now - b.at) * rate.perSec / 1000)
    b.at = now
    if b.n < 1 then
        P.metrics.limited = P.metrics.limited + 1
        if not b.warned then b.warned = true; print("[ALifePolicy] " .. who .. " sends '" .. tostring(name) .. "' too fast; extra calls dropped") end
        return false
    end
    b.n = b.n - 1
    b.warned = nil
    return true
end
function P.failed(player, name, e)
    P.metrics.failed = P.metrics.failed + 1
    local now = nowMs()
    local who = player ~= nil and keyOf(player) or "?"
    name = tostring(name)
    local f = fails[who]
    if f == nil then f = {}; fails[who] = f end
    local fe = f[name]
    if fe == nil then fe = { from = now, n = 0, sup = 0, logAt = nil }; f[name] = fe end
    if now - fe.from > P.FAIL_WINDOW_MS then fe.from = now; fe.n = 0 end
    fe.n = fe.n + 1
    -- log: the first error per sender and command name in full, then at most one summary line a minute
    if fe.logAt == nil then
        fe.logAt = now
        print("[ALifePolicy] '" .. name .. "' failed on input from " .. who .. " (the handler stays on for everyone): " .. tostring(e))
    else
        fe.sup = fe.sup + 1
        if now - fe.logAt >= 60000 then
            print("[ALifePolicy] '" .. name .. "' failed " .. fe.sup .. " more times on input from " .. who .. " in the last minute")
            fe.logAt = now; fe.sup = 0
        end
    end
    if fe.n >= P.FAIL_LIMIT and fe.till == nil then
        fe.till = now + P.IGNORE_MS
        print("[ALifePolicy] " .. who .. " sent " .. fe.n .. " broken '" .. name .. "' commands in a minute; ignoring that command from them for " .. math.floor(P.IGNORE_MS / 1000) .. " s")
    end
end
-- one action per player per name every ms (audit H6 / L1: reputation, capture and deal buttons). MP server only.
function P.cooldown(player, name, ms)
    if not on(player) then return true end
    local now = nowMs()
    local who = keyOf(player)
    local mine = cooldowns[who]
    if mine == nil then mine = {}; cooldowns[who] = mine end
    local last = mine[name]
    if last ~= nil and now - last < (tonumber(ms) or 0) then P.metrics.limited = P.metrics.limited + 1; return false end
    mine[name] = now
    return true
end
function P.refused(player, name, why)
    P.metrics.refused = P.metrics.refused + 1
    return false, why or "refused"
end

-- ------------------------------------------------------------------------------- NPC ownership (C1)
local function shellXY(uid)
    local pa = ProjectALife
    if not (type(pa) == "table" and fn(pa.Talk, "shellFor")) then return nil end
    local x, y = nil, nil
    pcall(function() local sh = pa.Talk.shellFor(tostring(uid)); if sh ~= nil then x, y = sh:getX(), sh:getY() end end)
    return x, y
end
local function playerXY(player)
    local x, y = nil, nil
    pcall(function() x, y = player:getX(), player:getY() end)
    return x, y
end
function P.near(player, uid, tiles)
    local x, y = shellXY(uid)
    local px, py = playerXY(player)
    if x == nil or px == nil then return false end
    tiles = tonumber(tiles) or P.NEAR
    return (x - px) ^ 2 + (y - py) ^ 2 <= tiles * tiles
end
-- our settler row (x / y = the base spot they settled at), else the patch's roster entry
local function settlerEntry(uid)
    local m = M()
    if fn(m, "settlerOf") then local ok, e = pcall(m.settlerOf, uid); if ok and type(e) == "table" then return e end end
    local T = ALifeTalkPatch
    if fn(T, "settlerOf") then local ok, e = pcall(T.settlerOf, uid); if ok and type(e) == "table" then return e end end
    return nil
end
function P.settlerMine(player, uid)
    if not on(player) then return true end
    local e = settlerEntry(tostring(uid))
    if e == nil then return false end
    local m = M()
    if not fn(m, "playerBase") then return false end
    local ok, b = pcall(m.playerBase, player)
    if not ok or type(b) ~= "table" or not tonumber(b.x1) then return false end
    local ex, ey = tonumber(e.x), tonumber(e.y)
    if ex == nil and type(e.bounds) == "table" and tonumber(e.bounds.x1) then
        ex, ey = (e.bounds.x1 + e.bounds.x2) / 2, (e.bounds.y1 + e.bounds.y2) / 2
    end
    if ex == nil or ey == nil then return false end
    local cx, cy = (b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2
    return (ex - cx) ^ 2 + (ey - cy) ^ 2 <= P.BASE_RADIUS * P.BASE_RADIUS
end
-- verb: "follow" / "hold" / "guard" / "talk" may also reach an NPC nobody owns, when you stand near them;
-- anything else ("base", "dismiss", stances, place orders) needs them to be yours.
P.NEAR_VERBS = { follow = true, hold = true, guard = true, talk = true }
function P.mayCommand(player, uid, verb)
    if not on(player) or uid == nil then return true end
    uid = tostring(uid)
    local m = M()
    if fn(m, "partyOwnerOk") then
        local ok, mine = pcall(m.partyOwnerOk, uid, player)
        if ok and mine == false then return false end
        if ok and mine == true then return true end
    end
    if fn(m, "partyIsMemberLive") then
        local ok, live = pcall(m.partyIsMemberLive, uid, player)
        if ok and live == true then return true end
    end
    if settlerEntry(uid) ~= nil then return P.settlerMine(player, uid) end
    if P.NEAR_VERBS[tostring(verb)] then return P.near(player, uid, P.NEAR) end
    return false
end

-- audit M2: does this player know this person (reads about them are scoped to people you know)? Yours or standing
-- near you (mayCommand "talk"), or A-Life says you've met (a name you know or an opinion of you), or, for someone
-- A-Life no longer has a record of, the people book's copy names you. A-Life's own per-person stores are shared by
-- every player (audit H5), so this narrows who can read, it does not split one person's history per player.
local function opinionKey(pa, player)
    local k = nil
    if type(pa) == "table" and fn(pa.NpcOpinion, "keyOf") then pcall(function() k = pa.NpcOpinion.keyOf(player) end) end
    return k
end
local function speechKey(pa, player)
    local k = nil
    if type(pa) == "table" and fn(pa.Speech, "playerKey") then pcall(function() k = pa.Speech.playerKey(player) end) end
    return k
end
function P.knows(player, uid)
    if not on(player) then return true end
    if uid == nil then return false end
    uid = tostring(uid)
    if P.mayCommand(player, uid, "talk") then return true end
    local pa = ProjectALife
    if type(pa) ~= "table" then return false end
    local r = nil
    if type(pa.ActorRegistry) == "table" and fn(pa.ActorRegistry, "read") then pcall(function() r = pa.ActorRegistry.read(uid) end) end
    local okey, skey = opinionKey(pa, player), speechKey(pa, player)
    if type(r) == "table" then
        if skey ~= nil and fn(pa.Names, "knows") then local ok, yes = pcall(pa.Names.knows, r, skey); if ok and yes then return true end end
        if okey ~= nil and fn(pa.NpcOpinion, "rowOf") then local ok, row = pcall(pa.NpcOpinion.rowOf, r, okey); if ok and row ~= nil then return true end end
        return false
    end
    local m = M()
    if not fn(m, "bucket") then return false end
    local ok, book = pcall(m.bucket, "book")
    local e = ok and type(book) == "table" and book[uid] or nil
    if type(e) ~= "table" then return false end
    for _, t in ipairs({ e.op, e.intro }) do
        if type(t) == "table" and ((okey ~= nil and t[okey] ~= nil) or (skey ~= nil and t[skey] ~= nil)) then return true end
    end
    return false
end

-- one line at server start: which network names still have no declared policy (they behave as before)
if type(Events) == "table" and Events.OnServerStarted and type(Events.OnServerStarted.Add) == "function" then
    Events.OnServerStarted.Add(function()
        local ok, list = pcall(P.undeclared)
        if ok and #list > 0 then print("[ALifePolicy] " .. #list .. " network names have no declared policy yet: " .. table.concat(list, ", ")) end
    end)
end
print("[ALifePolicy] ready " .. P.VERSION .. ": MP server checks who may order NPCs, per-player rate limits")
return P
