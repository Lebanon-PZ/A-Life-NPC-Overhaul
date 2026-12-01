-- A-Life NPC Overhaul pre-1.0 (Nov 30, Joe: "NPCs too sensitive to yelling"): SHOUT CALM, on A-Life's own noise
-- ladder (ModuleCareful.hearShout, never replaced). A-Life counts every shout near a neutral / wary group as a strike
-- (the shout key, a "!" line, "yell ..."): a told-off line instead of an answer, and the 5th strike in a row turns a
-- wary group hostile. Strikes only reset after 2 quiet minutes, so a chat with a few "!" lines over half an hour
-- added up. Real people mind noise that draws the dead, not a raised voice:
--   1. strikes fade: one per shoutForgiveSec of quiet (A-Life: none fade while you keep talking).
--   2. a typed yell is talk (Joe: yelling is for reaching people farther off and getting attention): A-Life's own
--      design carries it 25 tiles (loudRadius, talk 12), but its noise check ran first and ate it whenever a wary or
--      neutral person was in that range. Within shoutTalkTiles (default = that 25) it is answered, no strike. Only
--      the wordless shout key (and typed yells beyond that) count as noise.
--   3. the dead already on you (shoutDangerTiles): a shout is a call for help, no strike.
--   4. (Joe Nov 30) crouched, a normal line is a whisper: only people within whisperTiles hear it (A-Life's answer
--      range, our hearing / overhearing, who stops to listen). A typed yell while crouched is still a yell.
--      (Chat Plus's old crouch whisper sat in its radio hook, switched off by the A-Life Talk merge.)
-- Server-authoritative (A-Life's ModuleCareful runs on the server / in SP). Settings: shoutCalm, shoutForgiveSec,
-- shoutTalkTiles, shoutDangerTiles.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeLLMTalk/ALifeLLMTalk_Main"

ALifeShoutCalm = ALifeShoutCalm or {}
local P = ALifeShoutCalm
local TAG = "[ALifeShoutCalm]"
P.VERSION = ALifeSide.MOD_VERSION
P.metrics = P.metrics or { faded = 0, talk = 0, danger = 0, passed = 0 }
P.DEFAULTS = {
    shoutCalm = true,       -- the rules below (off = A-Life's noise ladder exactly as it is)
    shoutForgiveSec = 45,   -- one noise strike fades per this many seconds of quiet (0 = A-Life's 2 quiet minutes)
    shoutTalkTiles = 30,    -- a typed yell this far is talk that grabs attention, not noise
    whisperCrouch = true,   -- crouched, a normal line is a whisper
    whisperTiles = 6,       -- ... heard this far (vanilla's sneak whisper, C + Q, is volume 6)
    talkReachSync = true,   -- A-Life answers as far as our hearing reaches: talk talkTiles (15), yell shoutTiles (30) (A-Life: 12 / 25)
    shoutDangerTiles = 8,   -- zombies this close to you: shouting is a call for help, not noise
}
P.ROWS = {
    { "shoutCalm", "Shouting: people mind noise that draws the dead, not a raised voice (off: A-Life's strict noise warnings)" },
    { "shoutForgiveSec", "Shouting: a noise warning fades after this many seconds of quiet", { 0, 20, 45, 90 } },
    { "shoutTalkTiles", "Shouting: a typed yell this far is talk that gets their attention, not noise (tiles)", { 0, 6, 15, 30, 40 } },
    { "whisperCrouch", "Talking: crouched, what you say is a whisper (a yell is still a yell)" },
    { "whisperTiles", "Talking: a whisper is heard this far (tiles)", { 3, 4, 6, 8 } },
    { "talkReachSync", "Talking: people answer as far as the hearing range in sandbox (talk 15, yell 30; off: A-Life's 12 / 25)" },
    { "shoutDangerTiles", "Shouting with the dead this close is a call for help (tiles)", { 0, 5, 8, 12 } },
}
do -- keys in the settings file at LOAD (or they reset on restart)
    local m = ALifeLLMTalk
    if type(m) == "table" then
        m.settings = m.settings or {}
        m.fileKeys = m.fileKeys or {}
        for k, v in pairs(P.DEFAULTS) do
            if m.settings[k] == nil then m.settings[k] = v end
            local have = false
            for _, x in ipairs(m.fileKeys) do if x == k then have = true end end
            if not have then m.fileKeys[#m.fileKeys + 1] = k end
        end
    end
end

local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function log(msg) print(TAG .. " " .. tostring(msg)) end
local function nowMs() if type(getTimestampMs) == "function" then return getTimestampMs() end return 0 end
function P.setting(key)
    local m = ALifeLLMTalk
    local v = nil
    if type(m) == "table" and type(m.settings) == "table" then v = m.settings[key] end
    if v == nil then v = P.DEFAULTS[key] end
    return v
end
local function num(key) return tonumber(P.setting(key)) or P.DEFAULTS[key] or 0 end

-- 1. strikes fade: A-Life's Careful.noise rows { count, atMs } lose one per shoutForgiveSec since the last strike
function P.fade(noise, now)
    local forgive = num("shoutForgiveSec") * 1000
    if type(noise) ~= "table" or forgive <= 0 then return 0 end
    local gone, faded = {}, 0
    for key, e in pairs(noise) do
        if type(e) == "table" and tonumber(e.atMs) and tonumber(e.count) then
            local steps = math.floor((now - e.atMs) / forgive)
            if steps > 0 then
                faded = faded + math.min(steps, e.count)
                e.count = math.max(0, e.count - steps)
                e.atMs = e.atMs + steps * forgive
                if e.count <= 0 then gone[#gone + 1] = key end
            end
        end
    end
    for _, key in ipairs(gone) do noise[key] = nil end
    P.metrics.faded = P.metrics.faded + faded
    return faded
end

local function dist(shell, player)
    local d = nil
    pcall(function() d = math.sqrt((shell:getX() - player:getX()) ^ 2 + (shell:getY() - player:getY()) ^ 2) end)
    return d
end

-- the walking dead near the player (A-Life's people are IsoZombies too: never counted)
function P.deadNear(player, tiles)
    if player == nil or tiles <= 0 then return 0 end
    local n = 0
    pcall(function()
        local px, py, pz = player:getX(), player:getY(), math.floor(player:getZ())
        local zs = getCell():getZombieList()
        local pa = PA()
        for i = 0, math.min(zs:size(), 600) - 1 do
            local zb = zs:get(i)
            if zb ~= nil and not zb:isDead() and math.floor(zb:getZ()) == pz
                    and math.abs(zb:getX() - px) <= tiles and math.abs(zb:getY() - py) <= tiles then
                local person = false
                if pa and fn(pa.Speech, "variable") then
                    local v = pa.Speech.variable(zb, "ALifeUID")
                    person = v ~= nil and tostring(v) ~= ""
                end
                if not person then n = n + 1; if n >= 1 then return end end
            end
        end
    end)
    return n
end

-- why this shout is no noise to them (nil = it is)
function P.excuse(shell, player)
    if P.typingPlayer ~= nil and P.typingPlayer == player then
        local d = dist(shell, player)
        if d ~= nil and d <= num("shoutTalkTiles") then return "talk" end
    end
    if P.deadNear(player, num("shoutDangerTiles")) > 0 then return "danger" end
    return nil
end

function P.wrapHearShout(Careful)
    local orig = Careful.hearShout
    Careful.hearShout = function(actor, shell, player, now, ...)
        if P.setting("shoutCalm") == false then return orig(actor, shell, player, now, ...) end
        local t = tonumber(now) or nowMs()
        pcall(P.fade, Careful.noise, t)
        if shell ~= nil and player ~= nil then
            local ok, why = pcall(P.excuse, shell, player)
            if ok and why ~= nil then
                P.metrics[why] = (P.metrics[why] or 0) + 1
                return false -- not handled: no strike, no telling-off, the line gets its answer
            end
        end
        P.metrics.passed = P.metrics.passed + 1
        return orig(actor, shell, player, now, ...)
    end
end

-- Joe Nov 30: talk 15, yell 30. A-Life's own answer range (Talk.settings listenRadius 12 / loudRadius 25) follows
-- our hearing range (talkTiles / shoutTiles), set before each typed line. A value someone else set for the moment
-- (the radio's whisper narrows listenRadius around its call) is left alone: only A-Life's default or our last one moves.
P.synced = P.synced or {}
function P.syncReach(Talk)
    local st = type(Talk) == "table" and Talk.settings or nil
    if type(st) ~= "table" or P.setting("talkReachSync") == false then return end
    local m = ALifeLLMTalk
    local talk = tonumber(type(m) == "table" and type(m.settings) == "table" and m.settings.talkTiles or nil)
    local yell = tonumber(type(m) == "table" and type(m.settings) == "table" and m.settings.shoutTiles or nil)
    if talk and (st.listenRadius == 12 or st.listenRadius == P.synced.listen) then st.listenRadius = talk; P.synced.listen = talk end
    if yell and (st.loudRadius == 25 or st.loudRadius == P.synced.loud) then st.loudRadius = yell; P.synced.loud = yell end
end

-- crouched + not yelling = a whisper: its reach, or nil for a normal line
function P.whisperTiles(player, loud)
    if loud == true or player == nil or P.setting("whisperCrouch") == false then return nil end
    local ok, s = pcall(function() return player:isSneaking() end)
    if not ok or s ~= true then return nil end
    return num("whisperTiles")
end
if type(ALifeLLMTalk) == "table" then ALifeLLMTalk.whisperTilesFor = P.whisperTiles end
P.metrics.whispers = P.metrics.whispers or 0

-- who is typing a line right now (A-Life's Talk.onPlayerText runs hearShout inside it, synchronously)
function P.wrapTalk(Talk)
    local orig = Talk.onPlayerText
    Talk.onPlayerText = function(player, text, loud, ...)
        local prev = P.typingPlayer
        P.typingPlayer = player
        pcall(P.syncReach, Talk)
        local w = P.whisperTiles(player, loud)
        local st = type(Talk.settings) == "table" and Talk.settings or nil
        local normal = st and st.listenRadius or nil
        if w ~= nil and st ~= nil and tonumber(normal) and w < normal then st.listenRadius = w; P.metrics.whispers = P.metrics.whispers + 1 end
        local ok, a, b, c, d = pcall(orig, player, text, loud, ...)
        if st ~= nil and normal ~= nil then st.listenRadius = normal end
        P.typingPlayer = prev
        if not ok then error(a, 0) end
        return a, b, c, d
    end
end

function P.install()
    local pa = PA()
    local Careful, Talk = pa and pa.ModuleCareful, pa and pa.Talk
    local n = 0
    if fn(Careful, "hearShout") and Careful.hearShout ~= P.wrappedHear then
        P.wrapHearShout(Careful); P.wrappedHear = Careful.hearShout; n = n + 1
    elseif P.wrappedHear ~= nil then n = n + 1 end
    if fn(Talk, "onPlayerText") and Talk.onPlayerText ~= P.wrappedTalk then
        P.wrapTalk(Talk); P.wrappedTalk = Talk.onPlayerText; n = n + 1
    elseif P.wrappedTalk ~= nil then n = n + 1 end
    pcall(P.syncReach, Talk)
    local m = ALifeLLMTalk
    if type(m) == "table" and type(m.settingRows) == "table" then
        local have = {}
        for _, r in ipairs(m.settingRows) do have[r[1]] = true end
        for _, r in ipairs(P.ROWS) do if not have[r[1]] then m.settingRows[#m.settingRows + 1] = r end end
    end
    if type(m) == "table" then
        m.settingCatOf = m.settingCatOf or {}
        for k in pairs(P.DEFAULTS) do if m.settingCatOf[k] == nil then m.settingCatOf[k] = "Groups, trade and the world" end end
    end
    log("ready v" .. tostring(P.VERSION) .. ": " .. n .. "/2 hooks; crouched whisper " .. (P.setting("whisperCrouch") == false and "off" or (num("whisperTiles") .. " tiles")) .. "; noise ladder + typed lines; strikes fade every "
        .. num("shoutForgiveSec") .. " s, typed yells are talk within " .. num("shoutTalkTiles") .. " tiles, call for help with the dead within "
        .. num("shoutDangerTiles") .. "; A-Life answers to " .. tostring(Talk and Talk.settings and Talk.settings.listenRadius) .. " / "
        .. tostring(Talk and Talk.settings and Talk.settings.loudRadius) .. " tiles" .. (P.setting("shoutCalm") == false and " (OFF)" or ""))
    return n
end
if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() local ok, e = pcall(P.install); if not ok then log("install failed: " .. tostring(e)) end end) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(function() pcall(P.install) end) end
end
return P
