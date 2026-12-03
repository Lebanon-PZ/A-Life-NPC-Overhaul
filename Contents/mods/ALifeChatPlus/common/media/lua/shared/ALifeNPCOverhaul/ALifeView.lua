-- Camera check for the world-anchored overlays (head glyphs, hover text, floating sign text, popups, last words, order names).
-- They all project with the isometric maths, which is wrong in Project Viewpoint's 3D views: the text
-- slid around the screen instead of sitting over the head.
-- pre-1.0 (Dec 1): with the optional companion "A-Life NPC Overhaul - Viewpoint" (signed ZombieBuddy Java,
-- exposes ALifeViewpoint) they are placed with Viewpoint's own camera, the one it floats speech with.
-- Without it they hide while 3D is on, as before.
-- pre-1.0 (Dec 1, Joe "1-4"): what a Viewpoint player expects to just work:
--   1+2 look at someone = they are who the hover line, the talk key and the quick wheel are for (no mouse in 3D).
--       Viewpoint.Addons.viewState() (Viewpoint's own Lua, no companion needed): eye + crosshair ray in tiles / levels,
--       crosshairHit = first thing the crosshair hits (a wall in between = nobody), cursorHit when the mouse is free.
--   3   NPC lines go out as the game's over-head speech in 3D (ALifeTalk_Bubbles), which Viewpoint draws itself.
--   4   floor markings (camp, work zones, order spots): addAreaHighlight is not drawn in Viewpoint 3D, so ours are
--       drawn on the floor with the camera here (V.area, painted by ALifeFxView; needs the companion).
-- Detection is the same call the Viewpoint companion mods use: Viewpoint.View.next() names the view a key
-- press would switch to, "first" = the 3D view is off.
require "ALifeLLMTalk/ALifeLLMTalk_Main"
ALifeView = ALifeView or {}
local V = ALifeView

-- settings (rule 2): registered at load time so they survive a restart
V.DEFAULTS = { viewLook = true, viewLookTiles = 8, viewPlainSpeech = true, viewMarks = true, viewMarksTiles = 30,
    viewPrompt = true, viewCompass = true, viewKeyTold = false,
    lookReact = true, lookStareSec = 5, lookStareTiles = 6, lookAimSec = 1, lookReactMin = 5 }
V.KEYS = { "viewLook", "viewLookTiles", "viewPlainSpeech", "viewMarks", "viewMarksTiles", "viewPrompt", "viewCompass", "viewKeyTold",
    "lookReact", "lookStareSec", "lookStareTiles", "lookAimSec", "lookReactMin" }
local function M() local m = rawget(_G, "ALifeLLMTalk"); return type(m) == "table" and m or nil end
function V.register()
    local m = M()
    if m == nil or type(m.settings) ~= "table" then return false end
    m.fileKeys = m.fileKeys or {}
    for _, k in ipairs(V.KEYS) do
        if m.settings[k] == nil then m.settings[k] = V.DEFAULTS[k] end
        local have = false
        for _, x in ipairs(m.fileKeys) do if x == k then have = true end end
        if not have then m.fileKeys[#m.fileKeys + 1] = k end
    end
    return true
end
V.register()
function V.get(k)
    local m = M()
    local v = nil
    if m ~= nil and type(m.settings) == "table" then v = m.settings[k] end
    if v == nil then return V.DEFAULTS[k] end
    return v
end
function V.num(k) return tonumber(V.get(k)) or tonumber(V.DEFAULTS[k]) or 0 end

function V.in3D()
    local vp = rawget(_G, "Viewpoint")
    local view = type(vp) == "table" and vp.View or nil
    if view == nil then return false end
    local fn = view.next
    if type(fn) ~= "function" then return false end
    local ok, nextView = pcall(fn)
    return ok and nextView ~= nil and nextView ~= "first"
end

-- Iso: one level = 192 px at zoom 1 (IsoUtils.YToScreen, 42.21). Viewpoint: one level = 2.4494896 m
-- (WorldToScreen.pixel, WorldPose). So the overlays' "px above the feet" offsets are ~78 px per metre at zoom 1.
V.M_PER_LEVEL = 2.4494896
V.ISO_PX_PER_M = 192 / V.M_PER_LEVEL
V.ZOOM_MIN = 0.2   -- right up close: don't let head offsets / icon sizes blow up
V.ZOOM_MAX = 12    -- far away

local function java()
    local j = rawget(_G, "ALifeViewpoint")
    if j == nil then return nil end
    local ok, fn = pcall(function() return j.pixel end)
    if not ok or fn == nil then return nil end
    return j
end
function V.hasJava() return java() ~= nil end

-- one point -> UI pixels (rise in metres above level z); nil = behind the camera / no companion
function V.pixel(x, y, z, rise)
    local j = java()
    if j == nil then return nil end
    local ok, sx, sy = pcall(function()
        if not j.pixel(x, y, z, rise or 0) then return nil end
        return j.pixelX(), j.pixelY()
    end)
    if not ok or sx == nil or sy == nil or sx ~= sx or sy ~= sy then return nil end
    return sx, sy
end

-- world feet (x, y in tiles, z level) -> UI pixels in Viewpoint 3D, plus a "zoom" that makes the callers'
-- iso pixel offsets (head height /zoom, icon size /zoom) the same real height at that distance.
-- nil = behind the camera, no companion, or Viewpoint's camera not found.
function V.project3D(x, y, z)
    local j = java()
    if j == nil then return nil end
    local ok, sx, sy, hy = pcall(function()
        if not j.pixel(x, y, z, 1.0) then return nil end
        local headY = j.pixelY()
        if not j.pixel(x, y, z, 0) then return nil end
        return j.pixelX(), j.pixelY(), headY
    end)
    if not ok or sx == nil or sy == nil or hy == nil then return nil end
    local perM = sy - hy
    if perM ~= perM or perM <= 0.01 then return nil end -- NaN, or looking straight down/up the line
    local zoom = V.ISO_PX_PER_M / perM
    if zoom < V.ZOOM_MIN then zoom = V.ZOOM_MIN elseif zoom > V.ZOOM_MAX then zoom = V.ZOOM_MAX end
    return sx, sy, zoom
end

-- the one call the overlays use: iso = false (caller does its iso maths), 3D = position or nil (hide)
function V.screen(x, y, z)
    if not V.in3D() then return false end
    return V.project3D(x, y, z)
end

----------------------------------------------------------------------------------------------------------------
-- 1+2: who you are looking at
----------------------------------------------------------------------------------------------------------------
-- Viewpoint's view table (Viewpoint.Addons.viewState, read on the main thread, nil when its addon system is off)
function V.viewState()
    local vp = rawget(_G, "Viewpoint")
    local a = type(vp) == "table" and vp.Addons or nil
    if a == nil then return nil end
    local ok, s = pcall(function() return a.viewState() end)
    if ok and s ~= nil and type(s) ~= "boolean" then return s end
    return nil
end
local function field(t, k) local ok, v = pcall(function() return t[k] end); if ok then return v end return nil end
local function xyz(t)
    if t == nil then return nil end
    local x, y, z = tonumber(field(t, "x")), tonumber(field(t, "y")), tonumber(field(t, "z"))
    if x == nil or y == nil or z == nil then return nil end
    return x, y, z
end
-- where the crosshair (or the free mouse) lands: x, y tiles, z level; nil = sky / nothing
function V.lookPoint()
    if not V.in3D() then return nil end
    local s = V.viewState()
    if s == nil then return nil end
    if field(s, "cursorCaptured") == false then return xyz(field(s, "cursorHit")) end
    return xyz(field(s, "crosshairHit"))
end

V.BODY = { 0.35, 0.95, 1.55 }   -- metres above the feet: legs, chest, head
V.BODY_R = 0.42                 -- metres from the crosshair line that still counts as "on them"
V.CENTRE_PX = 48                -- fallback (no view table): px from the screen centre

local function posOf(e)
    local sh = type(e) == "table" and e.shell or nil
    if sh == nil then return nil end
    local ok, x, y, z = pcall(function() return sh:getX(), sh:getY(), sh:getZ() end)
    if ok and x then return x, y, z end
    return nil
end
local function near(player, x, y, maxT)
    if player == nil then return true end
    local ok, px, py = pcall(function() return player:getX(), player:getY() end)
    if not ok or px == nil then return true end
    return (x - px) ^ 2 + (y - py) ^ 2 <= maxT * maxT
end

-- list = { { uid, shell }, ... } (the hover scan); player = you (MP: passed in); -> the entry you look at, or nil
function V.lookAt(list, player, maxTiles)
    if type(list) ~= "table" or #list == 0 or V.get("viewLook") == false then return nil end
    maxTiles = tonumber(maxTiles) or V.num("viewLookTiles")
    local Z = V.M_PER_LEVEL
    local s = V.viewState()
    if s ~= nil then
        if field(s, "cursorCaptured") == false then
            -- mouse free: whoever stands where the mouse points (feet within a tile)
            local hx, hy, hz = xyz(field(s, "cursorHit"))
            if hx == nil then return nil end
            local best, bd = nil, 1.0
            for _, e in ipairs(list) do
                local x, y, z = posOf(e)
                if x and math.abs(z - hz) < 1 and near(player, x, y, maxTiles) then
                    local d = math.sqrt((x - hx) ^ 2 + (y - hy) ^ 2)
                    if d <= bd then best, bd = e, d end
                end
            end
            return best
        end
        local c = field(s, "crosshair")
        local ox, oy, oz = xyz(c)
        local dx, dy, dz = tonumber(field(c, "dx")), tonumber(field(c, "dy")), tonumber(field(c, "dz"))
        if ox == nil or dx == nil or dy == nil or dz == nil then return nil end
        oz, dz = oz * Z, dz * Z                                    -- levels -> metres (x, y tiles ~ metres)
        local len = math.sqrt(dx * dx + dy * dy + dz * dz)
        if len < 1e-6 then return nil end
        dx, dy, dz = dx / len, dy / len, dz / len
        local hitT = nil
        local hx, hy, hz = xyz(field(s, "crosshairHit"))
        if hx ~= nil then hitT = math.sqrt((hx - ox) ^ 2 + (hy - oy) ^ 2 + (hz * Z - oz) ^ 2) end
        local reach = maxTiles + 8                                -- third person: the camera sits behind you
        local best, bt = nil, nil
        for _, e in ipairs(list) do
            local x, y, z = posOf(e)
            if x and near(player, x, y, maxTiles) then
                for _, rise in ipairs(V.BODY) do
                    local vx, vy, vz = x - ox, y - oy, z * Z + rise - oz
                    local t = vx * dx + vy * dy + vz * dz
                    if t > 0.2 and t <= reach and (hitT == nil or t <= hitT + 0.75) then
                        local perp2 = vx * vx + vy * vy + vz * vz - t * t
                        if perp2 <= V.BODY_R * V.BODY_R and (bt == nil or t < bt) then best, bt = e, t end
                    end
                end
            end
        end
        return best
    end
    -- no view table (Viewpoint's addon system off): the person nearest the screen centre (needs the companion)
    if not V.hasJava() then return nil end
    local cx, cy = nil, nil
    pcall(function() cx, cy = getCore():getScreenWidth() / 2, getCore():getScreenHeight() / 2 end)
    if cx == nil then return nil end
    local best, bd = nil, V.CENTRE_PX * V.CENTRE_PX
    for _, e in ipairs(list) do
        local x, y, z = posOf(e)
        if x and near(player, x, y, maxTiles) then
            local sx, sy = V.pixel(x, y, z, 0.95)
            if sx then
                local d = (sx - cx) ^ 2 + (sy - cy) ^ 2
                if d <= bd then best, bd = e, d end
            end
        end
    end
    return best
end

----------------------------------------------------------------------------------------------------------------
-- 4: floor markings. Use V.area(...) where we called addAreaHighlight(...) (same arguments; pn = the ForPlayer form).
-- Iso: passed straight to the game. 3D: kept for this frame and painted on the floor by ALifeFxView.
----------------------------------------------------------------------------------------------------------------
V.areaNow = V.areaNow or {}
V.AREA_MAX = 400
function V.area(x1, y1, x2, y2, z, r, g, b, a, pn)
    if V.in3D() then
        if V.get("viewMarks") ~= false and #V.areaNow < V.AREA_MAX then
            V.areaNow[#V.areaNow + 1] = { x1, y1, x2, y2, z or 0, r or 1, g or 1, b or 1, a or 0.5 }
        end
        return
    end
    if pn ~= nil then
        if type(addAreaHighlightForPlayer) == "function" then addAreaHighlightForPlayer(pn, x1, y1, x2, y2, z, r, g, b, a) end
    elseif type(addAreaHighlight) == "function" then
        addAreaHighlight(x1, y1, x2, y2, z, r, g, b, a)
    end
end
-- the painter takes what the last frame marked (marks come from OnPostUIDraw, after the UI pass: one frame late)
function V.takeAreas()
    local list = V.areaNow
    V.areaNow = {}
    return list
end
V.CELL = 3          -- big areas are cut into pieces so a piece behind the camera only loses itself
V.QUAD_MAX = 700
V.FLOOR_RISE = 0.03 -- metres: just above the floor
-- -> quads { x1, y1, x2, y2, x3, y3, x4, y4, r, g, b, a } in UI pixels
function V.floorQuads(list, player)
    local out = {}
    if type(list) ~= "table" or #list == 0 or not V.hasJava() then return out end
    local maxT = V.num("viewMarksTiles")
    local px, py = nil, nil
    if player ~= nil then pcall(function() px, py = player:getX(), player:getY() end) end
    for _, m in ipairs(list) do
        local x1, y1, x2, y2, z = m[1], m[2], m[3], m[4], m[5]
        local cache = {}
        local function corner(x, y)
            local k = x .. "," .. y
            local c = cache[k]
            if c == nil then
                local sx, sy = V.pixel(x, y, z, V.FLOOR_RISE)
                c = sx and { sx, sy } or false
                cache[k] = c
            end
            return c or nil
        end
        local cx = x1
        while cx < x2 and #out < V.QUAD_MAX do
            local ex = math.min(x2, cx + V.CELL)
            local cy = y1
            while cy < y2 and #out < V.QUAD_MAX do
                local ey = math.min(y2, cy + V.CELL)
                local mx, my = (cx + ex) / 2, (cy + ey) / 2
                if px == nil or (mx - px) ^ 2 + (my - py) ^ 2 <= maxT * maxT then
                    local a, b, c, d = corner(cx, cy), corner(ex, cy), corner(ex, ey), corner(cx, ey)
                    if a and b and c and d then
                        out[#out + 1] = { a[1], a[2], b[1], b[2], c[1], c[2], d[1], d[2], m[6], m[7], m[8], m[9] }
                    end
                end
                cy = ey
            end
            cx = ex
        end
    end
    return out
end

local hasJ = V.hasJava()
print("[ALifeView] ready pre-1.0: " .. (hasJ and "overlays follow Viewpoint 3D (companion loaded)" or "overlays hide in Viewpoint 3D")
    .. "; look-to-talk " .. tostring(V.get("viewLook") ~= false) .. ", floor marks " .. tostring(V.get("viewMarks") ~= false))
