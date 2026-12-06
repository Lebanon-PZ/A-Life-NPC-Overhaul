-- A-Life NPC Overhaul pre-1.0: BUILDING PREFERENCES B6, the menu (docs/PLAN-BUILDING-PREFS.md).
-- Right-click (radial "camp" group) inside a building: "Mark building for groups" -> market / stronghold / farm / ...
-- For map mods whose room names the game doesn't know. The server checks admin or your own claim (ALifeBuildPrefs.setMark).
require "ISUI/ISWorldObjectContextMenu"
local TAG = "[ALifeBuildPrefsMenu]"

local LABEL = { market = "Market (traders)", stronghold = "Stronghold (warbands)", farm = "Farm (farmers)", workshop = "Workshop (crafters)",
    church = "Church (the faithful)", school = "School (open groups)", clinic = "Clinic (medics)", prison = "Prison (slavers)" }

local function fill(playerNum, context, worldobjects, test)
    local BP = ALifeBuildPrefs
    local M = ALifeLLMTalk
    if test == true or type(BP) ~= "table" or type(context) ~= "table" or type(M) ~= "table" then return end
    if M.settings.bpMarks == false or M.settings.bpOn == false then return end
    local sq = nil
    for _, o in ipairs(worldobjects or {}) do pcall(function() sq = sq or o:getSquare() end) end
    if sq == nil then return end
    local inside = false
    pcall(function() inside = sq:getBuilding() ~= nil end)
    if not inside then return end
    local x, y = sq:getX(), sq:getY()
    local player = getSpecificPlayer(playerNum)
    local o = context:addOption(ALifeTr and ALifeTr("IGUI_ALCP_Menu_Mark_building", "Mark building for groups") or "Mark building for groups", nil, nil)
    local sub = ISContextMenu:getNew(context)
    context:addSubMenu(o, sub)
    for _, m in ipairs(BP.MARK_ORDER) do
        if m ~= "prison" or M.settings.darkContent == true then
            sub:addOption(LABEL[m] or m, player, function(p) ALifeCmd.send(p, "bpMark", { x = x, y = y, mark = m }) end)
        end
    end
    sub:addOption("Clear mark", player, function(p) ALifeCmd.send(p, "bpMark", { x = x, y = y, mark = "" }) end)
end

if type(ALifeCmd) == "table" and type(ALifeCmd.onClient) == "function" then
    ALifeCmd.onClient("bpMarkDone", function(payload)
        local text = type(payload) == "table" and tostring(payload.words or "") or ""
        if text == "" then return end
        local p = getSpecificPlayer(0)
        if p and HaloTextHelper and type(HaloTextHelper.addText) == "function" then pcall(HaloTextHelper.addText, p, "Building " .. text)
        else print(TAG .. " " .. text) end
    end)
end
if type(ALifeRadial) == "table" and type(ALifeRadial.addFiller) == "function" then
    ALifeRadial.addFiller("buildmark", "camp", function(...) local ok, err = pcall(fill, ...); if not ok then print(TAG .. " menu failed: " .. tostring(err)) end end)
end
print(TAG .. " loaded")
