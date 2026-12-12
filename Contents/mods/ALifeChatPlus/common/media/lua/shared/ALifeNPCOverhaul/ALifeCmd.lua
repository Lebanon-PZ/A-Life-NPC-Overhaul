-- A-Life NPC Overhaul 0.8.2: ONE COMMAND CHANNEL (built for multiplayer, works the same in single player).
--   Client asks:  ALifeCmd.send(player, name, args)   -> sendClientCommand(player, "ALifeNPCOverhaul", name, args) in MP,
--                                                        a direct call to the server handler in single player.
--   Server answers: ALifeCmd.reply(player, name, payload) -> sendServerCommand(...) in MP, a direct call in SP.
--   Handlers: ALifeCmd.onServer(name, fn(player, args)), ALifeCmd.onClient(name, fn(payload)).
-- Args cross the network, so only plain strings / numbers / booleans (and plain tables, 3 levels deep) are sent;
-- strings are capped. A handler that errors logs its first error; it is switched off for the session only after
-- C.maxFails errors in a row (a success in between resets the count), same rule as AA_Tick.
-- Audit H3: on an MP server a handler that fails on one client's message stays on for everyone; the failure is
-- counted for that sender (ALifePolicy), and each sender has a per-command rate limit.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifePolicy"
ALifeCmd = ALifeCmd or {}
local C = ALifeCmd
local TAG = "[ALifeCmd]"
C.VERSION = ALifeSide.MOD_VERSION
C.MODULE = "ALifeNPCOverhaul"
C.server = C.server or {}
C.client = C.client or {}
C.off = C.off or {}
C.maxFails = C.maxFails or 5
C.fails = C.fails or {}   -- consecutive failures per "kind:name"; nil = none
C.logged = C.logged or {} -- first error per "kind:name" already logged
C.metrics = C.metrics or { sent = 0, handled = 0, replied = 0, dropped = 0 }
C.MAX_STR = 300
C.MAX_KEYS = 40
C.MAX_KEY_LEN = 64 -- audit L2

local function log(msg) print(TAG .. " " .. tostring(msg)) end
local function isMPClient() return ALifeSide.client() end
local function isMPServer() return ALifeSide.server() end

function C.onServer(name, f)
    if C.server[name] ~= nil and C.server[name] ~= f then log("onServer '" .. tostring(name) .. "' registered twice; the last one wins") end
    C.server[name] = f
end
function C.onClient(name, f) C.client[name] = f end

local function cleanValue(v, depth)
    local t = type(v)
    if t == "string" then
        if #v > C.MAX_STR then return string.sub(v, 1, C.MAX_STR) end
        return v
    end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return nil end
        return v
    end
    if t == "boolean" then return v end
    if t == "table" and depth < 3 then
        local out, n = {}, 0
        -- audit L2: every entry counts toward MAX_KEYS (also ones that clean to nothing), and a key longer than
        -- MAX_KEY_LEN characters, or a number key that isn't a real number, is dropped
        for k, x in pairs(v) do
            if n >= C.MAX_KEYS then break end
            n = n + 1
            local tk = type(k)
            local keyOk = (tk == "string" and #k <= C.MAX_KEY_LEN) or (tk == "number" and k == k and k ~= math.huge and k ~= -math.huge)
            if keyOk then
                local c = cleanValue(x, depth + 1)
                if c ~= nil then out[k] = c end
            end
        end
        return out
    end
    return nil
end
function C.clean(args)
    if type(args) ~= "table" then return {} end
    return cleanValue(args, 0) or {}
end

local function run(kind, list, name, a, b, net)
    local f = list[name]
    if f == nil then C.metrics.dropped = C.metrics.dropped + 1; return false, nil end
    local key = kind .. ":" .. name
    if C.off[key] then return false, nil end
    local ok, out = pcall(f, a, b)
    if not ok and net then
        -- audit H3: one client's bad message never switches the feature off for every player
        if type(ALifePolicy) == "table" and type(ALifePolicy.failed) == "function" then pcall(ALifePolicy.failed, a, name, out) end
        return false, nil
    end
    if not ok then
        -- client handlers and the single player path: log the first error, switch off only after maxFails in a row
        local c = (C.fails[key] or 0) + 1
        C.fails[key] = c
        if not C.logged[key] then C.logged[key] = true; log(kind .. " handler '" .. name .. "' error: " .. tostring(out)) end
        if c >= C.maxFails then
            C.off[key] = true
            C.fails[key] = nil
            log(kind .. " handler '" .. name .. "' failed " .. c .. " times in a row, off for this session: " .. tostring(out))
        end
        return false, nil
    end
    if C.fails[key] ~= nil then C.fails[key] = nil end
    return true, out
end

-- client side: ask the server
function C.send(player, name, args)
    if player == nil or type(name) ~= "string" then return false end
    args = C.clean(args)
    C.metrics.sent = C.metrics.sent + 1
    if isMPClient() then
        if type(sendClientCommand) ~= "function" then return false end
        return pcall(sendClientCommand, player, C.MODULE, name, args) == true
    end
    return C.handle(player, name, args)
end

-- server side: run a handler (from the network in MP, directly in SP)
function C.handle(player, name, args)
    C.metrics.handled = C.metrics.handled + 1
    local ok = run("server", C.server, name, player, C.clean(args))
    return ok
end

-- server side: answer one player
function C.reply(player, name, payload)
    payload = C.clean(payload)
    C.metrics.replied = C.metrics.replied + 1
    if isMPServer() then
        if type(sendServerCommand) ~= "function" or player == nil then return false end
        return pcall(sendServerCommand, player, C.MODULE, name, payload) == true
    end
    local ok = run("client", C.client, name, payload)
    return ok
end

function C.onClientCommand(module, command, player, args)
    if module ~= C.MODULE then return end
    -- audit H3: per-player, per-command rate limit (and a sender that keeps failing is ignored for a while)
    if type(ALifePolicy) == "table" and type(ALifePolicy.gate) == "function" and not ALifePolicy.gate(player, command) then
        C.metrics.dropped = C.metrics.dropped + 1
        return
    end
    C.metrics.handled = C.metrics.handled + 1
    run("server", C.server, command, player, C.clean(args), true)
end
function C.onServerCommand(module, command, args)
    if module ~= C.MODULE then return end
    run("client", C.client, command, C.clean(args))
end

if not C._events and type(Events) == "table" then
    C._events = true
    if Events.OnClientCommand ~= nil then Events.OnClientCommand.Add(C.onClientCommand) end
    if Events.OnServerCommand ~= nil then Events.OnServerCommand.Add(C.onServerCommand) end
end
print(TAG .. " loaded v" .. C.VERSION)
