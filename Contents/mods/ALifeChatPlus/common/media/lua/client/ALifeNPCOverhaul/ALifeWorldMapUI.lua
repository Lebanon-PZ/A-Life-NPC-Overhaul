-- A-Life NPC Overhaul pre-1.0: THE WORLD ON YOUR MAP, the screen (docs/PLAN-WORLD-MAP.md W2, W3, W13, W15, W19).
-- Marks on the VANILLA world map as real map annotations (symbols API v2, read in 42.23 ISUI/Maps):
--   * one fact = a stamp (vanilla symbol: House, Star, X, Exclamation, Diamond, ArrowEast, Skull, Cross) + the text in
--     the hand of who told you: the handwritten note layer in pen ink by source (your own black pen, a scout's blue,
--     a trader's green, a rumour in faint pencil, threats in red) and the radio in the typed street layer; a second,
--     smaller line says when and from whom (NEW until you've had it on screen). Old news fades.
--   * only OUR marks are ever touched (each found by its exact text / symbol and spot); a mark you rub off stays off
--     until there's newer news; the vanilla Forget button counts as rubbing them all off.
--   * hover a mark: a small card; click it: the World window on that group; right-click the map: pin a place.
--   * a "W" button on the vanilla button bar (count of new marks on it) opens the World window, a FLOATING window
--     (Joe Dec 5): Groups (what happened, what they say about you, orders, send a scout, tell them), History (dated,
--     RimWorld style, struck lines say why), About you, Pins. A slim strip at the top of the map: news count, kind
--     filters, whether news can reach you.
--   * talk (radial on a person): what's happening around here / buy what they know / tell them what you know.
-- Client only. Data comes from the world side's views (ALifeRemote: SP direct, MP the server's answer).
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISTextBox"

ALifeWorldMapUI = ALifeWorldMapUI or {}
local U = ALifeWorldMapUI
local TAG = "[ALifeWorldMapUI]"
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function MT() return type(ALifeLLMTalk) == "table" and ALifeLLMTalk or nil end
local function setting(k, d)
    local m = MT()
    local v = nil
    if m ~= nil and type(m.settings) == "table" then v = m.settings[k] end
    if v == nil then return d end
    return v
end
local function on() return setting("wlOn", true) ~= false end
local function player() local p = nil; pcall(function() p = getSpecificPlayer(0) end); return p end
local function nowMs() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
local function view(name, fallback)
    local R = ALifeRemote
    if not fn(R, "get") then return fallback end
    local ok, v = pcall(R.get, name, player())
    if ok and type(v) == "table" then return v end
    return fallback
end
local function send(name, args) if type(ALifeCmd) == "table" and fn(ALifeCmd, "send") then pcall(ALifeCmd.send, player(), name, args or {}) end end
local FONT_S = UIFont.Small
local FONT_M = UIFont.Medium
local function fh(font, d) local v = nil; pcall(function() v = getTextManager():getFontHeight(font) end); return tonumber(v) or d end
local HS = fh(UIFont.Small, 15)
local HM = fh(UIFont.Medium, 19)
local function tw(font, s) local v = nil; pcall(function() v = getTextManager():MeasureStringX(font, tostring(s or "")) end); return tonumber(v) or #tostring(s or "") * 7 end
local function wrap(font, s, w)
    local out, line = {}, ""
    for word in string.gmatch(tostring(s or ""), "%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if tw(font, try) > w and line ~= "" then out[#out + 1] = line; line = word else line = try end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end
local function toast(text, bad)
    local m = MT()
    if m and fn(m, "momToast") then pcall(m.momToast, text, bad and 1 or 0.9, bad and 0.55 or 0.85, bad and 0.5 or 0.6) return end
    local p = player()
    if p and HaloTextHelper and fn(HaloTextHelper, "addText") then pcall(HaloTextHelper.addText, p, text) end
end
U.stats = U.stats or { placed = 0, removed = 0, erased = 0, passes = 0, clicks = 0 }
U.stats.failed = U.stats.failed or 0
U.retry = U.retry or {}   -- id -> adds that did not land since the map opened (3 tries, then it waits for the next open)
U.ADDS_PER_PASS = 20

----------------------------------------------------------------------------------------------------------------
-- the hands (pens) and stamps
----------------------------------------------------------------------------------------------------------------
U.INK = { you = { 0.129, 0.129, 0.129 }, scout = { 0.156, 0.188, 0.49 }, trader = { 0.06, 0.39, 0.17 }, radio = { 0.1, 0.1, 0.1 },
    rumour = { 0.2, 0.2, 0.2 }, threat = { 0.65, 0.054, 0.054 } }
U.INK_UI = { you = { 0.92, 0.9, 0.86 }, scout = { 0.62, 0.76, 0.94 }, trader = { 0.66, 0.83, 0.62 }, radio = { 0.9, 0.9, 0.9 }, rumour = { 0.72, 0.71, 0.68 }, threat = { 0.94, 0.4, 0.38 } }
U.STAMP = { camp = "House", took = "Star", fight = "X", threat = "Exclamation", fell = "Diamond", caravan = "ArrowEast", horde = "Skull", grave = "Cross", news = "Circle",
    chance = "Diamond", ways = "Circle" }
-- Brain 6 (V2.6): "ways" = the belief layer (one short mark per group whose ways you heard), toggled like the others
U.KINDS = { { "camp", "Camps" }, { "took", "Takeovers" }, { "fight", "Fights" }, { "threat", "Threats" }, { "chance", "Opportunities" }, { "ways", "Ways" } }
U.KIND_OF = { camp = "camp", took = "took", fight = "fight", threat = "threat", fell = "chance", caravan = "chance", horde = "chance", grave = "chance", news = "took",
    chance = "chance", ways = "ways" }
U.off = U.off or {}
-- colour by what it is (dark enough to read on the map's paper); size by how big the news is (shared WL.BIG weights)
U.KCOL = { camp = { 0.08, 0.42, 0.18 }, took = { 0.78, 0.38, 0.04 }, fight = { 0.72, 0.14, 0.10 }, threat = { 0.86, 0.04, 0.04 },
    fell = { 0.45, 0.18, 0.55 }, caravan = { 0.10, 0.32, 0.70 }, horde = { 0.18, 0.40, 0.40 }, grave = { 0.38, 0.38, 0.40 },
    news = { 0.40, 0.26, 0.10 }, chance = { 0.62, 0.48, 0.05 }, ways = { 0.30, 0.22, 0.62 } }
U.BIG = { threat = 6, fell = 5, took = 5, fight = 4, camp = 3, news = 3, grave = 3, horde = 2, caravan = 1, chance = 2, ways = 1 }
function U.sizeOf(k)
    if setting("wlSizeKind", true) == false then return 1 end
    return 0.85 + 0.07 * (U.BIG[k] or 2)
end

----------------------------------------------------------------------------------------------------------------
-- W2 our marks on the vanilla map (placed list kept in the save, so we know our own after a reload)
----------------------------------------------------------------------------------------------------------------
function U.placed()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_WorldMapMarks") end
    if type(d) ~= "table" then U._mem = U._mem or {}; d = U._mem end
    if type(d.m) ~= "table" then d.m = {} end
    return d.m
end
local function symbols()
    local map = ISWorldMap_instance
    if map == nil or map.mapAPI == nil then return nil, nil end
    local sym = nil
    pcall(function() sym = map.mapAPI:getSymbolsAPIv2() end)
    return sym, map
end
-- One walk over the map's symbols per pass: text -> { {i, x, y} }, stamp id -> { {i, x, y} }. Looking a mark up is then a
-- table read. Removing a symbol shifts the indexes after it, so a removal drops the table and the next lookup walks again.
local inPass, curIdx = false, nil
local function indexSyms(sym)
    local idx = { t = {}, s = {} }
    pcall(function()
        for i = 0, sym:getSymbolCount() - 1 do
            local s = sym:getSymbolByIndex(i)
            if s ~= nil then
                local key, bucket = nil, nil
                if s:isText() then key, bucket = s:getUntranslatedText(), idx.t else key, bucket = s:getSymbolID(), idx.s end
                if key ~= nil then
                    local l = bucket[key]
                    if l == nil then l = {}; bucket[key] = l end
                    l[#l + 1] = { i = i, x = s:getWorldX(), y = s:getWorldY() }
                end
            end
        end
    end)
    return idx
end
-- find one of our symbols: kind "t" (text) / "s" (stamp), by its text or symbol id and its spot (the last one wins)
local function findSym(sym, kind, key, x, y)
    if key == nil then return nil end
    if curIdx == nil then curIdx = indexSyms(sym) end
    local l = (kind == "t" and curIdx.t or curIdx.s)[key]
    if l == nil then return nil end
    for j = #l, 1, -1 do
        local e = l[j]
        if math.abs(e.x - x) < 1 and math.abs(e.y - y) < 1 then return e.i end
    end
    return nil
end
-- take one placed mark off the map. With a bag, only collects the symbol indexes (one batch removal later, one re-walk).
local function removeSpec(sym, p, bag)
    if type(p) ~= "table" or not tonumber(p.x) then return end
    for _, part in ipairs({ { "t", p.t1 }, { "t", p.t2 }, { "s", p.tex }, { "t", p.cl } }) do
        if part[2] then
            local i = findSym(sym, part[1], part[2], p.x, p.y)
            if i ~= nil then
                if bag then bag[i] = true else pcall(function() sym:removeSymbolByIndex(i) end); U.stats.removed = U.stats.removed + 1; curIdx = nil end
            end
        end
    end
    if not bag then curIdx = nil end
end
local function flushRemoves(sym, bag)
    local list = {}
    for i in pairs(bag) do list[#list + 1] = i end
    if #list == 0 then return end
    table.sort(list, function(a, b) return a > b end)
    for _, i in ipairs(list) do pcall(function() sym:removeSymbolByIndex(i) end); U.stats.removed = U.stats.removed + 1 end
    curIdx = nil
end
local function layerOf(sym, ink)
    local l = nil
    pcall(function() l = sym:getDefaultTextLayerID() end)
    return l
end
-- true only when the call worked and a symbol came back; the error text otherwise
local function addText(sym, text, layer, x, y, rgb, a, scale, ax, ay, minZ, maxZ)
    local s = nil
    local ok, err = pcall(function()
        s = layer and sym:addUntranslatedText(text, layer, x, y) or sym:addUntranslatedText(text, nil, x, y)
        s:setRGBA(rgb[1], rgb[2], rgb[3], a)
        s:setAnchor(ax, ay)
        s:setScale(scale)
        if minZ and minZ > 0 then s:setMinZoom(minZ) end
        if maxZ and maxZ > 0 then s:setMaxZoom(maxZ) end
    end)
    if ok and s ~= nil then return true end
    return false, ok and "no symbol came back" or tostring(err)
end
-- true only when every part (texture, texts) landed. A part that fails takes back what this call already added (new
-- symbols are appended, so everything past the old count is ours). Text already on the map at the spot is reused.
local function addSpec(sym, p)
    if (U.debugFailAdds or 0) > 0 then U.debugFailAdds = U.debugFailAdds - 1; return false, "debug: add failed on purpose" end
    local sz = tonumber(p.sz) or 1
    local base = 1
    pcall(function() base = tonumber(ISMap.SCALE) or 1 end)
    local scale = base * (tonumber(setting("wlMarkScale", 100)) or 100) / 100 * sz
    local rgb = p.rgb or U.INK[p.ink] or U.INK.you
    local d = tonumber(p.d) or 0   -- stacked: how far down (in lines of base text) this mark is written from the spot
    local a = p.alpha or 1
    local layer = layerOf(sym, p.ink)
    local minZ = tonumber(p.minZ) or 0
    local detail = tonumber(setting("wlDetailZoom", 0)) or 0
    if findSym(sym, "t", p.t1, p.x, p.y) ~= nil and (p.t2 == nil or findSym(sym, "t", p.t2, p.x, p.y) ~= nil)
        and (p.cl == nil or findSym(sym, "t", p.cl, p.x, p.y) ~= nil) and (p.tex == nil or findSym(sym, "s", p.tex, p.x, p.y) ~= nil) then
        return true -- already there
    end
    local n0 = 0
    pcall(function() n0 = sym:getSymbolCount() end)
    local function fail(err)
        pcall(function() for i = sym:getSymbolCount() - 1, n0, -1 do sym:removeSymbolByIndex(i) end end)
        curIdx = nil
        return false, err
    end
    if p.tex then
        local ts = nil
        local ok, err = pcall(function()
            ts = sym:addTexture(p.tex, p.x, p.y)
            ts:setRGBA(rgb[1], rgb[2], rgb[3], a)
            ts:setAnchor(1.0, 0.5 - d / math.max(0.5, sz * 1.2))
            ts:setScale(scale)
            if minZ > 0 then ts:setMinZoom(minZ) end
        end)
        if not ok or ts == nil then return fail(ok and "no texture came back" or tostring(err)) end
    end
    -- anchors are fractions of the text's own height: moving a text down d lines moves its anchor up d / height
    local ok, err = addText(sym, p.t1, layer, p.x, p.y, rgb, a, scale, 0.0, 1.0 - d / sz, minZ, nil)
    if not ok then return fail(err) end
    if p.t2 then
        ok, err = addText(sym, p.t2, layer, p.x, p.y, rgb, a * 0.85, scale * 0.8, 0.0, 0.0 - d / (0.8 * sz), math.max(minZ, detail), nil)
        if not ok then return fail(err) end
    end
    if p.cl then
        ok, err = addText(sym, p.cl, layer, p.x, p.y, U.INK.you, 1, scale, 0.5, 0.5, nil, tonumber(p.clZ))
        if not ok then return fail(err) end
    end
    -- the new symbols are at the end: the lookup table (if any) learns them without a re-walk
    if curIdx ~= nil then
        local function add(bucket, key, i) if key ~= nil then local l = bucket[key]; if l == nil then l = {}; bucket[key] = l end; l[#l + 1] = { i = i, x = p.x, y = p.y } end end
        local i = n0
        if p.tex then add(curIdx.s, p.tex, i); i = i + 1 end
        add(curIdx.t, p.t1, i); i = i + 1
        if p.t2 then add(curIdx.t, p.t2, i); i = i + 1 end
        if p.cl then add(curIdx.t, p.cl, i) end
    end
    return true
end
local function specOf(m)
    local old = string.find(tostring(m.a), "week", 1, true) or string.find(tostring(m.a), "long", 1, true)
    local alpha = (m.ink == "rumour") and 0.6 or 1
    if old and setting("wlFade", true) ~= false then alpha = alpha * 0.6 end
    local rgb = setting("wlColorKind", true) ~= false and U.KCOL[m.k] or nil
    return { v = m.v, x = m.x, y = m.y, t1 = tostring(m.t), t2 = ((m.new and setting("wlNew", true) ~= false) and "NEW - " or "") .. tostring(m.a) .. ", " .. tostring(m.s),
        tex = U.STAMP[m.k], ink = m.ink, alpha = alpha, rgb = rgb, sz = U.sizeOf(m.k), k = m.k }
end
local function sameSpec(a, b)
    return a and b and a.v == b.v and a.t1 == b.t1 and a.t2 == b.t2 and a.ink == b.ink and a.alpha == b.alpha and a.minZ == b.minZ and a.cl == b.cl
        and a.rgb == b.rgb and a.sz == b.sz and a.d == b.d
end
-- how big a placed mark really is on screen right now (the engine's own display box, as vanilla's symbol tools read it):
-- width of its widest line, height above (title) and below (small line) the spot. nil = not placed yet / unreadable.
local function measure(sym, p)
    local w, h1, h2 = nil, nil, nil
    pcall(function()
        local i1 = findSym(sym, "t", p.t1, p.x, p.y)
        if i1 ~= nil then
            local s = sym:getSymbolByIndex(i1)
            w, h1 = s:getDisplayWidth(), s:getDisplayHeight()
        end
        local i2 = p.t2 and findSym(sym, "t", p.t2, p.x, p.y) or nil
        if i2 ~= nil then
            local s = sym:getSymbolByIndex(i2)
            w = math.max(w or 0, s:getDisplayWidth())
            h2 = s:getDisplayHeight()
        end
    end)
    if tonumber(w) == nil or tonumber(h1) == nil then return nil end
    return { w = w, h1 = h1, h2 = tonumber(h2) or 0 }
end
-- marks whose boxes would overlap on screen are written one under the other (biggest news on top), never on top of each
-- other. Judged from each mark's UNSHIFTED box (so stacking itself never changes who overlaps) at the current zoom;
-- unmeasured marks use a guess until the next pass. Returns id -> lines down from the spot.
function U.stack(want, list, map)
    local out = {}
    if setting("wlStack", true) == false or map == nil then return out end
    local api = map.mapAPI
    local boxes = {}
    for _, m in ipairs(list) do
        local p = want[m.id]
        if p ~= nil then
            local ux, uy = nil, nil
            pcall(function() ux, uy = api:worldToUIX(m.x, m.y), api:worldToUIY(m.x, m.y) end)
            if tonumber(ux) and tonumber(uy) then
                local me = p.m or { w = 9 * #tostring(p.t1), h1 = 34, h2 = 22 }
                boxes[#boxes + 1] = { id = m.id, k = m.k, x1 = ux - 6, x2 = ux + me.w + 6, y1 = uy - me.h1 - 6, y2 = uy + me.h2 + 6 }
            end
        end
    end
    -- overlapping boxes (and chains of them) form one stack
    local group = {}
    for i = 1, #boxes do group[i] = i end
    local function find(i) while group[i] ~= i do group[i] = group[group[i]]; i = group[i] end return i end
    for i = 1, #boxes do
        for j = i + 1, #boxes do
            local a, b = boxes[i], boxes[j]
            if a.x1 < b.x2 and b.x1 < a.x2 and a.y1 < b.y2 and b.y1 < a.y2 then group[find(j)] = find(i) end
        end
    end
    local stacks = {}
    for i, b in ipairs(boxes) do
        local g = find(i)
        stacks[g] = stacks[g] or {}
        table.insert(stacks[g], b)
    end
    for _, members in pairs(stacks) do
        if #members > 1 then
            table.sort(members, function(a, b)
                local x, y = U.BIG[a.k] or 2, U.BIG[b.k] or 2
                if x ~= y then return x > y end
                return tostring(a.id) < tostring(b.id)
            end)
            local used = 0
            for _, b in ipairs(members) do
                out[b.id] = used
                local p = want[b.id]
                used = used + (p.sz or 1) * 1.8 + 0.5
            end
        end
    end
    return out
end
-- one pass: our marks match what you know (adds, updates, takes off, notices what you rubbed off)
local function syncPass(force)
    local sym, map = symbols()
    if sym == nil or not on() then return 0 end
    local now = nowMs()
    if not force and now - (U.lastSync or 0) < 2000 then return 0 end
    U.lastSync = now
    U.stats.passes = U.stats.passes + 1
    local marks = view("wlMarks", {})
    local placed = U.placed()
    -- one-time (per session) migration of rows saved before marks were checked: counted as landed only if the symbol is there
    if force and not U.migrated then
        U.migrated = true
        for id, p in pairs(placed) do
            if not p.erased and p.landed == nil then
                if findSym(sym, "t", p.t1, p.x, p.y) ~= nil then p.landed = true else placed[id] = nil end
            end
        end
    end
    local want = {}
    local list = {}
    for _, m in ipairs(marks) do
        if type(m) == "table" and m.id and m.k ~= "pin" and not m.gone and not U.off[U.KIND_OF[m.k] or "took"] then
            want[m.id] = specOf(m)
            list[#list + 1] = m
        end
    end
    -- clutter: four or more marks close together show as one "N things here" when zoomed out (setting wlClusterZoom)
    local cz = tonumber(setting("wlClusterZoom", 15)) or 0
    if cz > 0 then
        local cells = {}
        for _, m in ipairs(list) do
            local key = math.floor(m.x / 80) .. ":" .. math.floor(m.y / 80)
            cells[key] = cells[key] or {}
            table.insert(cells[key], m)
        end
        for _, ms in pairs(cells) do
            if #ms >= 4 then
                for i, m in ipairs(ms) do
                    local p = want[m.id]
                    p.minZ = cz
                    if i == 1 then p.cl = #ms .. " things here"; p.clZ = cz end
                end
            end
        end
    end
    -- what is on screen now: each placed mark's real size, then who overlaps whom
    for id, p in pairs(want) do
        local old = placed[id]
        if old and not old.erased then p.m = measure(sym, old) or old.m end
    end
    local down = U.stack(want, list, map)
    for id, p in pairs(want) do p.d = down[id] or 0 end
    -- off: gone, filtered, or no longer known (symbols collected, then taken off in one batch)
    local bag = {}
    for id, p in pairs(placed) do
        if want[id] == nil and not p.erased then removeSpec(sym, p, bag); placed[id] = nil end
        if p.erased and want[id] == nil then placed[id] = nil end
    end
    flushRemoves(sym, bag)
    -- on / changed / rubbed off. A mark counts as placed only when it landed; one that did not is tried again on later
    -- passes (3 tries per map open), and it is never read as "the player rubbed it off".
    local seen = {}
    local adds, failedNow, firstErr = 0, 0, nil
    local alive = true
    local function tryAdd(id, p)
        if (U.retry[id] or 0) >= 3 then return false end
        if adds >= U.ADDS_PER_PASS then return false end
        adds = adds + 1
        local ok, err = addSpec(sym, p)
        if ok then
            p.landed = true
            placed[id] = p
            U.stats.placed = U.stats.placed + 1
            U.retry[id] = nil
            return true
        end
        placed[id] = nil
        U.stats.failed = U.stats.failed + 1
        U.retry[id] = (U.retry[id] or 0) + 1
        failedNow = failedNow + 1
        if firstErr == nil then firstErr = tostring(err) end
        return false
    end
    for id, p in pairs(want) do
        -- the map closed mid-pass: stop here, what landed stays
        local up = false
        pcall(function() up = ISWorldMap_instance == map and map.mapAPI ~= nil and (map.isVisible == nil or map:isVisible()) end)
        if not up then alive = false; break end
        local old = placed[id]
        if old and old.erased then
            if tonumber(old.erased) ~= tonumber(p.v) then placed[id] = nil; old = nil end
        end
        if old and not old.erased then
            if sameSpec(old, p) then
                if old.landed ~= true then
                    -- a row from before marks were checked: only a symbol that is really there counts
                    if findSym(sym, "t", old.t1, old.x, old.y) ~= nil then old.landed = true else placed[id] = nil end
                elseif findSym(sym, "t", old.t1, old.x, old.y) == nil then
                    removeSpec(sym, old)
                    placed[id] = { erased = p.v }
                    U.stats.erased = U.stats.erased + 1
                    send("wlErased", { id = id, v = p.v })
                end
            elseif adds < U.ADDS_PER_PASS and (U.retry[id] or 0) < 3 then
                removeSpec(sym, old)
                placed[id] = nil
                tryAdd(id, p)
            end
        elseif old == nil then
            tryAdd(id, p)
        end
        -- seen: on screen now
        if map and placed[id] and not placed[id].erased then
            local ux, uy = nil, nil
            pcall(function() ux, uy = map.mapAPI:worldToUIX(p.x, p.y), map.mapAPI:worldToUIY(p.x, p.y) end)
            if ux and ux >= 0 and uy >= 0 and ux <= map.width and uy <= map.height then seen[#seen + 1] = id end
        end
    end
    if #seen > 0 then
        local args = {}
        for i = 1, math.min(38, #seen) do args["i" .. i] = seen[i] end
        send("wlSeen", args)
    end
    -- one log line per map open, only when something failed
    if failedNow > 0 then
        U.openFailed = (U.openFailed or 0) + failedNow
        if not U.openLogged then
            U.openLogged = true
            print(TAG .. " " .. failedNow .. " marks did not land (first error: " .. tostring(firstErr) .. ")")
        end
    end
    return #list
end
-- the pass runs with one lookup table over the map's symbols; it is dropped when the pass ends, however it ends
function U.sync(force)
    inPass, curIdx = true, nil
    local ok, r = pcall(syncPass, force)
    inPass, curIdx = false, nil
    if not ok then error(r, 0) end
    return r
end
-- the mark under the mouse: its fact row
function U.hit(map, x, y)
    local sym = nil
    pcall(function() sym = map.mapAPI:getSymbolsAPIv2() end)
    if sym == nil then return nil end
    local idx = nil
    pcall(function() idx = sym:hitTest(x, y) end)
    if idx == nil or idx < 0 then return nil end
    local s = nil
    pcall(function() s = sym:getSymbolByIndex(idx) end)
    if s == nil then return nil end
    local sx, sy, txt, sid = nil, nil, nil, nil
    pcall(function() sx, sy = s:getWorldX(), s:getWorldY(); if s:isText() then txt = s:getUntranslatedText() else sid = s:getSymbolID() end end)
    if sx == nil then return nil end
    for id, p in pairs(U.placed()) do
        if not p.erased and tonumber(p.x) and math.abs(p.x - sx) < 1 and math.abs(p.y - sy) < 1 and (txt == p.t1 or txt == p.t2 or txt == p.cl or sid == p.tex) then
            for _, m in ipairs(view("wlMarks", {})) do if m.id == id then return m, p end end
            return { id = id, t = p.t1 }, p
        end
    end
    return nil
end

----------------------------------------------------------------------------------------------------------------
-- the vanilla map: W button, top strip, hover card, click, right-click, Forget
----------------------------------------------------------------------------------------------------------------
local STRIP_BG = { r = 0.09, g = 0.094, b = 0.106, a = 0.88 }
function U.hookMap()
    if type(ISWorldMap) ~= "table" or ISWorldMap._alcpWorld then return ISWorldMap ~= nil end
    ISWorldMap._alcpWorld = true
    local create = ISWorldMap.createChildren
    ISWorldMap.createChildren = function(self, ...)
        local r = create(self, ...)
        pcall(U.addButtons, self)
        return r
    end
    local render = ISWorldMap.render
    ISWorldMap.render = function(self, ...)
        local r = render(self, ...)
        if on() then
            local ok, err = pcall(U.renderMap, self)
            if not ok and not U.renderFault then U.renderFault = true; print(TAG .. " draw failed (logged once): " .. tostring(err)) end
        end
        return r
    end
    local mm = ISWorldMap.onMouseMove
    ISWorldMap.onMouseMove = function(self, dx, dy, ...)
        local r = mm(self, dx, dy, ...)
        self.alcpHover = nil
        if on() and not self.dragging and self.symbolsUI and self.symbolsUI.currentTool == nil then
            local ok, m = pcall(U.hit, self, self:getMouseX(), self:getMouseY())
            if ok then self.alcpHover = m end
        end
        return r
    end
    local mu = ISWorldMap.onMouseUp
    ISWorldMap.onMouseUp = function(self, x, y, ...)
        local wasDrag, moved = self.dragging, self.dragMoved
        local tool = self.symbolsUI and self.symbolsUI.currentTool
        local r = mu(self, x, y, ...)
        if on() and wasDrag and not moved and tool == nil then
            local ok, m = pcall(U.hit, self, x, y)
            if ok and m then U.stats.clicks = U.stats.clicks + 1; U.open(m.g, m.id) end
        end
        return r
    end
    local rmu = ISWorldMap.onRightMouseUp
    ISWorldMap.onRightMouseUp = function(self, x, y, ...)
        if not on() or (self.symbolsUI and self.symbolsUI.currentTool ~= nil) then return rmu(self, x, y, ...) end
        local r = rmu(self, x, y, ...)
        local ok = pcall(U.rightMenu, self, x, y, r == true)
        if ok then return true end
        return r
    end
    local forget = ISWorldMap.onConfirmForget
    if type(forget) == "function" then
        ISWorldMap.onConfirmForget = function(self, button, ...)
            local r = forget(self, button, ...)
            if button and button.internal == "YES" then
                local placed = U.placed()
                for id in pairs(placed) do placed[id] = nil end
                send("wlErased", { all = true })
            end
            return r
        end
    end
    local show = ISWorldMap.ShowWorldMap
    ISWorldMap.ShowWorldMap = function(...)
        local r = show(...)
        U.retry, U.openLogged, U.openFailed = {}, nil, nil -- a map open: three fresh tries for every mark, one log line again
        pcall(U.sync, true)
        return r
    end
    return true
end
function U.addButtons(map)
    if not on() or map.buttonPanel == nil or map.closeBtn == nil then return end
    local bp = map.buttonPanel
    local size = map.closeBtn.height
    local b = ISButton:new(0, 0, size, size, "W", map, function() U.toggle() end)
    b:initialise(); b:instantiate()
    if type(AA_Tip) == "table" and fn(AA_Tip, "own") then pcall(AA_Tip.own, b, "The world: what your people know (groups, history, pins)") end
    -- before Close: shift Close right, put W in its place
    b:setX(map.closeBtn.x)
    map.closeBtn:setX(map.closeBtn.x + size + 10)
    bp:addChild(b)
    bp:shrinkWrap(0, 0, nil)
    bp:setX(map.width - 10 - bp.width)
    map.alcpWorldBtn = b
    -- the strip handle: the news count. Click = World window, drag = move the strip, right-click = spots
    local pill = ISButton:new(0, 14, 80, HS + 8, "No news", map, nil)
    pill:initialise(); pill:instantiate()
    pill.onMouseDown = U.pillDown
    pill.onMouseMove = U.pillMove
    pill.onMouseMoveOutside = U.pillMove
    pill.onMouseUp = U.pillUp
    pill.onMouseUpOutside = U.pillUpOutside
    pill.onRightMouseDown = function() return true end
    pill.onRightMouseUp = U.pillRight
    pill.alcpMap = map
    if type(AA_Tip) == "table" and fn(AA_Tip, "own") then pcall(AA_Tip.own, pill, "News. Click: the World window. Drag: move this strip. Right-click: pick a spot.") end
    map:addChild(pill)
    map.alcpPill = pill
    -- the strip: kind filters
    map.alcpChips = {}
    local x = 0
    for _, kv in ipairs(U.KINDS) do
        local k, label = kv[1], kv[2]
        local w = tw(FONT_S, label) + 16
        local c = ISButton:new(0, 14, w, HS + 8, label, map, function() U.off[k] = not U.off[k]; U.chipLook(map); U.sync(true) end)
        c:initialise(); c:instantiate()
        c.alcpKind = k
        map:addChild(c)
        map.alcpChips[#map.alcpChips + 1] = c
        x = x + w + 6
    end
    map.alcpChipsW = x
    U.chipLook(map)
end
function U.chipLook(map)
    for _, c in ipairs(map.alcpChips or {}) do
        local off = U.off[c.alcpKind]
        c.backgroundColor = off and { r = 0.85, g = 0.82, b = 0.74, a = 0.8 } or { r = 0.09, g = 0.094, b = 0.106, a = 0.88 }
        c.textColor = off and { r = 0.4, g = 0.38, b = 0.33, a = 1 } or { r = 0.91, g = 0.9, b = 0.88, a = 1 }
    end
end
-- where the strip sits (Joe Dec 6: other map mods use the top centre too, e.g. A-Qo-Life's toggle + caption).
-- spots: auto (top; bottom when a known top-centre mod is on), top, bottom, left (a column), custom (dragged; kept as
-- fractions of the map so it survives a resolution change). Saved per save in the UI store, chosen in game.
U.SPOTS = { { "auto", "Auto" }, { "top", "Top centre" }, { "bottom", "Bottom centre" }, { "left", "Left side (column)" } }
function U.topTaken()
    return type(AQoLife) == "table"
end
function U.spot()
    local st = U.uiStore()
    local s = st.stripPos
    if s ~= "top" and s ~= "bottom" and s ~= "left" and s ~= "custom" then s = "auto" end
    if s == "auto" then s = U.topTaken() and "bottom" or "top" end
    return s, st
end
-- lay the strip out: items = list of widths; returns list of {x, y}
function U.stripLayout(map, widths, h)
    local s, st = U.spot()
    local out = {}
    local vert = (s == "left") or (s == "custom" and st.vert == true)
    local total = 0
    for i, w in ipairs(widths) do total = total + w + (i > 1 and 8 or 0) end
    local colW = 0
    for _, w in ipairs(widths) do colW = math.max(colW, w) end
    local colH = #widths * (h + 4)
    local x, y
    if s == "top" then x, y = math.floor((map.width - total) / 2), 14
    elseif s == "bottom" then
        x, y = math.floor((map.width - total) / 2), map.height - h - 20
        -- vanilla button bar (bottom right): sit above it if the row would run into it
        local bp = map.buttonPanel
        if bp and tonumber(bp.x) and x + total > bp.x - 8 then y = math.min(y, bp.y - h - 8) end
    elseif s == "left" then x, y = 14, math.floor(map.height * 0.22)
    else
        x, y = math.floor((tonumber(st.sx) or 0.3) * map.width), math.floor((tonumber(st.sy) or 0.1) * map.height)
    end
    local maxX = map.width - (vert and colW or total) - 4
    local maxY = map.height - (vert and colH or h) - 4
    x = math.max(4, math.min(maxX, x)); y = math.max(4, math.min(maxY, y))
    for i, w in ipairs(widths) do
        out[i] = { x, y }
        if vert then y = y + h + 4 else x = x + w + 8 end
    end
    return out, s
end
function U.setSpot(s)
    local st = U.uiStore()
    st.stripPos = s
    if s ~= "custom" then st.vert = nil end
end
function U.pillDown(self, x, y)
    self.alcpDrag = true
    self.alcpMoved = 0
    self.pressed = true
    return true
end
function U.pillMove(self, dx, dy)
    if not self.alcpDrag then return end
    self.alcpMoved = (self.alcpMoved or 0) + math.abs(dx) + math.abs(dy)
    if self.alcpMoved < 5 then return end
    local map = self.alcpMap
    if map == nil then return end
    local st = U.uiStore()
    if st.stripPos ~= "custom" then
        local s = U.spot()
        st.vert = (s == "left") or nil
        st.stripPos = "custom"
    end
    local nx, ny = self:getX() + dx, self:getY() + dy
    st.sx = math.max(0, math.min(1, nx / math.max(1, map.width)))
    st.sy = math.max(0, math.min(1, ny / math.max(1, map.height)))
    self:setX(nx); self:setY(ny)
end
function U.pillUp(self, x, y)
    local click = self.alcpDrag and (self.alcpMoved or 0) < 5
    self.alcpDrag = false
    self.pressed = false
    if click then U.toggle() end
    return true
end
function U.pillUpOutside(self, x, y)
    self.alcpDrag = false
    self.pressed = false
end
function U.pillRight(self, x, y)
    local ctx = ISContextMenu.get(0, self:getAbsoluteX() + x, self:getAbsoluteY() + y)
    local cur = U.uiStore().stripPos or "auto"
    for _, kv in ipairs(U.SPOTS) do
        local id = kv[1]
        ctx:addOption((cur == id and "* " or "") .. "News strip: " .. kv[2], nil, function() U.setSpot(id) end)
    end
    if cur == "custom" then
        ctx:addOption("News strip: " .. (U.uiStore().vert and "lay it in a row" or "stack it in a column"), nil, function() local st = U.uiStore(); st.vert = not st.vert or nil end)
    end
    return true
end
function U.renderMap(map)
    U.sync(false)
    local st = view("wlStatus", {})
    -- strip: count + chips + contact
    local count = tonumber(st.newN) or 0
    local label = count > 0 and (count .. " new") or "No news"
    local cw = tw(FONT_S, label) + 16
    local contact = st.away and ("Away from camp. Last news reached you " .. tostring(st.last) .. ".") or (st.contact and "At camp: you hear what your people hear." or "")
    local kw = contact ~= "" and (tw(FONT_S, contact) + 20) or 0
    local h = HS + 8
    local widths = { cw }
    for _, c in ipairs(map.alcpChips or {}) do widths[#widths + 1] = c.width end
    if kw > 0 then widths[#widths + 1] = kw end
    local at = U.stripLayout(map, widths, h)
    local pill = map.alcpPill
    if pill then
        if pill.title ~= label then pill:setTitle(label) end
        pill:setWidth(cw)
        if not pill.alcpDrag or (pill.alcpMoved or 0) < 5 then pill:setX(at[1][1]); pill:setY(at[1][2]) end
        pill.backgroundColor = count > 0 and { r = 0.71, g = 0.33, b = 0.04, a = 0.95 } or { r = 0.15, g = 0.15, b = 0.16, a = 0.8 }
        pill.backgroundColorMouseOver = count > 0 and { r = 0.8, g = 0.4, b = 0.08, a = 1 } or { r = 0.24, g = 0.24, b = 0.26, a = 0.9 }
    end
    for i, c in ipairs(map.alcpChips or {}) do c:setX(at[i + 1][1]); c:setY(at[i + 1][2]) end
    if kw > 0 then
        local p = at[#at]
        map:drawRect(p[1], p[2], kw, h, STRIP_BG.a, STRIP_BG.r, STRIP_BG.g, STRIP_BG.b)
        map:drawText(contact, p[1] + 10, p[2] + 4, 0.91, 0.9, 0.88, 1, FONT_S)
    end
    -- the W button shows the count
    local b = map.alcpWorldBtn
    if b and count > 0 then
        local bx, by = b:getAbsoluteX() - map:getAbsoluteX(), b:getAbsoluteY() - map:getAbsoluteY()
        map:drawRect(bx + b.width - 16, by - 6, 18, HS, 1, 0.71, 0.33, 0.04)
        map:drawTextCentre(tostring(math.min(99, count)), bx + b.width - 7, by - 6, 1, 1, 1, 1, FONT_S)
    end
    -- hover card
    local m = map.alcpHover
    if type(m) == "table" and m.t then
        local mx, my = map:getMouseX() + 18, map:getMouseY() + 10
        local l1 = tostring(m.t)
        local l2 = (m.a and m.s) and (tostring(m.a) .. ", " .. tostring(m.s)) or ""
        local w = math.max(tw(FONT_S, l1), tw(FONT_S, l2)) + 20
        local h = HS * (l2 ~= "" and 2 or 1) + 14
        if mx + w > map.width then mx = map.width - w - 4 end
        map:drawRect(mx, my, w, h, 0.94, 0.09, 0.094, 0.106)
        map:drawRectBorder(mx, my, w, h, 0.6, 0.4, 0.4, 0.42)
        local ink = U.INK_UI[m.ink or "you"] or U.INK_UI.you
        map:drawText(l1, mx + 10, my + 7, ink[1], ink[2], ink[3], 1, FONT_S)
        if l2 ~= "" then map:drawText(l2, mx + 10, my + 7 + HS, 0.64, 0.63, 0.6, 1, FONT_S) end
    end
end
-- right-click on the map: pin a place (added to the vanilla admin / debug menu when that one shows)
U.PIN_KINDS = { { "stay", "Stay away" }, { "trade", "Trade" }, { "loot", "Loot" }, { "theirs", "Theirs" }, { "note", "Note..." } }
-- a context menu that is showing and has options in it
function U.menuOpen(ctx)
    if type(ctx) ~= "table" or ctx.javaObject == nil or type(ctx.getIsVisible) ~= "function" then return false end
    if not ctx:getIsVisible() then return false end
    if type(ctx.options) == "table" and #ctx.options > 0 then return true end
    return (tonumber(ctx.numOptions) or 0) > 1
end
function U.rightMenu(map, x, y, vanillaShown)
    if setting("wlPins", true) == false then error("pins off") end
    local wx, wy = map.mapAPI:uiToWorldX(x, y), map.mapAPI:uiToWorldY(x, y)
    -- add to the menu vanilla just built (admin / debug: Teleport Here etc.) when one is open. ISContextMenu.get
    -- clears the player's menu, so it is only called when nothing is showing (vanilla's map menu often returns nil,
    -- not true, so its return value alone can't tell us)
    local ctx = nil
    local open = type(getPlayerContextMenu) == "function" and getPlayerContextMenu(0) or nil
    if U.menuOpen(open) or (vanillaShown and open ~= nil) then ctx = open
    else ctx = ISContextMenu.get(0, x + map:getAbsoluteX(), y + map:getAbsoluteY()) end
    if ctx == nil then error("no context menu") end
    local o = ctx:addOption("Pin a place here", nil, nil)
    local sub = ISContextMenu:getNew(ctx)
    ctx:addSubMenu(o, sub)
    for _, kv in ipairs(U.PIN_KINDS) do
        local kind, label = kv[1], kv[2]
        sub:addOption(label, nil, function() U.askPinName(kind, wx, wy) end)
    end
    ctx:addOption("The world (what your people know)", nil, function() U.open(nil, nil) end)
end
function U.askPinName(kind, wx, wy)
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local modal = ISTextBox:new(sw / 2 - 180, sh / 2 - 70, 360, 140, "Name this place", "", nil, function(_, button)
        if button.internal == "OK" then
            local name = button.parent.entry:getText() or ""
            send("wlPin", { x = math.floor(wx), y = math.floor(wy), kind = kind, name = name })
        end
    end, 0)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
end

----------------------------------------------------------------------------------------------------------------
-- W19 the World window (floating; remembers where you left it)
----------------------------------------------------------------------------------------------------------------
ALifeWorldWindow = ISCollapsableWindow:derive("ALifeWorldWindow")
local W = ALifeWorldWindow
local PAD = 12
local C_TEXT, C_DIM, C_GOLD, C_RED, C_GREEN, C_BG = { 0.91, 0.9, 0.88 }, { 0.64, 0.63, 0.6 }, { 0.85, 0.64, 0.25 }, { 0.94, 0.4, 0.38 }, { 0.66, 0.83, 0.62 }, { 0.11, 0.117, 0.133 }
U.TABS = { { "groups", "Groups" }, { "chances", "Chances" }, { "history", "History" }, { "about", "About you" }, { "pins", "Pins" } }
function U.uiStore()
    local d = nil
    if type(ModData) == "table" and fn(ModData, "getOrCreate") then d = ModData.getOrCreate("ALifeChatPlus_WorldMapUI") end
    return type(d) == "table" and d or {}
end
function W:new(x, y, w, h)
    local o = ISCollapsableWindow.new(self, x, y, w, h)
    o.title = "The world"
    o.resizable = false
    o.tab = "groups"
    o.selG = nil
    o.backgroundColor = { r = 0.082, g = 0.086, b = 0.098, a = 0.96 }
    o.borderColor = { r = 0.23, g = 0.23, b = 0.25, a = 1 }
    return o
end
function W:createChildren()
    ISCollapsableWindow.createChildren(self)
    local th = self:titleBarHeight()
    self.tabBtns = {}
    local x = PAD
    local tabW = math.floor((self.width - PAD * 2) / #U.TABS)
    for _, kv in ipairs(U.TABS) do
        local id = kv[1]
        local b = ISButton:new(x, th + 8, tabW - 4, HS + 14, kv[2], self, function() self.tab = id; self:fill() end)
        b:initialise(); b:instantiate()
        b.alcpTab = id
        self:addChild(b)
        self.tabBtns[#self.tabBtns + 1] = b
        x = x + tabW
    end
    local top = th + 8 + HS + 22
    self.listTop = top
    self.list = ISScrollingListBox:new(PAD, top, self.width - PAD * 2, math.floor((self.height - top) * 0.46))
    self.list:initialise(); self.list:instantiate()
    self.list.itemheight = HS * 2 + 12
    self.list.font = FONT_S
    self.list.drawBorder = true
    self.list.backgroundColor = { r = 0.06, g = 0.063, b = 0.07, a = 0.9 }
    self.list.doDrawItem = U.drawItem
    self.list.alcpWin = self
    self.list:setOnMouseDownFunction(self, W.onPick)
    self:addChild(self.list)
    self.detailTop = top + self.list.height + 8
    -- detail buttons (Groups: orders + actions; Pins: find / remove; History: find)
    self.orderBtns = {}
    local ox = PAD
    for _, kv in ipairs({ { "none", "No orders" }, { "avoid", "Avoid" }, { "trade", "Trade" }, { "keep", "Keep out" }, { "hit", "Hit on sight" } }) do
        local id = kv[1]
        local w = tw(FONT_S, kv[2]) + 14
        local b = ISButton:new(ox, 0, w, HS + 8, kv[2], self, function() self:setOrder(id) end)
        b:initialise(); b:instantiate(); b.alcpOrder = id
        self:addChild(b)
        self.orderBtns[#self.orderBtns + 1] = b
        ox = ox + w + 4
    end
    local bw = math.floor((self.width - PAD * 2 - 16) / 3)
    self.btnScout = ISButton:new(PAD, 0, bw, 30, "Send a scout", self, function() if self.selG then send("wlScout", { g = self.selG }) end end)
    self.btnTell = ISButton:new(PAD + bw + 8, 0, bw, 30, "Tell them...", self, function() if self.selG then send("wlTellList", { to = self.selG }) end end)
    self.btnFind = ISButton:new(PAD + (bw + 8) * 2, 0, bw, 30, "Find on map", self, function() self:findSel() end)
    self.btnUnpin = ISButton:new(PAD + bw + 8, 0, bw, 30, "Remove pin", self, function() self:unpin() end)
    -- Brain 6: the wrongly blamed (search where the clue points, then bring proof), and Stop backing (V2.2, V2.10)
    self.btnSearch = ISButton:new(PAD, 0, bw, 30, "Search here", self, function() local it = self.selItem; if type(it) == "table" and it.id then send("oppClear", { id = it.id, step = "search" }) end end)
    self.btnProof = ISButton:new(PAD + bw + 8, 0, bw, 30, "Bring proof", self, function() local it = self.selItem; if type(it) == "table" and it.id then send("oppClear", { id = it.id, step = "clear" }) end end)
    self.btnUnback = ISButton:new(PAD, 0, bw, 30, "Stop backing", self, function() send("kmUnback", {}) end)
    for _, b in ipairs({ self.btnScout, self.btnTell, self.btnFind, self.btnUnpin, self.btnSearch, self.btnProof, self.btnUnback }) do b:initialise(); b:instantiate(); self:addChild(b) end
    self.btnScout.backgroundColor = { r = 0.85, g = 0.64, b = 0.25, a = 1 }
    self.btnScout.textColor = { r = 0.1, g = 0.08, b = 0.02, a = 1 }
    self:fill()
end
function W:onPick(item)
    if type(item) ~= "table" then return end
    if self.tab == "groups" or self.tab == "about" then self.selG = item.g end
    if (self.tab == "history" or self.tab == "chances") and item.x then U.find(item.x, item.y) end
    self.selItem = item
end
function W:setOrder(o)
    if self.selG == nil then return end
    send("wlOrder", { g = self.selG, o = o })
    for _, c in ipairs(self.cards or {}) do if c.g == self.selG then c.o = (o ~= "none") and o or nil end end
end
function W:findSel()
    local it = self.selItem
    if type(it) == "table" and it.x then U.find(it.x, it.y) end
end
function W:unpin()
    local it = self.selItem
    if type(it) == "table" and it.id and self.tab == "pins" then send("wlUnpin", { id = it.id }); self.list:removeItemByIndex(self.list.selected) end
end
-- rows per tab
function W:fill()
    if self.list == nil then return end
    self.list:clear()
    self.lastFill = nowMs()
    local w = self.list.width - 24
    if self.tab == "groups" or self.tab == "about" then
        self.cards = view("wlGroups", {})
        for _, c in ipairs(self.cards) do
            if self.tab == "groups" or c.y1 then
                local lines = {}
                if self.tab == "groups" then
                    for _, l in ipairs(wrap(FONT_S, c.l1 or "", w)) do lines[#lines + 1] = { l, C_DIM } end
                else
                    for j = 1, 3 do if c["y" .. j] then for _, l in ipairs(wrap(FONT_S, c["y" .. j], w)) do lines[#lines + 1] = { l, (c["w" .. j] == 1) and C_GREEN or C_RED } end end end
                end
                self.list:addItem(c.n, { kind = "card", c = c, g = c.g, x = c.x, y = c.y, lines = lines })
                self.list.items[#self.list.items].height = HM + 10 + HS * #lines + 8
            end
        end
        if #self.list.items == 0 then self.list:addItem("-", { kind = "empty", text = self.tab == "groups" and "You don't know of any groups yet. Traders, the radio, your scouts and your own eyes tell you about them." or "Nobody has said what they think of you yet." }); self.list.items[1].height = HS * 3 + 12 end
        if self.selG == nil and self.cards[1] then self.selG = self.cards[1].g; self.selItem = { x = self.cards[1].x, y = self.cards[1].y } end
    elseif self.tab == "history" then
        local lastDay = nil
        for _, e in ipairs(view("wlHistory", {})) do
            if e.day ~= lastDay then
                lastDay = e.day
                self.list:addItem("day", { kind = "day", text = "DAY " .. tostring(e.day) })
                self.list.items[#self.list.items].height = HS + 10
            end
            local lines = wrap(FONT_S, tostring(e.t) .. (e.s and ("  (" .. tostring(e.s) .. ")") or ""), w - 50)
            local extra = e.why and wrap(FONT_S, tostring(e.why), w - 50) or {}
            self.list:addItem(e.t, { kind = "hist", e = e, x = e.x, y = e.y, lines = lines, extra = extra })
            self.list.items[#self.list.items].height = HS * (#lines + #extra) + 10
        end
        if #self.list.items == 0 then self.list:addItem("-", { kind = "empty", text = "Nothing heard yet." }); self.list.items[1].height = HS * 2 + 12 end
    elseif self.tab == "chances" then
        for _, o in ipairs(view("wlOpps", {})) do
            local lines = wrap(FONT_S, tostring(o.t), w - 20)
            if o.k == "blamed" then
                local hint = o.found and "You found something. Take it to their leader." or "Go where the clue points and search."
                for _, l in ipairs(wrap(FONT_S, hint, w - 20)) do lines[#lines + 1] = l end
            end
            self.list:addItem(o.t, { kind = "opp", id = o.id, k = o.k, x = o.x, y = o.y, found = o.found, lines = lines })
            self.list.items[#self.list.items].height = HS * #lines + 12
        end
        if #self.list.items == 0 then self.list:addItem("-", { kind = "empty", text = "Nothing to chase right now. People thrown out of their groups, groups about to split and people wrongly blamed show up here when your camp hears of them." }); self.list.items[1].height = HS * 3 + 12 end
    elseif self.tab == "pins" then
        for _, p in ipairs(view("wlPins", {})) do
            self.list:addItem(p.t, { kind = "pin", id = p.id, x = p.x, y = p.y, text = p.t })
            self.list.items[#self.list.items].height = HS + 14
        end
        if #self.list.items == 0 then self.list:addItem("-", { kind = "empty", text = "Right-click the map to pin and name a place. Your camp sees your pins." }); self.list.items[1].height = HS * 2 + 12 end
    end
end
function U.drawItem(list, y, item, alt)
    local d = item.item or {}
    local win = list.alcpWin
    local h = item.height
    local w = list.width
    if list.selected == item.index and d.kind ~= "day" and d.kind ~= "empty" then list:drawRect(0, y, w, h, 0.5, 0.29, 0.26, 0.21) end
    if d.kind == "card" then
        local c = d.c
        list:drawText(tostring(c.n), 10, y + 6, C_TEXT[1], C_TEXT[2], C_TEXT[3], 1, FONT_M)
        if c.new then list:drawText("NEW", 14 + tw(FONT_M, c.n), y + 9, C_GOLD[1], C_GOLD[2], C_GOLD[3], 1, FONT_S) end
        if c.o then list:drawText(tostring(({ avoid = "Avoid", trade = "Trade", keep = "Keep out", hit = "Hit on sight" })[c.o] or ""), w - 90, y + 9, C_GOLD[1], C_GOLD[2], C_GOLD[3], 1, FONT_S) end
        local ly = y + HM + 8
        for _, l in ipairs(d.lines or {}) do list:drawText(l[1], 10, ly, l[2][1], l[2][2], l[2][3], 1, FONT_S); ly = ly + HS end
    elseif d.kind == "day" then
        list:drawText(d.text, 10, y + 5, C_GOLD[1], C_GOLD[2], C_GOLD[3], 1, FONT_S)
    elseif d.kind == "hist" then
        local e = d.e
        local hr = tonumber(e.hr) or 0
        local when = hr == 0 and "midnight" or (hr < 12 and (hr .. " am") or (hr == 12 and "noon" or ((hr - 12) .. " pm")))
        list:drawText(when, 10, y + 5, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S)
        local col = e.why and C_DIM or ((e.k == "threat" or e.k == "fight") and C_RED or ((e.k == "took" or e.k == "fell") and C_GOLD or C_TEXT))
        local ly = y + 5
        for _, l in ipairs(d.lines or {}) do
            list:drawText(l, 64, ly, col[1], col[2], col[3], 1, FONT_S)
            if e.why then list:drawRect(64, ly + math.floor(HS / 2), tw(FONT_S, l), 1, 0.9, col[1], col[2], col[3]) end
            ly = ly + HS
        end
        for _, l in ipairs(d.extra or {}) do list:drawText(l, 64, ly, 0.75, 0.74, 0.7, 1, FONT_S); ly = ly + HS end
    elseif d.kind == "pin" then
        list:drawText(tostring(d.text), 10, y + 7, 0.62, 0.76, 0.94, 1, FONT_S)
    elseif d.kind == "opp" then
        local ly = y + 6
        for i, l in ipairs(d.lines or {}) do
            local col = i == 1 and ((d.k == "blamed") and C_GOLD or C_TEXT) or C_DIM
            list:drawText(l, 10, ly, col[1], col[2], col[3], 1, FONT_S); ly = ly + HS
        end
    elseif d.kind == "empty" then
        local ly = y + 6
        for _, l in ipairs(wrap(FONT_S, d.text, w - 20)) do list:drawText(l, 10, ly, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); ly = ly + HS end
    end
    return y + h
end
function W:prerender()
    ISCollapsableWindow.prerender(self)
    if nowMs() - (self.lastFill or 0) > 3000 then
        local sel = self.list and self.list.selected or 1
        self:fill()
        if self.list and sel and sel <= #self.list.items then self.list.selected = sel end
    end
    for _, b in ipairs(self.tabBtns or {}) do
        local onT = b.alcpTab == self.tab
        b.backgroundColor = onT and { r = 0.26, g = 0.2, b = 0.09, a = 1 } or { r = 0.12, g = 0.125, b = 0.14, a = 1 }
        b.borderColor = onT and { r = 0.85, g = 0.64, b = 0.25, a = 1 } or { r = 0.25, g = 0.25, b = 0.27, a = 1 }
    end
end
function W:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then return end
    local y = self.detailTop
    local w = self.width - PAD * 2
    local showGroup = (self.tab == "groups") and self.selG ~= nil
    for _, b in ipairs(self.orderBtns or {}) do b:setVisible(showGroup) end
    self.btnScout:setVisible(showGroup and setting("wlScouts", true) ~= false)
    self.btnTell:setVisible(showGroup and setting("wlSell", true) ~= false)
    self.btnFind:setVisible(self.tab ~= "about")
    self.btnUnpin:setVisible(self.tab == "pins")
    local blamed = self.tab == "chances" and type(self.selItem) == "table" and self.selItem.k == "blamed"
    self.btnSearch:setVisible(blamed)
    self.btnProof:setVisible(blamed and self.selItem.found == true)
    local km = (self.tab == "about") and view("wlKm", { on = false }) or nil
    self.btnUnback:setVisible(km ~= nil and km.backed ~= nil)
    if showGroup then
        local c = nil
        for _, cc in ipairs(self.cards or {}) do if cc.g == self.selG then c = cc end end
        if c then
            self:drawText(tostring(c.n), PAD, y, C_TEXT[1], C_TEXT[2], C_TEXT[3], 1, FONT_M)
            y = y + HM + 4
            if c.w then for _, l in ipairs(wrap(FONT_S, c.w, w)) do self:drawText(l, PAD, y, 0.79, 0.78, 0.75, 1, FONT_S); y = y + HS end end
            y = y + 4
            -- Brain 6 (V2.1): what they believe and their law, as heard (with the source and how old it is)
            for _, row in ipairs({ { "WHAT THEY BELIEVE", c.wy, c.wys }, { "THEIR LAW", c.lw, c.lws } }) do
                if row[2] then
                    self:drawText(row[1], PAD, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 2
                    for _, l in ipairs(wrap(FONT_S, row[2], w - 12)) do self:drawText(l, PAD + 12, y, C_TEXT[1], C_TEXT[2], C_TEXT[3], 1, FONT_S); y = y + HS end
                    if row[3] then self:drawText(tostring(row[3]), PAD + 12, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 3 end
                end
            end
            self:drawText("WHAT HAPPENED", PAD, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 2
            for j = 1, 4 do
                if c["l" .. j] then
                    local col = (c["k" .. j] == "threat" or c["k" .. j] == "fight") and C_RED or ((c["k" .. j] == "took" or c["k" .. j] == "fell") and C_GOLD or C_TEXT)
                    for _, l in ipairs(wrap(FONT_S, c["l" .. j], w - 12)) do self:drawText(l, PAD + 12, y, col[1], col[2], col[3], 1, FONT_S); y = y + HS end
                    self:drawText(tostring(c["s" .. j] or ""), PAD + 12, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 3
                end
            end
            if c.y1 then
                self:drawText("WHAT THEY SAY ABOUT YOU", PAD, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 2
                for j = 1, 3 do if c["y" .. j] then local col = (c["w" .. j] == 1) and C_GREEN or C_RED; for _, l in ipairs(wrap(FONT_S, c["y" .. j], w - 12)) do self:drawText(l, PAD + 12, y, col[1], col[2], col[3], 1, FONT_S); y = y + HS end end end
            end
            y = y + 6
            if setting("wlOrders", true) ~= false then
                self:drawText("YOUR ORDERS FOR THEM", PAD, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 2
                for _, b in ipairs(self.orderBtns) do
                    b:setY(y)
                    local sel = (c.o == b.alcpOrder) or (c.o == nil and b.alcpOrder == "none")
                    b.backgroundColor = sel and { r = 0.85, g = 0.64, b = 0.25, a = 1 } or { r = 0.12, g = 0.125, b = 0.14, a = 1 }
                    b.textColor = sel and { r = 0.1, g = 0.08, b = 0.02, a = 1 } or { r = 0.79, g = 0.78, b = 0.75, a = 1 }
                end
                y = y + HS + 14
            else for _, b in ipairs(self.orderBtns) do b:setVisible(false) end end
        end
    end
    -- Brain 6 (V2.10): the Kingmaker row on the About you tab
    if km ~= nil and km.on then
        self:drawText("WHO YOU BACK", PAD, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS + 2
        self:drawText(km.backed and tostring(km.backed) or "Nobody", PAD + 12, y, C_TEXT[1], C_TEXT[2], C_TEXT[3], 1, FONT_S); y = y + HS
        if km.top then for _, l in ipairs(wrap(FONT_S, "The strongest around here, as far as you know: " .. tostring(km.top), w - 12)) do self:drawText(l, PAD + 12, y, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S); y = y + HS end end
    end
    local by = self.height - 30 - PAD - (self.scoutsH or 0)
    for _, b in ipairs({ self.btnScout, self.btnTell, self.btnFind, self.btnUnpin, self.btnSearch, self.btnProof, self.btnUnback }) do b:setY(by) end
    if self.tab == "chances" then self.btnFind:setX(PAD + (math.floor((self.width - PAD * 2 - 16) / 3) + 8) * 2) end
    if self.tab == "pins" then self.btnFind:setX(PAD) end
    -- scouts under way
    local sc = view("wlScouts", {})
    local sy = self.height - PAD - HS * #sc
    self.scoutsH = #sc > 0 and (HS * #sc + 6) or 0
    for _, l in ipairs(sc) do self:drawText(tostring(l), PAD, sy, C_GOLD[1], C_GOLD[2], C_GOLD[3], 1, FONT_S); sy = sy + HS end
end
function W:onMove()
    local st = U.uiStore()
    st.x, st.y = self:getX(), self:getY()
end
function W:close()
    local st = U.uiStore()
    st.x, st.y = self:getX(), self:getY()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    U.win = nil
end
function W:onMouseUp(x, y)
    local r = ISCollapsableWindow.onMouseUp(self, x, y)
    local st = U.uiStore()
    st.x, st.y = self:getX(), self:getY()
    return r
end

function U.open(g, factId)
    if not on() then return end
    if U.win == nil then
        local st = U.uiStore()
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        local w, h = 460, math.min(sh - 80, 760)
        local x, y = tonumber(st.x) or (sw - w - 360), tonumber(st.y) or 60
        x = math.max(0, math.min(sw - w, x)); y = math.max(0, math.min(sh - 60, y))
        U.win = ALifeWorldWindow:new(x, y, w, h)
        U.win:initialise()
        U.win:addToUIManager()
    end
    U.win:setVisible(true)
    U.win:bringToTop()
    pcall(function() U.win:setAlwaysOnTop(true) end)
    if g ~= nil then U.win.tab = "groups"; U.win.selG = g; U.win:fill()
        for i, it in ipairs(U.win.list.items) do if type(it.item) == "table" and it.item.g == g then U.win.list.selected = i; U.win.selItem = it.item end end
    end
end
function U.toggle()
    if U.win and U.win:isVisible() then U.win:close() else U.open(nil, nil) end
end
function U.find(x, y)
    if not (tonumber(x) and tonumber(y)) then return end
    if ISWorldMap_instance and ISWorldMap_instance:isVisible() then
        pcall(function() ISWorldMap_instance.mapAPI:centerOn(x, y) end)
    elseif fn(ISWorldMap, "ShowWorldMap") then
        pcall(ISWorldMap.ShowWorldMap, 0, x, y)
    end
end

----------------------------------------------------------------------------------------------------------------
-- dialogs: buy from a trader, tell a group, what someone said
----------------------------------------------------------------------------------------------------------------
local function modal(title, text)
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local m = ISModalRichText:new(sw / 2 - 220, sh / 2 - 110, 440, 220, " <SIZE:medium> " .. tostring(title) .. " <LINE> <SIZE:small> " .. tostring(text), false)
    m:initialise(); m:addToUIManager(); m:setAlwaysOnTop(true)
    return m
end
ALifeWorldPickDialog = ISCollapsableWindow:derive("ALifeWorldPickDialog")
local PD = ALifeWorldPickDialog
function PD:new(title, rows, onPick, labels)
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local h = math.min(sh - 100, 90 + #rows * (HS * 2 + 22))
    local o = ISCollapsableWindow.new(self, sw / 2 - 230, sh / 2 - h / 2, 460, h)
    o.title, o.rows, o.onPick, o.labels, o.resizable = title, rows, onPick, labels or { "Pick" }, false
    o.backgroundColor = { r = 0.082, g = 0.086, b = 0.098, a = 0.97 }
    return o
end
function PD:createChildren()
    ISCollapsableWindow.createChildren(self)
    local y = self:titleBarHeight() + 10
    for _, r in ipairs(self.rows) do
        local bx = self.width - PAD
        for li = #self.labels, 1, -1 do
            local label = self.labels[li]
            local bw = tw(FONT_S, label) + 18
            bx = bx - bw
            local b = ISButton:new(bx, y + 4, bw, 26, label, self, function() self.onPick(r, li); self:close() end)
            b:initialise(); b:instantiate(); self:addChild(b)
            bx = bx - 6
        end
        r._y, r._w = y, bx - PAD - 8
        y = y + HS * 2 + 22
    end
end
function PD:render()
    ISCollapsableWindow.render(self)
    for _, r in ipairs(self.rows) do
        local ly = r._y + 4
        for i, l in ipairs(wrap(FONT_S, r.t, r._w or 200)) do if i <= 2 then self:drawText(l, PAD, ly, C_TEXT[1], C_TEXT[2], C_TEXT[3], 1, FONT_S); ly = ly + HS end end
        if r.sub then self:drawText(r.sub, PAD, ly, C_DIM[1], C_DIM[2], C_DIM[3], 1, FONT_S) end
    end
end
function PD:close() ISCollapsableWindow.close(self); self:removeFromUIManager() end
local function pick(title, rows, onPick, labels)
    local d = ALifeWorldPickDialog:new(title, rows, onPick, labels)
    d:initialise(); d:addToUIManager(); d:setAlwaysOnTop(true)
    return d
end
if type(ALifeCmd) == "table" and fn(ALifeCmd, "onClient") then
    ALifeCmd.onClient("wlDone", function(a) if type(a) == "table" and a.words and a.words ~= "" then toast(tostring(a.words), a.ok ~= true) end; if U.win then U.win.lastFill = 0 end end)
    ALifeCmd.onClient("wlSaid", function(a) if type(a) == "table" then modal(tostring(a.who or "They"), tostring(a.text or "")) end end)
    ALifeCmd.onClient("wlOffers", function(a)
        if type(a) ~= "table" then return end
        if a.none then modal(tostring(a.who or "They"), tostring(a.none)); return end
        local rows = {}
        for _, o in pairs(type(a.offers) == "table" and a.offers or {}) do if type(o) == "table" then rows[#rows + 1] = { t = tostring(o.t), sub = tostring(o.cost) .. " food from your trading post", g = o.g, uid = a.uid } end end
        if #rows == 0 then modal(tostring(a.who or "They"), "\"Nothing you don't already know.\""); return end
        pick("What " .. tostring(a.who or "they") .. " knows", rows, function(r) send("wlBuy", { uid = U.lastAsk, g = r.g }) end, { "Buy" })
    end)
    ALifeCmd.onClient("wlTellOpts", function(a)
        if type(a) ~= "table" then return end
        if a.none then toast(tostring(a.none), true); return end
        local rows = {}
        for _, o in pairs(type(a.list) == "table" and a.list or {}) do if type(o) == "table" then rows[#rows + 1] = { t = tostring(o.t), id = o.id, sub = "They may act on it. If the others find out who told, they'll remember." } end end
        if #rows == 0 then toast("You know nothing they'd want to hear.", true); return end
        pick("Tell " .. tostring(a.name or "them") .. "...", rows, function(r, which) send("wlTell", { to = a.to, uid = U.lastAsk, id = r.id, sell = which == 2 }) end, { "Give it", "Sell it" })
    end)
end

----------------------------------------------------------------------------------------------------------------
-- talk: the person you clicked (radial "npc" group)
----------------------------------------------------------------------------------------------------------------
local function clickedUid(worldobjects)
    local function uidOf(c)
        if c == nil or type(c.getModData) ~= "function" then return nil end
        local ok, data = pcall(function() return c:getModData() end)
        if ok and type(data) == "table" and type(data.ProjectALifeUID) == "string" then return data.ProjectALifeUID end
        return nil
    end
    for _, c in ipairs(type(worldobjects) == "table" and worldobjects or {}) do local u = uidOf(c); if u then return u end end
    for _, o in ipairs(type(worldobjects) == "table" and worldobjects or {}) do
        local moving = nil
        pcall(function() moving = o:getSquare():getMovingObjects() end)
        if moving ~= nil then
            local n = 0
            pcall(function() n = moving:size() end)
            for i = 0, n - 1 do local c = nil; pcall(function() c = moving:get(i) end); local u = uidOf(c); if u then return u end end
        end
    end
    return nil
end
local function talkFill(playerNum, context, worldobjects, test)
    if test == true or not on() or type(context) ~= "table" then return end
    local uid = clickedUid(worldobjects)
    if uid == nil then return end
    if setting("wlAsk", true) ~= false then context:addOption("What's happening around here?", nil, function() U.lastAsk = uid; send("wlAsk", { uid = uid }) end) end
    if setting("wlBuyInfo", true) ~= false then context:addOption("Buy what they know", nil, function() U.lastAsk = uid; send("wlBuyList", { uid = uid }) end) end
    if setting("wlSell", true) ~= false then context:addOption("Tell them what you know...", nil, function() U.lastAsk = uid; send("wlTellList", { uid = uid }) end) end
end

----------------------------------------------------------------------------------------------------------------
-- install
----------------------------------------------------------------------------------------------------------------
local function install()
    pcall(U.hookMap)
    if type(ALifeRadial) == "table" and fn(ALifeRadial, "addFiller") then
        ALifeRadial.addFiller("worldtalk", "npc", function(...) local ok, err = pcall(talkFill, ...); if not ok then print(TAG .. " talk menu: " .. tostring(err)) end end)
    end
end
install()
if Events and Events.OnGameStart then Events.OnGameStart.Add(function() install(); print(TAG .. " ready v" .. tostring(ALifeSide and ALifeSide.MOD_VERSION or "?") .. ": " .. (on() and "on" or "off")) end) end
