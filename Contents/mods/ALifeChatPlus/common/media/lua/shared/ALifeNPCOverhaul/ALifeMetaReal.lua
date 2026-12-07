-- A-Life NPC Overhaul pre-1.0 (Dec 6): NO MADE-UP FIGHTS IN THE DISTANCE.
-- A-Life plays "meta" sounds: distant gunfire, shootouts, screams, distress calls, shelling, at random spots around
-- you, with nobody behind them (ALifeMetaEvents / ALifeMetaDirector / ALifeMetaClient, 42.20 source). Rule 1: a
-- fight you hear is a fight that happened.
--   * Fake: A-Life's own "gunfire" meta event (server MetaDirector.fire) goes quiet (the day's slot is still used up,
--     so nothing else comes more often). Its ambience bank never picks a fight sound (MetaEvents.ambienceWeightFor = 0,
--     it picks a siren, alarm, eerie noise instead). Every other path (first-day beats, the new-game opener, the
--     military event's shots) asks MetaEvents.soundAllowed before it plays: refused for fight sounds. Helicopters,
--     sirens, car alarms, crashes (A-Life spawns a real wreck), dogs, jets are left alone.
--   * Real: a fight settled off screen (a Brain 2 raid or assault reaching its target, an ambush on the road) is heard
--     by anyone within metaHearTiles, from its true direction: gunfire when either side has ammo, else shouting and
--     screams (half the range: voices don't carry like shots). Same sound files A-Life uses.
-- Settings: metaRealOnly (on), metaHearTiles (500). World side decides (server in MP), the sound plays client side
-- (ALifeCmd "metaReal"). Admin "Distant gunfire" from A-Life's admin panel still plays (admin = true passes).
-- Unverified on 42.21: A-Life names (MetaDirector.fire, MetaEvents.soundAllowed / ambienceWeightFor,
-- AudioPolicy.playLocal) are 42.20 source; all guarded.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeCmd"
require "ALifeLLMTalk/ALifeLLMTalk_Main"
local Events = ALifeSide.hooks("world", "ALifeMetaReal")

ALifeMetaReal = ALifeMetaReal or {}
local MR = ALifeMetaReal
MR.TAG = "[ALifeMetaReal]"
MR.stats = MR.stats or { quiet = 0, refused = 0, heard = 0, sent = 0 }

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function log(m) print(MR.TAG .. " " .. tostring(m)) end
local function TM() return type(ALifeLLMTalk) == "table" and ALifeLLMTalk or nil end

-- fight sounds (A-Life 42.20 names)
MR.FIGHT = {
    MetaPistol1 = true, MetaPistol2 = true, MetaPistol3 = true, MetaShotgun1 = true, MetaAssaultRifle1 = true,
    MetaScream = true,
    PALWorldShootout = true, PALWorldShootout2 = true, PALWorldHunterRifle = true,
    PALWorldScream = true, PALWorldDistress1 = true, PALWorldDistress2 = true, PALWorldTortured = true,
    PALWorldArtillery1 = true, PALWorldArtillery2 = true, PALWorldArtillery3 = true, PALWorldWarExplosions = true,
    PALWireShotgun5 = true, PALWireMachinegun = true,
}
MR.GUN_CUES = { "PALWorldShootout", "PALWorldShootout2", "PALWorldHunterRifle" }
MR.VOICE_CUES = { "PALWorldScream", "PALWorldDistress1", "PALWorldDistress2" }
MR.EMIT_MAX = 400 -- tiles: further than this the sound is placed this far out on the true bearing (A-Life's meta range)

-- settings (fileKeys at load time)
MR.DEFAULTS = { metaRealOnly = true, metaHearTiles = 500 }
function MR.registerSettings()
    local M = TM()
    if M == nil or type(M.settings) ~= "table" then return false end
    M.fileKeys = M.fileKeys or {}
    local have = {}
    for _, k in ipairs(M.fileKeys) do have[k] = true end
    for k, v in pairs(MR.DEFAULTS) do
        if M.settings[k] == nil then M.settings[k] = v end
        if not have[k] then M.fileKeys[#M.fileKeys + 1] = k end
    end
    if type(M.settingRows) == "table" then
        local rows = {}
        for _, r in ipairs(M.settingRows) do rows[r[1]] = true end
        if not rows.metaRealOnly then M.settingRows[#M.settingRows + 1] = { "metaRealOnly", "Distant gunfire, screams and shelling only when a real fight happened (A-Life's made-up ones off)" } end
        if not rows.metaHearTiles then M.settingRows[#M.settingRows + 1] = { "metaHearTiles", "Hear a real fight off screen this far away (tiles; shouting carries half as far)", { 200, 350, 500, 800 } } end
        if type(M.settingCatOf) == "table" then
            M.settingCatOf.metaRealOnly = "Interface and immersion"
            M.settingCatOf.metaHearTiles = "Interface and immersion"
        end
    end
    return true
end
MR.registerSettings()
function MR.setting(k)
    local M = TM()
    local v = nil
    if M and type(M.settings) == "table" then v = M.settings[k] end
    if v == nil then v = MR.DEFAULTS[k] end
    return v
end
function MR.on() return MR.setting("metaRealOnly") ~= false end
function MR.hearTiles() local n = tonumber(MR.setting("metaHearTiles")); if n == nil or n < 0 then n = MR.DEFAULTS.metaHearTiles end return n end

----------------------------------------------------------------------------------------------------------------
-- fake: A-Life's made-up fights (both sides wrap what they run)
----------------------------------------------------------------------------------------------------------------
function MR.isFight(name) return MR.FIGHT[tostring(name or "")] == true end
function MR.installGates()
    local pa = PA()
    local ev = pa and pa.MetaEvents or nil
    local n = 0
    if type(ev) ~= "table" then return 0 end
    if fn(ev, "soundAllowed") and not ev.alcpRealWrapped then
        ev.alcpRealWrapped = true
        local orig = ev.soundAllowed
        ev.soundAllowed = function(name, ...)
            if MR.on() and MR.isFight(name) and not MR.adminPass() then MR.stats.refused = MR.stats.refused + 1; return false end
            return orig(name, ...)
        end
        n = n + 1
    end
    if fn(ev, "ambienceWeightFor") and not ev.alcpRealAmbWrapped then
        ev.alcpRealAmbWrapped = true
        local orig = ev.ambienceWeightFor
        ev.ambienceWeightFor = function(name, ...)
            if MR.on() and MR.isFight(name) then return 0 end
            return orig(name, ...)
        end
        n = n + 1
    end
    return n
end
-- A-Life's admin "Distant gunfire" / meta test buttons (client MetaClient.debugPlay) play as asked: a minute's pass
MR.ADMIN_PASS_MS = 60000
local function nowMs() local t = 0; pcall(function() t = getTimestampMs() end); return tonumber(t) or 0 end
function MR.adminPass() return nowMs() < (tonumber(MR.passUntilMs) or 0) end
function MR.installAdminPass()
    local pa = PA()
    local c = pa and pa.MetaClient or nil
    if not fn(c, "debugPlay") or c.alcpRealWrapped then return 0 end
    c.alcpRealWrapped = true
    local orig = c.debugPlay
    c.debugPlay = function(...)
        MR.passUntilMs = nowMs() + MR.ADMIN_PASS_MS
        return orig(...)
    end
    return 1
end
-- world side: the daily "gunfire" event goes quiet (an unknown kind: A-Life's client plans nothing for it)
MR.QUIET_KIND = "alcp_quiet"
function MR.installDirector()
    local pa = PA()
    local d = pa and pa.MetaDirector or nil
    if not fn(d, "fire") or d.alcpRealWrapped then return 0 end
    d.alcpRealWrapped = true
    local orig = d.fire
    d.fire = function(kind, player, day, hours, admin, ...)
        if kind == "gunfire" and admin ~= true and MR.on() then
            MR.stats.quiet = MR.stats.quiet + 1
            return orig(MR.QUIET_KIND, player, day, hours, admin, ...)
        end
        return orig(kind, player, day, hours, admin, ...)
    end
    return 1
end

----------------------------------------------------------------------------------------------------------------
-- real: a fight settled off screen is heard by whoever is in range
----------------------------------------------------------------------------------------------------------------
local function armed(b)
    local g = type(b) == "table" and type(b.goods) == "table" and b.goods or nil
    return g ~= nil and (tonumber(g.ammo) or 0) > 0
end
local function hash(s)
    s = tostring(s or "")
    local h = 7
    for i = 1, #s do h = (h * 31 + string.byte(s, i)) % 1000003 end
    return h
end
function MR.cueFor(key, guns)
    local bank = guns and MR.GUN_CUES or MR.VOICE_CUES
    return bank[(hash(key) % #bank) + 1]
end
function MR.listeners()
    local list = {}
    pcall(function()
        if ALifeSide.mpServer() then list = ALifeSide.online() or {} else local p = ALifeSide.you(); if p then list = { p } end end
    end)
    return list
end
-- where the emitter goes for a listener at (px, py): the true spot, or EMIT_MAX out on the true bearing
function MR.emitAt(px, py, x, y)
    local dx, dy = x - px, y - py
    local d = math.sqrt(dx * dx + dy * dy)
    if d <= MR.EMIT_MAX or d <= 0 then return math.floor(x), math.floor(y), d end
    local k = MR.EMIT_MAX / d
    return math.floor(px + dx * k), math.floor(py + dy * k), d
end
-- a real fight at (x, y): guns = either side had ammo. Returns how many were told.
function MR.fightAt(x, y, guns, key)
    x, y = tonumber(x), tonumber(y)
    if x == nil or y == nil or not MR.on() then return 0 end
    local reach = MR.hearTiles() * (guns and 1 or 0.5)
    if reach <= 0 then return 0 end
    local name = MR.cueFor(key or (x .. "," .. y), guns)
    local told = 0
    for _, p in ipairs(MR.listeners()) do
        local px, py = nil, nil
        pcall(function() px, py = p:getX(), p:getY() end)
        if px ~= nil then
            local ex, ey, d = MR.emitAt(px, py, x, y)
            if d <= reach then
                ALifeCmd.reply(p, "metaReal", { x = ex, y = ey, name = name, guns = guns == true })
                told = told + 1
            end
        end
    end
    MR.stats.sent = MR.stats.sent + told
    return told
end

-- client side: play it (A-Life's own player, past our fake-fight gate: this one is real)
function MR.play(payload)
    if type(payload) ~= "table" or not MR.FIGHT[tostring(payload.name)] then return false end
    local x, y = tonumber(payload.x), tonumber(payload.y)
    if x == nil or y == nil then return false end
    local pa = PA()
    local policy = pa and pa.AudioPolicy or nil
    local ok = false
    pcall(function()
        local emitter = getWorld():getFreeEmitter(x, y, 0)
        if emitter == nil then return end
        if fn(policy, "playLocal") then
            ok = policy.playLocal(emitter, payload.name, 1) ~= nil
        else
            ok = emitter:playSound(payload.name) ~= nil
        end
    end)
    if ok then MR.stats.heard = MR.stats.heard + 1 end
    return ok
end
ALifeCmd.onClient("metaReal", function(payload) MR.play(payload) end)

-- world side: the off-screen fights of Brain 2
function MR.installBrain()
    local BR = ALifeBrain
    local n = 0
    if type(BR) ~= "table" then return 0 end
    if fn(BR, "warArrive") and not BR.alcpRealWar then
        BR.alcpRealWar = true
        local orig = BR.warArrive
        BR.warArrive = function(run, b, h, ...)
            local before = type(run) == "table" and run.won or nil
            local r = orig(run, b, h, ...)
            pcall(function()
                -- a real outcome now (raid or assault settled by the odds), not a stand-off, a turn back or a siege day
                if type(run) ~= "table" or before ~= nil or run.won == nil or run.fight ~= nil or run.target == "you" then return end
                local o = fn(BR, "base") and BR.base(run.target) or nil
                if o == nil then return end
                MR.fightAt(o.x, o.y, armed(b) or armed(o), "war:" .. tostring(run.id))
            end)
            return r
        end
        n = n + 1
    end
    if fn(BR, "ambushSpring") and not BR.alcpRealAmb then
        BR.alcpRealAmb = true
        local orig = BR.ambushSpring
        BR.ambushSpring = function(a, b, run, h, ...)
            local x, y = nil, nil
            pcall(function() x, y = BR.whereNow(run, h) end)
            local r = orig(a, b, run, h, ...)
            if r == "offscreen" then
                pcall(function()
                    local victim = fn(BR, "home") and BR.home(run.from) or nil
                    MR.fightAt(x or run.x1, y or run.y1, armed(b) or armed(victim), "amb:" .. tostring(a and a.id) .. ":" .. tostring(run.id))
                end)
            end
            return r
        end
        n = n + 1
    end
    return n
end

function MR.install()
    MR.registerSettings()
    local g, d, b = 0, 0, 0
    if ALifeSide.ui() then g = MR.installGates(); MR.installAdminPass() end
    if ALifeSide.world() then
        if g == 0 then MR.installGates() end -- the director's side also asks soundAllowed (MP server: harmless)
        d = MR.installDirector()
        b = MR.installBrain()
    end
    return g, d, b
end
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        local ok, g, d, b = pcall(MR.install)
        if not ok then log("install failed: " .. tostring(g)); return end
        log("ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": made-up fights " .. (MR.on() and "off" or "on")
            .. " (gates " .. tostring(g) .. "/2, director " .. tostring(d) .. ", brain " .. tostring(b) .. "/2), real ones heard to " .. tostring(MR.hearTiles()) .. " tiles")
    end)
end
return MR
