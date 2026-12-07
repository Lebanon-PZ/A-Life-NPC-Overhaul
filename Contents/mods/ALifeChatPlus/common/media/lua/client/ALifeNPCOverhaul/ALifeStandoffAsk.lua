-- A-Life NPC Overhaul pre-1.0 (Dec 7 live test): stand-off asks you can't miss, and your answer said out loud.
-- A-Life's "they asked you" strip (ProjectALife.UI2Answer, client) arrives CLOSED: a small "[MMB] answer <name>" chip at
-- the bottom of the screen; the options only show after a middle click (A-Life's server never sends autoOpen for
-- stand-offs: ALifeAnswerChannel.offer builds its message without it). And a picked answer goes to the server
-- without your character saying anything (only typed lines are spoken, ALifeTalkInput.say).
--   * standoffAutoOpen (on): stand-off / robbery / call-out asks open at once (options, timer, keys 1-5); Esc or
--     right-click folds it back to the chip, which now reads "<name> wants an answer".
--   * standoffSayPick (on): the answer you pick is said over your head (SP: player:Say, as A-Life's own typed lines;
--     MP: addLineChatElement, on your screen).
-- Phone calls and radio replies (other asks on the same strip) are left alone.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeStandoffPlus"
pcall(require, "ProjectALife/UI2/ALifeUI2Answer")

ALifeStandoffAsk = ALifeStandoffAsk or {}
local X = ALifeStandoffAsk
local TAG = "[ALifeStandoffAsk]"
X.KINDS = { standoff = true, robbery = true, callout = true }
X.metrics = X.metrics or { opened = 0, said = 0 }

local function setting(key)
    local P = ALifeStandoffPlus
    if type(P) == "table" and type(P.setting) == "function" then return P.setting(key) end
    return true
end
local function UA() return type(ProjectALife) == "table" and ProjectALife.UI2Answer or nil end

-- a stand-off ask (not a phone call, not a radio reply)
function X.isStandoff(ask)
    if type(ask) ~= "table" or not X.KINDS[ask.kind] then return false end
    local id = tostring(ask.id or "")
    if string.sub(id, 1, 6) == "RADIO#" then return false end
    local phones = type(ProjectALife) == "table" and ProjectALife.PhonesClient or nil
    if type(phones) == "table" and type(phones.idPrefix) == "string" and string.sub(id, 1, #phones.idPrefix) == phones.idPrefix then return false end
    return true
end

function X.label(option)
    local text = tostring(option and option.label or "")
    local T = type(ProjectALife) == "table" and ProjectALife.Text or nil
    if type(T) == "table" and type(T.ui) == "function" then
        local ok, s = pcall(T.ui, text)
        if ok and type(s) == "string" then text = s end
    end
    return text
end

function X.say(text)
    if type(text) ~= "string" or text == "" then return false end
    local player = ALifeSide.you()
    if player == nil then return false end
    local mp = type(isClient) == "function" and isClient() == true
    local ok = false
    if not mp and type(player.Say) == "function" then ok = pcall(player.Say, player, text) end
    if not ok and type(player.addLineChatElement) == "function" then ok = pcall(player.addLineChatElement, player, text) end
    if ok then X.metrics.said = X.metrics.said + 1 end
    return ok
end

function X.install()
    local A = UA()
    if type(A) ~= "table" or A._alnoAsk then return A ~= nil and A._alnoAsk == true end
    if type(A.clean) ~= "function" or type(A.sendChoice) ~= "function" or type(A.chipLabel) ~= "function" then return false end
    A._alnoAsk = true
    local clean = A.clean
    A.clean = function(args, ...)
        local ask = clean(args, ...)
        if X.isStandoff(ask) and setting("standoffAutoOpen") ~= false then
            ask.autoOpen = true
            X.metrics.opened = X.metrics.opened + 1
        end
        return ask
    end
    local send = A.sendChoice
    A.sendChoice = function(ask, option, ...)
        local sent = send(ask, option, ...)
        if sent == true and X.isStandoff(ask) and setting("standoffSayPick") ~= false then pcall(X.say, X.label(option)) end
        return sent
    end
    local chip = A.chipLabel
    A.chipLabel = function(ask, ...)
        if X.isStandoff(ask) and setting("standoffAutoOpen") ~= false then
            local name = tostring(ask.name or "Someone")
            local T = type(ProjectALife) == "table" and ProjectALife.Text or nil
            if type(T) == "table" and type(T.ui) == "function" then
                local ok, s = pcall(T.ui, "{name} wants an answer", { name = name })
                if ok and type(s) == "string" then return s end
            end
            return name .. " wants an answer"
        end
        return chip(ask, ...)
    end
    print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": stand-off asks open at once ("
        .. tostring(setting("standoffAutoOpen") ~= false) .. "), picked answers said ("
        .. tostring(setting("standoffSayPick") ~= false) .. ")")
    return true
end

pcall(X.install)
if type(Events) == "table" and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(X.install) end) end
