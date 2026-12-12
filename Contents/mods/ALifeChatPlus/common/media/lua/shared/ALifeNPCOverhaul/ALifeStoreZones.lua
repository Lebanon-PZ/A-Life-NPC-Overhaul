-- Store zones: drag a box in the base, every container in it is a store of that kind, ones added later included.
-- Jeem's stores are single tiles (base.stores = { x, y, z, kinds }). A zone is one of Jeem's base.zones with kind
-- "store_<kind>"; sync() writes the containers found in it into base.stores, so every Jeem reader (counts, pantry,
-- arming, quartermaster, trader stall) works unchanged. entry.byZone[kind] = a zone put it there (so a zone can take
-- it back); zone.skip["x,y,z"] = you turned that one off by hand. A square that isn't loaded keeps what it had.
local Events = ALifeSide.hooks("world", "ALifeStoreZones")
require "ALifeNPCOverhaul/ALifeCampKit"
pcall(require, "ProjectALifeJimmy/Features/BaseAreas/Store")
pcall(require, "ProjectALifeJimmy/Services/StoreKinds")
local K = ALifeCampKit
ALifeStoreZones = ALifeStoreZones or {}
local Z = ALifeStoreZones
local TAG = "[ALifeStoreZones]"
Z.VERSION = ALifeSide.MOD_VERSION
Z.PREFIX = "store_"
Z.DEFAULTS = {
    storeZones = true,       -- the store buttons drag a zone (off: click single containers, as Jeem does)
    storeZoneSide = 40,      -- longest side of a store zone, tiles
    storeZonePerKind = 4,    -- most zones of one kind per base
    storeZoneTiles = 200,    -- most store containers a base can have
}
K.reg(Z.DEFAULTS, {
    { "storeZones", "Stores are zones: drag a box, every container in it counts" },
    { "storeZoneSide", "Store zones: longest side (tiles)", { 20, 40, 60 } },
    { "storeZonePerKind", "Store zones: most of one kind per base", { 2, 4, 8 } },
    { "storeZoneTiles", "Most store containers a base can have", { 100, 200, 400 } },
}, "Your camp and base")
local function set(k) return K.set(Z.DEFAULTS, k) end
local function num(k) return K.num(Z.DEFAULTS, k) end
local function log(m) print(TAG .. " " .. tostring(m)) end

local function J() return type(ProjectALifeJimmy) == "table" and ProjectALifeJimmy or nil end
local function B() local j = J(); return j and type(j.BaseAreas) == "table" and j.BaseAreas or nil end
local function SK() local j = J(); return j and type(j.StoreKinds) == "table" and j.StoreKinds or nil end
local function floor(v) return math.floor(tonumber(v) or 0) end
local function tkey(x, y, z) return floor(x) .. "," .. floor(y) .. "," .. floor(z) end
local function some(t) if type(t) ~= "table" then return false end; for _ in pairs(t) do return true end; return false end

-- the store kind a zone holds, or nil (a woodlot)
function Z.kindOf(zone)
    local k = type(zone) == "table" and tostring(zone.kind or "") or ""
    if string.sub(k, 1, #Z.PREFIX) ~= Z.PREFIX then return nil end
    k = string.sub(k, #Z.PREFIX + 1)
    local S = SK()
    return S and S.known[k] and k or nil
end

local function has(zone, x, y, z)
    return floor(zone.z) == floor(z) and x >= zone.x1 and x <= zone.x2 and y >= zone.y1 and y <= zone.y2
end

-- why a store zone can't go on r (a reason code), or nil
function Z.problem(base, kind, r)
    local b = B()
    if type(base) ~= "table" or type(r) ~= "table" then return "no_base" end
    if r.x2 - r.x1 + 1 > num("storeZoneSide") or r.y2 - r.y1 + 1 > num("storeZoneSide") then return "sz_big" end
    local n = 0
    for _, zone in ipairs(b.zonesOf(base, Z.PREFIX .. kind)) do n = n + 1 end
    if n >= num("storeZonePerKind") then return "sz_many" end
    local inside = false
    for _, a in ipairs(b.areasOf(base.id)) do
        if r.x2 >= a.x1 and r.x1 <= a.x2 and r.y2 >= a.y1 and r.y1 <= a.y2 then inside = true end
    end
    if not inside then return "sz_outside" end
    for _, other in ipairs(b.list()) do
        if other.baseId ~= base.id and r.x1 <= other.x2 and r.x2 >= other.x1 and r.y1 <= other.y2 and r.y2 >= other.y1 then
            return "overlaps " .. tostring((b.base(other.baseId) or other).name)
        end
    end
    return nil
end

-- the kinds a tile may take from its zones: the compost bin and drop box are alone on their container
local function allowed(want, manual)
    local S = SK()
    local manualAlone = false
    for k in pairs(manual) do if S.alone[k] then manualAlone = true end end
    if manualAlone then return {} end
    if some(manual) then
        for k in pairs(S.alone) do want[k] = nil end
        return want
    end
    if want.compost then return { compost = true } end
    if want.dropbox then return { dropbox = true } end
    return want
end

-- bring base.stores in line with the base's store zones. Returns true when something changed.
function Z.sync(base)
    local b = B()
    if b == nil or type(base) ~= "table" then return false end
    local zones = {}
    for _, zone in ipairs(b.zonesOf(base)) do if Z.kindOf(zone) then zones[#zones + 1] = zone end end
    local stores = type(base.stores) == "table" and base.stores or {}
    local old = {}
    for _, st in ipairs(stores) do old[tkey(st.x, st.y, st.z)] = st end
    local want, order = {}, {}
    local function add(x, y, z, kind)
        local key = tkey(x, y, z)
        local w = want[key]
        if w == nil then w = { x = x, y = y, z = z, kinds = {} }; want[key] = w; order[#order + 1] = key end
        w.kinds[kind] = true
    end
    for _, zone in ipairs(zones) do
        local kind, z = Z.kindOf(zone), floor(zone.z)
        for x = zone.x1, zone.x2 do
            for y = zone.y1, zone.y2 do
                local key = tkey(x, y, z)
                if not (type(zone.skip) == "table" and zone.skip[key]) then
                    local there = b.containerAt(x, y, z)
                    if there == nil then
                        local st = old[key]
                        if st and st.byZone and st.byZone[kind] then add(x, y, z, kind) end
                    elseif there == true then
                        local here = b.baseAt(x, y, 0)
                        local compost = b.composterAt(x, y, z) == true
                        if here and here.id == base.id and compost == (kind == "compost") then add(x, y, z, kind) end
                    end
                end
            end
        end
    end
    -- what each tile ends up taking from zones
    for key, w in pairs(want) do
        local st, manual = old[key], {}
        if st then
            for k, on in pairs(st.kinds or {}) do if on and not (st.byZone and st.byZone[k]) then manual[k] = true end end
        end
        w.kinds = allowed(w.kinds, manual)
    end
    local changed = false
    for i = #stores, 1, -1 do
        local st = stores[i]
        if st.byZone then
            local w = want[tkey(st.x, st.y, st.z)]
            for _, k in ipairs(SK().order) do
                if st.byZone[k] and not (w and w.kinds[k]) then st.byZone[k], st.kinds[k], changed = nil, nil, true end
            end
            if not some(st.byZone) then st.byZone = nil end
            if not some(st.kinds) then table.remove(stores, i); old[tkey(st.x, st.y, st.z)] = nil end
        end
    end
    local cap = num("storeZoneTiles")
    for _, key in ipairs(order) do
        local w = want[key]
        local st = old[key]
        if some(w.kinds) then
            if st == nil and #stores < cap then
                st = { x = w.x, y = w.y, z = w.z, kinds = {} }
                stores[#stores + 1] = st
                old[key] = st
            end
            if st then
                for k in pairs(w.kinds) do
                    if not st.kinds[k] then
                        st.byZone = st.byZone or {}
                        st.kinds[k], st.byZone[k], changed = true, true, true
                    end
                end
            end
        end
    end
    if changed then
        base.stores = stores
        base.storesV = base.storesV or 1
        b.syncLegacy(base)
        b.transmit()
    end
    return changed
end

function Z.syncAll()
    local b = B()
    if b == nil or type(b.data) ~= "function" then return end
    for _, base in pairs(b.data().bases) do
        local ok, err = pcall(Z.sync, base)
        if not ok then log("sync failed at " .. tostring(base.id) .. ": " .. tostring(err)) end
    end
end

-- you changed one container by hand: that wins over the zones on it
local function manualOff(base, x, y, z, kind)
    local key = tkey(x, y, z)
    for _, zone in ipairs(B().zonesOf(base)) do
        local k = Z.kindOf(zone)
        if k and (kind == "all" or k == kind) and has(zone, floor(x), floor(y), z) then
            zone.skip = zone.skip or {}
            zone.skip[key] = true
        end
    end
    local st = B().storeAt(base, x, y, z)
    if st and st.byZone then
        if kind == "all" then st.byZone = nil else st.byZone[kind] = nil end
    end
end
local function manualOn(base, x, y, z, kind)
    local key = tkey(x, y, z)
    for _, zone in ipairs(B().zonesOf(base, Z.PREFIX .. kind)) do
        if type(zone.skip) == "table" then zone.skip[key] = nil end
    end
    local st = B().storeAt(base, x, y, z)
    if st and st.byZone then
        st.byZone[kind] = nil
        if not some(st.byZone) then st.byZone = nil end
    end
end

local function mine(base, who)
    who = type(who) == "table" and who or {}
    return base ~= nil and B().canManage(base, who.key, who.faction, who.admin) == true
end

function Z.install()
    local b, S = B(), SK()
    if b == nil or S == nil or type(b.setStore) ~= "function" or type(b.zoneKinds) ~= "table" then return false end
    S.maxTiles0 = S.maxTiles0 or S.maxTiles
    S.maxTiles = math.max(S.maxTiles0, num("storeZoneTiles"))
    for _, k in ipairs(S.order) do
        b.zoneKinds[Z.PREFIX .. k] = { maxSide = num("storeZoneSide"), max = num("storeZonePerKind"), reach = 0 }
    end
    if b.alsStoreZones then return true end
    b.alsStoreZones = true
    -- a zone holds many containers, so no kind is "one per base" any more
    local limit = S.limit
    S.limit = function(kind) if S.known[kind] then return nil end; return limit(kind) end
    local problem = b.zoneProblem
    b.zoneProblem = function(base, kind, r)
        local k = Z.kindOf({ kind = kind })
        if k then return Z.problem(base, k, r) end
        return problem(base, kind, r)
    end
    local explain = b.explain
    b.explain = function(reason)
        local j = J()
        if reason == "sz_big" then return j.t("IGUI_ALifeNPC_StoreZoneBig", num("storeZoneSide")) end
        if reason == "sz_many" then return j.t("IGUI_ALifeNPC_StoreZoneMany", num("storeZonePerKind")) end
        if reason == "sz_outside" then return j.t("IGUI_ALifeNPC_StoreZoneOutside") end
        return explain(reason)
    end
    local add = b.addZone
    b.addZone = function(baseId, args, who)
        local zone, why = add(baseId, args, who)
        if zone and Z.kindOf(zone) then Z.sync(b.base(baseId)) end
        return zone, why
    end
    local remove = b.removeZone
    b.removeZone = function(baseId, zoneId, who)
        local ok, why = remove(baseId, zoneId, who)
        if ok then Z.sync(b.base(baseId)) end
        return ok, why
    end
    local setStore = b.setStore
    b.setStore = function(baseId, x, y, z, kind, on, who)
        local base = b.base(baseId)
        if on ~= false and S.known[kind] and mine(base, who) then
            -- the drop box and compost bin share a container with nothing: your click beats a zone's mark
            local st = b.storeAt(base, x, y, z)
            if st and st.byZone then
                local gone = {}
                for k in pairs(st.byZone) do if k ~= kind and (S.alone[k] or S.alone[kind]) then gone[#gone + 1] = k end end
                for _, k in ipairs(gone) do manualOff(base, x, y, z, k); st.kinds[k] = nil end
            end
        end
        local ok, why = setStore(baseId, x, y, z, kind, on, who)
        base = b.base(baseId)
        if ok and base then
            if on == false then manualOff(base, x, y, z, kind) else manualOn(base, x, y, z, kind) end
        end
        return ok, why
    end
    -- the crew reads the first drop box / compost bin: put the one with work (drop box) or room (compost) first
    local storesOf = b.storesOf
    b.storesOf = function(base, kind)
        local out = storesOf(base, kind)
        if (kind ~= "dropbox" and kind ~= "compost") or #out < 2 then return out end
        local j = J()
        local R = j.Residents and j.Residents.stores or nil
        if R == nil or type(R.tileContainers) ~= "function" then return out end
        local best, score = nil, nil
        for i, st in ipairs(out) do
            local list = R.tileContainers(st.x, st.y, st.z)
            if list then
                local n = 0
                for _, inventory in ipairs(list) do
                    local ok, size = pcall(function() return inventory:getItems():size() end)
                    n = n + (ok and size or 0)
                end
                local v = (kind == "dropbox") and (n > 0 and 1 or 0) or -n
                if score == nil or v > score then best, score = i, v end
            end
        end
        if best and best > 1 then table.insert(out, 1, table.remove(out, best)) end
        return out
    end
    -- the server's answer names the store, not a woodlot
    local handle = b.handle
    b.handle = function(player, args)
        if type(args) == "table" and (args.op == "zone" or args.op == "unzone") then
            local j, who = J(), b.who(player)
            if args.op == "zone" and Z.kindOf({ kind = args.kind }) then
                local zone, why = b.addZone(args.baseId, args, who)
                if zone then return j.notice(player, "IGUI_ALifeNPC_StoreZoneOn", zone.x2 - zone.x1 + 1, zone.y2 - zone.y1 + 1) end
                -- (our reasons are worded on the player's side: a dedicated server only reads Jeem's texts)
                local said = ({ sz_big = j.keyed("IGUI_ALifeNPC_StoreZoneBig", num("storeZoneSide")),
                    sz_many = j.keyed("IGUI_ALifeNPC_StoreZoneMany", num("storeZonePerKind")),
                    sz_outside = j.keyed("IGUI_ALifeNPC_StoreZoneOutside") })[why]
                return j.notice(player, "IGUI_ALJ_Bases_Refused", said or b.explain(why))
            end
            if args.op == "unzone" then
                for _, zone in ipairs(b.zonesOf(b.base(args.baseId))) do
                    if zone.id == args.id and Z.kindOf(zone) then
                        local ok, why = b.removeZone(args.baseId, args.id, who)
                        if ok then return j.notice(player, "IGUI_ALifeNPC_StoreZoneOff") end
                        return j.notice(player, "IGUI_ALJ_Bases_Refused", b.explain(why))
                    end
                end
            end
        end
        return handle(player, args)
    end
    log("ready v" .. Z.VERSION .. ": store zones " .. (set("storeZones") ~= false and "on" or "off"))
    return true
end

Z.install()
if Events then
    if Events.OnGameStart then Events.OnGameStart.Add(Z.install) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(Z.install) end
    if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(function() if Z.install() then Z.syncAll() end end) end
end
return Z
