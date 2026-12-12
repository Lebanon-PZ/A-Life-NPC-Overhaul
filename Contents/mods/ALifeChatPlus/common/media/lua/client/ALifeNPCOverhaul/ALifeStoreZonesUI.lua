-- Store zones in Jeem's Bases tab: the store buttons drag a box (as woodlots), the plan and parts list name each
-- zone, and a click on it removes it. Single containers are still marked by right-click or from the parts list.
require "ALifeNPCOverhaul/ALifeStoreZones"
pcall(require, "ProjectALifeJimmy/Features/BaseAreas/SelectTool")
pcall(require, "ProjectALifeJimmy/Features/BaseAreas/Menu")
pcall(require, "ProjectALifeJimmy/Features/BaseAreas/ManagerPlan")
pcall(require, "ProjectALifeJimmy/Features/BaseAreas/Manager")
ALifeStoreZonesUI = ALifeStoreZonesUI or {}
local U = ALifeStoreZonesUI
local Z = ALifeStoreZones

local function J() return type(ProjectALifeJimmy) == "table" and ProjectALifeJimmy or nil end

local function label(j, zone)
    return j.t("IGUI_ALifeNPC_StoreZoneLabel", j.t(j.StoreKinds.nameKeys[Z.kindOf(zone)]), zone.x2 - zone.x1 + 1, zone.y2 - zone.y1 + 1)
end

function U.install()
    local j = J()
    if j == nil or not Z.install() then return false end
    local M, Pl, Ov = j.BaseManager, j.BaseManagerPlan, j.BaseOverlay
    if type(M) ~= "table" or type(Pl) ~= "table" or type(M.placeStore) ~= "function" or type(Pl.parts) ~= "function" then return false end
    if Ov and Ov.colors then
        for _, k in ipairs(j.StoreKinds.order) do Ov.colors[Z.PREFIX .. k] = Ov.colors[k] or Ov.colors.weapons end
    end
    if M.alsStoreZones then return true end
    M.alsStoreZones = true
    local B = j.BaseAreas

    local place = M.placeStore
    M.placeStore = function(kind)
        local base = M.selectedBase()
        if ALifeCampKit.set(Z.DEFAULTS, "storeZones") == false then return place(kind) end
        if base == nil or not j.StoreKinds.known[kind] then return nil end
        local p = ALifeSide.localPlayer()
        local tool = j.BaseSelectTool.open(p, "zone", base.id, function(q, r)
            j.BaseAreaMenu.send(q, { op = "zone", baseId = base.id, kind = Z.PREFIX .. kind, x1 = r.x1, y1 = r.y1, x2 = r.x2, y2 = r.y2,
                z = math.floor(q:getZ()) })
        end, { title = j.t("IGUI_ALifeNPC_StoreZoneTitle", j.t(j.StoreKinds.nameKeys[kind]), tostring(base.name)), zoneKind = Z.PREFIX .. kind })
        if tool == nil then return nil end
        -- (what Jeem's own tools do: the Journal hides while you drag, and comes back after)
        local ask = { tool = tool }
        j.emit("basesPlacing", ask)
        if ask.hid then tool.backNote = true end
        M.tool = tool
        tool.onClose = function()
            if M.tool == tool then M.tool = nil end
            M.sig = nil
            j.emit("basesPlaced", { tool = tool })
        end
        return tool
    end

    -- no kind is one-per-base now: "(n)" never "(n/1)"
    M.kindCount = function(key, name, n) return j.t(key .. "Any", name, n) end

    local parts = Pl.parts
    local zparts = function(base)
        local out = parts(base)
        for _, part in ipairs(out) do
            local k = part.kind == "zone" and Z.kindOf(part.zone) or nil
            if k then
                part.label = label(j, part.zone) .. Pl.floorText(part.zone.z)
                part.storeKind, part.z = k, math.floor(tonumber(part.zone.z) or 0)
            end
        end
        return out
    end
    Pl.parts, M.parts = zparts, zparts

    local items = Pl.items
    Pl.items = function(base, info)
        local out = items(base, info)
        for _, item in ipairs(out) do
            if item.part and item.part.storeKind then
                item.label, item.color = j.t(j.StoreKinds.nameKeys[item.part.storeKind]), "warn"
            end
        end
        return out
    end

    local rows = M.partMenuRows
    M.partMenuRows = function(base, part)
        if base ~= nil and type(part) == "table" and part.kind == "zone" and Z.kindOf(part.zone) then
            local text = j.t("IGUI_ALifeNPC_StoreZoneRemove")
            return { { label = text, asks = M.removePart, arg = part, run = function(a) M.confirm(text, M.removePart, a) end } }
        end
        return rows(base, part)
    end

    local kinds = M.kindMenuRows
    M.kindMenuRows = function(base, kind)
        local out = kinds(base, kind)
        if base == nil then return out end
        for _, part in ipairs(M.parts(base)) do
            if part.kind == "zone" and part.storeKind == kind then
                out[#out + 1] = { label = part.label, sub = M.partMenuRows(base, part) }
            end
        end
        return out
    end
    print("[ALifeStoreZonesUI] ready v" .. Z.VERSION .. ": store buttons drag zones")
    return true
end

U.install()
if Events and Events.OnGameStart then Events.OnGameStart.Add(U.install) end
return U
