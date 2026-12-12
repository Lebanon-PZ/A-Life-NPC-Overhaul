-- Journal 2, step 2 (docs/PLAN-UI-JOURNAL-2.md): THE DRAWING KIT. Every page of ours draws its new parts with
-- these, on A-Life's own UI2Chrome / UI2Kit / UI2Theme (so the journal looks like one window):
--   header strip (what this tab is for + "How it works"), section line, card row (face or initials, status dot, job
--   icon), cue chip (Relationship *Good*), tile button, sub-tab row, timeline (activity log rows), pulse dot,
--   soft bar (no number), empty state (one line + the button that starts it), "needs you" card (Yes / Not now).
-- Immediate mode: a page calls these from its render with a y and gets back the height used. Clickable parts add a
-- hit box (JK.hit); the page's onMouseDown calls JK.click(el, x, y) first. Hit boxes are rebuilt every frame.
-- Icons: media/ui/ALifeTalk/icons/<name>.png, flat white, tinted when drawn. A missing one draws nothing (callers
-- that need a fallback get false back). JK.restyle(panel) gives every plain ISButton under a page A-Life's look.
-- Client only. No OnTick: everything runs inside a page's render while it is open.
ALifeJournalKit = ALifeJournalKit or {}
local JK = ALifeJournalKit
JK.VERSION = type(ALifeSide) == "table" and ALifeSide.MOD_VERSION or "?"
JK.ICONS = "media/ui/ALifeTalk/icons/"
JK.tex = JK.tex or {}
JK.hits = JK.hits or setmetatable({}, { __mode = "k" })
JK.stats = JK.stats or { restyled = 0, iconMiss = 0 }

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
-- A-Life's drawing tables (nil when A-Life's UI2 is missing: the page keeps its old look)
function JK.ok()
    local p = PA()
    return p ~= nil and type(p.UI2Chrome) == "table" and type(p.UI2Kit) == "table" and type(p.UI2Theme) == "table"
end
local function lib() local p = PA(); return p.UI2Chrome, p.UI2Kit, p.UI2Theme end
function JK.skin() local _, _, T = lib(); local K = nil; pcall(function() K = T.skin("chrome") end); return K or T.fallbackSkin() end
function JK.px(v) local Ch = lib(); return Ch.px(v) end
function JK.fontH(font) local _, Kit = lib(); return Kit.fontH(font or UIFont.Small) end
function JK.textW(font, s) local _, Kit = lib(); return Kit.measure(font or UIFont.Small, tostring(s or "")) end
local function mouse(el)
    local mx, my = -1, -1
    pcall(function() if el:isMouseOver() then mx, my = el:getMouseX(), el:getMouseY() end end)
    return mx, my
end
local function inside(x, y, r) return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h end
function JK.over(el, x, y, w, h) local mx, my = mouse(el); return inside(mx, my, { x = x, y = y, w = w, h = h }) end

-- colours by meaning (A-Life's palette): fine / hurt or tired / hostile / gone / busy / ours
function JK.tone(name)
    local K = JK.skin()
    if name == "good" or name == "green" then return K.green or K.optTeal end
    if name == "warn" or name == "amber" then return K.amber or K.optImportant end
    if name == "bad" or name == "red" then return K.red or K.optRisky end
    if name == "gone" or name == "grey" then return K.faint end
    if name == "accent" or name == "busy" then return K.optSelect end
    if name == "dim" then return K.dim end
    return K.text
end

-- ------------------------------------------------------------------------------------------------- hit boxes
function JK.begin(el) JK.hits[el] = {} end
function JK.hit(el, x, y, w, h, f, tip)
    local L = JK.hits[el]
    if L == nil then L = {}; JK.hits[el] = L end
    L[#L + 1] = { x = x, y = y, w = w, h = h, f = f, tip = tip }
end
-- the page's onMouseDown: true when a kit part took the click
function JK.click(el, x, y)
    local L = JK.hits[el]
    if L == nil then return false end
    for i = #L, 1, -1 do
        local r = L[i]
        if inside(x, y, r) and type(r.f) == "function" then
            local ok, err = pcall(r.f)
            if not ok then print("[ALifeJournalKit] click failed: " .. tostring(err)) end
            pcall(function() getSoundManager():playUISound("UIActivateButton") end)
            return true
        end
    end
    return false
end
-- the tooltip of the hit box under the mouse (drawn by JK.drawTip at the end of render)
function JK.tipAt(el)
    local L = JK.hits[el]
    if L == nil then return nil end
    local mx, my = mouse(el)
    for i = #L, 1, -1 do if L[i].tip and inside(mx, my, L[i]) then return L[i].tip end end
    return nil
end
function JK.drawTip(el, a)
    local tip = JK.tipAt(el)
    if tip == nil then return end
    local Ch = lib()
    local mx, my = mouse(el)
    local lines = type(tip) == "table" and tip or { tostring(tip) }
    local w = 0
    for _, l in ipairs(lines) do w = math.max(w, JK.textW(UIFont.Small, l)) end
    w = w + JK.px(20)
    local x = math.min(mx + 12, el.width - w - 4)
    pcall(Ch.tip, el, math.max(2, x), my + 18, w, lines, a or 1)
end

-- ------------------------------------------------------------------------------------------------- icons
function JK.icon(name)
    if name == nil then return nil end
    local t = JK.tex[name]
    if t == nil then
        local ok, tex = pcall(getTexture, JK.ICONS .. tostring(name) .. ".png")
        t = ok and tex or false
        if t == false then JK.stats.iconMiss = JK.stats.iconMiss + 1 end
        JK.tex[name] = t
    end
    return t or nil
end
function JK.drawIcon(el, name, x, y, size, c, a)
    local t = JK.icon(name)
    if t == nil then return false end
    c = c or JK.tone("text")
    el:drawTextureScaledAspect(t, x, y, size, size, a or 1, c.r, c.g, c.b)
    return true
end
-- job word -> icon (roles from the Work tab / camp roles)
JK.JOB = { guard = "guard", medic = "medic", doctor = "medic", farmer = "farm", farm = "farm", scout = "scout", cook = "cook",
    builder = "build", build = "build", hauler = "haul", haul = "haul", steward = "chronicle", trader = "trade", general = "general",
    forager = "farm", hunter = "scout", fisher = "farm", mechanic = "tools", tailor = "tools", tools = "tools" }
function JK.jobIcon(role) return JK.JOB[string.lower(tostring(role or "general"))] or "general" end

-- ------------------------------------------------------------------------------------------------- pieces
-- header strip: what this tab is for, "How it works" on the right (onHow: opens the help note). Returns height.
function JK.header(el, x, y, w, purpose, onHow, a, icon)
    local Ch, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local h = fh + JK.px(12)
    Kit.rect(el, x, y, w, h, K.optKeyFill or K.black, 0.35 * a)
    Kit.rect(el, x, y, 2, h, K.optKeyEdge, 0.8 * a)
    local tx = x + JK.px(10)
    if icon and JK.drawIcon(el, icon, tx, y + math.floor((h - fh) / 2), fh, K.optCyan, a) then tx = tx + fh + JK.px(6) end
    local how = onHow and "How it works" or nil
    local hw = how and (JK.textW(UIFont.Small, how) + JK.px(16)) or 0
    local Kt = ProjectALife.UI2Kit
    Kit.text(el, Kt.fit(UIFont.Small, tostring(purpose or ""), w - (tx - x) - hw - JK.px(8)), tx, y + math.floor((h - fh) / 2), K.text, 0.9 * a, UIFont.Small)
    if how then
        local hx = x + w - hw
        local hot = JK.over(el, hx, y, hw, h)
        JK.drawIcon(el, "info", hx, y + math.floor((h - fh) / 2), fh, hot and K.optLight or K.optCyan, a)
        Kit.text(el, how, hx + fh + JK.px(4), y + math.floor((h - fh) / 2), hot and K.optLight or K.optCyan, a, UIFont.Small)
        JK.hit(el, hx, y, hw, h, onHow)
    end
    return h + JK.px(6)
end
function JK.section(el, x, y, w, label, a)
    local Ch = lib()
    local h = 0
    pcall(function() h = Ch.section(el, x, y, w, label, a, UIFont.Small) end)
    return h
end
-- a status dot; busy = pulses
function JK.dot(el, cx, cy, r, tone, a, busy)
    local _, Kit = lib()
    local c = JK.tone(tone)
    if busy then
        local p = Kit.pulse(1400)
        Kit.diamond(el, cx, cy, r + 2, c, 0.25 * p * a)
    end
    Kit.diamond(el, cx, cy, r, c, a)
end
-- a rough bar (never a number): frac 0..1
function JK.softBar(el, x, y, w, h, frac, tone, a)
    local Ch = lib()
    pcall(Ch.bar, el, x, y, w, h, frac, JK.tone(tone or "accent"), 0.85 * a)
    return h
end
-- cue chip: "Relationship" + a word in the cue's colour. Returns width.
function JK.chip(el, x, y, label, word, tone, a, icon)
    local _, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local pad = JK.px(8)
    local iw = (icon and JK.icon(icon)) and (fh + JK.px(4)) or 0
    local lw = JK.textW(UIFont.Small, label)
    local ww = JK.textW(UIFont.Small, word)
    local w = pad + iw + lw + JK.px(6) + ww + pad
    local h = fh + JK.px(6)
    Kit.rect(el, x, y, w, h, K.black, 0.45 * a)
    Kit.frame(el, x, y, w, h, K.line, 0.8 * a)
    local tx = x + pad
    if iw > 0 then JK.drawIcon(el, icon, tx, y + JK.px(3), fh, K.dim, a); tx = tx + iw end
    Kit.text(el, label, tx, y + JK.px(3), K.dim, a, UIFont.Small)
    Kit.text(el, word, tx + lw + JK.px(6), y + JK.px(3), JK.tone(tone), a, UIFont.Small)
    return w, h
end
-- tile button: icon over a label. off = greyed (tip says why)
function JK.tile(el, x, y, w, h, icon, label, f, a, off, tip)
    local Ch, Kit = lib()
    local K = JK.skin()
    local hot = not off and JK.over(el, x, y, w, h)
    pcall(Ch.button, el, x, y, w, h, "", nil, hot, a, UIFont.Small, off)
    local fh = JK.fontH(UIFont.Small)
    local is = math.max(12, math.min(h - fh - JK.px(14), JK.px(26)))
    local c = off and K.faint or (hot and K.optLight or K.optCyan)
    local drew = JK.drawIcon(el, icon, x + math.floor((w - is) / 2), y + JK.px(5), is, c, a)
    local lab = ProjectALife.UI2Kit.fit(UIFont.Small, tostring(label), w - JK.px(6))
    local ty = drew and (y + JK.px(5) + is + JK.px(3)) or (y + math.floor((h - fh) / 2))
    Kit.text(el, lab, x + math.floor((w - JK.textW(UIFont.Small, lab)) / 2), ty, c, a, UIFont.Small)
    if not off then JK.hit(el, x, y, w, h, f, tip) elseif tip then JK.hit(el, x, y, w, h, nil, tip) end
end
-- a row of tiles across w; tiles = { { icon, label, f, off, tip } }. Returns height.
function JK.tiles(el, x, y, w, tiles, a, h)
    local n = #tiles
    if n == 0 then return 0 end
    local gap = JK.px(6)
    h = h or math.max(JK.px(52), JK.fontH(UIFont.Small) + JK.px(36))
    local tw = math.floor((w - gap * (n - 1)) / n)
    for i, t in ipairs(tiles) do JK.tile(el, x + (i - 1) * (tw + gap), y, tw, h, t[1], t[2], t[3], a, t[4], t[5]) end
    return h + gap
end
-- sub-tab row: tabs = { { id, label } }; onPick(id). Returns height.
function JK.subtabs(el, x, y, w, tabs, active, onPick, a)
    local Ch, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local h = fh + JK.px(10)
    local tx = x
    for _, t in ipairs(tabs) do
        local tw = JK.textW(UIFont.Small, t[2]) + JK.px(22)
        local on = t[1] == active
        local hot = JK.over(el, tx, y, tw, h)
        pcall(Ch.tab, el, tx, y, tw, h, t[2], on or hot, a, UIFont.Small)
        local id = t[1]
        JK.hit(el, tx, y, tw, h, function() onPick(id) end)
        tx = tx + tw + JK.px(2)
    end
    Kit.rect(el, x, y + h, w, 1, K.line, 0.7 * a)
    return h + JK.px(6)
end
-- kind of an activity row -> icon + tone
JK.KIND = { camp = { "camp", "accent" }, build = { "build", "accent" }, farm = { "farm", "good" }, run = { "run", "accent" },
    trade = { "trade", "good" }, order = { "order", "dim" }, people = { "people", "text" }, fight = { "fight", "bad" },
    law = { "law", "warn" }, world = { "world", "dim" }, other = { "info", "dim" } }
-- timeline: rows = { { h, k, t, u? } } newest first; nameOf(uid) optional. Returns height. Words, time as words.
function JK.timeline(el, x, y, w, rows, maxRows, a, nameOf, agoOf, maxH)
    local _, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local lh = fh + 2
    local yy = y
    local n = 0
    local ago = agoOf or (type(ALifeActivity) == "table" and ALifeActivity.ago) or function() return "" end
    for _, r in ipairs(rows or {}) do
        if n >= (maxRows or 99) or (maxH and yy - y + lh > maxH) then break end
        local kk = JK.KIND[r.k] or JK.KIND.other
        local c = JK.tone(kk[2])
        Kit.rect(el, x + math.floor(fh / 2), yy + fh, 1, lh, K.line, 0.6 * a)
        if not JK.drawIcon(el, kk[1], x, yy + 1, fh - 2, c, a) then JK.dot(el, x + math.floor(fh / 2), yy + math.floor(fh / 2), 3, kk[2], a) end
        local when = tostring(ago(r.h) or "")
        local ww = JK.textW(UIFont.Small, when)
        local text = tostring(r.t or "")
        if r.u and nameOf and not string.find(text, "^%u%l+") then
            local nm = nameOf(r.u)
            if nm and nm ~= "" then text = nm .. ": " .. text end
        end
        local lines = ProjectALife.UI2Kit.wrap(UIFont.Small, text, w - fh - JK.px(14) - ww)
        for i, l in ipairs(lines) do
            if maxH and yy - y + lh > maxH then break end
            Kit.text(el, l, x + fh + JK.px(6), yy, K.text, (i == 1 and 0.95 or 0.8) * a, UIFont.Small)
            if i == 1 then Kit.text(el, when, x + w - ww, yy, K.faint, a, UIFont.Small) end
            yy = yy + lh
        end
        n = n + 1
    end
    return yy - y
end
-- empty state: one line + the one button that starts it. Returns height.
function JK.empty(el, x, y, w, text, btnLabel, f, a)
    local Ch, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local lines = ProjectALife.UI2Kit.wrap(UIFont.Small, tostring(text or ""), w - JK.px(20))
    local yy = y + JK.px(6)
    for _, l in ipairs(lines) do Kit.text(el, l, x + JK.px(10), yy, K.dim, a, UIFont.Small); yy = yy + fh + 2 end
    if btnLabel and f then
        local bw = Ch.buttonWidth(btnLabel, UIFont.Small)
        local bh = fh + JK.px(10)
        local hot = JK.over(el, x + JK.px(10), yy + JK.px(4), bw, bh)
        pcall(Ch.button, el, x + JK.px(10), yy + JK.px(4), bw, bh, btnLabel, "primary", hot, a, UIFont.Small)
        JK.hit(el, x + JK.px(10), yy + JK.px(4), bw, bh, f)
        yy = yy + bh + JK.px(8)
    end
    return yy - y + JK.px(4)
end
-- "needs you": card = { who (name), text, yes = fn, no = fn, yesLabel, noLabel, done (text after Yes) }. One per tab.
function JK.needs(el, x, y, w, card, a)
    if type(card) ~= "table" then return 0 end
    local Ch, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local pad = JK.px(10)
    local text = card.done or ((card.who and (card.who .. ": ") or "") .. tostring(card.text or ""))
    local lines = ProjectALife.UI2Kit.wrap(UIFont.Small, text, w - pad * 2 - fh - JK.px(6))
    local bh = fh + JK.px(10)
    local h = pad + #lines * (fh + 2) + (card.done and 0 or (bh + JK.px(6))) + pad
    local edge = card.done and K.green or K.amber
    Kit.rect(el, x, y, w, h, K.black, 0.5 * a)
    Kit.rect(el, x, y, 3, h, edge, a)
    Kit.frame(el, x, y, w, h, edge, 0.45 * a)
    JK.drawIcon(el, card.done and "info" or "ask", x + pad, y + pad, fh, edge, a)
    local yy = y + pad
    for _, l in ipairs(lines) do Kit.text(el, l, x + pad + fh + JK.px(6), yy, K.text, a, UIFont.Small); yy = yy + fh + 2 end
    if not card.done then
        yy = yy + JK.px(6)
        local bx = x + pad + fh + JK.px(6)
        local yl, nl = card.yesLabel or "Yes", card.noLabel or "Not now"
        local yw, nw = Ch.buttonWidth(yl, UIFont.Small), Ch.buttonWidth(nl, UIFont.Small)
        pcall(Ch.button, el, bx, yy, yw, bh, yl, "primary", JK.over(el, bx, yy, yw, bh), a, UIFont.Small)
        JK.hit(el, bx, yy, yw, bh, card.yes)
        pcall(Ch.button, el, bx + yw + JK.px(6), yy, nw, bh, nl, nil, JK.over(el, bx + yw + JK.px(6), yy, nw, bh), a, UIFont.Small)
        JK.hit(el, bx + yw + JK.px(6), yy, nw, bh, card.no)
    end
    return h + JK.px(8)
end
-- "Right now" line: dot (pulses when busy) + text + optional rough bar under it. Returns height.
function JK.nowLine(el, x, y, w, text, tone, busy, frac, a)
    local _, Kit = lib()
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    JK.dot(el, x + JK.px(5), y + math.floor(fh / 2), 3, tone or (busy and "busy" or "gone"), a, busy)
    local lines = ProjectALife.UI2Kit.wrap(UIFont.Small, tostring(text or ""), w - JK.px(16))
    local yy = y
    for _, l in ipairs(lines) do Kit.text(el, l, x + JK.px(16), yy, K.text, 0.92 * a, UIFont.Small); yy = yy + fh + 2 end
    if frac then yy = yy + JK.softBar(el, x + JK.px(16), yy + 1, math.min(JK.px(160), w - JK.px(16)), JK.px(5), frac, tone, a) + 3 end
    return yy - y + 2
end
-- a card row of a list: row = { name, sub, dot (tone), busy, icon (job), initials }; face drawn by the caller in
-- [x+4, x+4+h-8] when it has one (faceW > 0). Returns the text colour used.
function JK.cardRow(el, x, y, w, h, row, state, a, faceW)
    local Ch, Kit = lib()
    local K = JK.skin()
    local tc = K.text
    pcall(function() tc = Ch.rowSoft(el, x, y, w, h, state, a) or K.text end)
    tc = K.text
    local fh = JK.fontH(UIFont.Small)
    local fx = x + JK.px(6)
    local fs = h - JK.px(8)
    if (faceW or 0) <= 0 then
        Kit.rect(el, fx, y + JK.px(4), fs, fs, K.optKeyFill or K.black, 0.9 * a)
        local ini = tostring(row.initials or string.sub(tostring(row.name or "?"), 1, 1))
        Kit.text(el, ini, fx + math.floor((fs - JK.textW(UIFont.Small, ini)) / 2), y + math.floor((h - fh) / 2), K.optCyan, a, UIFont.Small)
    end
    local tx = fx + fs + JK.px(8)
    local iconS = fh
    local rightW = iconS + JK.px(18)
    local nameY = row.sub and (y + math.floor(h / 2) - fh) or (y + math.floor((h - fh) / 2))
    Kit.text(el, ProjectALife.UI2Kit.fit(UIFont.Small, tostring(row.name or ""), w - (tx - x) - rightW), tx, nameY, tc, a, UIFont.Small)
    if row.sub then Kit.text(el, ProjectALife.UI2Kit.fit(UIFont.Small, tostring(row.sub), w - (tx - x) - rightW), tx, nameY + fh, K.faint, a, UIFont.Small) end
    JK.dot(el, x + w - JK.px(8), y + math.floor(h / 2), 3, row.dot or "good", a, row.busy)
    if row.icon then JK.drawIcon(el, row.icon, x + w - JK.px(14) - iconS - 2, y + math.floor((h - iconS) / 2), iconS, K.dim, a) end
    return tc
end

-- ------------------------------------------------------------------------------------------------- buttons
-- every plain ISButton under a page gets A-Life's look (ours already styled are left alone). Returns how many.
function JK.restyle(panel, depth)
    depth = depth or 0
    if type(panel) ~= "table" or depth > 6 or not JK.ok() then return 0 end
    local Ch = lib()
    local n = 0
    local kids = nil
    pcall(function() kids = panel:getChildren() end)
    if kids == nil then return 0 end
    for _, c in pairs(kids) do
        if type(c) == "table" then
            if ISButton ~= nil and c.Type == "ISButton" and c.fancyAccent == nil and c.alcpKit == nil and c.prerender == ISButton.prerender then
                if pcall(Ch.styleButton, c, false) then c.alcpKit = true; n = n + 1 end
            end
            n = n + JK.restyle(c, depth + 1)
        end
    end
    JK.stats.restyled = JK.stats.restyled + n
    return n
end
print("[ALifeJournalKit] ready v" .. tostring(JK.VERSION) .. ": journal drawing kit")
return JK
