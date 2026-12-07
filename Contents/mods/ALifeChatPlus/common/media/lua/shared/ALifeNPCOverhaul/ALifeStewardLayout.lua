-- A-Life NPC Overhaul pre-1.0: THE STEWARD LAYS OUT THE CAMP (docs/PLAN-STEWARD.md H2 + H11). World side.
-- When your camp gets its base, the Steward marks it out, through Jeem's own records (never a second list):
--   * STORES by room and container (container types: vanilla's IGUI_ContainerTitle_* list): fridges, freezers and
--     kitchen / pantry cupboards -> Food; garage / shed / workshop -> Tools, then Materials; bathroom / medicine
--     cabinet -> Medical; wardrobe / dresser -> Clothes; lockers / military crates -> Weapons + Ammo; plank and log
--     piles -> Materials; the biggest box by the way in -> the drop box. Up to stewardLayoutPerKind of a kind.
--   * WOODLOT: the thickest stand of trees within stewardWoodlotTiles (Jeem woodlot zone).
--   * HAUL & SORT: one collect area over the base (our camp's haul), so loose loot gets sorted into the stores.
--   * BODIES (H11): a work zone over the base + stewardBodyMargin, bodies piled in the far corner of the grounds from
--     the main house (Jeem's body dump too, when it has none).
-- YOUR MARKS WIN: the Steward only marks what nobody marked (a container that's already a store of any kind is left
-- as it is). Remove one of the Steward's marks and it's never put back (a "don't" note).
-- PRIVATE: right-click a container > "Mine, leave it": never a store, never hauled from. The room you sleep in is
-- private too (stewardPrivateBedroom): what's in it stays yours.
-- Unloaded base: nothing is marked until its squares are loaded (no guessing at containers).
require "ALifeNPCOverhaul/AA_Side"
local Events = ALifeSide.hooks("world", "ALifeStewardLayout")
require "ALifeNPCOverhaul/ALifeSteward"
local ST = ALifeSteward
local K = ALifeCampKit
if type(ST) ~= "table" or type(K) ~= "table" then return end
ALifeStewardLayout = ALifeStewardLayout or {}
local LA = ALifeStewardLayout
local TAG = "[ALifeStewardLayout]"
LA.VERSION = ALifeSide.MOD_VERSION
LA.DEFAULTS = {
    stewardAutoLayout = true,     -- the Steward marks stores, woodlot, haul area and body zone at founding
    stewardLayoutPerKind = 3,     -- most store containers of one kind the Steward marks
    stewardPrivateBedroom = true, -- what's in the room you sleep in is private
    stewardWoodlotTiles = 40,     -- how far out the Steward looks for a woodlot
    stewardBodyMargin = 10,       -- tiles around the base the body zone reaches
}
K.reg(LA.DEFAULTS, {
    { "stewardAutoLayout", "Steward: marks stores, woodlot, haul area and body zone when the camp is founded" },
    { "stewardLayoutPerKind", "Steward: most containers of one kind they mark as a store", { 1, 2, 3, 5 } },
    { "stewardPrivateBedroom", "Steward: what's in the room you sleep in stays yours" },
    { "stewardWoodlotTiles", "Steward: how far out they look for a woodlot (tiles)", { 20, 40, 60 } },
    { "stewardBodyMargin", "Steward: how far past the base the body zone reaches (tiles)", { 0, 5, 10, 20 } },
}, "Your camp and base")
local function set(k) return K.set(LA.DEFAULTS, k) end
local function num(k) return K.num(LA.DEFAULTS, k) end
local fn = K.fn
local function log(m) print(TAG .. " " .. tostring(m)) end
local function JB() local j = ProjectALifeJimmy; return type(j) == "table" and type(j.BaseAreas) == "table" and j.BaseAreas or nil end
LA.stats = LA.stats or { stores = 0, zones = 0, haul = 0, bodies = 0, dont = 0, private = 0, skipped = 0 }

----------------------------------------------------------------------------------------------------------------
-- what a container is good for
----------------------------------------------------------------------------------------------------------------
LA.STORABLE = { counter = 1, crate = 1, cupboard = 1, desk = 1, dishescabinet = 1, dresser = 1, filingcabinet = 1, freezer = 1, fridge = 1,
    garagestorage = 1, locker = 1, medicine = 1, metal_shelves = 1, militarycrate = 1, militarylocker = 1, officedrawers = 1, shelves = 1,
    sidetable = 1, smallbox = 1, smallcrate = 1, toolcabinet = 1, wardrobe = 1, cardboardbox = 1, plankstash = 1, logs = 1 }
LA.BY_CONTAINER = { fridge = { "food" }, freezer = { "food" }, medicine = { "medical" }, militarylocker = { "weapons", "ammo" },
    locker = { "weapons", "ammo" }, militarycrate = { "weapons", "ammo" }, toolcabinet = { "tools" }, garagestorage = { "tools" },
    wardrobe = { "clothing" }, dresser = { "clothing" }, plankstash = { "materials" }, logs = { "materials" } }
LA.BY_ROOM = { { "kitchen", "food" }, { "pantry", "food" }, { "dining", "food" }, { "garage", "tools" }, { "shed", "tools" },
    { "workshop", "tools" }, { "tool", "tools" }, { "storage", "materials" }, { "warehouse", "materials" }, { "bathroom", "medical" },
    { "medical", "medical" }, { "clinic", "medical" }, { "pharmacy", "medical" }, { "bedroom", "clothing" }, { "closet", "clothing" },
    { "laundry", "clothing" } }
LA.ENTRY = { hall = true, hallway = true, entry = true, livingroom = true, garage = true, foyer = true }
function LA.ctype(c) local t = ""; pcall(function() t = string.lower(tostring(c:getType() or "")) end); return t end
function LA.roomName(sq)
    local n = nil
    pcall(function()
        local room = sq:getRoom()
        if room == nil then return end -- outdoors: indexing nil logs an error even inside pcall
        local def = room:getRoomDef()
        if def then n = def:getName() end
        if n == nil then n = room:getName() end
    end)
    return n and string.lower(tostring(n)) or nil
end
function LA.roomBox(sq)
    local b = nil
    pcall(function()
        local room = sq:getRoom()
        local def = room and room:getRoomDef()
        if def == nil then return end
        b = { x1 = def:getX(), y1 = def:getY(), x2 = def:getX2() - 1, y2 = def:getY2() - 1, z = sq:getZ() }
    end)
    return b
end
-- the kinds a container at this square should hold (nil: not a store)
function LA.kindsFor(c, room)
    local t = LA.ctype(c)
    if not LA.STORABLE[t] then return nil end
    if LA.BY_CONTAINER[t] then return LA.BY_CONTAINER[t] end
    if room then for _, r in ipairs(LA.BY_ROOM) do if string.find(room, r[1], 1, true) then return { r[2] } end end end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- marks: ours vs yours
----------------------------------------------------------------------------------------------------------------
function LA.marks(baseId)
    local d = ST.data()
    local m = d.marks[baseId]
    if type(m) ~= "table" then m = { stores = {} }; d.marks[baseId] = m end
    if type(m.stores) ~= "table" then m.stores = {} end
    return m
end
function LA.dont(baseId)
    local d = ST.data()
    if type(d.dont[baseId]) ~= "table" then d.dont[baseId] = {} end
    return d.dont[baseId]
end
-- private: marked by a player, or in the room a player sleeps in
function LA.isPrivate(x, y, z)
    local d = ST.data()
    local key = ST.tkey(x, y, z)
    if d.private[key] then return true, d.private[key] end
    if set("stewardPrivateBedroom") ~= false and type(d.bedrooms) == "table" then
        for who, b in pairs(d.bedrooms) do
            if type(b) == "table" and (b.z or 0) == math.floor(z or 0) and x >= b.x1 and x <= b.x2 and y >= b.y1 and y <= b.y2 then return true, who end
        end
    end
    return false
end
function LA.setPrivate(player, x, y, z, on)
    x, y, z = K.cnum(x), K.cnum(y), K.cnum(z) or 0
    if x == nil or y == nil then return false, "args" end
    local d = ST.data()
    local key = ST.tkey(x, y, z)
    local who = ALifeSide.keyOf(player) or "you"
    if on == false then
        if d.private[key] ~= nil and d.private[key] ~= who and not ALifeSide.isAdmin(player) then return false, "not_yours" end
        d.private[key] = nil
        return true
    end
    if d.private[key] ~= nil and d.private[key] ~= who then return false, "not_yours" end -- (someone else's already)
    d.private[key] = who
    LA.stats.private = LA.stats.private + 1
    -- one of the Steward's stores on it: no longer a store (yours never are touched)
    local base = ST.base(player)
    if base then
        local m = LA.marks(base.id)
        local kinds = m.stores[key]
        if type(kinds) == "table" then
            local B, w = JB(), fn(ALifeCamp, "who") and ALifeCamp.who(player) or nil
            for kind in pairs(kinds) do if fn(B, "setStore") then pcall(B.setStore, base.id, x, y, z, kind, false, w) end end
            m.stores[key] = nil
        end
    end
    return true
end
-- the room each player sleeps in (seen asleep inside the base)
function LA.watchSleep(player)
    local base = ST.base(player)
    local box = base and ST.box(base) or nil
    if box == nil then return end
    local d = ST.data()
    d.bedrooms = type(d.bedrooms) == "table" and d.bedrooms or {}
    for _, p in ipairs(ALifeSide.online()) do
        local asleep = false
        pcall(function() asleep = p:isAsleep() == true end)
        local x, y, z = K.pos(p)
        if asleep and x and K.inBase(box, x, y) then
            local sq = ST.sq(x, y, z)
            local b = sq and LA.roomBox(sq) or nil
            if b == nil then b = { x1 = math.floor(x) - 2, y1 = math.floor(y) - 2, x2 = math.floor(x) + 2, y2 = math.floor(y) + 2, z = math.floor(z or 0) } end
            d.bedrooms[ALifeSide.keyOf(p) or "you"] = b
        end
    end
end
-- your edits since: a Steward store kind you took off, a zone you removed = a "don't" note
function LA.sweep(base)
    if base == nil then return 0 end
    local m, no = LA.marks(base.id), LA.dont(base.id)
    local B = JB()
    local n = 0
    for key, kinds in pairs(m.stores) do
        local x, y, z = string.match(key, "^(-?%d+),(-?%d+),(-?%d+)$")
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        local st = (x and fn(B, "storeAt")) and B.storeAt(base, x, y, z) or nil
        local left = 0
        for kind in pairs(kinds) do
            if st == nil or type(st.kinds) ~= "table" or not st.kinds[kind] then
                kinds[kind] = nil; no[key .. ":" .. kind] = true; n = n + 1
            else left = left + 1 end
        end
        if left == 0 then m.stores[key] = nil end
    end
    if m.woodlot then
        local found = false
        for _, z in ipairs(fn(B, "zonesOf") and B.zonesOf(base, "woodlot") or {}) do if z.id == m.woodlot then found = true end end
        if not found then m.woodlot = nil; no.woodlot = true; n = n + 1 end
    end
    local M = K.M()
    if m.haul and M and fn(M, "cpData") then
        local found = false
        for _, a in ipairs(M.cpData().areas or {}) do if a.id == m.haul then found = true end end
        if not found then m.haul = nil; no.haul = true; n = n + 1 end
    end
    if m.wz and M and fn(M, "wzData") then
        if M.wzData().zones[tostring(m.wz)] == nil then m.wz = nil; no.wz = true; n = n + 1 end
    end
    LA.stats.dont = LA.stats.dont + n
    return n
end

----------------------------------------------------------------------------------------------------------------
-- laying it out
----------------------------------------------------------------------------------------------------------------
local function centre(a) return math.floor((a.x1 + a.x2) / 2), math.floor((a.y1 + a.y2) / 2) end
function LA.mainArea(base)
    local best = nil
    for _, a in ipairs(ST.areasOf(base)) do
        if a.role == "main" then return a end
        if a.role == "quarters" and best == nil then best = a end
    end
    return best or ST.box(base)
end
-- every store-worthy container on the base's loaded squares: { x, y, z, c, room, kinds, cap }
function LA.containers(base)
    local box = ST.box(base)
    if box == nil then return nil end
    local cx, cy = centre(box)
    local main = LA.mainArea(base)
    local mx, my = centre(main or box)
    if ST.sq(mx, my, 0) == nil and ST.sq(cx, cy, 0) == nil then return nil end -- not loaded: later
    -- where to look: the buildings (main / quarters) and a few tiles round them; no buildings: the middle of the grounds
    local rects = {}
    for _, a in ipairs(ST.areasOf(base)) do
        if a.role == "main" or a.role == "quarters" then
            rects[#rects + 1] = { x1 = math.max(box.x1, a.x1 - 6), y1 = math.max(box.y1, a.y1 - 6), x2 = math.min(box.x2, a.x2 + 6), y2 = math.min(box.y2, a.y2 + 6) }
        end
    end
    if #rects == 0 then rects[1] = { x1 = math.max(box.x1, cx - 30), y1 = math.max(box.y1, cy - 30), x2 = math.min(box.x2, cx + 29), y2 = math.min(box.y2, cy + 29) } end
    local out, seen = {}, {}
    for _, r in ipairs(rects) do
    for z = 0, 1 do
        for x = r.x1, r.x2 do
            for y = r.y1, r.y2 do
                local sq = (not seen[x .. "," .. y .. "," .. z]) and ST.sq(x, y, z) or nil
                seen[x .. "," .. y .. "," .. z] = true
                if sq then
                    local list = nil
                    pcall(function() list = sq:getObjects() end)
                    if list then
                        for i = 0, list:size() - 1 do
                            local o = list:get(i)
                            local c = nil
                            pcall(function() c = o:getContainer() end)
                            if c ~= nil then
                                local room = LA.roomName(sq)
                                local cap = 0
                                pcall(function() cap = tonumber(c:getCapacity()) or 0 end)
                                out[#out + 1] = { x = x, y = y, z = z, c = c, room = room, kinds = LA.kindsFor(c, room), cap = cap, t = LA.ctype(c),
                                    outside = room == nil }
                                break
                            end
                        end
                    end
                end
            end
        end
    end
    end
    return out, main
end
local function who(player) return fn(ALifeCamp, "who") and ALifeCamp.who(player) or nil end
-- mark kind on a tile as the Steward. Returns true when Jeem took it.
function LA.mark(player, base, x, y, z, kind)
    local key = ST.tkey(x, y, z)
    local no = LA.dont(base.id)
    if no[key .. ":" .. kind] then LA.stats.skipped = LA.stats.skipped + 1; return false, "dont" end
    if LA.isPrivate(x, y, z) then LA.stats.skipped = LA.stats.skipped + 1; return false, "private" end
    local B = JB()
    if not fn(B, "setStore") then return false, "nojeem" end
    local ok, done, why = pcall(B.setStore, base.id, x, y, z, kind, true, who(player))
    if not ok or done ~= true then return false, ok and why or "error" end
    local m = LA.marks(base.id)
    m.stores[key] = type(m.stores[key]) == "table" and m.stores[key] or {}
    m.stores[key][kind] = true
    LA.stats.stores = LA.stats.stores + 1
    return true
end
-- the stores. Returns how many tiles got a mark.
function LA.stores(player, base)
    local list, main = LA.containers(base)
    if list == nil then return nil end
    local per = math.max(1, num("stewardLayoutPerKind"))
    local B = JB()
    local have = {}
    for _, st in ipairs(ST.storesOf(base)) do for k, on in pairs(st.kinds or {}) do if on then have[k] = (have[k] or 0) + 1 end end end
    local mx, my = centre(main or ST.box(base))
    -- best first: cold storage, then the room's own kind, near the main house
    table.sort(list, function(a, b)
        local ac, bc = (a.t == "fridge" or a.t == "freezer") and 0 or 1, (b.t == "fridge" or b.t == "freezer") and 0 or 1
        if ac ~= bc then return ac < bc end
        local ad, bd = K.d2(a.x, a.y, mx, my), K.d2(b.x, b.y, mx, my)
        if ad ~= bd then return ad < bd end
        return a.x * 100000 + a.y < b.x * 100000 + b.y
    end)
    local n = 0
    local used = {}
    for _, e in ipairs(list) do
        local key = ST.tkey(e.x, e.y, e.z)
        local taken = fn(B, "storeAt") and B.storeAt(base, e.x, e.y, e.z) or nil -- yours (or anyone's): never touched
        if taken == nil and e.kinds then
            local any = false
            for i, kind in ipairs(e.kinds) do
                -- a garage's first tools box, then materials
                if kind == "tools" and (have.tools or 0) >= per then kind = "materials" end
                if (have[kind] or 0) < per and LA.mark(player, base, e.x, e.y, e.z, kind) then have[kind] = (have[kind] or 0) + 1; any = true end
            end
            if any then n = n + 1; used[key] = true end
        end
    end
    -- the drop box: the biggest box by the way in (entry rooms, the garage, the yard), nearest the main house
    if (have.dropbox or 0) == 0 then
        local best, bs = nil, nil
        for _, e in ipairs(list) do
            local key = ST.tkey(e.x, e.y, e.z)
            if not used[key] and LA.STORABLE[e.t] and e.t ~= "fridge" and e.t ~= "freezer" and (fn(B, "storeAt") and B.storeAt(base, e.x, e.y, e.z)) == nil
                and not LA.isPrivate(e.x, e.y, e.z) then
                local entry = e.outside or (e.room and LA.ENTRY[e.room]) or false
                local s = e.cap + (entry and 100 or 0) - math.sqrt(K.d2(e.x, e.y, mx, my))
                if bs == nil or s > bs then best, bs = e, s end
            end
        end
        if best and LA.mark(player, base, best.x, best.y, best.z, "dropbox") then n = n + 1 end
    end
    return n
end
-- the woodlot: the thickest stand of trees near the base (10 x 10 cells, nearer is better)
function LA.woodlot(player, base)
    local B = JB()
    local m, no = LA.marks(base.id), LA.dont(base.id)
    if no.woodlot or m.woodlot or not fn(B, "addZone") then return false end
    if #(fn(B, "zonesOf") and B.zonesOf(base, "woodlot") or {}) > 0 then return false end -- you marked one
    local box = ST.box(base)
    if box == nil then return false end
    local far = math.max(10, num("stewardWoodlotTiles"))
    local cx, cy = centre(box)
    local best, bs = nil, nil
    for gx = box.x1 - far, box.x2 + far, 10 do
        for gy = box.y1 - far, box.y2 + far, 10 do
            if not (gx + 9 >= box.x1 and gx <= box.x2 and gy + 9 >= box.y1 and gy <= box.y2) then
                local trees = 0
                for x = gx, gx + 9 do
                    for y = gy, gy + 9 do
                        local sq = ST.sq(x, y, 0)
                        if sq then local t = false; pcall(function() t = sq:HasTree() == true end); if t then trees = trees + 1 end end
                    end
                end
                if trees >= 6 then
                    local s = trees / (1 + math.sqrt(K.d2(gx + 5, gy + 5, cx, cy)) / 20)
                    if bs == nil or s > bs then best, bs = { x1 = gx, y1 = gy, x2 = gx + 9, y2 = gy + 9 }, s end
                end
            end
        end
    end
    if best == nil then return false end
    local ok, zone = pcall(B.addZone, base.id, { kind = "woodlot", x1 = best.x1 - 2, y1 = best.y1 - 2, x2 = best.x2 + 2, y2 = best.y2 + 2, z = 0 }, who(player))
    if not ok or type(zone) ~= "table" then return false end
    m.woodlot = zone.id
    LA.stats.zones = LA.stats.zones + 1
    return true
end
-- haul & sort over the base (our camp's collect area; capped at its biggest side, centred on the main house)
function LA.haul(player, base)
    local M = K.M()
    local m, no = LA.marks(base.id), LA.dont(base.id)
    if no.haul or m.haul or M == nil or not fn(M, "cpData") then return false end
    local d = M.cpData()
    d.areas = type(d.areas) == "table" and d.areas or {}
    local cfg = type(M.cpCfg) == "table" and M.cpCfg or {}
    if #d.areas >= (tonumber(cfg.maxHaulAreas) or 4) then return false end
    local box = ST.box(base)
    if box == nil then return false end
    local side = tonumber(cfg.maxSide) or 40
    local mx, my = centre(LA.mainArea(base) or box)
    local half = math.floor(side / 2)
    local a = { x1 = math.max(box.x1, mx - half), y1 = math.max(box.y1, my - half), x2 = math.min(box.x2, mx + half - 1), y2 = math.min(box.y2, my + half - 1), z = 0 }
    d.nextArea = tonumber(d.nextArea) or 1
    a.id = d.nextArea
    d.nextArea = d.nextArea + 1
    a.steward = true
    d.areas[#d.areas + 1] = a
    M.cpScan = nil
    m.haul = a.id
    LA.stats.haul = LA.stats.haul + 1
    return true
end
-- the far corner of the grounds from the main house (bodies, burning)
function LA.farCorner(base)
    local box = ST.box(base)
    if box == nil then return nil end
    local mx, my = centre(LA.mainArea(base) or box)
    local best, bd = nil, -1
    for _, c in ipairs({ { box.x1 + 1, box.y1 + 1 }, { box.x2 - 1, box.y1 + 1 }, { box.x1 + 1, box.y2 - 1 }, { box.x2 - 1, box.y2 - 1 } }) do
        local dd = K.d2(c[1], c[2], mx, my)
        if dd > bd then best, bd = { x = c[1], y = c[2], z = 0 }, dd end
    end
    return best
end
-- H11 bodies: a work zone over the base, piled in the far corner (and Jeem's dump there when it has none)
function LA.bodies(player, base)
    local M = K.M()
    local m, no = LA.marks(base.id), LA.dont(base.id)
    local spot = LA.farCorner(base)
    if spot == nil then return false end
    local B = JB()
    if base.dump == nil and not no.dump and fn(B, "setDump") then
        local ok, done = pcall(B.setDump, base.id, spot.x, spot.y, spot.z, who(player))
        if ok and done then m.dump = true end
    end
    if no.wz or m.wz or M == nil or not fn(M, "wzAddZone") or not fn(M, "wzData") then return m.dump == true end
    local box = ST.box(base)
    local mg = math.max(0, num("stewardBodyMargin"))
    local far = 75
    if fn(M, "wzOpt") then far = tonumber(M.wzOpt("WZMaxDistance")) or 75 end
    mg = math.min(mg, far)
    local area = { x1 = box.x1 - mg, y1 = box.y1 - mg, x2 = box.x2 + mg, y2 = box.y2 + mg, z = 0 }
    local kind = "pile"
    local zn = M.wzAddZone(area, { x = spot.x, y = spot.y, z = spot.z, kind = kind })
    if type(zn) ~= "table" then return false end
    zn.steward = true
    m.wz = zn.id
    LA.stats.bodies = LA.stats.bodies + 1
    return true
end
-- the whole layout. Returns a report line, or nil (nothing to do / not loaded yet)
function LA.layout(player, base)
    local m = LA.marks(base.id)
    local n = LA.stores(player, base)
    if n == nil then return nil end -- not loaded: try again later
    local wl = LA.woodlot(player, base)
    local hl = LA.haul(player, base)
    local bd = LA.bodies(player, base)
    m.done = K.hours()
    local parts = {}
    if n > 0 then parts[#parts + 1] = "marked out the stores" end
    if wl then parts[#parts + 1] = "picked a woodlot" end
    if hl then parts[#parts + 1] = "set the loose stuff to be sorted" end
    if bd then parts[#parts + 1] = "chose where the bodies go" end
    if #parts == 0 then return "Looked the place over; you'd already set it up." end
    return "Walked the base: " .. table.concat(parts, ", ") .. ". Change anything you like; they'll leave your marks alone."
end

-- the project (in the base: just happens on Advisor)
ST.addProject({ id = "layout", label = "Lay out the base", setting = "stewardAutoLayout",
    need = function(ctx) local m = LA.marks(ctx.base.id); return m.done == nil and 3 or 0 end,
    run = function(ctx) return LA.layout(ctx.player, ctx.base) end })

-- every hour: whose bedroom is whose, your edits, and a pass right after founding
function LA.hourly(player, h)
    if not ST.on() then return end
    pcall(LA.watchSleep, player)
    local base = ST.base(player)
    if base == nil then return end
    pcall(LA.sweep, base)
    local m = LA.marks(base.id)
    if m.done == nil and not m.poked and set("stewardAutoLayout") ~= false then m.poked = true; ST.poke("founded") end
end
K.hourly(TAG, function(p, h) LA.hourly(p, h) end)

-- haul & sort never takes from a private container or out of a store (a store isn't loose loot)
function LA.install()
    local M = K.M()
    if M == nil then return false end
    K.wrap(M, "cpHaulList", "steward:haul", function(orig)
        return function(now, ...)
            local list = orig(now, ...)
            if type(list) ~= "table" then return list end
            local base = ST.base(K.player())
            local B = JB()
            local out = {}
            for _, e in ipairs(list) do
                local skip = false
                if not e.ground then
                    if LA.isPrivate(e.x, e.y, e.z) then skip = true
                    elseif base and fn(B, "storeAt") and B.storeAt(base, e.x, e.y, e.z) ~= nil then skip = true end
                end
                if not skip then out[#out + 1] = e end
            end
            if #out ~= #list then M.cpScan = out end
            return out
        end
    end)
    return true
end

-- "Mine, leave it": the camp menu (right-click > Camp > Steward). The write runs on the world side (K.act / K.run: SP
-- directly, MP on the server as the sender, values checked there).
-- (mode "on" / "off": a false argument doesn't survive the trip to the server)
K.act("stewardPrivate", function(player, x, y, z, mode)
    local ok = LA.setPrivate(player, x, y, z, not (mode == "off" or mode == false))
    if not ok then return false end
end)
function LA.privateWho(x, y, z) local _, w = LA.isPrivate(x, y, z); return w end
local function hasContainer(sq)
    local yes = false
    pcall(function()
        local objs = sq:getObjects()
        for i = 0, objs:size() - 1 do if objs:get(i):getContainer() ~= nil then yes = true; break end end
    end)
    return yes
end
function LA.menu(child, off, player, x, y, z)
    if not ST.on() then return end
    local sq = ST.sq(x, y, z)
    if sq == nil or not hasContainer(sq) then return end
    local m = child("Steward")
    local w = LA.privateWho(x, y, z)
    local me = ALifeSide.keyOf(player) or "you"
    if w == nil then
        m:addOption("Mine, leave it (never a store, never hauled from)", nil, function() K.run("stewardPrivate", player, x, y, z, "on") end)
    elseif w == me then
        m:addOption("Not mine any more (the camp may use it)", nil, function() K.run("stewardPrivate", player, x, y, z, "off") end)
    else
        local o = m:addOption("Someone else's: the camp leaves it alone")
        off(o, "Private to another player, or in a room someone sleeps in.")
    end
end
if not LA._menu then LA._menu = true; K.addMenu(function(...) return LA.menu(...) end) end

pcall(LA.install)
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        pcall(LA.install)
        log("ready v" .. LA.VERSION .. ": the Steward lays out the base (" .. (set("stewardAutoLayout") ~= false and "on" or "off") .. "), your marks win, private containers left alone")
    end)
end
return LA
