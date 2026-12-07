-- A-Life NPC Overhaul pre-1.0 (Dec 7 live test, entry 17): invisible means unseen.
-- With the admin / debug "invisible" (or ghost mode) on, NPCs still greeted you, stared, called out, walked up to talk,
-- and your opinion with them moved (+/- popups). A-Life only checks invisibility for targeting (ALifeTargetPolicy) and
-- the careful module (ALifeModuleCareful); its talk presence (greet, pass, spot, stare, chatter: one list,
-- ModuleTalkPresence.players) and NpcOpinion never do, and neither did ours.
-- One rule (setting unseenIgnored, on): while you are invisible or in ghost mode nobody notices you:
--   * A-Life's talk presence leaves you out of its player list (no greet / pass / spot / stare, chatter not about you);
--   * no opinion changes for you, except from what you really do to them (hits, kills: they feel it);
--   * ours: nobody walks up to talk (Approach), no stare / aim reactions (LookReact).
-- What you say out loud still reaches them (a voice from nowhere is heard).
require "ALifeNPCOverhaul/AA_Side"
require "ALifeLLMTalk/ALifeLLMTalk_Main"

ALifeUnseen =ALifeUnseen or {}
local U = ALifeUnseen
U.metrics = U.metrics or { left = 0, opinions = 0 }
U.FELT = { hit = true, kill = true, shot = true, shoot = true, attack = true, assault = true }

local function M() return type(ALifeLLMTalk) == "table" and ALifeLLMTalk or nil end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end

function U.on()
    local m = M()
    if m == nil or type(m.settings) ~= "table" then return true end
    return m.settings.unseenIgnored ~= false
end

local function flag(p, name)
    if p == nil then return false end
    local ok, f = pcall(function() return p[name] end)
    if not ok or type(f) ~= "function" then return false end
    local ok2, v = pcall(f, p)
    return ok2 and v == true
end
-- invisible or ghost mode (vanilla IsoPlayer isInvisible / isGhostMode, the same calls A-Life's TargetPolicy uses)
function U.hidden(player)
    if not U.on() then return false end
    return flag(player, "isInvisible") or flag(player, "isGhostMode")
end

do -- setting known at load
    local m = M()
    if m ~= nil and type(m.settings) == "table" then
        if m.settings.unseenIgnored == nil then m.settings.unseenIgnored = true end
        if type(m.fileKeys) == "table" then
            local have = false
            for _, k in ipairs(m.fileKeys) do if k == "unseenIgnored" then have = true end end
            if not have then m.fileKeys[#m.fileKeys + 1] = "unseenIgnored" end
        end
        if type(m.settingRows) == "table" then
            local have = false
            for _, r in ipairs(m.settingRows) do if r[1] == "unseenIgnored" then have = true end end
            if not have then m.settingRows[#m.settingRows + 1] = { "unseenIgnored", "Invisible or ghost mode: nobody notices you (no greetings, no opinion changes)" } end
        end
        if type(m.settingCatOf) == "table" then m.settingCatOf.unseenIgnored = "Interface and immersion" end
    end
end

-- A-Life's talk presence: one player list for greet / pass / spot / stare / chatter
function U.wrapPresence(P)
    if type(P) ~= "table" or P._alnoUnseen or not fn(P, "players") then return type(P) == "table" and P._alnoUnseen == true end
    P._alnoUnseen = true
    local players = P.players
    P.players = function(...)
        local list = players(...)
        if type(list) ~= "table" or not U.on() then return list end
        local out = {}
        for _, p in ipairs(list) do
            if U.hidden(p) then U.metrics.left = U.metrics.left + 1 else out[#out + 1] = p end
        end
        return out
    end
    P.playerListAtMs = nil -- drop the cached list
    return true
end

-- opinion: nothing moves for someone they can't see, except what they feel. The check itself sits inside our own
-- NpcOpinion.adjust wrap (ALifeLLMTalk_Persona: wrappedAdjust + origAdjust, every opinion change goes through one
-- of them); here only the "felt" flag around A-Life's note(hit / kill ...) and noteKill.
function U.blocks(player)
    if U.felt or not U.hidden(player) then return false end
    U.metrics.opinions = U.metrics.opinions + 1
    return true
end
function U.wrapOpinion(O)
    if type(O) ~= "table" then return false end
    if fn(O, "note") and not O._alnoUnseenNote then
        O._alnoUnseenNote = true
        local note = O.note
        O.note = function(kind, ref, player, ...)
            if U.hidden(player) and not U.FELT[tostring(kind)] then U.metrics.opinions = U.metrics.opinions + 1; return false end
            local was = U.felt
            U.felt = U.FELT[tostring(kind)] == true or was
            local ok, a, b = pcall(note, kind, ref, player, ...)
            U.felt = was
            if not ok then error(a, 0) end
            return a, b
        end
    end
    if fn(O, "noteKill") and not O._alnoUnseenKill then
        O._alnoUnseenKill = true
        local nk = O.noteKill
        O.noteKill = function(...)
            local was = U.felt
            U.felt = true
            local ok, a, b = pcall(nk, ...)
            U.felt = was
            if not ok then error(a, 0) end
            return a, b
        end
    end
    return true
end

function U.install()
    local pa = type(ProjectALife) == "table" and ProjectALife or {}
    local n = 0
    if U.wrapPresence(pa.ModuleTalkPresence) then n = n + 1 end
    if U.wrapOpinion(pa.NpcOpinion) then n = n + 1 end
    print("[ALifeUnseen] ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": " .. n .. "/2 hooks (talk presence, opinion); invisible = unseen "
        .. (U.on() and "on" or "off"))
    return n
end
if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(U.install) end) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(function() pcall(U.install) end) end
end
