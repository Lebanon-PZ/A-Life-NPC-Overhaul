-- A-Life NPC Overhaul pre-1.0: KEEP BARRICADES. Your barricades stay up when NPCs live with you.
-- Root cause: Jeem's residents carry memory.outpostId (your camp is an A-Life outpost site). A-Life lets an outpost
-- resident blocked by a barricade inside its own site take it apart, every plank and metal sheet/bar
-- (ObstacleTraversal.dismantle, from OutpostAccess "own_outpost_unsealed" and BaseStateEntry.open). So your own
-- wood and metal barricades vanished once a camp was set up.
-- Fix: wrap ObstacleTraversal.dismantle; a barricade NPCs didn't make (no A-Life BaseHeat npc stamp, no
-- ProjectALifeOutpostSite mark) is left alone. A-Life's own fallbacks then run: the resident reroutes, or after a few
-- tries stays put (BaseStateEntry.hold). Hostile breaching (Traversal.giveWay) is untouched.
-- Setting keepPlayerBarricades (default on). Server / SP (A-Life's traversal is server code). Nothing per frame.
require "ALifeNPCOverhaul/AA_Side"

ALifeKeepBarricades = ALifeKeepBarricades or {}
local KB = ALifeKeepBarricades
local TAG = "[ALifeKeepBarricades]"
KB.VERSION = ALifeSide.MOD_VERSION
KB.metrics = KB.metrics or { kept = 0, passed = 0 }

local function PA() return type(ProjectALife) == "table" and ProjectALife or {} end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function log(m) print(TAG .. " " .. tostring(m)) end

function KB.on()
    local M = ALifeLLMTalk
    if type(M) == "table" and type(M.settings) == "table" and M.settings.keepPlayerBarricades == false then return false end
    return true
end

-- made by NPCs: A-Life's own stamps (BaseHeat npc board key; OutpostBuilder.markBarricade site tag)
function KB.npcMade(barricade)
    if barricade == nil then return false end
    local heat = PA().BaseHeat
    if fn(heat, "npcBarricade") then
        local ok, yes = pcall(heat.npcBarricade, barricade)
        if ok and yes == true then return true end
    end
    local tagged = false
    pcall(function()
        if barricade.hasModData ~= nil and barricade:hasModData() ~= true then return end
        local d = barricade:getModData()
        tagged = d ~= nil and d.ProjectALifeOutpostSite ~= nil
    end)
    return tagged
end

function KB.wrap()
    local T = PA().ObstacleTraversal
    if not fn(T, "dismantle") then return false end
    local marks = rawget(T, "_alcpHooks")
    if type(marks) ~= "table" then marks = {}; rawset(T, "_alcpHooks", marks) end
    local mark = marks.dismantle
    if type(mark) == "table" and T.dismantle == mark.wrapper then return true end
    local orig = (type(mark) == "table" and mark.orig) or T.dismantle
    local wrapper = function(barricade, object, ...)
        local keep = false
        pcall(function() keep = KB.on() and not KB.npcMade(barricade) end)
        if keep then
            KB.metrics.kept = KB.metrics.kept + 1
            if KB.metrics.kept == 1 or KB.metrics.kept % 50 == 0 then log("kept a barricade NPCs didn't build (" .. KB.metrics.kept .. " so far)") end
            return 0
        end
        KB.metrics.passed = KB.metrics.passed + 1
        return orig(barricade, object, ...)
    end
    T.dismantle = wrapper
    marks.dismantle = { orig = orig, wrapper = wrapper }
    KB.hooked = true
    return true
end

local function start()
    local ok = pcall(KB.wrap)
    log("ready v" .. tostring(KB.VERSION) .. ": residents leave barricades they didn't build (" .. (KB.on() and "on" or "off")
        .. ", hook " .. ((ok and KB.hooked) and "on" or "waiting") .. ")")
end
if type(Events) == "table" then
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(start) end
    if Events.OnServerStarted ~= nil then Events.OnServerStarted.Add(start) end
end
return KB
