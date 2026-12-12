-- A-Life NPC Overhaul pre-1.0: the journal's menus (ALifeJournalTabs loads this).
--   Row 1: a few group buttons (People, Camp, World, Log...), each with a list that drops on hover.
--   Row 2: orders and screen toggles, the same on every tab; the page's own buttons sit beside them.
--   Bottom line: what just happened when you pressed something, in the camp's words; else the last thing noted.
-- Hover is worked out while the journal draws (no OnTick). Client only.
-- The game loads client files A-Z, so this file runs before ALifeJournalTabs: it makes the shared table itself
-- (ALifeJournalTabs keeps it: "ALifeJournalTabs = ALifeJournalTabs or {}").
if ALifeLLMTalk == nil then require "ALifeLLMTalk/ALifeLLMTalk_Main" end
ALifeJournalTabs = ALifeJournalTabs or {}
local JT = ALifeJournalTabs
local M = ALifeLLMTalk
if type(M) ~= "table" or ISPanel == nil then print("[ALifeJournalMenu] not loaded: no ALifeLLMTalk or ISPanel"); return end

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function now() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
local function tr(key, en, a)
    if type(ALifeTr) == "function" then return ALifeTr("IGUI_ALCP_" .. key, en, a) end
    return (string.gsub(en, "{1}", function() return tostring(a or "") end))
end
local function A() return ProjectALife.UI2Chrome, ProjectALife.UI2Kit, ProjectALife.UI2Theme end
local function fontH() local _, Kit = A(); return Kit.fontH(UIFont.Small) end

-- the groups of row 1, in order (a tab that isn't listed gets its own button after them)
JT.groups = {
    { ids = { "active" } },
    { label = "People", ids = { "alcp_people", "alcp_home", "alcp_party", "reputation" } },
    { label = "Camp", ids = { "alcp_camp", "alcp_work", "alcp_build", "alcp_trade", "jimmyPeople" } },
    { label = "World", ids = { "alcp_radio", "alcp_chronicle" } },
    { label = "Log", ids = { "alcp_now", "alcp_journal" } },
    { ids = { "alcp_ai" } },
}
JT.closeMs, JT.inMs, JT.sayMs = 450, 120, 8000

function JT.rowH()
    local Ch = A()
    return math.max(Ch.px(28), fontH() + 8)
end

----------------------------------------------------------------------------------------------------------------
-- the bottom line
----------------------------------------------------------------------------------------------------------------
function JT.say(text, bad)
    if type(text) ~= "string" or text == "" then return end
    JT.echo = { text = text, bad = bad == true, at = now() }
end
M.alcpSay = JT.say

local function inside(r, x, y) return r ~= nil and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h end
-- a click on the bottom line: everything that went by (the old "Missed something?" button)
function JT.clickEcho(win, x, y)
    local r = JT.echoRect
    if r == nil or r.win ~= win or not inside(r, x, y) or not fn(M, "winNotices") then return false end
    M.winNotices()
    return true
end
function JT.drawEcho(win, a)
    local Ch, _, T = A()
    local K = T.skin("chrome")
    local pad = Ch.px(22)
    local y = win.height - pad + math.max(0, math.floor((pad - fontH()) / 2))
    JT.echoRect = { win = win, x = pad, y = y - 2, w = win.width - pad * 2, h = fontH() + 4 }
    local hot = inside(JT.echoRect, win:getMouseX(), win:getMouseY())
    local e = JT.echo
    if e ~= nil and now() - e.at < JT.sayMs then
        local n = math.floor((now() - e.at) / 12) + 1 -- (written out, like a note being jotted)
        Ch.boldText(win, string.sub(e.text, 1, n), pad, y, e.bad and K.optRisky or K.text, a, UIFont.Small)
        return
    end
    local row = M.ntRows and M.ntRows(1)[1] or nil
    if row == nil then return end
    local text = tostring(row.when or "") .. "  " .. tostring(row.text or "")
    if #text > 120 then text = string.sub(text, 1, 118) .. ".." end
    if hot then text = text .. "   " .. tr("Echo_More2", "(click: everything you missed)") end
    Ch.boldText(win, text, pad, y, hot and K.text or K.dim, a, UIFont.Small)
end

----------------------------------------------------------------------------------------------------------------
-- orders and toggles: each answers on the bottom line with what really happened
----------------------------------------------------------------------------------------------------------------
local function names(uids)
    local out = {}
    for i, m in ipairs(uids) do
        if i > 3 then break end
        local uid = type(m) == "table" and (m.uid or m) or m
        out[#out + 1] = tostring(fn(M, "qolName") and M.qolName(uid) or uid)
    end
    local s = table.concat(out, ", ")
    if #uids > 3 then s = tr("Echo_More", "{1} and the others", s) end
    return s
end
function JT.give(q)
    local party = nil
    if q.who == "party" then
        local p = nil
        pcall(function() p = ALifeSide.you() end)
        party = fn(M, "partyMembers") and M.partyMembers(p) or {}
        if #party == 0 then JT.say(tr("Echo_Alone", "You call out, but nobody is with you."), true); return false end
    end
    if not (fn(M, "qoRun") and M.qoRun(q.id)) then
        JT.say(tr("Echo_Nobody", "Nobody takes that up."), true)
        return false
    end
    if q.id == "party" then JT.say(tr("Echo_Follow", "\"With me.\" {1} fall in.", names(party)))
    elseif q.id == "partywait" then JT.say(tr("Echo_Wait", "\"Hold here.\" {1} stop where they are.", names(party)))
    else JT.say(tr("Echo_Camp", "You shout \"{1}\" Word goes round the camp.", tr("Order_" .. q.id, q.label))) end
    return true
end

local function widget(kind)
    if M.wgShown(kind) then M.wgClose(kind) else M.wgOpen(kind) end
    return M.wgShown(kind)
end
JT.screen = {
    { label = "Camp box", key = "ShowBox", have = function() return fn(M, "wgOpen") end,
      on = function() return M.wgShown("widget") end, flip = function() return widget("widget") end },
    { label = "Party overlay", key = "ShowParty", have = function() return fn(M, "phudToggle") end,
      on = function() return fn(M, "phudShown") and M.phudShown() end, flip = function() M.phudToggle(); return M.phudShown() end },
    { label = "Quick order buttons", key = "ShowQuick", have = function() return fn(M, "wgOpen") end,
      on = function() return M.wgShown("quick") end, flip = function() return widget("quick") end },
}

function JT.orderItems()
    local out = {}
    for _, q in ipairs(M.qoOrders or {}) do
        local ok = false
        pcall(function() ok = q.who ~= "person" and (q.ok == nil or q.ok() == true) end)
        if ok then out[#out + 1] = { label = tr("Order_" .. q.id, q.label), run = function() JT.give(q) end } end
    end
    return out
end
function JT.screenItems()
    local out = {}
    for _, s in ipairs(JT.screen) do
        if s.have() then
            local label = tr("Echo_" .. s.key, s.label)
            out[#out + 1] = { label = label, on = s.on() == true, run = function()
                local on = s.flip()
                JT.say(on and tr("Echo_Shown", "{1}: on your screen now.", label) or tr("Echo_Hidden", "{1}: put away.", label))
            end }
        end
    end
    return out
end
-- the buttons of row 2 that never change
function JT.barButtons()
    local out = {}
    if #JT.orderItems() > 0 then out[#out + 1] = { id = "orders", label = tr("Bar_Orders", "Orders"), menu = JT.orderItems } end
    if #JT.screenItems() > 0 then out[#out + 1] = { id = "show", label = tr("Bar_Show", "On screen"), menu = JT.screenItems } end
    return out
end

----------------------------------------------------------------------------------------------------------------
-- two small panels: the bar (row 2) and the dropped list
----------------------------------------------------------------------------------------------------------------
local Bar = ISPanel:derive("ALifeJournalBar")
local List = ISPanel:derive("ALifeJournalList")
local function panel(class, x, y, w, h)
    local o = ISPanel.new(class, x, y, w, h)
    o.background = false
    o.moveWithMouse = false
    return o
end
local function alpha()
    return (ProjectALife.TalkUi ~= nil and ProjectALife.TalkUi.opacity and ProjectALife.TalkUi.opacity()) or 1
end

local function barLayout()
    local Ch = A()
    local out, x = {}, 0
    for _, b in ipairs(JT.barButtons()) do
        local bw = Ch.buttonWidth(b.label, UIFont.Small, Ch.px(30)) + (b.menu and Ch.px(12) or 0)
        out[#out + 1] = { x = x, y = 0, w = bw, h = JT.rowH(), def = b }
        x = x + bw + Ch.px(6)
    end
    return out, x
end

local function drawBar(self)
    local Ch, Kit, T = A()
    local K = T.skin("chrome")
    local a = alpha()
    local mx, my = self:getMouseX(), self:getMouseY()
    for _, r in ipairs(self.rects or {}) do
        local hot = (mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h) or (JT.menu ~= nil and JT.menu.key == r.def.id)
        Ch.button(self, r.x, r.y, r.w - (r.def.menu and Ch.px(12) or 0), r.h, r.def.label, nil, hot, a, UIFont.Small)
        if r.def.menu then
            Ch.pip(self, r.x + r.w - Ch.px(10), r.y + math.floor(r.h / 2) - 2, Ch.px(9), hot and K.optLight or K.optKeyEdge, a)
        end
    end
    Kit.rect(self, self.width - Ch.px(8), 3, 1, self.height - 6, K.line, a)
end
function Bar:render() local ok, e = pcall(drawBar, self); if not ok then JT.logOnce("bar", e) end end
function Bar:onMouseDown(x, y)
    for _, r in ipairs(self.rects or {}) do
        if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
            if r.def.run then r.def.run() end
            return true
        end
    end
    return true
end

local function drawList(self)
    local Ch, Kit, T = A()
    local K = T.skin("chrome")
    local k = math.min(1, (now() - self.openedAt) / JT.inMs)
    local a = alpha() * (0.4 + 0.6 * k)
    local dy = 0
    Kit.rect(self, 0, 0, self.width, self.height, K.optPlate, 0.99 * a)
    Kit.rect(self, 0, 0, self.width, 2, K.optKeyEdge, a)
    Kit.frame(self, 0, 0, self.width, self.height, K.line, a)
    local mx, my = self:getMouseX(), self:getMouseY()
    for i, it in ipairs(self.items) do
        local ry = 4 + (i - 1) * self.rowH + dy
        local hot = mx >= 0 and mx <= self.width and my >= ry and my < ry + self.rowH
        if hot then Kit.rect(self, 2, ry, self.width - 4, self.rowH, K.optSelect, 0.3 * a) end
        if it.on then Kit.rect(self, 2, ry + 3, 3, self.rowH - 6, K.optKeyEdge, a) end
        Ch.boldText(self, it.label, 14, ry + math.floor((self.rowH - fontH()) / 2), (hot or it.on) and K.optLight or K.text, a, UIFont.Small)
    end
end
function List:render() local ok, e = pcall(drawList, self); if not ok then JT.logOnce("list", e) end end
function List:onMouseDown(x, y)
    local i = math.floor((y - 4) / self.rowH) + 1
    local it = self.items[i]
    if it ~= nil then
        JT.closeMenu()
        local ok, e = pcall(it.run)
        if not ok then JT.logOnce("menu item", e) end
    end
    return true
end

JT.logged = {}
function JT.logOnce(where, err)
    if JT.logged[where] then return end
    JT.logged[where] = true
    print("[ALifeJournalMenu] " .. where .. " failed (logged once): " .. tostring(err))
end

local function drop(el)
    if el == nil then return end
    if el.parent ~= nil and type(el.parent.removeChild) == "function" then el.parent:removeChild(el) end
    el.parent = nil
end
function JT.closeMenu()
    drop(JT.menu)
    JT.menu = nil
end
function JT.openMenu(win, key, items, x, y)
    if JT.menu ~= nil and JT.menu.key == key and JT.menu.parent == win then return JT.menu end
    JT.closeMenu()
    if #items == 0 then return nil end
    local Ch, Kit = A()
    local w = Ch.px(150)
    for _, it in ipairs(items) do w = math.max(w, Ch.boldWidth(UIFont.Small, it.label, 0) + Ch.px(32)) end
    local rowH = fontH() + Ch.px(12)
    local o = panel(List, math.max(0, math.min(x, (tonumber(win.width) or 800) - w - 4)), y, w, #items * rowH + 8)
    o.key, o.items, o.rowH, o.openedAt, o.seenAt = key, items, rowH, now(), now()
    o:initialise()
    win:addChild(o)
    o:bringToTop()
    JT.menu = o
    return o
end

-- the bar at (x, y) of the journal; returns its width
function JT.placeBar(win, x, y)
    local rects, w = barLayout()
    w = w + A().px(8)
    local b = JT.bar
    if b == nil or b.parent ~= win then
        drop(b)
        b = panel(Bar, x, y, w, JT.rowH())
        b:initialise()
        win:addChild(b)
        JT.bar = b
    end
    b:setX(x); b:setY(y); b:setWidth(w); b:setHeight(JT.rowH())
    b.rects = rects
    return w
end
function JT.dropAll()
    JT.closeMenu()
    drop(JT.bar)
    JT.bar = nil
end
function JT.raise()
    if JT.bar ~= nil then JT.bar:bringToTop() end
    if JT.menu ~= nil then JT.menu:bringToTop() end
end

-- every frame the journal draws: a button under the mouse drops its list; the list goes shortly after the mouse leaves
function JT.hover(win)
    if win.hit == nil then return end
    local mx, my = win:getMouseX(), win:getMouseY()
    local m0 = JT.menu
    if m0 ~= nil and m0.parent == win then
        local from = m0.from
        local overList = inside({ x = m0.x - 6, y = m0.y - 2, w = m0.width + 12, h = m0.height + 8 }, mx, my)
        local overBtn = from ~= nil and inside({ x = from.x, y = from.y, w = from.w, h = from.h + 4 }, mx, my)
        if overList or overBtn then m0.seenAt = now(); return end
    end
    for _, r in ipairs(win.hit.tabs or {}) do
        if r.items ~= nil and inside(r, mx, my) then
            local items = {}
            for _, t in ipairs(r.items) do
                items[#items + 1] = { label = t.label, on = t.id == win.tab, run = function() win.tab, win.page, win.selected = t.id, "main", nil end }
            end
            local m = JT.openMenu(win, "tab:" .. r.id, items, r.x, r.y + r.h)
            if m then m.seenAt = now(); m.from = r end
            return
        end
    end
    local b = JT.bar
    if b ~= nil and b.parent == win then
        for _, r in ipairs(b.rects or {}) do
            local box = { x = b.x + r.x, y = b.y + r.y, w = r.w, h = r.h }
            if r.def.menu and inside(box, mx, my) then
                local m = JT.openMenu(win, r.def.id, r.def.menu(), box.x, box.y + box.h)
                if m then m.seenAt = now(); m.from = box end
                return
            end
        end
    end
    local m = JT.menu
    if m ~= nil and now() - m.seenAt > JT.closeMs then JT.closeMenu() end
end

----------------------------------------------------------------------------------------------------------------
-- row 1: the group buttons
----------------------------------------------------------------------------------------------------------------
-- { { label, tabs = { tab, ... } }, ... } from A-Life's flat tab list
function JT.grouped(tabs)
    local by, used, out = {}, {}, {}
    for _, t in ipairs(tabs) do by[t.id] = t end
    for _, g in ipairs(JT.groups) do
        local have = {}
        for _, id in ipairs(g.ids) do if by[id] then have[#have + 1] = by[id]; used[id] = true end end
        if #have > 0 then out[#out + 1] = { label = g.label and tr("Group_" .. g.label, g.label), tabs = have } end
    end
    for _, t in ipairs(tabs) do if not used[t.id] then out[#out + 1] = { tabs = { t } } end end
    return out
end

-- draws row 1 and places row 2 under it; returns the height of both (A-Life lays its page out below that)
function JT.tabsRows(win, x, y, w, tabs, active, a, hit, font)
    local Ch, Kit, T = A()
    local K = T.skin("chrome")
    font = font or UIFont.Small
    local h = JT.rowH()
    local gap, pad, rowGap = Ch.px(6), Ch.px(12), Ch.px(4)
    local left, right = x + h + gap, x + w - h - gap
    Ch.keyChip(win, x, y, h, "Q", a, font, true)
    hit.prev = { x = x, y = y, w = h, h = h }
    local at, row = left, 0
    for _, g in ipairs(JT.grouped(tabs)) do
        local here = nil
        for _, t in ipairs(g.tabs) do if t.id == active then here = t end end
        local many = #g.tabs > 1
        local label = (many and not here) and g.label or (here or g.tabs[1]).label
        label = T.caseText(label)
        local arrow = many and Ch.px(12) or 0
        local tw = Ch.boldWidth(font, label, 0) + pad * 2 + arrow
        if at + tw > right and at > left then row = row + 1; at = left end
        local ty = y + row * (h + rowGap)
        local open = JT.menu ~= nil and JT.menu.key == "tab:" .. (here or g.tabs[1]).id
        Ch.tab(win, at, ty, tw, h, "", here ~= nil or open, a, font)
        Ch.boldText(win, label, at + pad, ty + math.floor((h - Kit.fontH(font)) / 2), K.text, (here or open) and a or 0.6 * a, font)
        if many then Ch.pip(win, at + tw - pad - Ch.px(6), ty + math.floor(h / 2) - 2, Ch.px(8), (here or open) and K.optLight or K.optKeyEdge, a) end
        hit[#hit + 1] = { x = at, y = ty, w = tw, h = h, id = (here or g.tabs[1]).id, items = many and g.tabs or nil }
        at = at + tw + gap
    end
    local ey = y + row * (h + rowGap)
    Ch.keyChip(win, at, ey, h, "E", a, font, true)
    hit.next = { x = at, y = ey, w = h, h = h }
    local barY = ey + h + Ch.px(8)
    local barW = JT.placeBar(win, x, barY)
    JT.barAt = { win = win, x = x, y = barY, w = barW, h = h }
    return barY - y + h
end

----------------------------------------------------------------------------------------------------------------
-- a page's own buttons: one row beside the bar; what doesn't fit goes under "More"
----------------------------------------------------------------------------------------------------------------
-- every button a page has, wherever it used to sit: its switches (People's filters, Trade's views) first, then the rest
function JT.rowList(page)
    local out, switches = {}, 0
    local function add(b) if b ~= nil then out[#out + 1] = b end end
    for _, fb in ipairs(page.fbtns or {}) do
        if M.Theme and M.Theme.styleButton then M.Theme.styleButton(fb.b, fb.id == page.filter and M.UIStyle.accent or nil) end
        add(fb.b)
    end
    for _, b in ipairs(page.viewBtns or {}) do add(b) end
    switches = #out
    for _, b in ipairs(page.buttons or {}) do add(b) end
    for _, b in ipairs(page.cmdBtns or {}) do add(b) end
    for _, b in ipairs(page.alcpWarBtns or {}) do add(b) end
    add(page.saveBtn); add(page.resetBtn)
    if page.closeBtn ~= nil then page.closeBtn:setVisible(false) end -- (the journal has its own Esc)
    return out, switches
end
function JT.pageRow(page)
    local Ch = A()
    if page.alcpMore ~= nil then page:removeChild(page.alcpMore); page.alcpMore = nil end
    local x, right = page.alcpBarLeft or 0, page.width - 4
    local list, switches = JT.rowList(page)
    local bh = math.min(JT.rowH(), list[1] and list[1]:getHeight() or JT.rowH())
    local y = math.max(0, math.floor(((page.alcpBarH or bh) - bh) / 2))
    local total = 0
    local forced = 0
    for _, b in ipairs(list) do if b.alcpMore then forced = forced + 1 else total = total + b:getWidth() + 6 end end
    if switches > 0 and switches < #list then total = total + 12 end
    local moreW = Ch.buttonWidth(tr("Tab_More", "More"), UIFont.Small, Ch.px(30))
    local limit = (x + total > right or forced > 0) and (right - moreW - 6) or right
    local over = {}
    -- Journal 2: a page's switches (People's All / Camp / With me / Gone) sit at the right end of the row
    if page.alcpSwitchRight and switches > 0 and x + total + moreW + 6 <= right then
        local sx = right - moreW - 6
        for i = switches, 1, -1 do sx = sx - list[i]:getWidth() - 6; list[i]:setX(sx + 6); list[i]:setY(y); list[i]:setVisible(true) end
        local rest = {}
        for i = switches + 1, #list do rest[#rest + 1] = list[i] end
        list, switches, limit = rest, 0, sx
    end
    local spilled = false
    for i, b in ipairs(list) do
        if i == switches + 1 and switches > 0 then x = x + 12 end -- (a gap between the switches and the actions)
        if b.alcpMore then
            b:setVisible(false)
            over[#over + 1] = b
        elseif not spilled and x + b:getWidth() <= limit then
            b:setX(x); b:setY(y); b:setVisible(true)
            x = x + b:getWidth() + 6
        else
            spilled = true
            b:setVisible(false)
            over[#over + 1] = b
        end
    end
    for _, b in ipairs(over) do b:setX(x); b:setY(y) end -- (a menu it opens lands by "More")
    if #over > 0 then
        local more = ISButton:new(x, y, moreW, bh, tr("Tab_More", "More"), page, function(win, btn)
            local items = {}
            for _, b in ipairs(over) do
                items[#items + 1] = { label = tostring(b.title), run = function() b.onclick(b.target, b) end }
            end
            local j = JT.cur and JT.cur.journal or nil
            if j then
                local m = JT.openMenu(j, "more", items, win.x + btn:getX(), win.y + btn:getY() + btn:getHeight())
                if m then m.seenAt = now() + 600 end
            end
        end)
        more:initialise(); more:instantiate()
        more.font = page.font
        if M.Theme and M.Theme.styleButton then M.Theme.styleButton(more) end
        page:addChild(more)
        page.alcpMore = more
    end
end

print("[ALifeJournalMenu] ready: grouped tabs, one row of buttons on every page, a bottom line")

return JT
