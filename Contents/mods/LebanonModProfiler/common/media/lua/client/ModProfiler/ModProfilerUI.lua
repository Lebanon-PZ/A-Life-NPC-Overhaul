-- Mod Profiler 1.0.0 (Lebanon): the window and the mini HUD. Core: shared/!!ModProfiler_Lebanon.lua (ModProfilerCore).
-- Open: world right-click "Mod Profiler", or the key in Options > Mods > Mod Profiler (the HUD has its own key).
-- Header: Lua ms per 5 s, % of one core, fps, worst frame, hitches in the last minute.
-- Graph: 5 minutes (5 s bars) / 1 hour / session (1 minute bars), stacked by the top 5 mods, red marks = hitches.
-- Tabs: Mods, Hitches (frame, Lua vs engine, the scene, the calls), Events (+ storms), Clock (per firing of the game
-- clock events), Network (per module / ModData key, per minute), Compare (two spans side by side).
-- Multiplayer: "This client" or "Server" (admins; the server answers with its own numbers). Compare is this side only.
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISPanel"
ModProfilerUI = ModProfilerUI or {}
local U = ModProfilerUI
local P = ModProfilerCore
local function nowMs() return getTimestampMs() end
local FONT_S, FONT_M, FONT_L = UIFont.Small, UIFont.Medium, UIFont.Large
local function fh(font, d) local v = nil; pcall(function() v = getTextManager():getFontHeight(font) end); return tonumber(v) or d end
local HS, HM, HL = fh(UIFont.Small, 15), fh(UIFont.Medium, 19), fh(UIFont.Large, 24)
local function tw(font, s) local v = nil; pcall(function() v = getTextManager():MeasureStringX(font, tostring(s or "")) end); return tonumber(v) or #tostring(s or "") * 7 end
local function n1(x) return tostring(math.floor((tonumber(x) or 0) * 10 + 0.5) / 10) end
local function kb(b) b = tonumber(b) or 0; if b < 1024 then return math.floor(b) .. " B" end; return n1(b / 1024) .. " KB" end
local PAD = 12
local C = {
    text = { 0.92, 0.91, 0.89 }, dim = { 0.6, 0.6, 0.58 }, faint = { 0.32, 0.32, 0.34 }, gold = { 0.89, 0.67, 0.27 },
    green = { 0.5, 0.82, 0.52 }, red = { 0.95, 0.42, 0.4 }, amber = { 0.95, 0.72, 0.3 }, blue = { 0.45, 0.65, 0.95 }, panel = { 0.07, 0.074, 0.085 }, grid = { 0.18, 0.18, 0.2 },
}
local PALETTE = { { 0.36, 0.62, 0.95 }, { 0.42, 0.82, 0.62 }, { 0.93, 0.47, 0.42 }, { 0.72, 0.52, 0.95 }, { 0.95, 0.62, 0.3 },
    { 0.33, 0.8, 0.85 }, { 0.92, 0.45, 0.72 }, { 0.68, 0.8, 0.35 }, { 0.6, 0.66, 0.78 }, { 0.85, 0.82, 0.4 } }
local function hash(s) local h = 5381; s = tostring(s); for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end; return h end
function U.colorOf(mod)
    if mod == "vanilla" then return { 0.55, 0.55, 0.55 } end
    return PALETTE[1 + hash(mod) % #PALETTE]
end
local NAMES = {}
function U.modName(folder)
    if NAMES[folder] then return NAMES[folder] end
    local n = folder
    if folder ~= "vanilla" and folder ~= "?" then pcall(function() local i = getModInfo(folder); if i ~= nil then n = tostring(i:getName()) end end) end
    NAMES[folder] = n
    return n
end
local function ago(ms)
    local s = math.floor((tonumber(ms) or 0) / 1000)
    if s < 60 then return s .. "s ago" end
    if s < 3600 then return math.floor(s / 60) .. "m " .. (s % 60) .. "s ago" end
    return math.floor(s / 3600) .. "h " .. math.floor((s % 3600) / 60) .. "m ago"
end

----------------------------------------------------------------------------------------------------------------
-- options (client)
----------------------------------------------------------------------------------------------------------------
if type(PZAPI) == "table" and type(PZAPI.ModOptions) == "table" and type(PZAPI.ModOptions.create) == "function" and not U.opts then
    pcall(function()
        local o = PZAPI.ModOptions:create("LebanonModProfiler", "Mod Profiler")
        U.keyOpt = o:addKeyBind("openKey", "Open / close the profiler", 0, "Opens the Mod Profiler window (also on the world right-click menu).")
        U.hudKeyOpt = o:addKeyBind("hudKey", "Show / hide the mini HUD", 0, "A small readout (fps, Lua, hitches) you can drag anywhere.")
        U.hitchOpt = o:addSlider("hitchMs", "Hitch: a frame longer than (ms)", 50, 1000, 25, 100, "Frames longer than this go in the hitch log with the calls that ran in them.")
        U.reportOpt = o:addSlider("reportMs", "Write hitches longer than (ms) to ModProfilerLB_hitches.txt", 100, 5000, 50, 250, "Big hitches go to Zomboid/Lua/ModProfilerLB_hitches.txt with the scene and the calls, for bug reports.")
        U.stormOpt = o:addSlider("stormCalls", "Storm: one handler called this often in one frame", 20, 2000, 10, 100, "Handlers called this many times in a single frame show as storms (Events tab).")
        U.csvOpt = o:addTickBox("csv", "Save a line a minute to ModProfilerLB_history.txt", true, "Total Lua use, fps, worst frame, hitches, network and the top mods, once a minute, kept across sessions.")
        U.uiOpt = o:addTickBox("ui", "Time windows and timed actions (render, prerender, update)", true, "Every window's drawing and every timed action's update, by mod.")
        U.netOpt = o:addTickBox("net", "Network meter", true, "Counts and sizes what each mod sends and receives (commands and ModData).")
        U.opts = o
    end)
end
function U.applyOpts()
    if type(P) ~= "table" then return end
    local function num(opt, k) pcall(function() if opt then P.cfg[k] = tonumber(opt:getValue()) or P.cfg[k] end end) end
    local function flag(opt, k) pcall(function() if opt then P.cfg[k] = opt:getValue() == true end end) end
    num(U.hitchOpt, "hitchMs"); num(U.reportOpt, "reportMs"); num(U.stormOpt, "stormCalls")
    flag(U.csvOpt, "csv"); flag(U.uiOpt, "ui"); flag(U.netOpt, "net")
end

----------------------------------------------------------------------------------------------------------------
-- data: this side, or the server (MP client)
----------------------------------------------------------------------------------------------------------------
local function mpClient() local c = false; pcall(function() c = isClient() == true end); return c end
local function me() local p = nil; pcall(function() p = getSpecificPlayer(0) end); return p end
function U.ask(cmd)
    local p = me()
    if p == nil then return end
    local c = P.cfg
    pcall(sendClientCommand, p, P.MOD, cmd or "ask", { hitchMs = c.hitchMs, reportMs = c.reportMs, stormCalls = c.stormCalls, csv = c.csv, ui = c.ui, net = c.net })
end
function U.snap(side)
    if type(P) ~= "table" then return nil end
    if side == "server" and mpClient() then
        if nowMs() - (U.askedAt or -1e12) > 2000 then U.askedAt = nowMs(); U.ask("ask") end
        return U.serverSnap
    end
    local ok, s = pcall(P.snapshot, 14, 6)
    return ok and s or nil
end
if type(Events) == "table" and Events.OnServerCommand then
    Events.OnServerCommand.Add(function(module, command, args)
        if module ~= (P and P.MOD) then return end
        if command == "denied" then U.denied = true; return end
        if command == "snap" and type(args) == "table" and type(args.lines) == "table" then
            local lines = {}
            for i = 1, tonumber(args.n) or 0 do local l = args.lines[i]; if l == nil then break end; lines[#lines + 1] = tostring(l) end
            U.serverSnap = P.decode(lines, nowMs())
            U.denied = false
        end
    end)
end

----------------------------------------------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------------------------------------------
ModProfilerWindow = ISCollapsableWindow:derive("ModProfilerWindow")
local W = ModProfilerWindow
U.TABS = { { "mods", "Mods" }, { "hitches", "Hitches" }, { "events", "Events" }, { "clock", "Clock" }, { "net", "Network" }, { "compare", "Compare" } }
U.RANGES = { { "5m", "5 min" }, { "1h", "1 hour" }, { "all", "Session" } }
function W:new(x, y, w, h)
    local o = ISCollapsableWindow.new(self, x, y, w, h)
    o.title = "Mod Profiler"
    o.resizable = true
    o.tab, o.range, o.side = "mods", "5m", "here"
    o.open, o.scroll = {}, 0
    o.backgroundColor = { r = 0.05, g = 0.053, b = 0.062, a = 0.97 }
    o.borderColor = { r = 0.25, g = 0.25, b = 0.28, a = 1 }
    o.minimumWidth, o.minimumHeight = 620, 500
    return o
end
local function btn(self, label, f, tip)
    local b = ISButton:new(0, 0, tw(FONT_S, label) + 22, HS + 10, label, self, f)
    b:initialise(); b:instantiate()
    b.backgroundColor = { r = 0.13, g = 0.135, b = 0.15, a = 1 }
    b.borderColor = { r = 0.3, g = 0.3, b = 0.33, a = 1 }
    if tip then b.tooltip = tip end
    self:addChild(b)
    return b
end
local function paint(b, on)
    b.backgroundColor = on and { r = C.gold[1], g = C.gold[2], b = C.gold[3], a = 1 } or { r = 0.13, g = 0.135, b = 0.15, a = 1 }
    b.textColor = on and { r = 0.08, g = 0.06, b = 0.02, a = 1 } or { r = 0.9, g = 0.9, b = 0.88, a = 1 }
end
local function serverSide(self) return self.side == "server" and mpClient() end
function W:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.tabBtns, self.rangeBtns = {}, {}
    for _, kv in ipairs(U.TABS) do local id = kv[1]; local b = btn(self, kv[2], function() self.tab = id; self.scroll = 0 end); b.id = id; self.tabBtns[#self.tabBtns + 1] = b end
    for _, kv in ipairs(U.RANGES) do local id = kv[1]; local b = btn(self, kv[2], function() self.range = id end); b.id = id; self.rangeBtns[#self.rangeBtns + 1] = b end
    self.bPause = btn(self, "Pause", function() if serverSide(self) then U.ask("pause") else P.paused = not P.paused end end, "Stop / start counting (handlers still run)")
    self.bReset = btn(self, "Reset", function() if serverSide(self) then U.ask("reset") else P.reset() end end, "Zero every counter, the history, the hitch log, clock and network")
    self.bReport = btn(self, "Write report", function()
        if serverSide(self) then U.ask("report"); U.say("Report written on the server: Zomboid/Lua/ModProfilerLB_report.txt")
        else U.say(P.writeReport() and "Written: Zomboid/Lua/ModProfilerLB_report.txt (send it with your bug report)" or "Could not write the report") end
    end, "Everything in one file: top mods, storms, clock, network, every hitch kept, the mod list")
    self.bHud = btn(self, "Mini HUD", function() U.toggleHud() end, "A small readout you can drag anywhere (own key in Options > Mods)")
    self.bSide = btn(self, "Side: this client", function() self.side = (self.side == "server") and "here" or "server"; self.bSide:setTitle(self.side == "server" and "Side: server" or "Side: this client") end, "Multiplayer: this game or the server (admins)")
    self.cmpBtns = {}
    for _, kv in ipairs({ { "A", "start", "Start A" }, { "A", "stop", "Stop A" }, { "B", "start", "Start B" }, { "B", "stop", "Stop B" }, { "A", "clear", "Clear" } }) do
        local name, what = kv[1], kv[2]
        local b = btn(self, kv[3], function() if what == "clear" then P.mark("A", "clear"); P.mark("B", "clear") else P.mark(name, what) end end,
            "Mark a span: e.g. A with a mod on, B with it off, or A before a patch and B after")
        self.cmpBtns[#self.cmpBtns + 1] = b
    end
end
function U.say(text) U.note = { text = tostring(text), at = nowMs() } end
function W:layout()
    local th = self:titleBarHeight()
    local x = PAD
    for _, b in ipairs(self.tabBtns) do b:setX(x); b:setY(th + 6); x = x + b.width + 4; paint(b, b.id == self.tab) end
    x = self.width - PAD
    for i = #self.rangeBtns, 1, -1 do local b = self.rangeBtns[i]; x = x - b.width; b:setX(x); b:setY(th + 6); x = x - 4; paint(b, b.id == self.range) end
    self.top = th + 6 + HS + 20
    local by = self.height - HS - 18
    x = PAD
    for _, b in ipairs({ self.bPause, self.bReset, self.bReport, self.bHud, self.bSide }) do
        local vis = b ~= self.bSide or mpClient()
        b:setVisible(vis)
        if vis then b:setX(x); b:setY(by); x = x + b.width + 6 end
    end
    for _, b in ipairs(self.cmpBtns) do b:setVisible(false) end
end
function W:prerender()
    ISCollapsableWindow.prerender(self)
    if self.isCollapsed then return end
    self:layout()
    U.applyOpts()
    local t = nowMs()
    if t - (self.snapAt or 0) > 1000 then self.snapAt = t; self.snapData = U.snap(self.side) end
end

local function rect(self, x, y, w, h, c, a) self:drawRect(x, y, w, h, a or 1, c[1], c[2], c[3]) end
local function text(self, s, x, y, c, font, a) self:drawText(tostring(s), x, y, c[1], c[2], c[3], a or 1, font or FONT_S) end
local function textR(self, s, xr, y, c, font) text(self, s, xr - tw(font or FONT_S, s), y, c, font) end
function W:series(s)
    if self.range == "5m" then return s.hist or {}, 5 end
    local long = s.long or {}
    if self.range == "1h" then
        local out = {}
        for i = math.max(1, #long - 59), #long do out[#out + 1] = long[i] end
        return out, 60
    end
    local sq = (P and P.squeeze) and P.squeeze(long, 120) or long
    return sq, 60 * math.max(1, math.ceil(#long / 120))
end
function W:drawHeader(s, x0, y, w)
    local now5 = tonumber(s.total) or 0
    text(self, n1(now5) .. " ms", x0, y, C.text, FONT_L)
    text(self, "Lua per 5 s", x0 + tw(FONT_L, n1(now5) .. " ms") + 8, y + HL - HS - 2, C.dim)
    local pct = now5 / 5000 * 100
    text(self, n1(pct) .. "% of one core", x0, y + HL + 2, pct < 2 and C.green or (pct < 5 and C.amber or C.red))
    text(self, "avg " .. n1(s.avg) .. " ms", x0 + 140, y + HL + 2, C.dim)
    local fps, worst, hm = tonumber(s.fps) or 0, tonumber(s.worst) or 0, tonumber(s.hitchMin) or 0
    textR(self, math.floor(fps + 0.5) .. " fps", x0 + w, y, fps >= 50 and C.green or (fps >= 30 and C.amber or C.red), FONT_M)
    textR(self, "worst frame " .. math.floor(worst) .. " ms", x0 + w, y + HM + 2, worst < 50 and C.dim or (worst < 150 and C.amber or C.red))
    textR(self, hm .. " hitch" .. (hm == 1 and "" or "es") .. " last minute (" .. tostring(s.nHitches or 0) .. " total)", x0 + w, y + HM + HS + 4, hm == 0 and C.dim or C.red)
    local sub = tostring(s.handlers or 0) .. " timed functions in " .. tostring(s.nMods or #(s.mods or {})) .. " mods" .. (s.ui and ", windows included" or "") .. (s.paused and "  -  PAUSED" or "")
    text(self, sub, x0, y + HL + HS + 6, s.paused and C.amber or C.dim)
    if U.note and nowMs() - U.note.at < 6000 then text(self, U.note.text, x0, y + HL + HS * 2 + 8, C.gold) end
    return y + HL + HS * 3 + 14
end
function W:drawGraph(s, x0, y, w)
    local gh = 110
    rect(self, x0, y, w, gh, C.panel, 0.95)
    local pts, secs = self:series(s)
    local maxT = 5
    for _, h in ipairs(pts) do if (h.total or 0) > maxT then maxT = h.total end end
    for i = 1, 3 do rect(self, x0, y + gh - math.floor(gh * i / 4), w, 1, C.grid, 0.8) end
    text(self, "max " .. n1(maxT) .. " ms " .. ((self.range == "5m") and "per 5 s" or "per minute"), x0 + 6, y + 4, C.dim)
    local span = #pts * secs
    local lbl = span < 120 and (span .. " s") or (span < 7200 and (math.floor(span / 60) .. " min") or (n1(span / 3600) .. " h"))
    textR(self, "last " .. lbl .. "  (red = hitch)", x0 + w - 6, y + 4, C.dim)
    local top = {}
    for i = 1, math.min(5, #(s.mods or {})) do top[#top + 1] = s.mods[i].mod end
    local slots = (self.range == "all") and 120 or 60
    local bw = math.max(2, math.floor((w - 4) / slots))
    local startX = x0 + w - 2 - #pts * bw
    local inner = gh - 26
    for i, h in ipairs(pts) do
        local bx = startX + (i - 1) * bw
        local by = y + gh - 2
        local used = 0
        for _, mod in ipairs(top) do
            local v = (h.parts or {})[mod] or 0
            if v > 0 then
                local bh = math.max(1, math.floor(inner * v / maxT))
                rect(self, bx, by - bh, math.max(1, bw - 1), bh, U.colorOf(mod), 0.9)
                by, used = by - bh, used + v
            end
        end
        local rest = (h.total or 0) - used
        if rest > 0 then local bh = math.max(1, math.floor(inner * rest / maxT)); rect(self, bx, by - bh, math.max(1, bw - 1), bh, C.faint, 0.9) end
        if (h.hitches or 0) > 0 then rect(self, bx, y + 18, math.max(2, bw - 1), 4, C.red, 1) end
    end
    local lx, ly = x0, y + gh + 4
    for _, mod in ipairs(top) do
        local name = U.modName(mod)
        if #name > 22 then name = string.sub(name, 1, 21) .. "." end
        rect(self, lx, ly + 4, 8, 8, U.colorOf(mod), 1)
        text(self, name, lx + 12, ly, C.dim)
        lx = lx + tw(FONT_S, name) + 26
    end
    return ly + HS + 8
end
-- a row with a coloured bar under it
local function barRow(self, x0, yy, w, rowH, col, frac, title, right, rightCol, open)
    rect(self, x0, yy, w, rowH - 2, C.panel, open and 1 or 0.7)
    rect(self, x0, yy, 4, rowH - 2, col, 1)
    rect(self, x0 + 10, yy + rowH - 8, math.max(2, math.floor((w * 0.42) * math.min(1, frac))), 4, col, 0.85)
    text(self, title, x0 + 10, yy + 3, C.text, FONT_M)
    textR(self, right, x0 + w - 6, yy + 6, rightCol or C.text)
end
function W:drawMods(s, x0, y, w, bottom)
    textR(self, "avg ms / 5 s    now    worst call    calls / 5 s", x0 + w, y, C.dim)
    text(self, "MOD", x0, y, C.dim)
    y = y + HS + 4
    self.rows = {}
    local maxA = 0.1
    for _, m in ipairs(s.mods or {}) do if m.avg > maxA then maxA = m.avg end end
    local rowH = HM + 10
    local yy = y - self.scroll
    for _, m in ipairs(s.mods or {}) do
        if yy + rowH > y and yy < bottom then
            local open = self.open[m.mod]
            barRow(self, x0, yy, w, rowH, U.colorOf(m.mod), m.avg / maxA, (open and "v " or "> ") .. U.modName(m.mod),
                n1(m.avg) .. "      " .. n1(m.last) .. "      " .. math.floor(m.max) .. " ms      " .. n1(m.calls), m.max >= 50 and C.red or (m.max >= 16 and C.amber or C.text), open)
            self.rows[#self.rows + 1] = { y = yy, h = rowH, mod = m.mod }
        end
        yy = yy + rowH
        if self.open[m.mod] then
            for _, h in ipairs(m.h or {}) do
                if yy + HS + 4 > y and yy < bottom then
                    text(self, (h.ev ~= "" and (h.ev .. "  ") or "") .. tostring(h.file) .. ((h.line or 0) > 0 and (":" .. h.line) or ""), x0 + 22, yy + 2, C.dim)
                    textR(self, n1(h.avg) .. "      " .. n1(h.last) .. "      " .. math.floor(h.max) .. " ms      " .. n1(h.calls), x0 + w - 6, yy + 2, h.max >= 16 and C.amber or C.dim)
                end
                yy = yy + HS + 4
            end
        end
    end
    if #(s.mods or {}) == 0 then text(self, "No timed functions yet.", x0, y, C.dim) end
    return yy + self.scroll - y
end
function U.sceneText(c)
    c = c or {}
    local parts = {}
    if c.z then parts[#parts + 1] = c.z .. " zombies" end
    if c.o then parts[#parts + 1] = c.o .. " moving objects" end
    if c.speed then parts[#parts + 1] = "speed " .. c.speed end
    if c.car then parts[#parts + 1] = "in a car" end
    if c.x then parts[#parts + 1] = "at " .. c.x .. "," .. c.y end
    return table.concat(parts, ", ")
end
function W:drawHitches(s, x0, y, w, bottom)
    text(self, "Frames over " .. tostring(P.cfg.hitchMs) .. " ms. Lua = time in timed calls that frame; the rest is the engine. Over " .. tostring(P.cfg.reportMs) .. " ms: also in ModProfilerLB_hitches.txt.", x0, y, C.dim)
    y = y + HS + 6
    local yy = y - self.scroll
    local now = s.nowMs or nowMs()
    for _, h in ipairs(s.hitches or {}) do
        local rh = HS * (2 + #(h.top or {})) + 10
        if yy + rh > y and yy < bottom then
            local col = h.gap >= 500 and C.red or C.amber
            rect(self, x0, yy, w, rh - 2, C.panel, 0.8)
            rect(self, x0, yy, 4, rh - 2, col, 1)
            local who = (h.gap > 0 and h.lua / h.gap >= 0.5) and "mostly Lua" or "mostly engine (GC, loading, rendering)"
            text(self, math.floor(h.gap) .. " ms frame", x0 + 10, yy + 4, col)
            text(self, "Lua " .. math.floor(h.lua) .. " ms - " .. who .. (h.paused and " - paused" or ""), x0 + 110, yy + 4, C.text)
            textR(self, ago(now - h.t) .. ", game hour " .. n1(h.h), x0 + w - 6, yy + 4, C.dim)
            text(self, U.sceneText(h.ctx), x0 + 22, yy + 4 + HS, C.blue)
            local ly = yy + 4 + HS * 2
            for _, e in ipairs(h.top or {}) do
                text(self, math.floor(e.ms) .. " ms  " .. U.modName(e.mod) .. "  " .. tostring(e.ev) .. "  " .. tostring(e.where), x0 + 22, ly, C.dim)
                ly = ly + HS
            end
        end
        yy = yy + rh
    end
    if #(s.hitches or {}) == 0 then text(self, "No hitches yet.", x0, y, C.green) end
    return yy + self.scroll - y
end
function W:drawEvents(s, x0, y, w, bottom)
    local yy = y - self.scroll
    if #(s.storms or {}) > 0 then
        if yy > y - HS then text(self, "STORMS: one handler called " .. tostring(P.cfg.stormCalls) .. "+ times in a single frame", x0, yy, C.red) end
        yy = yy + HS + 4
        for _, st in ipairs(s.storms) do
            if yy + HS > y and yy < bottom then
                text(self, st.maxPF .. "x", x0 + 10, yy, C.red)
                text(self, U.modName(st.mod) .. "  " .. tostring(st.ev) .. "  " .. tostring(st.file), x0 + 70, yy, C.text)
            end
            yy = yy + HS + 2
        end
        yy = yy + 8
    end
    if yy > y - HS and yy < bottom then
        textR(self, "avg ms / 5 s    calls / 5 s    worst call    functions", x0 + w, yy, C.dim)
        text(self, "EVENT", x0, yy, C.dim)
    end
    yy = yy + HS + 4
    local maxA = 0.1
    for _, e in ipairs(s.evs or {}) do if e.avg > maxA then maxA = e.avg end end
    for _, e in ipairs(s.evs or {}) do
        if yy + HM + 6 > y and yy < bottom then
            barRow(self, x0, yy, w, HM + 8, C.gold, e.avg / maxA, tostring(e.ev), n1(e.avg) .. "      " .. n1(e.calls) .. "      " .. math.floor(e.max) .. " ms      " .. tostring(e.n), e.max >= 50 and C.red or C.text)
        end
        yy = yy + HM + 8
    end
    return yy + self.scroll - y
end
function W:drawClock(s, x0, y, w, bottom)
    text(self, "What each firing of the game clock events costs. A big worst firing = a mod doing a lot at once on the hour / day.", x0, y, C.dim)
    y = y + HS + 6
    local yy = y - self.scroll
    local maxM = 1
    for _, c in ipairs(s.clock or {}) do if c.max > maxM then maxM = c.max end end
    for _, c in ipairs(s.clock or {}) do
        local parts = {}
        for mod, v in pairs(c.parts or {}) do if v > 0 then parts[#parts + 1] = { mod = mod, v = v } end end
        table.sort(parts, function(a, b) return a.v > b.v end)
        local rh = HM + 10 + HS * math.min(4, #parts) + 4
        if yy + rh > y and yy < bottom then
            barRow(self, x0, yy, w, HM + 10, c.max >= 100 and C.red or C.gold, c.max / maxM, tostring(c.ev),
                c.n .. " firings    avg " .. n1(c.avg) .. " ms    worst " .. math.floor(c.max) .. " ms (game hour " .. n1(c.worstH) .. ")", c.max >= 100 and C.red or C.text)
            local ly = yy + HM + 12
            for i = 1, math.min(4, #parts) do
                rect(self, x0 + 22, ly + 4, 8, 8, U.colorOf(parts[i].mod), 1)
                text(self, math.floor(parts[i].v) .. " ms  " .. U.modName(parts[i].mod), x0 + 36, ly, C.dim)
                ly = ly + HS
            end
        end
        yy = yy + rh
    end
    if #(s.clock or {}) == 0 then text(self, "No clock event has fired yet (they follow the game clock: a game minute, ten, an hour, a day).", x0, y, C.dim) end
    return yy + self.scroll - y
end
function W:drawNet(s, x0, y, w, bottom)
    text(self, "Per minute, by command module or ModData key. Sizes are estimates (strings + 4, numbers 8).", x0, y, C.dim)
    y = y + HS + 6
    textR(self, "out calls    out    in calls    in    last 5 s", x0 + w, y, C.dim)
    text(self, "MODULE", x0, y, C.dim)
    y = y + HS + 4
    local yy = y - self.scroll
    local maxB = 1
    for _, n in ipairs(s.net or {}) do if n.ob + n.ib > maxB then maxB = n.ob + n.ib end end
    for _, n in ipairs(s.net or {}) do
        if yy + HM + 10 > y and yy < bottom then
            local isMD = string.sub(tostring(n.name), 1, 8) == "ModData:"
            barRow(self, x0, yy, w, HM + 10, isMD and C.blue or C.gold, (n.ob + n.ib) / maxB, tostring(n.name),
                n1(n.oc) .. "    " .. kb(n.ob) .. "    " .. n1(n.ic) .. "    " .. kb(n.ib) .. "    " .. kb(n.lob + n.lib), (n.ob + n.ib) > 102400 and C.amber or C.text)
        end
        yy = yy + HM + 10
    end
    if #(s.net or {}) == 0 then text(self, "Nothing sent or received yet (single player sends little; multiplayer is where this matters).", x0, y, C.dim) end
    return yy + self.scroll - y
end
function W:drawCompare(x0, y, w, bottom)
    -- buttons in the content area
    local bx = x0
    for _, b in ipairs(self.cmpBtns) do b:setVisible(true); b:setX(bx); b:setY(y); bx = bx + b.width + 6 end
    y = y + HS + 18
    if serverSide(self) then text(self, "Compare works on this side only.", x0, y, C.amber); y = y + HS + 4 end
    local c = P.compare()
    local A, B = c.spans.A, c.spans.B
    local function spanLine(sp, name)
        if sp == nil then return name .. ": not marked" end
        return name .. ": " .. math.floor(sp.secs) .. " s" .. (sp.live and " (running)" or "") .. ", Lua " .. n1(sp.total) .. " ms / 5 s, " .. math.floor(sp.fps + 0.5) .. " fps, "
            .. n1(sp.hitchMin) .. " hitches / min, net " .. n1(sp.netKBmin) .. " KB / min"
    end
    text(self, spanLine(A, "A"), x0, y, C.blue); y = y + HS + 2
    text(self, spanLine(B, "B"), x0, y, C.gold); y = y + HS + 8
    textR(self, "A ms / 5 s     B ms / 5 s     change", x0 + w, y, C.dim)
    text(self, "MOD", x0, y, C.dim)
    y = y + HS + 4
    local yy = y - self.scroll
    local maxV = 0.1
    for _, m in ipairs(c.mods) do maxV = math.max(maxV, m.a, m.b) end
    for _, m in ipairs(c.mods) do
        if yy + HM + 12 > y and yy < bottom then
            rect(self, x0, yy, w, HM + 10, C.panel, 0.7)
            rect(self, x0 + 10, yy + HM + 1, math.max(1, math.floor(w * 0.4 * m.a / maxV)), 3, C.blue, 0.9)
            rect(self, x0 + 10, yy + HM + 5, math.max(1, math.floor(w * 0.4 * m.b / maxV)), 3, C.gold, 0.9)
            text(self, U.modName(m.mod), x0 + 10, yy + 2, C.text)
            local d = m.d
            local dc = (A and B) and (d > 0.5 and C.red or (d < -0.5 and C.green or C.dim)) or C.dim
            textR(self, n1(m.a) .. "          " .. n1(m.b) .. "          " .. ((A and B) and ((d >= 0 and "+" or "") .. n1(d)) or "-"), x0 + w - 6, yy + 4, dc)
        end
        yy = yy + HM + 12
    end
    if #c.mods == 0 then text(self, "Start A, play a bit, Stop A. Change something (a mod off, a patch, another town), then Start B / Stop B.", x0, y, C.dim) end
    return yy + self.scroll - y
end
function W:drawAll()
    local s = self.snapData
    local x0, y, w = PAD, self.top, self.width - PAD * 2
    local bottom = self.height - HS - 24
    if s == nil then
        local msg = self.side == "server" and (U.denied and "The server says: admins only." or "Waiting for the server...") or "Profiler core not loaded."
        text(self, msg, x0, y, C.dim, FONT_M)
        return
    end
    self.bPause:setTitle(s.paused and "Resume" or "Pause")
    y = self:drawHeader(s, x0, y, w)
    if self.tab ~= "compare" then y = self:drawGraph(s, x0, y, w) + 4 end
    self.listTop = y
    if self.tab == "mods" then self.contentH = self:drawMods(s, x0, y, w, bottom)
    elseif self.tab == "hitches" then self.contentH = self:drawHitches(s, x0, y, w, bottom)
    elseif self.tab == "events" then self.contentH = self:drawEvents(s, x0, y, w, bottom)
    elseif self.tab == "clock" then self.contentH = self:drawClock(s, x0, y, w, bottom)
    elseif self.tab == "net" then self.contentH = self:drawNet(s, x0, y, w, bottom)
    else self.contentH = self:drawCompare(x0, y, w, bottom) end
    self.viewH = bottom - y
end
function W:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then return end
    self:setStencilRect(0, self:titleBarHeight(), self.width, self.height - self:titleBarHeight() - HS - 22)
    local ok, err = pcall(self.drawAll, self)
    self:clearStencilRect()
    if not ok and not self.errSaid then self.errSaid = true; print("[ModProfiler] draw failed: " .. tostring(err)) end
end
function W:onMouseWheel(del)
    local maxS = math.max(0, (self.contentH or 0) - (self.viewH or 0))
    self.scroll = math.max(0, math.min(maxS, (self.scroll or 0) + del * 40))
    return true
end
function W:onMouseDown(x, y)
    if self.tab == "mods" and not self.isCollapsed then
        for _, r in ipairs(self.rows or {}) do
            if y >= r.y and y < r.y + r.h and y >= (self.listTop or 0) and x >= PAD and x <= self.width - PAD then self.open[r.mod] = not self.open[r.mod]; return true end
        end
    end
    return ISCollapsableWindow.onMouseDown(self, x, y)
end
function W:close()
    U.place = { x = self:getX(), y = self:getY(), w = self:getWidth(), h = self:getHeight() }
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    U.win = nil
end
function U.open()
    if U.win == nil then
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        local p = U.place or {}
        local w = tonumber(p.w) or math.min(820, sw - 80)
        local h = tonumber(p.h) or math.min(760, sh - 80)
        U.win = ModProfilerWindow:new(tonumber(p.x) or math.floor((sw - w) / 2), tonumber(p.y) or 40, w, h)
        U.win:initialise()
        U.win:addToUIManager()
    end
    U.win:setVisible(true)
    U.win:bringToTop()
end
function U.toggle() if U.win and U.win:isVisible() then U.win:close() else U.open() end end

----------------------------------------------------------------------------------------------------------------
-- the mini HUD (this side): fps, Lua %, worst frame, hitches a minute; drag to move
----------------------------------------------------------------------------------------------------------------
ModProfilerHUD = ISPanel:derive("ModProfilerHUD")
local HUD = ModProfilerHUD
function HUD:new(x, y)
    local o = ISPanel.new(self, x, y, 230, HS * 2 + 12)
    o.backgroundColor = { r = 0.04, g = 0.045, b = 0.05, a = 0.75 }
    o.borderColor = { r = 0.3, g = 0.3, b = 0.33, a = 0.8 }
    o.moveWithMouse = true
    return o
end
function U.hudLine()
    local last = P.hist[#P.hist]
    local hm = 0
    for _, h in ipairs(P.hitches) do if nowMs() - h.t <= 60000 then hm = hm + 1 end end
    if last == nil then return "measuring...", "", C.dim end
    local pct = (last.total or 0) / 5000 * 100
    local fps = math.floor((last.fps or 0) + 0.5)
    local l1 = fps .. " fps   Lua " .. n1(pct) .. "%"
    local l2 = "worst " .. math.floor(last.worst or 0) .. " ms   " .. hm .. " hitch" .. (hm == 1 and "" or "es") .. "/min"
    local col = (hm > 0 or fps < 30) and C.red or ((pct >= 2 or fps < 50) and C.amber or C.green)
    return l1, l2, col
end
function HUD:render()
    ISPanel.render(self)
    if nowMs() - (self.at or 0) > 500 then self.at = nowMs(); self.l1, self.l2, self.col = U.hudLine() end
    local c = self.col or C.dim
    self:drawRect(0, 0, 4, self.height, 1, c[1], c[2], c[3])
    self:drawText(tostring(self.l1 or ""), 10, 4, C.text[1], C.text[2], C.text[3], 1, FONT_S)
    self:drawText(tostring(self.l2 or ""), 10, 6 + HS, C.dim[1], C.dim[2], C.dim[3], 1, FONT_S)
end
function U.toggleHud()
    if U.hud and U.hud:isVisible() then U.hud:removeFromUIManager(); U.hud = nil; return end
    local sw = getCore():getScreenWidth()
    U.hud = ModProfilerHUD:new(sw - 250, 60)
    U.hud:initialise()
    U.hud:addToUIManager()
    pcall(function() U.hud:setAlwaysOnTop(true) end)
end

if type(Events) == "table" and Events.OnKeyPressed then
    Events.OnKeyPressed.Add(function(key)
        if key == nil or key == 0 then return end
        local k, h = nil, nil
        pcall(function() k = U.keyOpt and U.keyOpt:getValue() end)
        pcall(function() h = U.hudKeyOpt and U.hudKeyOpt:getValue() end)
        if k and k ~= 0 and key == k then pcall(U.toggle) end
        if h and h ~= 0 and key == h then pcall(U.toggleHud) end
    end)
end
if type(Events) == "table" and Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
        if test then return end
        pcall(function() context:addOption("Mod Profiler", nil, function() U.open() end) end)
    end)
end
print("[ModProfiler] window ready (world right-click: Mod Profiler; mini HUD key in Options > Mods)")
