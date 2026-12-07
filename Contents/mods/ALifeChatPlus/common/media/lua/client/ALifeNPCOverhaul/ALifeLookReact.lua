-- A-Life NPC Overhaul pre-1.0 (Dec 1): PEOPLE NOTICE YOUR EYES (Project Viewpoint 3D only: the only view with a gaze).
--   * stare at someone close for a while: they turn to you and say something ("What're you looking at?" from someone
--     wary of you, "What?" from a friend). Once per person per lookReactMin minutes.
--   * aim at someone who isn't hostile: they turn and react ("Whoa, it's me!" / "Easy. Easy now...").
--     What they DO about a gun on them stays A-Life's (holdouts, robberies, stand-offs read your aim the same way:
--     Viewpoint turns your body with the camera). Hostiles: nothing here, A-Life's fight.
-- Words only: no opinion change. Lines go through M.say (A-Life's Speech.say: turns them to you, their bubble).
-- Who you look at = ALifeFxView.look (ALifeView.lookAt). Settings: lookReact, lookStareSec, lookStareTiles,
-- lookAimSec, lookReactMin. Client only (MP: the line shows on your screen).
require "ALifeNPCOverhaul/ALifeView"
require "ALifeNPCOverhaul/ALifeFxView"
local V = ALifeView
if type(V) ~= "table" then return end
ALifeLookReact = ALifeLookReact or {}
local R = ALifeLookReact
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function you() local p = nil; pcall(function() p = ALifeSide.you() end); return p end
local function nowMs() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end

R.LINES = {
    stare = {
        warm = { "What?", "Something on my face?", "You alright?", "You need something?" },
        wary = { "What're you looking at?", "Keep walking.", "Got a problem?", "Take a picture, it'll last longer." },
        plain = { "Can I help you?", "Something you need?", "...Hey.", "Do I know you?" },
    },
    aim = {
        warm = { "Hey! Point that somewhere else!", "Whoa, whoa. It's me!", "Watch where you're aiming that!" },
        wary = { "Don't do anything stupid.", "Lower it. Slowly.", "You really want to do this?" },
        plain = { "Easy. Easy now...", "Whoa. I'm not looking for trouble.", "Put that down, friend." },
    },
}
R.GLOBAL_MS = 20000      -- at most one reaction this often, anyone
R.AIM_TILES = 15         -- aiming counts further out than staring
R.cur, R.last, R.lastAny = nil, {}, -1e12

local function hash(s) local h = 5381; s = tostring(s); for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end; return h end
function R.pick(kind, tone, seed)
    local set = R.LINES[kind] or R.LINES.stare
    local list = set[tone] or set.plain
    return list[(hash(seed) % #list) + 1]
end
-- their tone toward you (the hover cue's: warm / wary / plain / hostile); nil = not known yet
function R.toneOf(uid)
    local H = ALifeHover
    if not fn(H, "linesFor") then return nil end
    local ok, lines, tone = pcall(H.linesFor, uid)
    if ok and lines ~= nil then return tone end
    return nil
end
-- someone you're talking to, or busy fighting: no comment
function R.busy(e)
    local WT = ALifeWindowTalk
    if fn(WT, "window") then
        local ok, win = pcall(WT.window)
        if ok and win ~= nil and tostring(win.uid) == tostring(e.uid) then return true end
    end
    local M = ALifeLLMTalk
    if fn(M, "inCombat") then
        local ok, c = pcall(M.inCombat, e.shell)
        if ok and c == true then return true end
    end
    local dead = false
    pcall(function() dead = e.shell:isDead() == true end)
    return dead
end
-- pure: what fires now. c = { since, aimSince }, aiming, d2 (tiles squared) -> "stare" / "aim" / nil
function R.due(c, aiming, d2, now)
    if c == nil then return nil end
    if aiming then
        if c.aimSince ~= nil and now - c.aimSince >= V.num("lookAimSec") * 1000 and d2 <= R.AIM_TILES * R.AIM_TILES then return "aim" end
        return nil
    end
    local st = V.num("lookStareTiles")
    if now - c.since >= V.num("lookStareSec") * 1000 and d2 <= st * st then return "stare" end
    return nil
end
function R.step(now)
    if V.get("lookReact") == false or not V.in3D() then R.cur = nil; return nil end
    local F = ALifeFxView
    local e = fn(F, "look") and F.look(now) or nil
    local p = you()
    if e == nil or p == nil then R.cur = nil; return nil end
    if type(ALifeUnseen) == "table" and ALifeUnseen.hidden(p) then R.cur = nil; return nil end -- Dec 7: invisible = unseen
    local aiming = false
    pcall(function() aiming = p:isAiming() == true end)
    if R.cur == nil or R.cur.uid ~= e.uid then R.cur = { uid = e.uid, since = now } end
    if aiming then R.cur.aimSince = R.cur.aimSince or now else R.cur.aimSince = nil end
    local x, y = nil, nil
    pcall(function() x, y = e.shell:getX(), e.shell:getY() end)
    if x == nil then return nil end
    local d2 = (x - p:getX()) ^ 2 + (y - p:getY()) ^ 2
    local kind = R.due(R.cur, aiming, d2, now)
    if kind == nil then return nil end
    if now - R.lastAny < R.GLOBAL_MS then return nil end
    local key = e.uid .. ":" .. kind
    if R.last[key] and now - R.last[key] < V.num("lookReactMin") * 60000 then return nil end
    local tone = R.toneOf(e.uid)
    if tone == nil or tone == "hostile" or R.busy(e) then return nil end
    local text = R.pick(kind, tone, e.uid .. kind .. tostring(math.floor(now / 60000)))
    local M = ALifeLLMTalk
    if not fn(M, "say") then return nil end
    R.last[key], R.lastAny = now, now
    R.cur.since = now  -- a stare starts again after a reaction
    pcall(M.say, e.shell, p, text)
    return kind, text
end

if Events and Events.OnTick and not R._hooked then
    R._hooked = true
    local nextAt = 0
    Events.OnTick.Add(function()
        local now = nowMs()
        if now < nextAt then return end
        nextAt = now + 250
        local ok, err = pcall(R.step, now)
        if not ok and not R.warned then R.warned = true; print("[ALifeLookReact] error (logged once): " .. tostring(err)) end
    end)
end
print("[ALifeLookReact] ready pre-1.0: people notice stares and aim in Viewpoint 3D (" .. (V.get("lookReact") == false and "off" or "on") .. ")")
