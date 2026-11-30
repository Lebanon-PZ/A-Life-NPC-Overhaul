-- A-Life NPC Overhaul pre-1.0: NPC VOICES - the voice says exactly the line on screen (docs/PLAN-VOICE.md, "Voice follows
-- the line"). Before, the bridge voiced the AI's raw line the moment it was made, so what you heard and what you read
-- drifted apart: the game cuts / garbles a line by distance (earshot), drops late or stale replies, swaps in A-Life's own
-- answer, caps overhead text (plainBubbles: 3 lines a 6 s), changes words (A-Life's gendered words, injury lines), and
-- A-Life's own lines were never voiced at all.
-- Now: the line is voiced at the moment it is DRAWN (ALifeTalk_Bubbles' Speech.display wrapper, A-Life's Speech.sayLine),
-- with the drawn text. Each voiced line gets an id; the game writes it to Zomboid\Lua\alifetalk_voice_lines.txt, the
-- bridge speaks it and pushes back "spoke" = uid || start ms || length ms || id. With that id:
--   * A-Life bubble cards (plainBubbles off): the bubble of THAT line ends voiceBubbleLingerMs after its voice stops
--     (never shorter than voiceBubbleMinMs), pages turn with the voice. No more guessing by time window (that fitted the
--     wrong bubble and cut lines short).
--   * HD voices: the line's text (bubble card or plain overhead text) waits for its voice to start, voiceBubbleWaitHdMaxMs
--     at most. Only lines that are voiced and not background chatter wait.
-- Requests carry voiceByGame = true, so the bridge stops voicing lines itself (radio, walkie and bulletins still do:
-- those are not drawn over anyone). Old bridge: it ignores the flag and keeps voicing itself; nothing reads our file.
-- Client only (lines are drawn here; the voice plays on this PC).
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("ui", "ALifeVoiceBubble") -- pre-1.0 MP: one side switch
require "ALifeLLMTalk/ALifeLLMTalk_Main"
local M = ALifeLLMTalk
ALifeVoiceBubble = ALifeVoiceBubble or {}
local V = ALifeVoiceBubble
V.VERSION = ALifeSide.MOD_VERSION
V.LINES_FILE = "alifetalk_voice_lines.txt"
V.seq = V.seq or 0
V.metrics = V.metrics or { pushes = 0, fitted = 0, voiced = 0, skipped = 0, waited = 0 }
V.DEFAULTS = {
    voiceFollowsLine = true,    -- the voice says exactly the line on screen (off: the bridge voices AI lines itself)
    voiceBubbleFit = true,      -- bubble time follows the voice
    voiceBubbleLingerMs = 1200, -- the bubble stays this long after the voice stops
    voiceBubbleMinMs = 2200,    -- never shorter than this (time to read it)
    voicePushPollMs = 400,      -- how often the voice news is read while NPC voices are on
    voicePushFastMs = 100,      -- ...and while a line waits for its voice
    voiceBubbleWaitHd = true,   -- HD voices: a line's text shows when its voice starts (not before it)
    voiceBubbleWaitHdMaxMs = 1500, -- ...but never waits longer than this (voice slow, dropped or off)
    voicePain = false,          -- pain barks ("Argh!") get a voice too
    voiceAnswerMs = 6000,       -- an NPC line this soon after you spoke counts as an answer (voiced before chatter)
    voiceSameLineMs = 4000,     -- the same words from the same NPC this soon after = not voiced again
    voiceLinesKept = 12,        -- lines kept in the voice file for the bridge
}
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function nowMs() local ok, v = pcall(getTimestampMs); return ok and type(v) == "number" and v or 0 end
function V.setting(k)
    local v = nil
    if type(M) == "table" and type(M.settings) == "table" then v = M.settings[k] end
    if v == nil then v = V.DEFAULTS[k] end
    return v
end
if type(M) == "table" and type(M.settings) == "table" then
    M.fileKeys = M.fileKeys or {}
    for k, v in pairs(V.DEFAULTS) do
        if M.settings[k] == nil then M.settings[k] = v end
        local have = false
        for _, x in ipairs(M.fileKeys) do if x == k then have = true end end
        if not have then M.fileKeys[#M.fileKeys + 1] = k end
    end
end
local function num(k, d) return tonumber(V.setting(k)) or d end

-- the game draws lines through our hooks and NPC voices are on -> the game says what gets voiced
function V.follows()
    if V.setting("voiceFollowsLine") == false then return false end
    return (type(ALifeBubbles) == "table" and ALifeBubbles.installed == true) or V.sayLineWrapped == true
end

----------------------------------------------------------------------------------------------------------------
-- which kind of line (the bridge's names: its queue order + which engine)
----------------------------------------------------------------------------------------------------------------
V.SELF = { radio = true, walkie = true, bulletin = true } -- the bridge voices these itself (not drawn over anyone)
V.KEEP = { reply = "reply", gift = "gift", death = "death", speak = "speak", ambient = "ambient", chime = "chime",
    banter = "banter" }
V.modeNow = nil -- set while one of our finishes draws its line
function V.kindFor(kind, now)
    if kind == "pain" then return V.setting("voicePain") == true and "react" or nil end
    if kind == "final" then return "death" end
    if kind == "ambient" then return "ambient" end
    local m = V.modeNow
    if m ~= nil then
        if V.SELF[m] then return nil end
        return V.KEEP[m] or "react"
    end
    if now - (tonumber(type(M) == "table" and M.lastPlayerLineAt or nil) or -1e12) < num("voiceAnswerMs", 6000) then return "react" end
    return "chime" -- A-Life talking on its own: background (one at a time, dropped when late)
end
V.BACKGROUND = { ambient = true, chime = true, banter = true }

----------------------------------------------------------------------------------------------------------------
-- a line being drawn: begin (before it is drawn) -> commit (it was drawn: voice it) or cancel
----------------------------------------------------------------------------------------------------------------
V.lines = V.lines or {}   -- id -> { uid, text, kind, shell, at, entries = { bubble entries }, draw = fn, drawBy }
V.lastBy = V.lastBy or {} -- uid -> { norm, at }
V.out = V.out or {}       -- encoded rows in the file
V.n = V.n or 0
V.waiting = 0
V.lastSentAt = -1e12
do -- this game session's tag (small number: Kahlua prints big ones badly)
    local s = 0
    pcall(function() s = math.floor((tonumber(getTimestamp()) or 0) % 1000000) end)
    if s == 0 and type(ZombRand) == "function" then pcall(function() s = ZombRand(1, 999999) end) end
    V.session = V.session or tostring(s)
end
local function norm(t) return string.lower((string.gsub(tostring(t or ""), "[%s%p]+", " "))) end
local function isPlayer(o)
    local ok, yes = pcall(function() return instanceof(o, "IsoPlayer") end)
    return ok and yes == true
end
function V.uidOf(shell, uid)
    if uid ~= nil and tostring(uid) ~= "" and tostring(uid) ~= "nil" then return tostring(uid) end
    local u = nil
    pcall(function() u = ProjectALife.Speech.variable(shell, "ALifeUID") end)
    if u == nil or tostring(u) == "" then return nil end
    return tostring(u)
end
function V.begin(shell, text, kind, uid)
    if not V.follows() or shell == nil or type(text) ~= "string" then return nil end
    local now = nowMs()
    if not V.voiceOn(now) then return nil end
    uid = V.uidOf(shell, uid)
    if uid == nil or isPlayer(shell) then return nil end
    local say = string.gsub(string.gsub(text, "^%s+", ""), "%s+$", "")
    if not string.find(say, "%w") then return nil end -- "...", "?!": nothing to say
    local bk = V.kindFor(kind, now)
    if bk == nil then V.metrics.skipped = V.metrics.skipped + 1; return nil end
    local key = norm(say)
    local last = V.lastBy[uid]
    if last ~= nil and last.norm == key and now - last.at < num("voiceSameLineMs", 4000) then return nil end
    V.n = V.n + 1
    local L = { id = V.n, uid = uid, text = say, norm = key, kind = bk, shell = shell, at = now, entries = {},
        tone = V.toneNow, gesture = V.gestureNow }
    V.lines[L.id] = L
    return L.id
end
function V.cancel(id) if id ~= nil then V.lines[id] = nil end end
-- this line's text waits for its voice (HD only: Piper starts at once)
function V.waits(id)
    local L = id and V.lines[id] or nil
    if L == nil or L.sent or not V.hdOn or V.setting("voiceBubbleWaitHd") == false then return false end
    return not V.BACKGROUND[L.kind]
end
-- plain overhead text (ALifeTalk_Bubbles): drawn now, or when its voice starts
function V.later(id, draw)
    local L = id and V.lines[id] or nil
    if L == nil or type(draw) ~= "function" or not V.waits(id) then return false end
    L.draw, L.drawBy = draw, nowMs() + num("voiceBubbleWaitHdMaxMs", 1500)
    V.waiting = V.waiting + 1
    V.metrics.waited = V.metrics.waited + 1
    return true
end
-- a held bubble whose line gets no voice after all: shown now
function V.unhold(L)
    local wait = num("voiceBubbleWaitHdMaxMs", 1500)
    for _, e in ipairs(L.entries or {}) do
        if e.voiceHeld then e.voiceHeld = nil; e.startMs, e.endMs = e.startMs - wait, e.endMs - wait end
    end
end
function V.drawNow(L)
    local d = L.draw
    if d == nil then return end
    L.draw = nil
    V.waiting = math.max(0, V.waiting - 1)
    pcall(d)
end
function V.vzFor(L)
    local vz = {}
    local d, floors = nil, 0
    pcall(function()
        local p = ALifeSide.you()
        if p ~= nil then d = math.sqrt((p:getX() - L.shell:getX()) ^ 2 + (p:getY() - L.shell:getY()) ^ 2) end
        if p ~= nil then floors = math.floor(p:getZ()) - math.floor(L.shell:getZ()) end
    end)
    if type(ALifeVoiceCast) == "table" and fn(ALifeVoiceCast, "forRequest") then
        local ok, v = pcall(ALifeVoiceCast.forRequest, L.uid, d, floors)
        if ok and type(v) == "table" then for k, x in pairs(v) do vz[k] = x end end
    end
    pcall(function() if fn(M, "personaOf") then local row = M.personaOf(L.uid); if type(row) == "table" then vz.sex = row.sex end end end)
    pcall(function() if fn(M, "ageOf") then vz.age = tonumber(M.ageOf(L.uid)) end end)
    if L.tone ~= nil then vz.tone = tostring(L.tone) end
    if L.gesture ~= nil then vz.gesture = tostring(L.gesture) end
    local h = type(M) == "table" and type(M.voiceMood) == "table" and M.voiceMood[L.uid] or nil
    if type(h) == "table" and nowMs() - (h.at or 0) < 120000 then vz.mood, vz.loss = h.mood, h.loss end
    vz.line = L.id
    return vz
end
function V.commit(id)
    local L = id and V.lines[id] or nil
    if L == nil or L.sent then return false end
    L.sent = true
    local now = nowMs()
    V.lastBy[L.uid] = { norm = L.norm, at = now }
    local vz = V.vzFor(L)
    if tonumber(vz.vol) ~= nil and tonumber(vz.vol) <= 0.02 then -- too far to hear: no voice, text shows now
        V.drawNow(L)
        V.unhold(L)
        V.lines[id] = nil
        return false
    end
    local row = { s = V.session, n = L.id, uid = L.uid, kind = L.kind, text = L.text, vz = vz }
    local ok, enc = pcall(M.jsonEncode, row)
    if not ok or type(enc) ~= "string" then V.drawNow(L); V.unhold(L); return false end
    V.out[#V.out + 1] = enc
    local keep = math.max(1, math.floor(num("voiceLinesKept", 12)))
    while #V.out > keep do table.remove(V.out, 1) end
    if fn(M, "writeFile") then M.writeFile(V.LINES_FILE, table.concat(V.out, "\n") .. "\n") end
    V.lastSentAt = now
    V.metrics.voiced = V.metrics.voiced + 1
    return true
end
-- drawn in one go (no bubble entry to tag): begin + commit
function V.lineShown(shell, text, kind, uid)
    local id = V.begin(shell, text, kind, uid)
    if id ~= nil then V.commit(id) end
    return id
end

----------------------------------------------------------------------------------------------------------------
-- A-Life bubble cards: tag the entries built for a voiced line, hold them (HD), fit them to the voice
----------------------------------------------------------------------------------------------------------------
V.current = nil -- the line id while its bubble is being built
-- one bubble entry (A-Life's: startMs, endMs, totalMs, pageMs[], pageCount) -> fitted to the voice
function V.fit(e, s)
    if type(e) ~= "table" or type(s) ~= "table" or tonumber(e.startMs) == nil or tonumber(e.totalMs) == nil then return false end
    local want = (s.start - e.startMs) + s.ms + num("voiceBubbleLingerMs", 1200)
    want = math.max(want, num("voiceBubbleMinMs", 2200))
    want = math.min(want, 60000)
    if math.abs(want - e.totalMs) < 50 then return false end
    if type(e.pageMs) == "table" and e.totalMs > 0 then
        local k = want / e.totalMs
        for i = 1, (e.pageCount or #e.pageMs) do if tonumber(e.pageMs[i]) then e.pageMs[i] = e.pageMs[i] * k end end
    end
    e.totalMs = want
    e.endMs = e.startMs + want
    V.metrics.fitted = V.metrics.fitted + 1
    return true
end
-- A-Life draws nothing while now < startMs (Layout.fade returns 0): a held bubble is built as usual, its start moved
function V.hold(e, id)
    if type(e) ~= "table" or tonumber(e.startMs) == nil or tonumber(e.endMs) == nil or not V.waits(id) then return false end
    local wait = num("voiceBubbleWaitHdMaxMs", 1500)
    e.startMs, e.endMs = e.startMs + wait, e.endMs + wait
    e.voiceHeld = true
    return true
end
function V.release(e, start)
    if not e.voiceHeld then return false end
    e.voiceHeld = nil
    local d = tonumber(start) - e.startMs
    if d > 0 or math.abs(d) > 20000 then return false end -- voice later than the hold: the bubble shows on its own
    e.startMs, e.endMs = e.startMs + d, e.endMs + d
    return true
end
function V.wrapBuild()
    local B = type(ProjectALife) == "table" and ProjectALife.SpeechBubbles or nil
    if not fn(B, "build") or B.build == V._wrapped then return false end
    local orig = B.build
    V._wrapped = function(...)
        local e = orig(...)
        local id = V.current
        if type(e) == "table" and id ~= nil and V.lines[id] ~= nil then
            e.voiceLine = id
            local L = V.lines[id]
            L.entries[#L.entries + 1] = e
            pcall(V.hold, e, id)
        end
        return e
    end
    B.build = V._wrapped
    return true
end
-- A-Life's Speech.sayLine draws without Speech.display (its own lines)
function V.wrapSayLine()
    local S = type(ProjectALife) == "table" and ProjectALife.Speech or nil
    if not fn(S, "sayLine") or S.sayLine == V._sayLine then return V.sayLineWrapped == true end
    local orig = S.sayLine
    V._sayLine = function(shell, text, kind)
        local id = V.begin(shell, text, kind, nil)
        local old = V.current
        V.current = id
        local ok, res = pcall(orig, shell, text, kind)
        V.current = old
        if ok and res == true and id ~= nil then V.commit(id) else V.cancel(id) end
        if not ok then error(res, 0) end
        return res
    end
    S.sayLine = V._sayLine
    V.sayLineWrapped = true
    return true
end

----------------------------------------------------------------------------------------------------------------
-- our finishes tell which kind of line is being drawn (+ the AI's tone for HD emotion)
----------------------------------------------------------------------------------------------------------------
function V.during(mode, r, f, ...)
    local oldM, oldT, oldG = V.modeNow, V.toneNow, V.gestureNow
    V.modeNow = mode
    if type(r) == "table" then V.toneNow, V.gestureNow = r.tone, r.gesture end
    local ok, a, b = pcall(f, ...)
    V.modeNow, V.toneNow, V.gestureNow = oldM, oldT, oldG
    if not ok then error(a, 0) end
    return a, b
end
function V.wrapModes()
    if type(M) ~= "table" then return 0 end
    local n = 0
    local function wrap(name, modeOf)
        local orig = M[name]
        if type(orig) ~= "function" or (V._wrappedFns and V._wrappedFns[name] == orig) then return end
        local w = function(a, r, ...) return V.during(modeOf(a), r, orig, a, r, ...) end
        M[name] = w
        V._wrappedFns = V._wrappedFns or {}
        V._wrappedFns[name] = w
        n = n + 1
    end
    wrap("finish", function(p) return type(p) == "table" and p.mode or "reply" end)
    wrap("finishChime", function(job) return type(job) == "table" and job.mode or "chime" end)
    wrap("fallback", function() return "reply" end) -- A-Life's own answer / the thinking line, when the AI is slow
    if type(M.eventModes) == "table" then
        for mode, em in pairs(M.eventModes) do
            if type(em) == "table" and type(em.finish) == "function" and not em.voiceWrapped then
                local orig = em.finish
                em.finish = function(p, r, ...) return V.during(mode, r, orig, p, r, ...) end
                em.voiceWrapped = true
                n = n + 1
            end
        end
    end
    return n
end

----------------------------------------------------------------------------------------------------------------
-- bridge -> game: "seq|spoke|uid|start||ms||line"
----------------------------------------------------------------------------------------------------------------
function V.onPush(uid, rest)
    local st, ms, ln = string.match(tostring(rest or ""), "^(%d+)||(%d+)||(%d+)")
    if st == nil then st, ms = string.match(tostring(rest or ""), "^(%d+)||(%d+)") end
    st, ms, ln = tonumber(st), tonumber(ms), tonumber(ln)
    if uid == nil or uid == "" or st == nil or ms == nil then return false end
    if math.abs(nowMs() - st) > 30000 then return false end -- an old line from an earlier session
    V.metrics.pushes = V.metrics.pushes + 1
    local L = ln and V.lines[ln] or nil
    if L == nil or L.uid ~= uid then return false end -- no id (radio, old bridge) or not ours: no bubble to touch
    V.drawNow(L) -- plain overhead text waiting for this voice: now
    local s = { start = st, ms = ms }
    for _, e in ipairs(L.entries) do
        pcall(V.release, e, st)
        if V.setting("voiceBubbleFit") ~= false then pcall(V.fit, e, s) end
    end
    return true
end
function V.read()
    if type(getFileReader) ~= "function" then return end
    local ok, r = pcall(getFileReader, "alifetalk_push.txt", false)
    if not ok or r == nil then return end
    pcall(function()
        local line = r:readLine()
        while line ~= nil do
            local seq, kind, uid, rest = string.match(tostring(line), "^(%d+)|([%w_]+)|([^|]*)|(.*)$")
            seq = tonumber(seq)
            if seq and kind == "spoke" and seq > V.seq then V.seq = seq; V.onPush(uid, rest) end
            line = r:readLine()
        end
    end)
    pcall(function() r:close() end)
end
-- NPC voices on? (helper status: npc_voice=on). Checked every few seconds, not every poll.
V.onAt, V.on = -1e12, false
function V.voiceOn(now)
    if now - V.onAt < 5000 then return V.on end
    V.onAt = now
    V.on = false
    pcall(function()
        local r = getFileReader("alifeai_status.txt", false)
        if r == nil then return end
        local line = r:readLine()
        V.hdOn = false
        while line ~= nil do
            if tostring(line) == "npc_voice=on" then V.on = true end
            if tostring(line) == "hd_voice=on" then V.hdOn = true end
            line = r:readLine()
        end
        r:close()
    end)
    return V.on
end
-- waiting text whose voice never came: shown at its deadline; old lines forgotten
function V.due(now)
    if V.waiting > 0 then
        for _, L in pairs(V.lines) do
            if L.draw ~= nil and now >= (L.drawBy or 0) then V.drawNow(L) end
        end
    end
    if now - (V.prunedAt or 0) < 2000 then return end
    V.prunedAt = now
    for id, L in pairs(V.lines) do
        if now - L.at > 60000 then V.drawNow(L); V.lines[id] = nil end
    end
end
V.lastAt = 0
function V.tick()
    local now = nowMs()
    V.due(now)
    local fast = V.waiting > 0 or now - V.lastSentAt < 15000
    if now - V.lastAt < (fast and num("voicePushFastMs", 100) or num("voicePushPollMs", 400)) then return end
    V.lastAt = now
    if not V.voiceOn(now) then return end
    if now - (V.installAt or -1e12) > 10000 then V.installAt = now; pcall(V.install) end -- modes registered late
    V.wrapBuild()
    V.read()
end
function V.install()
    pcall(V.wrapSayLine)
    local n = 0
    pcall(function() n = V.wrapModes() end)
    return n
end
if fn(M, "writeFile") then M.writeFile(V.LINES_FILE, "") end -- a new game: nothing left over for the bridge to say
if type(Events) == "table" and Events.OnGameStart then Events.OnGameStart.Add(function() pcall(V.install) end) end
if type(Events) == "table" and Events.OnTick then ALifeHealth.add(Events.OnTick, "ALifeVoiceBubble", function() pcall(V.tick) end) end
print("[ALifeVoiceBubble] ready " .. tostring(V.VERSION) .. ": NPC voices say the line on screen; bubbles last as long as the voice")
