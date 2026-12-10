-- A-Life NPC Overhaul pre-1.0: ADMIN PANEL window (client). Logic: shared/ALifeNPCOverhaul/ALifeAdmin.lua.
-- Opens on the "Admin panel" key (Options > Mods) or the world right-click menu. Only for single player with -debug or
-- multiplayer admins (the server checks every ask).
-- Tabs: Groups (every group + force buttons for the picked one), World (counters + our handlers' cost), Save data
-- (save table sizes), Camp tools. "Mod Profiler" opens the separate profiler mod's window when it is enabled.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeCmd"
pcall(require, "ALifeNPCOverhaul/ALifeAdmin")
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
ALifeAdminUI = ALifeAdminUI or {}
local U = ALifeAdminUI
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function player() return ALifeSide.localPlayer() end
local function nowMs() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
local function send(name, args) if fn(ALifeCmd, "send") then pcall(ALifeCmd.send, player(), name, args or {}) end end
local FONT_S = UIFont.Small
local function fh(font, d) local v = nil; pcall(function() v = getTextManager():getFontHeight(font) end); return tonumber(v) or d end
local HS = fh(UIFont.Small, 15)
local function tw(font, s) local v = nil; pcall(function() v = getTextManager():MeasureStringX(font, tostring(s or "")) end); return tonumber(v) or #tostring(s or "") * 7 end
local PAD = 12
local C = { text = { 0.92, 0.91, 0.89 }, dim = { 0.6, 0.6, 0.58 }, gold = { 0.89, 0.67, 0.27 }, green = { 0.5, 0.82, 0.52 }, red = { 0.95, 0.42, 0.4 }, grid = { 0.18, 0.18, 0.2 } }

function U.allowed()
    local A = ALifeAdmin
    if fn(A, "allowed") then return A.allowed(player()) end
    return false
end

----------------------------------------------------------------------------------------------------------------
-- data: text views (paged)
----------------------------------------------------------------------------------------------------------------
U.views = U.views or {}
U.log = U.log or {}
function U.ask(what, page, g)
    U.views[what] = U.views[what] or { lines = {}, page = 1, pages = 1 }
    send("admAsk", { what = what, page = page or 1, g = g })
end
if fn(ALifeCmd, "onClient") then
    ALifeCmd.onClient("admView", function(a)
        if type(a) ~= "table" or type(a.what) ~= "string" then return end
        local lines = {}
        for i = 1, 40 do local l = type(a.lines) == "table" and a.lines[i] or nil; if l == nil then break end; lines[#lines + 1] = tostring(l) end
        U.views[a.what] = { lines = lines, page = tonumber(a.page) or 1, pages = tonumber(a.pages) or 1, at = nowMs(), g = a.g }
        if U.win then U.win:fillList() end
    end)
    ALifeCmd.onClient("admDone", function(a)
        if type(a) ~= "table" then return end
        table.insert(U.log, 1, { ok = a.ok == true, text = tostring(a.text or ""), at = nowMs() })
        while #U.log > 6 do table.remove(U.log) end
        if U.win and (U.win.tab == "groups" or U.win.tab == "world") then U.win:refresh() end
    end)
end

----------------------------------------------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------------------------------------------
ALifeAdminWindow = ISCollapsableWindow:derive("ALifeAdminWindow")
local W = ALifeAdminWindow
U.TABS = { { "groups", "Groups" }, { "world", "World" }, { "data", "Save data" }, { "camp", "Camp tools" }, { "prof", "Mod Profiler" } }
U.FORCE = {
    { "think", "Think now", "Today's thinking + managers again for this group" },
    { "split", "Split", "A real piece walks out (Brain 4), no odds / gap / off-screen check" },
    { "war", "War party", "Up to 4 free people raid the nearest group (real run)" },
    { "trade", "Trade run", "Real trade run to the nearest group (food for meds)" },
    { "crime", "Crime + trial", "A real crime, found out and judged now (Brain 6)" },
    { "exile", "Exile", "Throw out one off-screen member (they carry ideas + intel)" },
    { "succession", "Kill leader", "A-Life marks the leader dead (off screen only); love / need / fear pick the next" },
    { "spread", "Push ideas", "Their top 2 tenets pushed hard on the nearest group" },
    { "rejoin", "Rejoin kin", "A splinter goes back to the group it left" },
    { "recruit", "Recruit", "They take in someone nearby (real recruit)" },
    { "back", "Back them", "Kingmaker: you back this group against the nearest one" },
}
U.CAMP = {
    { "towel", "Towel the nearest", "The admin towel recruit on the nearest person (15 tiles), crew and all" },
    { "bond", "Bond up nearest", "The nearest person within 10 tiles likes you a lot more" },
    { "heal", "Heal around me", "Full health for every A-Life person within 25 tiles" },
    { "unbusy", "Unstick around me", "Clears stance + walk cooldown for everyone within 25 tiles" },
    { "visit", "Visit: send nearest", "The nearest person walks over to look at your base (hosting, questions, the lot)" },
}
function W:new(x, y, w, h)
    local o = ISCollapsableWindow.new(self, x, y, w, h)
    o.title = "A-Life admin"
    o.resizable = true
    o.tab = "groups"
    o.backgroundColor = { r = 0.05, g = 0.053, b = 0.062, a = 0.97 }
    o.borderColor = { r = 0.25, g = 0.25, b = 0.28, a = 1 }
    o.minimumWidth, o.minimumHeight = 560, 420
    return o
end
local function btn(self, x, y, w, h, label, f, tip)
    local b = ISButton:new(x, y, w, h, label, self, f)
    b:initialise(); b:instantiate()
    b.backgroundColor = { r = 0.13, g = 0.135, b = 0.15, a = 1 }
    b.borderColor = { r = 0.3, g = 0.3, b = 0.33, a = 1 }
    if tip then b.tooltip = tip end
    self:addChild(b)
    return b
end
function W:createChildren()
    ISCollapsableWindow.createChildren(self)
    local th = self:titleBarHeight()
    self.tabBtns = {}
    local x = PAD
    for _, kv in ipairs(U.TABS) do
        local id = kv[1]
        local w = tw(FONT_S, kv[2]) + 26
        local b = btn(self, x, th + 6, w, HS + 12, kv[2], function() self:setTab(id) end)
        b.alcpTab = id
        self.tabBtns[#self.tabBtns + 1] = b
        x = x + w + 4
    end
    self.top = th + 6 + HS + 20
    self.list = ISScrollingListBox:new(PAD, self.top, self.width - PAD * 2, 100)
    self.list:initialise(); self.list:instantiate()
    self.list.font = FONT_S
    self.list.itemheight = HS + 6
    self.list.drawBorder = true
    self.list.backgroundColor = { r = 0.07, g = 0.074, b = 0.085, a = 0.95 }
    self.list.doDrawItem = U.drawLine
    self.list.alcpWin = self
    self.list:setOnMouseDownFunction(self, W.onPickLine)
    self:addChild(self.list)
    self.bPrev = btn(self, 0, 0, 60, HS + 10, "< Prev", function() self:page(-1) end)
    self.bNext = btn(self, 0, 0, 60, HS + 10, "Next >", function() self:page(1) end)
    self.bRefresh = btn(self, 0, 0, 74, HS + 10, "Refresh", function() self:refresh() end)
    self.bDetail = btn(self, 0, 0, 110, HS + 10, "Group detail", function() self.detail = not self.detail; self:refresh() end, "Everything about the picked group / back to all groups")
    self.bThinkAll = btn(self, 0, 0, 110, HS + 10, "Think all now", function() send("admDo", { act = "think" }) end, "Every group thinks again now")
    self.bSave = btn(self, 0, 0, 120, HS + 10, "Save to file", function() send("admDo", { act = "profSave" }) end, "Appends world counters, our handlers' cost and save sizes to Zomboid/Lua/ALifeChatPlus_profile.txt")
    self.forceBtns = {}
    for _, f in ipairs(U.FORCE) do
        local act = f[1]
        local b = btn(self, 0, 0, tw(FONT_S, f[2]) + 18, HS + 10, f[2], function() if self.selG then send("admDo", { act = act, g = self.selG }) end end, f[3])
        self.forceBtns[#self.forceBtns + 1] = b
    end
    self.campBtns = {}
    for _, f in ipairs(U.CAMP) do
        local act = f[1]
        self.campBtns[#self.campBtns + 1] = btn(self, 0, 0, 220, HS + 14, f[2], function() send("admDo", { act = act }) end, f[3])
    end
    self:setTab("groups")
end
function W:setTab(id)
    if id == "prof" then
        -- the profiler is its own mod: open its window, stay here
        if type(ModProfilerUI) == "table" and fn(ModProfilerUI, "open") then pcall(ModProfilerUI.open) return end
        table.insert(U.log, 1, { ok = false, text = "Mod Profiler isn't enabled: turn on 'Mod Profiler' in the mod list (same Workshop item), then load again.", at = nowMs() })
        return
    end
    self.tab = id
    for _, b in ipairs(self.tabBtns) do
        local on = b.alcpTab == id
        b.backgroundColor = on and { r = C.gold[1], g = C.gold[2], b = C.gold[3], a = 1 } or { r = 0.13, g = 0.135, b = 0.15, a = 1 }
        b.textColor = on and { r = 0.08, g = 0.06, b = 0.02, a = 1 } or { r = 0.9, g = 0.9, b = 0.88, a = 1 }
    end
    self:refresh()
end
function W:viewName()
    if self.tab == "groups" then return self.detail and "group" or "groups" end
    if self.tab == "world" or self.tab == "data" then return self.tab end
    return nil
end
function W:refresh()
    local v = self:viewName()
    if v then U.ask(v, (U.views[v] and U.views[v].page) or 1, self.selG) end
    self:fillList()
end
function W:page(d)
    local v = self:viewName()
    local cur = v and U.views[v]
    if not cur then return end
    U.ask(v, math.max(1, math.min(cur.pages or 1, (cur.page or 1) + d)), self.selG)
end
function W:fillList()
    if self.list == nil then return end
    local sel = self.list.selected
    self.list:clear()
    local v = self:viewName()
    local cur = v and U.views[v] or nil
    if cur == nil then return end
    local w = self.list.width - 24
    for _, l in ipairs(cur.lines or {}) do
        local lines, line = {}, ""
        for word in string.gmatch(l, "%S+") do
            local try = line == "" and word or (line .. " " .. word)
            if tw(FONT_S, try) > w and line ~= "" then lines[#lines + 1] = line; line = "    " .. word else line = try end
        end
        if line ~= "" then lines[#lines + 1] = line end
        if string.sub(l, 1, 2) == "  " and #lines > 0 then lines[1] = "  " .. lines[1] end
        self.list:addItem(l, { lines = lines, g = string.match(l, "^%[([^%]]+)%]"), raw = l })
        self.list.items[#self.list.items].height = HS * #lines + 6
    end
    if sel and sel <= #self.list.items then self.list.selected = sel end
end
function W:onPickLine(item) if type(item) == "table" and item.g then self.selG = item.g end end
function U.drawLine(list, y, item, alt)
    local d = item.item or {}
    local win = list.alcpWin
    if d.g and win and win.selG == d.g then list:drawRect(0, y, list.width, item.height, 0.35, C.gold[1] * 0.5, C.gold[2] * 0.5, C.gold[3] * 0.4)
    elseif list.selected == item.index then list:drawRect(0, y, list.width, item.height, 0.3, 0.3, 0.3, 0.32) end
    local raw = tostring(d.raw or "")
    local col = C.text
    if string.find(raw, "WAR", 1, true) or string.find(raw, "OFF at", 1, true) or string.find(raw, "failed", 1, true) then col = C.red
    elseif string.sub(raw, 1, 2) == "  " then col = C.dim
    elseif string.find(raw, "^Day ") then col = C.gold end
    local ly = y + 3
    for _, l in ipairs(d.lines or {}) do list:drawText(l, 8, ly, col[1], col[2], col[3], 1, FONT_S); ly = ly + HS end
    return y + item.height
end
function W:layout()
    local w, h = self.width, self.height
    local bottomLog = HS * 2 + 14
    local onList = self.tab ~= "camp"
    self.list:setVisible(onList)
    local forceRows = 0
    if self.tab == "groups" then
        local fx, rows = PAD, 1
        for _, b in ipairs(self.forceBtns) do if fx + b.width > w - PAD then fx = PAD; rows = rows + 1 end; fx = fx + b.width + 4 end
        forceRows = rows
    end
    local controlsH = (onList and (HS + 16) or 0) + forceRows * (HS + 14)
    self.list:setX(PAD); self.list:setY(self.top)
    self.list:setWidth(w - PAD * 2)
    self.list:setHeight(math.max(60, h - self.top - bottomLog - controlsH - 10))
    local cy = self.top + self.list.height + 6
    local x = PAD
    for _, b in ipairs({ self.bPrev, self.bNext, self.bRefresh, self.bDetail, self.bThinkAll, self.bSave }) do
        local vis = onList and ((b ~= self.bDetail and b ~= self.bThinkAll) or self.tab == "groups") and (b ~= self.bSave or self.tab == "world")
        b:setVisible(vis)
        if vis then b:setX(x); b:setY(cy); x = x + b.width + 6 end
    end
    self.bDetail:setTitle(self.detail and "All groups" or "Group detail")
    local fx, fy = PAD, cy + HS + 16
    for _, b in ipairs(self.forceBtns) do
        local vis = self.tab == "groups"
        b:setVisible(vis)
        if vis then
            if fx + b.width > w - PAD then fx = PAD; fy = fy + HS + 14 end
            b:setX(fx); b:setY(fy); fx = fx + b.width + 4
            b.enable = self.selG ~= nil
        end
    end
    for i, b in ipairs(self.campBtns) do
        b:setVisible(self.tab == "camp")
        b:setX(PAD); b:setY(self.top + 34 + (i - 1) * (HS + 24))
    end
end
function W:prerender()
    ISCollapsableWindow.prerender(self)
    if self.isCollapsed then return end
    self:layout()
    local t = nowMs()
    if (self.tab == "groups" or self.tab == "world") and t - (self.listAt or 0) > 4000 then self.listAt = t; self:refresh() end
end
local function text(self, s, x, y, c, a) self:drawText(tostring(s), x, y, c[1], c[2], c[3], a or 1, FONT_S) end
function W:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then return end
    if self.tab == "camp" then
        text(self, "Tools around you. Every one is a real path (no spawning).", PAD, self.top + 4, C.dim)
        for i, f in ipairs(U.CAMP) do text(self, f[3], PAD + 232, self.top + 38 + (i - 1) * (HS + 24), C.dim) end
    elseif self.tab == "groups" then
        local cur = U.views[self:viewName()]
        local label = (self.selG and ("Picked: " .. tostring(self.selG)) or "Click a group line to pick it") .. (cur and ("   page " .. tostring(cur.page) .. "/" .. tostring(cur.pages)) or "")
        text(self, label, self.width - PAD - tw(FONT_S, label), self.top - HS - 4, self.selG and C.gold or C.dim)
    end
    local ly = self.height - HS * 2 - 10
    self:drawRect(0, ly - 4, self.width, 1, 1, C.grid[1], C.grid[2], C.grid[3])
    for i = 1, math.min(2, #U.log) do
        local e = U.log[i]
        text(self, (e.ok and "OK  " or "NO  ") .. e.text, PAD, ly + (i - 1) * HS, e.ok and C.green or C.red, (nowMs() - e.at < 8000) and 1 or 0.55)
    end
end
function W:close()
    pcall(function()
        local d = ModData.getOrCreate("ALifeChatPlus_AdminUI")
        d.x, d.y, d.w, d.h = self:getX(), self:getY(), self:getWidth(), self:getHeight()
    end)
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    U.win = nil
end
function U.open()
    if not U.allowed() then
        local p = player()
        if p and HaloTextHelper and HaloTextHelper.addText then pcall(HaloTextHelper.addText, p, "Admin panel: admins only (single player: start the game with -debug)") end
        return
    end
    if U.win == nil then
        local d = {}
        pcall(function() d = ModData.getOrCreate("ALifeChatPlus_AdminUI") end)
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        local w = tonumber(d.w) or math.min(760, sw - 80)
        local h = tonumber(d.h) or math.min(640, sh - 80)
        U.win = ALifeAdminWindow:new(tonumber(d.x) or math.floor((sw - w) / 2), tonumber(d.y) or 60, w, h)
        U.win:initialise()
        U.win:addToUIManager()
    end
    U.win:setVisible(true)
    U.win:bringToTop()
end
function U.toggle() if U.win and U.win:isVisible() then U.win:close() else U.open() end end
if type(Events) == "table" and Events.OnKeyPressed and not U._keyHooked then
    U._keyHooked = true
    Events.OnKeyPressed.Add(function(key)
        local R = ALifeRadial
        local k = nil
        pcall(function() k = R and R.adminKeyOpt and R.adminKeyOpt:getValue() end)
        if k and k ~= 0 and key == k then pcall(U.toggle) end
    end)
end
if type(Events) == "table" and Events.OnFillWorldObjectContextMenu and not U._menuHooked then
    U._menuHooked = true
    Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, worldobjects, test)
        if test then return end
        if not U.allowed() then return end
        pcall(function() context:addOption("A-Life (admin): panel", nil, function() U.open() end) end)
    end)
end
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        print("[ALifeAdminUI] ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": admin window (" .. (U.allowed() and "you may open it" or "not for you here") .. ", Mod Profiler " .. ((type(ModProfilerCore) == "table") and "enabled" or "not enabled") .. ")")
    end)
end
