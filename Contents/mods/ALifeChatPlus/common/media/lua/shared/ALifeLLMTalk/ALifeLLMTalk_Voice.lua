-- A-Life Talk 0.5.0: optional voice (all the audio work happens in the bridge; nothing here needs it).
--   * Push-to-talk: hold the voice key in game (default: the ` key, change "pttKey" in the settings file) - the game
--     writes Zomboid/Lua/alifetalk_ptt.txt ("down"/"up"), the bridge records your microphone meanwhile, transcribes it
--     with faster-whisper and pushes the text back; it is said through A-Life's own chat path (TalkInput.say), exactly
--     as if you had typed it. The bridge can also use its own global hotkey (--ptt-key) instead.
--   * NPC voices: the bridge speaks NPC lines with Piper, one stable voice per NPC picked by sex and age (sent here as
--     req.voice). The game itself cannot play generated audio, so the bridge plays it on your speakers.
-- With the bridge started without --voice, the key just does nothing.
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("ui", "ALifeLLMTalk_Voice") -- pre-1.0 MP: one side switch (docs/PLAN-MP.md)
require "ALifeLLMTalk/ALifeLLMTalk_Main"
require "ALifeNPCOverhaul/ALifeVoiceCast" -- pre-1.0: locked NPC voices
if type(ALifeLLMTalk) == "table" then ALifeLLMTalk._file = "Voice"; if ALifeLLMTalk.fileBegin then ALifeLLMTalk.fileBegin("Voice") end end -- 0.5.1.6 perf label

local M = ALifeLLMTalk
if type(M) ~= "table" then return end
local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function log(msg) M.log(msg) end
local function nowMs() return M.nowMs() end

M.voiceState = { down = false, at = 0, heardAt = 0 }

local function writePtt(state)
    pcall(function()
        local w = getFileWriter("alifetalk_ptt.txt", true, false)
        w:write(state .. " " .. tostring(nowMs()) .. "\n")
        w:close()
    end)
end
-- pre-1.0 Linux (docs/PLAN-LINUX-P2.md): there is no global key hook, so the GAME reads the AI tab's talk key and
-- writes alifetalk_ptt.txt; the Linux helper's speech to text (bridge/alifeai_stt.py) listens while it says "down".
-- Only when the helper's status says ptt=game (the Windows helper hooks the key itself and never says so).
-- Key names: org.lwjglx.input.Keyboard (javap, 42.21). Mouse: isMouseButtonDown(n) -> zombie.input.Mouse.isButtonDown,
-- 2 = middle, 3/4 = the side buttons (GLFW order; unverified on every mouse, guarded).
M.PTT_KEYS = { capslock = "KEY_CAPITAL", rightctrl = "KEY_RCONTROL", rightalt = "KEY_RMENU", leftalt = "KEY_LMENU",
    scrolllock = "KEY_SCROLL", pause = "KEY_PAUSE", backtick = "KEY_GRAVE", tab = "KEY_TAB", insert = "KEY_INSERT",
    home = "KEY_HOME", ["end"] = "KEY_END", pageup = "KEY_PRIOR", pagedown = "KEY_NEXT" }
M.PTT_MOUSE = { middlemouse = 2, mouse4 = 3, mouse5 = 4 }
local gp, gpAt = nil, -1e18
-- { key = code } / { mouse = n } / false (the helper doesn't want the game to read the key)
function M.gamePtt()
    local now = nowMs()
    if now - gpAt < 3000 and gp ~= nil then return gp end
    gpAt = now
    gp = false
    local A = ALifeAISetup
    if type(A) ~= "table" or type(A.readKV) ~= "function" then return gp end
    local st = A.readKV("alifeai_status.txt")
    local t = st and tonumber(st.t) or nil
    if st == nil or st.ptt ~= "game" or t == nil or math.abs(now - t) > 20000 then return gp end
    local word = "capslock"
    pcall(function() local s = A.readSetup(); if s.ptt then word = string.lower(string.gsub(tostring(s.ptt), "[^%w]", "")) end end)
    if M.PTT_MOUSE[word] then gp = { mouse = M.PTT_MOUSE[word], word = word }; return gp end
    local name = M.PTT_KEYS[word]
    if name == nil and string.match(word, "^f%d%d?$") then name = "KEY_" .. string.upper(word) end
    if name == nil and string.match(word, "^%w$") then name = "KEY_" .. string.upper(word) end
    local code = name and type(Keyboard) == "table" and tonumber(Keyboard[name]) or nil
    gp = { key = code or (type(Keyboard) == "table" and Keyboard.KEY_CAPITAL) or 58, word = word,
        typed = string.match(word, "^%w$") ~= nil or word == "backtick" }
    return gp
end
function M.pttKey()
    local g = M.gamePtt()
    if g and g.key then return g.key end
    local k = M.settings.pttKey
    if type(k) == "number" then return k end
    if type(k) == "string" and type(Keyboard) == "table" and type(Keyboard[k]) == "number" then return Keyboard[k] end
    return type(Keyboard) == "table" and Keyboard.KEY_GRAVE or 41
end
local function typing()
    -- don't trigger while a text box (chat, A-Life talk box) has focus
    local ok, busy = pcall(function()
        return type(ISChat) == "table" and ISChat.instance ~= nil and ISChat.instance.focused == true
    end)
    if ok and busy then return true end
    local input = PA() and PA().TalkInput
    if input and input.box and type(input.box.isVisible) == "function" then
        local okV, vis = pcall(function() return input.box:isVisible() end)
        if okV and vis then return true end
    end
    return false
end
function M.onPttDown(key)
    if M.settings.voice == false or key ~= M.pttKey() or M.voiceState.down then return end
    -- a key you type with (a letter, `) doesn't listen while a text box is open; Caps Lock, F-keys, Ctrl/Alt always do
    local g = M.gamePtt()
    if (not g or g.typed) and typing() then return end
    M.voiceState.down, M.voiceState.at = true, nowMs()
    writePtt("down")
    local p = ALifeSide.you()
    if p then pcall(function() p:setHaloNote("Listening...", 120, 200, 140, 120) end) end
end
function M.onPttUp(key)
    if key ~= M.pttKey() or not M.voiceState.down then return end
    M.voiceState.down = false
    writePtt("up")
end

-- bridge -> game: the transcript ("voice" push: time ms || text)
M.pushHandlers = M.pushHandlers or {}
M.pushHandlers.voice = function(uid, rest)
    local ts, text = string.match(rest or "", "^(%d+)||(.*)$")
    ts = tonumber(ts)
    if ts == nil or text == nil or text == "" then return end
    if math.abs(nowMs() - ts) > 30000 then return end -- old line from an earlier session
    M.voiceState.heardAt = nowMs()
    local input = PA() and PA().TalkInput
    log("voice: \"" .. text .. "\"")
    if input and type(input.say) == "function" then
        pcall(input.say, text, false)
    else
        local p = ALifeSide.you()
        if p then pcall(function() p:Say(text) end) end
        local talk = PA() and PA().Talk
        if talk and type(talk.onPlayerText) == "function" then pcall(talk.onPlayerText, p, text, false) end
    end
end

-- which voice the bridge should use for this NPC
table.insert(M.requestExtras, function(req, player, listener, now)
    if M.settings.voice == false or not (listener and listener.record) then return end
    local age = M.ageOf and M.ageOf(listener.record.uid) or nil
    req.voice = { age = age, sex = req.npc and req.npc.sex or nil }
    -- pre-1.0: the NPC's locked voice (ALifeVoiceCast: picked once, never re-picked) + volume from distance
    if type(ALifeVoiceCast) == "table" and type(ALifeVoiceCast.forRequest) == "function" then
        local d = tonumber(listener.d2) and math.sqrt(listener.d2) or nil
        if d == nil and player and listener.shell then
            pcall(function() d = math.sqrt((player:getX() - listener.shell:getX()) ^ 2 + (player:getY() - listener.shell:getY()) ^ 2) end)
        end
        local ok, v = pcall(ALifeVoiceCast.forRequest, listener.record.uid, d)
        if ok and type(v) == "table" then for k, x in pairs(v) do req.voice[k] = x end end
    end
end)

-- pre-1.0 NPC voices, "voice follows the line": the game voices each line as it is drawn (ALifeVoiceBubble, client).
-- Requests then say voiceByGame = true and the bridge stops voicing its own raw replies (radio/walkie/bulletin still do).
-- MP server: the clients draw (and voice) the lines, so the flag goes out when the setting is on.
function M.voiceByGame()
    if M.settings.voiceFollowsLine == false then return false end
    if type(ALifeSide) == "table" and ALifeSide.mpServer() then return true end
    return type(ALifeVoiceBubble) == "table" and type(ALifeVoiceBubble.follows) == "function" and ALifeVoiceBubble.follows() == true
end
-- how the NPC feels right now (HD voices: mild emotion), kept from the last request about them
M.voiceMood = M.voiceMood or {}
function M.voiceMoodNote(req)
    local uid = type(req) == "table" and req.uid or nil
    if uid == nil then return end
    local ps = type(req.psyche) == "table" and req.psyche or {}
    local npc = type(req.npc) == "table" and req.npc or {}
    local parts = {}
    if type(ps.mood) == "string" and ps.mood ~= "" then parts[#parts + 1] = ps.mood end
    if type(npc.mood) == "string" and npc.mood ~= "" then parts[#parts + 1] = npc.mood end
    if npc.scared then parts[#parts + 1] = "afraid" end
    if npc.hurt then parts[#parts + 1] = "hurt" end
    local loss = type(req.loss) == "table" and tonumber(req.loss.n) ~= nil and tonumber(req.loss.n) > 0 or false
    M.voiceMood[tostring(uid)] = { mood = table.concat(parts, " "), loss = loss, at = nowMs() }
end

if M.settings.voice == nil then M.settings.voice = true end
if M.settings.pttKey == nil then M.settings.pttKey = "KEY_GRAVE" end
if type(M.fileKeys) == "table" then
    for _, k in ipairs({ "voice", "pttKey" }) do
        local have = false
        for _, x in ipairs(M.fileKeys) do if x == k then have = true end end
        if not have then M.fileKeys[#M.fileKeys + 1] = k end
    end
end
-- a mouse button as the talk key (Linux helper): polled, since mouse buttons don't fire key events
local mouseTick = 0
function M.pttMouseTick()
    mouseTick = mouseTick + 1
    if mouseTick < 2 then return end
    mouseTick = 0
    local g = M.gamePtt()
    if not (g and g.mouse) or M.settings.voice == false or type(isMouseButtonDown) ~= "function" then return end
    local ok, down = pcall(isMouseButtonDown, g.mouse)
    down = ok and down == true
    if down and not M.voiceState.down then
        M.voiceState.down, M.voiceState.at = true, nowMs()
        writePtt("down")
        local p = ALifeSide.you()
        if p then pcall(function() p:setHaloNote("Listening...", 120, 200, 140, 120) end) end
    elseif not down and M.voiceState.down then
        M.voiceState.down = false
        writePtt("up")
    end
end
if type(Events) == "table" then
    if Events.OnKeyStartPressed then Events.OnKeyStartPressed.Add(function(k) pcall(M.onPttDown, k) end) end
    if Events.OnKeyPressed then ALifeHealth.add(Events.OnKeyPressed, "ALifeLLMTalk_Voice", function(k) pcall(M.onPttUp, k) end) end
    if Events.OnTick then ALifeHealth.add(Events.OnTick, "ALifeLLMTalk_VoiceMouse", function() pcall(M.pttMouseTick) end) end
end
return M
