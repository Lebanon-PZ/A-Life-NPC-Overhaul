-- A-Life NPC Overhaul pre-1.0 (Stage 9 item 4): the law card on the client. Client only; no logic.
--   * Once after game start it asks the server for the cards of your open cases ("lawSync"), so a card lost to a reload or a
--     server restart comes back (same card id: the moments UI keeps one).
--   * It shows the server's "lawResult" as a short toast ("That's already settled.", "They've moved on."), at most one every
--     3 seconds. Outcomes of a good answer already arrive as letters, so only the refusals are toasted here.
-- Runs: lawSync once per game start; a toast per server reply (one per click). Nothing per tick.
require "ALifeNPCOverhaul/AA_Side"
ALifeLawCardClient = ALifeLawCardClient or {}
local L = ALifeLawCardClient
local WHY = { closed = "That's already settled.", bad = "That's already settled.", gone = "They've moved on." }
L.TOAST_MS = 3000
local function nowMs() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
function L.toast(text)
    local t = nowMs()
    if L.lastMs ~= nil and t - L.lastMs < L.TOAST_MS then return false end
    L.lastMs = t
    local m = ALifeLLMTalk
    if type(m) == "table" and type(m.momToast) == "function" then pcall(m.momToast, text, 1, 0.9, 0.5) return true end
    return false
end
function L.result(a)
    if type(a) ~= "table" or a.res ~= nil then return end -- an answered case: its letter says how it went
    local text = WHY[tostring(a.why)]
    if text then L.toast(text) end
end
function L.sync()
    if L.synced then return end
    local me = ALifeSide.localPlayer()
    if me == nil or type(ALifeCmd) ~= "table" or type(ALifeCmd.send) ~= "function" then return end
    L.synced = true
    pcall(ALifeCmd.send, me, "lawSync", {})
end
if type(ALifeCmd) == "table" and type(ALifeCmd.onClient) == "function" then ALifeCmd.onClient("lawResult", L.result) end
if type(Events) == "table" and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(L.sync) end) end
return L
