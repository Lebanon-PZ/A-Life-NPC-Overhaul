-- A-Life NPC Overhaul pre-1.0 (Dec 1): Viewpoint 3D, the parts drawn on the fx layer, + the settings rows for ALifeView.
--   * floor markings: addAreaHighlight is not drawn in Viewpoint's 3D views, so our marks (camp markings, work zones,
--     areas, order spots) were gone there. ALifeView.area keeps them for the frame; painted flat on the floor with
--     Viewpoint's camera here (needs the companion "A-Life NPC Overhaul - Viewpoint"). No depth: faint and near.
--   * key prompt under the crosshair while you look at someone: "[T] Talk  [G] Wheel" (the bound keys; none bound =
--     where to bind them). Aiming at someone on your side: their "With you." line there too, in its colour.
--   * one letter the first time you're in 3D with neither key bound.
--   * compass strip at the top instead of the screen-edge arrows: your people, left / right of where you look.
-- F.target = who you look at (refreshed here, read by ALifeLookReact). Client only.
require "ALifeNPCOverhaul/ALifeFx"
require "ALifeNPCOverhaul/ALifeView"
local K = ALifeFx
local V = ALifeView
if type(K) ~= "table" or type(V) ~= "table" then return end
ALifeFxView = ALifeFxView or {}
local F = ALifeFxView
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function you() local p = nil; pcall(function() p = ALifeSide.you() end); return p end

K.setting("viewLook", V.DEFAULTS.viewLook, "Viewpoint 3D: look at someone to read them; the talk key and quick wheel are for them")
K.setting("viewLookTiles", V.DEFAULTS.viewLookTiles, "Viewpoint 3D: how far away looking at someone counts (tiles)", { 4, 8, 12, 20 })
K.setting("viewPlainSpeech", V.DEFAULTS.viewPlainSpeech, "Viewpoint 3D: NPC lines as over-head speech, drawn by Viewpoint")
K.setting("viewMarks", V.DEFAULTS.viewMarks, "Viewpoint 3D: camp markings and order spots on the floor (needs the Viewpoint companion)")
K.setting("viewMarksTiles", V.DEFAULTS.viewMarksTiles, "Viewpoint 3D: floor markings this close only (tiles)", { 15, 30, 50 })
K.setting("viewPrompt", V.DEFAULTS.viewPrompt, "Viewpoint 3D: key prompt under the crosshair when you look at someone")
K.setting("viewCompass", V.DEFAULTS.viewCompass, "Viewpoint 3D: compass strip at the top with your people (instead of the edge arrows)")
K.setting("lookReact", V.DEFAULTS.lookReact, "Viewpoint 3D: people notice when you stare at them or aim at them, and say so")
K.setting("lookStareSec", V.DEFAULTS.lookStareSec, "Viewpoint 3D: seconds of staring before they notice", { 3, 5, 8, 12 })
K.setting("lookStareTiles", V.DEFAULTS.lookStareTiles, "Viewpoint 3D: staring only counts this close (tiles)", { 4, 6, 10 })
K.setting("lookAimSec", V.DEFAULTS.lookAimSec, "Viewpoint 3D: seconds aimed at before they react", { 0.5, 1, 2 })
K.setting("lookReactMin", V.DEFAULTS.lookReactMin, "Viewpoint 3D: minutes before the same person reacts again", { 2, 5, 15 })

----------------------------------------------------------------------------------------------------------------
-- who you look at (one lookup for the prompt and the reactions, a few times a second)
----------------------------------------------------------------------------------------------------------------
F.LOOK_MS = 150
F.target, F.lookAt, F.nearAt, F.near = nil, -1e12, -1e12, {}
function F.people(p, now)
    local H = ALifeHover
    if type(H) == "table" and type(H.near) == "table" and now - (H.scanAt or -1e12) < 1000 then return H.near end
    if now - F.nearAt >= 500 and fn(H, "scan") and p ~= nil then
        F.nearAt = now
        local ok, list = pcall(H.scan, p)
        if ok and type(list) == "table" then F.near = list end
    end
    return F.near
end
function F.look(now)
    if now - F.lookAt < F.LOOK_MS then return F.target end
    F.lookAt = now
    F.target = nil
    if not V.in3D() then return nil end
    local p = you()
    if p == nil then return nil end
    local ok, e = pcall(V.lookAt, F.people(p, now), p)
    if ok and type(e) == "table" then F.target = e end
    return F.target
end

----------------------------------------------------------------------------------------------------------------
-- keys
----------------------------------------------------------------------------------------------------------------
local function keyName(opt)
    if opt == nil or not fn(opt, "getValue") then return nil end
    local ok, k = pcall(opt.getValue, opt)
    if not ok or k == nil or k == 0 then return nil end
    local okN, name = pcall(function() return Keyboard.getKeyName(k) end)
    if okN and name ~= nil and tostring(name) ~= "" then return tostring(name) end
    return nil
end
-- { { key, words }, ... } for the bound ones
function F.keys()
    local R = ALifeRadial
    local out = {}
    if type(R) ~= "table" then return out end
    local t = keyName(R.talkKeyOpt)
    if t then out[#out + 1] = { t, "Talk" } end
    local w = keyName(R.keyOpt)
    if w then out[#out + 1] = { w, "Wheel" } end
    return out
end
F.BIND_WORDS = "Bind \"Talk to the nearest person\" or \"A-Life quick wheel\" in Options > Mods > A-Life NPC Overhaul."
-- one letter, the first time in 3D with neither key bound (viewKeyTold is saved, so once per install)
function F.tell(now)
    if now - (F.toldAt or -1e12) < 2000 then return end
    F.toldAt = now
    if V.get("viewKeyTold") == true or not V.in3D() or #F.keys() > 0 then return end
    local M = ALifeLLMTalk
    if not fn(M, "momToast") then return end
    pcall(M.momToast, "Project Viewpoint: look at someone and press a key to talk to them. " .. F.BIND_WORDS, 0.85, 0.8, 0.6)
    if type(M.settings) == "table" then M.settings.viewKeyTold = true end
    if fn(M, "saveSettingsFile") then pcall(M.saveSettingsFile) end
end

----------------------------------------------------------------------------------------------------------------
-- painters
----------------------------------------------------------------------------------------------------------------
F.ALPHA = 0.8   -- 3D marks have no depth (they show through walls): a bit fainter than the game's
F.drawn = 0
function F.paintFloor(layer, now)
    local list = V.takeAreas()
    if #list == 0 or not V.in3D() then return end
    local quads = V.floorQuads(list, you())
    F.drawn = #quads
    for _, q in ipairs(quads) do
        layer:drawPolygon(nil, q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], q[9], q[10], q[11], q[12] * F.ALPHA)
    end
end

-- where the crosshair is (screen centre), or the mouse when Viewpoint's cursor is free
function F.aimPoint(layer)
    local s = V.viewState()
    local free = false
    pcall(function() free = s ~= nil and s.cursorCaptured == false end)
    if free then
        local mx, my = nil, nil
        pcall(function() mx, my = getMouseX(), getMouseY() end)
        if mx then return mx + 18, my + 22 end
    end
    return layer.width / 2, layer.height / 2 + 34
end
-- the rows under the crosshair (pure-ish: reads keys, hover lines, aiming)
function F.promptRows(e, p)
    local rows = {}
    local H = ALifeHover
    local aiming = false
    pcall(function() aiming = p:isAiming() == true end)
    if aiming and fn(H, "linesFor") then
        local ok, lines, tone = pcall(H.linesFor, e.uid)
        if ok and type(lines) == "table" and lines[1] and tone == "warm" then
            rows[#rows + 1] = { text = tostring(lines[1]), r = 0.95, g = 0.55, b = 0.4 }
        end
    end
    local keys = F.keys()
    if #keys > 0 then rows[#rows + 1] = { keys = keys }
    else rows[#rows + 1] = { text = "Talk: bind a key in Options > Mods", r = 0.62, g = 0.62, b = 0.62 } end
    return rows
end
function F.paintPrompt(layer, now)
    F.tell(now)
    local e = F.look(now)
    if e == nil or V.get("viewPrompt") == false then return end
    local p = you()
    if p == nil then return end
    local tm = getTextManager()
    local fh = 16
    pcall(function() fh = tm:getFontHeight(UIFont.Small) end)
    local cx, y = F.aimPoint(layer)
    for _, row in ipairs(F.promptRows(e, p)) do
        if row.keys then
            -- key caps: [T] Talk   [G] Wheel
            local parts, total = {}, 0
            for _, k in ipairs(row.keys) do
                local kw = tm:MeasureStringX(UIFont.Small, k[1]) + 10
                local ww = tm:MeasureStringX(UIFont.Small, k[2])
                parts[#parts + 1] = { k[1], k[2], kw, ww }
                total = total + kw + 5 + ww + 14
            end
            local x = cx - (total - 14) / 2
            for _, k in ipairs(parts) do
                layer:drawRect(x, y - 1, k[3], fh + 2, 0.75, 0.08, 0.08, 0.08)
                layer:drawRectBorder(x, y - 1, k[3], fh + 2, 0.8, 0.85, 0.85, 0.85)
                layer:drawTextCentre(k[1], x + k[3] / 2, y, 0.95, 0.95, 0.95, 1, UIFont.Small)
                layer:drawText(k[2], x + k[3] + 5 + 1, y + 1, 0, 0, 0, 0.7, UIFont.Small)
                layer:drawText(k[2], x + k[3] + 5, y, 0.92, 0.92, 0.92, 1, UIFont.Small)
                x = x + k[3] + 5 + k[4] + 14
            end
        else
            layer:drawTextCentre(row.text, cx + 1, y + 1, 0, 0, 0, 0.7, UIFont.Small)
            layer:drawTextCentre(row.text, cx, y, row.r, row.g, row.b, 1, UIFont.Small)
        end
        y = y + fh + 6
    end
end

-- compass: your people left / right of where you look (pure part: F.bearing)
-- -> where on the strip (-1 left edge .. 1 right edge), and whether they're within the strip's half circle
function F.bearing(px, py, hx, hy, tx, ty)
    local heading = math.atan2(hy, hx)
    local rel = math.atan2(ty - py, tx - px) - heading
    while rel > math.pi do rel = rel - 2 * math.pi end
    while rel < -math.pi do rel = rel + 2 * math.pi end
    local half = math.pi / 2
    if rel > half then return 1, false end
    if rel < -half then return -1, false end
    return rel / half, true
end
F.STRIP_W, F.STRIP_Y = 420, 14
function F.paintCompass(layer, now)
    if not V.in3D() or V.get("viewCompass") == false then return end
    local A = ALifeFxArrows
    if not fn(A, "wanted") or not fn(A, "refresh") then return end
    local mode = K.num("edgeArrows", 2)
    if mode <= 0 then return end
    local rows = A.wanted(A.refresh(now), mode)
    if #rows == 0 then return end
    local s = V.viewState()
    local hx, hy = nil, nil
    pcall(function() hx, hy = tonumber(s.crosshair.dx), tonumber(s.crosshair.dy) end)
    if hx == nil or hy == nil or hx * hx + hy * hy < 1e-6 then return end
    local p = you()
    if p == nil then return end
    local px, py, pz = p:getX(), p:getY(), p:getZ()
    local w = math.min(F.STRIP_W, layer.width * 0.45)
    local cx, y = layer.width / 2, F.STRIP_Y
    layer:drawRect(cx - w / 2, y + 9, w, 1, 0.35, 0.85, 0.85, 0.85)
    layer:drawRect(cx - 1, y + 4, 2, 10, 0.5, 0.85, 0.85, 0.85)
    local bestName, bestD, bestX = nil, 0.12, nil
    for _, r in ipairs(rows) do
        local u, inside = F.bearing(px, py, hx, hy, tonumber(r.x), tonumber(r.y))
        local x = cx + u * w / 2
        local c = (fn(A, "state") and A.COL and A.COL[A.state(r)]) or { 0.47, 0.67, 0.75 }
        local a = inside and 0.95 or 0.5
        if math.floor(tonumber(r.z) or 0) ~= math.floor(pz) then a = a * 0.5 end
        layer:drawRect(x - 3, y + 5, 6, 9, a, c[1], c[2], c[3])
        if inside and math.abs(u) < bestD then bestName, bestD, bestX = string.match(tostring(r.name or ""), "^(%S+)"), math.abs(u), x end
    end
    if bestName and bestName ~= "" then
        layer:drawTextCentre(bestName, bestX, y + 16, 0.85, 0.85, 0.85, 0.9, UIFont.Small)
    end
end

K.paint("viewFloor", F.paintFloor)
K.paint("viewPrompt", F.paintPrompt)
K.paint("viewCompass", F.paintCompass)
print("[ALifeFxView] ready " .. tostring(K.VERSION) .. ": Viewpoint 3D key prompt, compass, floor markings " .. (V.hasJava() and "on" or "need the companion"))
