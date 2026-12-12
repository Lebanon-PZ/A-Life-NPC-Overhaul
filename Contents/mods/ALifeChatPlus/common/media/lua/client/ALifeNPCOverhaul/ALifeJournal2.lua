-- Journal 2 (docs/PLAN-UI-JOURNAL-2.md): THE JOURNAL EXPLAINS ITSELF AND SHOWS THE MOD WORKING.
-- Step 3: the page pattern + the People tab (the template).
-- Every tab of ours gets the same strip over its old text (J2.frame(PageClass, spec)):
--   1. header: one line on what the tab is for + "How it works" (the tab's own help note)
--   2. Right now: who / what is busy this minute (pulsing dot, rough bar, never a number); empty: one line + the one
--      button that starts it
--   3. Needs you: at most one ask, said by one of your people, Yes / Not now; after Yes it says what happened
--   4. Lately: what the systems really did (ALifeActivity), with rough game time
--   (5. the bottom line: ALifeJournalMenu, as before)
-- People is the template with its own layout: card list on the left (face, status dot, job icon), the person on the
-- right (face, who they are to you, word cues, quick tiles, sub-tabs About / History / Orders / Relationships, their
-- recent activity). Words only (rule 6), only what you'd know.
-- Setting journal2 = false: every page as it was. journal2Faces = false: initials in the list (only the header face).
-- Client only, inside A-Life's journal. Data from shared state / views (MP: what the client already reads). No OnTick:
-- data is gathered on the page's 2 s refresh, drawing happens in its render.
require "ALifeNPCOverhaul/AA_Side"
if ALifeLLMTalk == nil then require "ALifeLLMTalk/ALifeLLMTalk_Main" end
require "ALifeNPCOverhaul/ALifeCampKit"
require "ALifeNPCOverhaul/ALifeJournalKit"
local M = ALifeLLMTalk
if type(M) ~= "table" then return end
ALifeJournal2 = ALifeJournal2 or {}
local J2 = ALifeJournal2
local JK = ALifeJournalKit
local CK = ALifeCampKit
J2.VERSION = ALifeSide.MOD_VERSION
J2.DEFAULTS = {
    journal2 = true,          -- the new journal pages (off: every page as it was)
    journal2Faces = true,     -- faces in the People list (off: initials; the header keeps its face)
    journal2Lately = 4,       -- "Lately" lines on a tab
}
CK.reg(J2.DEFAULTS, {
    { "journal2", "Journal: new pages (what's happening, what needs you, what was done)" },
    { "journal2Faces", "Journal: faces in the People list (off: initials)" },
    { "journal2Lately", "Journal: lines under Lately", { 3, 4, 6, 8 } },
}, "Journal")
local function set(k) return CK.set(J2.DEFAULTS, k) end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function now() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end
local function you() local p = nil; pcall(function() p = ALifeSide.you() end); return p end
local function tr(key, en, ...)
    if type(ALifeTr) == "function" then return ALifeTr("IGUI_ALCP_J2_" .. key, en, ...) end
    local a = { ... }
    return (string.gsub(en, "{(%d)}", function(i) return tostring(a[tonumber(i)] or "") end))
end
J2.tr = tr
J2.stats = J2.stats or { frames = 0, people = 0, errors = 0 }
local function logOnce(where, err)
    J2.logged = J2.logged or {}
    if J2.logged[where] then return end
    J2.logged[where] = true
    J2.stats.errors = J2.stats.errors + 1
    print("[ALifeJournal2] " .. tostring(where) .. " failed (once): " .. tostring(err))
end
J2.logOnce = logOnce
function J2.on() return set("journal2") ~= false and JK.ok() end
function J2.alpha(win) return (win and win.fade) or 1 end
-- the short help note of a page (its first-time tip), in A-Life's modal
function J2.howItWorks(win)
    local text = win and win.tipText or nil
    if text == nil then return end
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local w, h = math.min(560, sw - 40), math.min(280, sh - 40)
    local modal = ISModalRichText:new((sw - w) / 2, (sh - h) / 2, w, h, text, false)
    modal:initialise(); modal:addToUIManager()
end
-- a context menu under the mouse
function J2.menu()
    local x, y = 0, 0
    pcall(function() x, y = getMouseX(), getMouseY() end)
    return ISContextMenu.get(0, x, y)
end
-- the activity log of your camp (newest first)
function J2.lately(kinds, n)
    if type(ALifeActivity) ~= "table" then return {} end
    local ok, rows = pcall(ALifeActivity.rows, nil, n or tonumber(set("journal2Lately")) or 4, kinds)
    return ok and rows or {}
end
function J2.name(uid) local n = nil; if fn(M, "qolName") then pcall(function() n = M.qolName(uid) end) end; return n end

----------------------------------------------------------------------------------------------------------------
-- the strip over a page's text: J2.frame(P, spec)
-- spec = { purpose = "...", icon = "camp", now = function(win) -> { lines = { { text, tone, busy, frac } },
--          empty = { text, btn, f } } , needs = function(win) -> card | nil, kinds = { activity kinds } | nil,
--          lately = function(win) -> rows (default: the activity log, spec.kinds) }
----------------------------------------------------------------------------------------------------------------
J2.frames = J2.frames or {}
local function gather(win, spec)
    local d = { at = now() }
    if fn(spec, "now") then local ok, r = pcall(spec.now, win); if ok then d.now = r else logOnce("now " .. tostring(spec.purpose), r) end end
    if fn(spec, "needs") then
        local ok, r = pcall(spec.needs, win)
        if ok and type(r) == "table" then
            local key = tostring(r.key or r.text)
            win.j2asked = win.j2asked or {}
            local st = win.j2asked[key]
            if st == "no" then r = nil
            elseif type(st) == "string" then r.done = st end
            if r then
                local yes, no = r.yes, r.no
                r.yes = function()
                    local ok2, res = pcall(yes)
                    win.j2asked[key] = (ok2 and type(res) == "string" and res) or (r.doneText or tr("Done", "Done."))
                    if win.j2 and win.j2.needs then win.j2.needs.done = win.j2asked[key] end
                end
                r.no = function() if no then pcall(no) end; win.j2asked[key] = "no"; if win.j2 then win.j2.needs = nil end end
            end
            d.needs = r
        elseif not ok then logOnce("needs " .. tostring(spec.purpose), r) end
    end
    if fn(spec, "lately") then local ok, r = pcall(spec.lately, win); d.lately = ok and r or {}
    else d.lately = J2.lately(spec.kinds) end
    return d
end
-- draws the strip; returns its height
function J2.drawStrip(win, spec, x, y, w, a)
    local d = win.j2 or {}
    local y0 = y
    y = y + JK.header(win, x, y, w, spec.purpose, function() J2.howItWorks(win) end, a, spec.icon)
    local nowD = d.now
    if type(nowD) == "table" then
        y = y + JK.section(win, x, y, w, tr("RightNow", "Right now"), a)
        local lines = type(nowD.lines) == "table" and nowD.lines or {}
        if #lines == 0 and type(nowD.empty) == "table" then
            y = y + JK.empty(win, x, y, w, nowD.empty.text, nowD.empty.btn, nowD.empty.f, a)
        else
            for i, l in ipairs(lines) do
                if i > 4 then break end
                y = y + JK.nowLine(win, x + JK.px(4), y, w - JK.px(4), l[1], l[2], l[3], l[4], a)
            end
        end
    end
    if type(d.needs) == "table" then y = y + JK.px(4) + JK.needs(win, x, y + JK.px(4), w, d.needs, a) end
    if type(d.lately) == "table" and #d.lately > 0 then
        y = y + JK.section(win, x, y, w, tr("Lately", "Lately"), a)
        y = y + JK.timeline(win, x + JK.px(4), y, w - JK.px(4), d.lately, spec.latelyN or tonumber(set("journal2Lately")) or 4, a, J2.name) + JK.px(4)
    end
    y = y + JK.px(4)
    return y - y0
end
function J2.frame(P, spec)
    if type(P) ~= "table" or type(spec) ~= "table" or rawget(P, "j2Framed") then return false end
    P.j2Framed = true
    P.j2Spec = spec
    J2.frames[#J2.frames + 1] = P
    local layout, refresh, render, down = P.layout, P.refresh, P.render, P.onMouseDown
    P.layout = function(self, ...)
        local r = layout(self, ...)
        if J2.on() and self.alcpEmbedded and self.body ~= nil then
            local ok, err = pcall(function()
                -- what moves down under the strip: the page's own drawing area (cards) or its text
                local ar = type(self.area) == "table" and self.area or nil
                local bx, by, bw, bh
                local top = fn(spec, "anchor") and spec.anchor(self) or nil -- (the widget at the top of the content)
                if top then bx, by, bw, bh = top:getX(), top:getY(), top:getWidth(), top:getHeight()
                elseif ar then bx, by, bw, bh = ar.x, ar.y, ar.w, ar.h
                else bx, by, bw, bh = self.body:getX(), self.body:getY(), self.body:getWidth(), self.body:getHeight() end
                local h = math.min(self.j2H or 0, math.floor(bh * (spec.share or 0.6)))
                self.j2Box = { x = bx, y = by, w = bw }
                self.j2Used = h
                if fn(spec, "shift") then spec.shift(self, h)
                elseif ar then ar.y, ar.h = by + h, math.max(40, bh - h)
                else
                    self.body:setY(by + h); self.body:setHeight(math.max(40, bh - h))
                    pcall(function() self.body:updateScrollbars() end)
                end
            end)
            if not ok then logOnce("layout", err) end
        else self.j2Box = nil end
        return r
    end
    P.refresh = function(self, ...)
        local r = refresh(self, ...)
        if J2.on() and self.alcpEmbedded then
            local ok, d = pcall(gather, self, spec)
            if ok then self.j2 = d else logOnce("gather", d) end
        end
        return r
    end
    P.render = function(self, ...)
        local r = render(self, ...)
        if J2.on() and self.alcpEmbedded and self.j2Box ~= nil then
            JK.begin(self)
            local b = self.j2Box
            local ok, h = pcall(J2.drawStrip, self, spec, b.x, b.y, b.w, J2.alpha(self))
            if ok then
                J2.stats.frames = J2.stats.frames + 1
                if math.abs((self.j2H or 0) - h) > 2 then self.j2H = h; pcall(self.layout, self) end
            else logOnce("strip", h) end
            pcall(JK.drawTip, self, J2.alpha(self))
        end
        return r
    end
    P.onMouseDown = function(self, x, y, ...)
        if J2.on() and self.alcpEmbedded and JK.click(self, x, y) then return true end
        return down(self, x, y, ...)
    end
    return true
end

----------------------------------------------------------------------------------------------------------------
-- PEOPLE (the template)
----------------------------------------------------------------------------------------------------------------
local P = {}
J2.People = P
P.TABS = { { "about", "About" }, { "hist", "History" }, { "orders", "Orders" }, { "ties", "Relationships" } }
local function bookOf(uid) return fn(M, "pb") and M.pb(tostring(uid), false) or nil end
function P.status(uid, e)
    local p = you()
    if type(e) == "table" and e.dead then return "dead" end
    if fn(M, "partyIsMember") and M.partyIsMember(uid, p) then return "party" end
    if fn(M, "cpIsHome") and M.cpIsHome(uid, p) then return "camp" end
    if type(e) == "table" and e.gone then return "lost" end
    return "known"
end
P.STATUS = { party = "Member", camp = "Member", known = "Known", lost = "Gone", dead = "Dead" }
P.WHERE = { party = "With you", camp = "Your camp" }
-- how they seem toward you: a word + a tone (never the number)
function P.relCue(value, label)
    local v = tonumber(value) or 0
    local tone = v >= 16 and "good" or (v <= -16 and "bad" or "dim")
    local word = nil
    if type(label) == "string" and label ~= "" then word = label
    elseif fn(M, "bandOf") then local ok, b = pcall(M.bandOf, v); word = ok and b or nil end
    word = tostring(word or "Unsure")
    return (string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)), tone
end
function P.moodCue(uid)
    local word, tone = nil, "dim"
    if fn(M, "moodOf") then
        local ok, list = pcall(M.moodOf, uid, 1)
        if ok and type(list) == "table" and list[1] then
            word = list[1].adj
            local val = tonumber(list[1].val) or 0
            tone = val > 0 and "good" or (val < 0 and "warn" or "dim")
        end
    end
    word = tostring(word or tr("MoodHard", "Hard to read"))
    return (string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)), tone
end
-- what you've learned of them: their story bits + likes you found out
function P.learned(uid)
    local story, likes = {}, {}
    if fn(M, "learnedStory") then local ok, s = pcall(M.learnedStory, uid); if ok and type(s) == "table" then story = s end end
    if fn(M, "likesOf") then
        local ok, l = pcall(M.likesOf, uid, false)
        if ok and type(l) == "table" and type(l.list) == "table" then
            for _, it in ipairs(l.list) do if it.known then likes[#likes + 1] = (it.like and "Likes " or "Can't stand ") .. tostring(it.label) end end
        end
    end
    return story, likes
end
function P.learnedWord(n)
    if n <= 0 then return tr("TraitsNone", "Nothing yet"), "dim" end
    if n <= 2 then return tr("TraitsLittle", "A little"), "dim" end
    if n <= 5 then return tr("TraitsSome", "Some"), "good" end
    return tr("TraitsLot", "A lot"), "good"
end
-- the row dot: grey gone, red hostile, amber hurt, green fine
function P.dotOf(r)
    if r.status == "dead" or r.status == "lost" then return "gone" end
    if (tonumber(r.value) or 0) <= -16 or r.nem then return "bad" end
    if r.hurt then return "warn" end
    return "good"
end
function P.jobOf(uid, st)
    if (st == "camp" or st == "party") and fn(M, "cpRoleOf") then local ok, r = pcall(M.cpRoleOf, uid); if ok then return r end end
    return nil
end
-- everything the right side shows for uid (on the 2 s refresh)
function P.data(win, uid)
    local e = bookOf(uid) or {}
    local st = P.status(uid, e)
    local row = win.j2rows and win.j2rows[uid] or {}
    local d = { uid = uid, name = J2.name(uid) or "Someone", st = st }
    local where = P.WHERE[st] or win.j2group and win.j2group[uid] or nil
    d.sub = tostring(P.STATUS[st] or "Known") .. (where and (" · " .. tostring(where)) or "")
    d.rel, d.relTone = P.relCue(row.value, e.label)
    if st == "dead" then d.rel, d.relTone = tr("RelDead", "Gone"), "gone" end
    d.mood, d.moodTone = P.moodCue(uid)
    d.story, d.likes = P.learned(uid)
    d.traits, d.traitsTone = P.learnedWord(#d.story + #d.likes)
    d.job = P.jobOf(uid, st)
    d.hist = {}
    if fn(M, "histRows") then local ok, h = pcall(M.histRows, uid); if ok and type(h) == "table" then for i = #h, 1, -1 do d.hist[#d.hist + 1] = h[i] end end end
    d.ties = {}
    if fn(M, "tiesOf") then local ok, t = pcall(M.tiesOf, uid, you(), 8); if ok and type(t) == "table" then d.ties = t end end
    d.recent = {}
    if type(ALifeActivity) == "table" then local ok, a = pcall(ALifeActivity.of, uid, 5); if ok then d.recent = a end end
    -- orders: what they're doing for you
    local ord = {}
    if st == "party" then
        local b = fn(M, "bucket") and M.bucket("party")[tostring(uid)] or nil
        local o = type(b) == "table" and b.order or "follow"
        ord[#ord + 1] = ({ follow = tr("OrdFollow", "Following you."), hold = tr("OrdHold", "Holding where you left them."), guard = tr("OrdGuard", "Standing guard.") })[o] or tr("OrdWith", "With you.")
    end
    if fn(M, "plOrderOf") then
        local o = M.plOrderOf(uid)
        local pl = o and fn(M, "plGet") and M.plGet(o.place) or nil
        if pl then ord[#ord + 1] = (o.mode == "hold" and tr("OrdPlHold", "Sent to hold {1}.", pl.name) or tr("OrdPlMeet", "Told to meet you at {1}.", pl.name)) end
    end
    if d.job and d.job ~= "general" then ord[#ord + 1] = tr("OrdJob", "Job: {1}.", (M.cpRoleLabel and M.cpRoleLabel[d.job]) or d.job) end
    d.orders = ord
    d.member = st == "camp" or st == "party"
    return d
end

-- ---------------------------------------------------------------------------------------------- list rows
function P.rowH(win) return JK.fontH(UIFont.Small) * 2 + JK.px(12) end
function P.drawItem(list, y, item, alt)
    local win = list.parent
    local r = item.item
    local a = J2.alpha(win)
    local h = list.itemheight
    if r.header then
        local x0 = r.header == 1 and 2 or 10
        local K = JK.skin()
        local fh = JK.fontH(UIFont.Small)
        local ty = y + math.floor((h - fh) / 2)
        JK.drawIcon(list, r.folded and "order" or "info", x0 + 2, ty, fh - 2, K.dim, a * 0.8)
        local label = tostring(r.label) .. "  " .. (r.folded and "+" or "")
        ProjectALife.UI2Kit.text(list, label, x0 + fh + 4, ty, r.header == 1 and (K.amber or K.text) or K.dim, a, UIFont.Small)
        ProjectALife.UI2Kit.rect(list, x0, y + h - 2, list:getWidth() - x0 - 6, 1, K.line, 0.6 * a)
        return y + h
    end
    local ind = r.indent == 2 and 14 or (r.indent == 1 and 6 or 0)
    local state = (list.selected == item.index) and 2 or ((list.mouseoverselected == item.index) and 1 or 0)
    -- the tick box (order several at once)
    local K = JK.skin()
    local tb = 10
    local ty = y + math.floor((h - tb) / 2)
    ProjectALife.UI2Kit.frame(list, 4 + ind, ty, tb, tb, K.optKeyEdge, 0.8 * a)
    if win.sel and win.sel[r.uid] then ProjectALife.UI2Kit.rect(list, 6 + ind, ty + 2, tb - 4, tb - 4, K.optKeyEdge, a) end
    local x = 18 + ind
    local job = r.job
    local faces = set("journal2Faces") ~= false
    JK.cardRow(list, x, y + 1, list:getWidth() - x - 4, h - 2, {
        name = r.name, sub = r.sub, dot = P.dotOf(r), busy = r.busy, icon = job and JK.jobIcon(job) or nil,
    }, state, a, faces and r.faceShown and 1 or 0)
    if faces then
        win.j2vis = win.j2vis or {}
        win.j2vis[#win.j2vis + 1] = { uid = r.uid, y = y + 1 + JK.px(4), x = x + JK.px(6), s = h - 2 - JK.px(8), item = r }
    end
    return y + h
end

-- ---------------------------------------------------------------------------------------------- faces
P.POOL = 12
function P.faces(win)
    if set("journal2Faces") == false or not fn(ALifeFx, "makePortrait") or win.list == nil then return end
    local list = win.list
    local ys = 0
    pcall(function() ys = list:getYScroll() end)
    local lx, ly, lh = list:getX(), list:getY(), list:getHeight()
    win.j2pool = win.j2pool or {}
    local used = {}
    local n = 0
    for _, v in ipairs(win.j2vis or {}) do
        local sy = v.y + ys
        if sy >= 0 and sy + v.s <= lh and n < P.POOL then
            n = n + 1
            local m = win.j2pool[n]
            if m == nil then m = ALifeFx.makePortrait(win, lx + v.x, ly + sy, v.s, v.s); win.j2pool[n] = m or false end
            if m then
                pcall(function() m:setX(lx + v.x); m:setY(ly + sy); m:setWidth(v.s); m:setHeight(v.s) end)
                if m.uid ~= v.uid then v.item.faceShown = ALifeFx.bindPortrait(m, v.uid) end
                v.item.faceShown = m.shown == true
                used[n] = true
            end
        end
    end
    for i = 1, P.POOL do
        local m = win.j2pool[i]
        if m and not used[i] and m.uid ~= nil then ALifeFx.dropPortrait(m) end
    end
    win.j2vis = {}
end
function P.dropFaces(win)
    for _, m in pairs(win.j2pool or {}) do if m then pcall(ALifeFx.dropPortrait, m) end end
    if win.j2face then pcall(ALifeFx.dropPortrait, win.j2face) end
end

-- ---------------------------------------------------------------------------------------------- the right side
function P.tiles(win, d)
    local uid = d.uid
    local member = d.member
    local function orders()
        local cm = J2.menu()
        local any = false
        for _, q in ipairs(M.qoOrders or {}) do
            local okQ = false
            pcall(function() okQ = q.who == "person" and (q.ok == nil or q.ok(uid) == true) end)
            if okQ then
                any = true
                cm:addOption(q.label, nil, function()
                    local n = fn(M, "bulkOrder") and M.bulkOrder({ uid }, q.id) or nil
                    if M.alcpSay and n ~= nil then M.alcpSay(n == 0 and tr("OrderNot", "{1} won't do that.", d.name) or tr("OrderTook", "{1} does as you say.", d.name), n == 0) end
                end)
            end
        end
        local places = fn(M, "qolStore") and M.qolStore().places or {}
        if member and fn(M, "bulkOrder") then
            for _, mode in ipairs({ "meet", "hold" }) do
                if #places > 0 then
                    local po = cm:addOption(mode == "meet" and tr("OrderMeet", "Meet me at") or tr("OrderHoldAt", "Hold"), nil, nil)
                    local ps = ISContextMenu:getNew(cm); cm:addSubMenu(po, ps)
                    for _, pl in ipairs(places) do ps:addOption(pl.name, nil, function() M.bulkOrder({ uid }, mode, pl.id) end) end
                    any = true
                end
            end
        end
        if not any then cm:addOption(tr("OrderNone", "They don't take orders from you."), nil, nil) end
    end
    local function job()
        local cm = J2.menu()
        for _, r in ipairs(M.cpRoles or {}) do
            cm:addOption(r.label, nil, function()
                local n = fn(M, "bulkOrder") and M.bulkOrder({ uid }, "role", r.id) or nil
                if M.alcpSay and n ~= nil then M.alcpSay(n == 0 and tr("JobNot", "{1} won't take that job.", d.name) or tr("JobTook", "{1} takes the job.", d.name), n == 0) end
            end)
        end
    end
    local alive = d.st ~= "dead" and d.st ~= "lost"
    return {
        { "talk", tr("Talk", "Talk"), function() if fn(M, "partyCommand") then M.partyCommand(uid, "talk", you()) end end, not alive, tr("TalkWhy", "They're not around.") },
        { "order", tr("GiveOrder", "Give order"), orders, not alive },
        { "job", tr("AssignJob", "Assign job"), job, not (member and fn(M, "bulkOrder") and type(M.cpRoles) == "table"), tr("JobWhy", "Only people at your camp or with you take a job.") },
        { "page", tr("TheirPage", "Their page"), function() if fn(M, "openRelationship") then M.openRelationship(uid) end end },
    }
end
local function lines(win, x, y, w, list, a, maxH, empty)
    local Kit = ProjectALife.UI2Kit
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    local yy = y
    if #list == 0 then Kit.text(win, tostring(empty or ""), x, yy, K.faint, a, UIFont.Small); return fh + 4 end
    for _, l in ipairs(list) do
        for _, s in ipairs(Kit.wrap(UIFont.Small, tostring(l), w)) do
            if yy - y + fh > maxH then return yy - y end
            Kit.text(win, s, x, yy, K.text, 0.9 * a, UIFont.Small)
            yy = yy + fh + 2
        end
    end
    return yy - y + 2
end
function P.drawSub(win, d, x, y, w, maxH, a)
    local tab = win.j2tab or "about"
    if tab == "about" then
        local out = {}
        for _, s in ipairs(d.story) do out[#out + 1] = s end
        for _, s in ipairs(d.likes) do out[#out + 1] = s end
        return lines(win, x, y, w, out, a, maxH, tr("AboutNone", "You don't know much about them yet. Talk, trade, travel together: they open up."))
    elseif tab == "hist" then
        local rows = {}
        for _, r in ipairs(d.hist) do rows[#rows + 1] = { h = r.h, k = (r.kind == "work" and "build") or (r.kind == "party" and "run") or "people", t = r.text } end
        if #rows == 0 then return lines(win, x, y, w, {}, a, maxH, tr("HistNone", "Nothing between you yet.")) end
        return JK.timeline(win, x, y, w, rows, 40, a, nil, nil, maxH)
    elseif tab == "orders" then
        local h = lines(win, x, y, w, d.orders, a, maxH, d.member and tr("OrdNone", "No standing orders.") or tr("OrdStranger", "They don't take orders from you."))
        return h
    else
        local out = {}
        for _, t in ipairs(d.ties) do out[#out + 1] = tostring(t.name) .. ": " .. tostring(t.word or t.type or "") .. (t.dead and (" (" .. tr("Dead", "dead") .. ")") or "") end
        return lines(win, x, y, w, out, a, maxH, tr("TiesNone", "You don't know who they're close to."))
    end
end
function P.drawRight(win, x, y, w, h, a)
    local d = win.j2p
    local yStart = y
    local Kit = ProjectALife.UI2Kit
    local K = JK.skin()
    local fh = JK.fontH(UIFont.Small)
    if d == nil then
        local any = win.list and #win.list.items > 0
        if win.j2face then pcall(ALifeFx.dropPortrait, win.j2face) end
        JK.empty(win, x, y, w, any and tr("Pick", "Pick someone on the left: what you know about them, what they're doing, and what you can ask of them.")
            or tr("NoOne", "You haven't met anyone yet. Walk up to someone and talk."), nil, nil, a)
        return
    end
    -- header: face, name, who they are to you, three cues
    local fs = math.max(JK.px(64), math.min(JK.px(110), fh * 6))
    Kit.rect(win, x, y, fs, fs, K.black, 0.55 * a)
    Kit.frame(win, x, y, fs, fs, K.optKeyEdge, 0.6 * a)
    if win.j2face == nil and fn(ALifeFx, "makePortrait") then win.j2face = ALifeFx.makePortrait(win, x + 1, y + 1, fs - 2, fs - 2) or false end
    local face = win.j2face
    if face then
        pcall(function() face:setX(x + 1); face:setY(y + 1); face:setWidth(fs - 2); face:setHeight(fs - 2) end)
        if face.uid ~= d.uid or now() - (win.j2faceAt or 0) > 5000 then win.j2faceAt = now(); pcall(ALifeFx.bindPortrait, face, d.uid) end
    end
    if not (face and face.shown) then
        local ini = string.sub(d.name, 1, 1)
        Kit.text(win, ini, x + math.floor((fs - JK.textW(UIFont.Small, ini)) / 2), y + math.floor((fs - fh) / 2), K.optCyan, a, UIFont.Small)
    end
    local tx = x + fs + JK.px(12)
    local tw = w - fs - JK.px(12)
    local mfh = JK.fontH(UIFont.Medium)
    Kit.text(win, Kit.fit(UIFont.Medium, d.name, tw), tx, y, K.text, a, UIFont.Medium)
    Kit.text(win, Kit.fit(UIFont.Small, d.sub, tw), tx, y + mfh + 2, K.dim, a, UIFont.Small)
    local cy = y + mfh + fh + JK.px(10)
    local cx = tx
    for _, c in ipairs({ { tr("Relationship", "Relationship"), d.rel, d.relTone, "heart" }, { tr("Mood", "Mood"), d.mood, d.moodTone, "mood" },
        { tr("Known", "Known"), d.traits, d.traitsTone, "traits" } }) do
        local cw = JK.chip(win, 0, -1000, c[1], c[2], c[3], 0, c[4]) -- (measure)
        if cx + cw > x + w then cx = tx; cy = cy + fh + JK.px(10) end
        JK.chip(win, cx, cy, c[1], c[2], c[3], a, c[4])
        cx = cx + cw + JK.px(6)
    end
    y = math.max(y + fs, cy + fh + JK.px(6)) + JK.px(8)
    y = y + JK.tiles(win, x, y, w, P.tiles(win, d), a)
    -- sub-tabs + their page
    y = y + JK.subtabs(win, x, y, w, P.TABS, win.j2tab or "about", function(id) win.j2tab = id end, a)
    local recentH = 0
    if #d.recent > 0 then recentH = JK.px(20) + math.min(#d.recent, 4) * (fh + 2) + JK.px(6) end
    local subH = math.max(fh * 3, h - (y - yStart) - recentH)
    y = y + P.drawSub(win, d, x + JK.px(4), y, w - JK.px(8), subH, a) + JK.px(8)
    if #d.recent > 0 and recentH > 0 then
        y = y + JK.section(win, x, y, w, tr("Recent", "Recent activity"), a)
        JK.timeline(win, x + JK.px(4), y, w - JK.px(4), d.recent, 4, a, nil, nil, recentH)
    end
end

-- ---------------------------------------------------------------------------------------------- install
function P.install()
    local PP = type(M.pageClasses) == "table" and M.pageClasses.ALifeTalkPeoplePage or nil
    if PP == nil or PP.j2People then return PP ~= nil end
    PP.j2People = true
    local layoutMore, text, render, showAvatar, down, actions, close = PP.layoutMore, PP.text, PP.render, PP.showAvatar, PP.onMouseDown, PP.actions, PP.onPageClose
    local function active(self) return J2.on() and self.alcpEmbedded end
    PP.layoutMore = function(self, top, by)
        layoutMore(self, top, by)
        self.alcpSwitchRight = active(self) -- (the filters sit at the right end of the journal row)
        if not active(self) then
            if self.j2was then self.j2was = nil; pcall(function() self.body:setVisible(true) end); P.dropFaces(self) end
            return
        end
        self.j2was = true
        pcall(function()
            local lw = math.max(JK.px(220), math.min(JK.px(340), math.floor(self.width * 0.36)))
            local hh = JK.fontH(UIFont.Small) + JK.px(18) -- the header strip
            self.j2top = top
            self.list:setX(10); self.list:setY(top + hh); self.list:setWidth(lw); self.list:setHeight(math.max(60, by - top - hh - 6))
            self.list.itemheight = P.rowH(self)
            self.list.doDrawItem = P.drawItem
            self.list.drawBorder = false
            self.list.backgroundColor = { r = 0, g = 0, b = 0, a = 0.25 }
            self.body:setVisible(false)
            if self.avatar then pcall(function() self.avatar:setVisible(false) end) end
            self.avatarBox = nil
            self.j2right = { x = 10 + lw + JK.px(14), y = top + hh, w = self.width - lw - JK.px(14) - 20, h = by - top - hh - 6 }
            self.j2head = { x = 10, y = top, w = self.width - 20 }
        end)
    end
    PP.showAvatar = function(self, uid)
        if active(self) then return end
        return showAvatar(self, uid)
    end
    PP.text = function(self)
        local t = text(self)
        if not active(self) then return t end
        local ok, err = pcall(function()
            -- per row: value, job, hurt, busy (2 s), and the group heading each one is under
            self.j2rows, self.j2group = {}, {}
            local g1, g2 = nil, nil
            local hNow = CK.hours()
            for _, it in ipairs(self.list and self.list.items or {}) do
                local r = it.item
                if r.header == 1 then g1, g2 = r.label, nil
                elseif r.header == 2 then g2 = r.label
                elseif type(r) == "table" and r.uid then
                    local kn = self.known and self.known[r.uid]
                    r.value = r.value or (kn and tonumber(kn.value)) or 0
                    r.job = P.jobOf(r.uid, r.status)
                    r.sub = tostring(P.STATUS[r.status] or "Known") .. ((P.WHERE[r.status] or g2) and (" · " .. tostring(P.WHERE[r.status] or g2)) or "")
                    if r.status ~= "dead" and fn(M, "biteInfo") then local okB, bi = pcall(M.biteInfo, r.uid); r.hurt = okB and bi ~= nil end
                    if fn(M, "nemesisOf") then local okN, nm = pcall(M.nemesisOf, r.uid); r.nem = okN and nm ~= nil or nil end
                    r.busy = false
                    if (r.status == "party" or r.status == "camp") and type(ALifeActivity) == "table" then
                        local last = ALifeActivity.of(r.uid, 1)[1]
                        r.busy = last ~= nil and hNow - (tonumber(last.h) or -99) < 1
                    end
                    self.j2rows[r.uid] = r
                    self.j2group[r.uid] = g2 or g1
                end
            end
            self.j2p = self.cur and P.data(self, self.cur) or nil
            J2.stats.people = J2.stats.people + 1
        end)
        if not ok then logOnce("people data", err) end
        return t
    end
    PP.render = function(self, ...)
        local r = render(self, ...)
        if not active(self) or self.j2right == nil then return r end
        JK.begin(self)
        local a = J2.alpha(self)
        local ok, err = pcall(function()
            local hd = self.j2head
            JK.header(self, hd.x, hd.y, hd.w, tr("PeoplePurpose", "Everyone you've met, what you know of them, and what you can ask of them."),
                function() J2.howItWorks(self) end, a, "people")
            local b = self.j2right
            P.drawRight(self, b.x, b.y, b.w, b.h, a)
            P.faces(self)
            JK.drawTip(self, a)
        end)
        if not ok then logOnce("people render", err) end
        return r
    end
    PP.onMouseDown = function(self, x, y, ...)
        if active(self) and JK.click(self, x, y) then return true end
        return down(self, x, y, ...)
    end
    -- the old Talk / Orders / Their page are tiles now; Sort and Jeem go under More
    PP.actions = function(self)
        local list = actions(self)
        if not active(self) then return list end
        local out = {}
        for _, a in ipairs(list) do
            local l = tostring(a.label)
            local function is(k, en) return l == en or (type(ALifeTr) == "function" and l == ALifeTr("IGUI_ALCP_" .. k, en)) end
            if not (is("BtnTalk", "Talk") or is("BtnOrders", "Orders") or is("BtnFullPage", "Their page")) then
                local sortW = type(ALifeTr) == "function" and ALifeTr("IGUI_ALCP_BtnSort", "Sort: ") or "Sort: "
                if string.sub(l, 1, #sortW) == sortW or is("BtnJeemPeople", "Jeem: my people") then a.more = true end
                out[#out + 1] = a
            end
        end
        return out
    end
    PP.onPageClose = function(self) P.dropFaces(self); if close then return close(self) end end
    return true
end

-- specs by page class name (ALifeJournal2Tabs fills it); a page gets its strip when it enters the journal
J2.specs = J2.specs or {}
function J2.spec(className, spec) J2.specs[className] = spec end
function J2.adopt(page)
    if type(page) ~= "table" or not J2.on() then return false end
    local name = page.Type
    local mt = getmetatable(page)
    local cls = (type(mt) == "table" and mt.Type == name) and mt or (type(M.pageClasses) == "table" and M.pageClasses[name] or nil) -- (two Radio pages share a name)
    if cls == nil then return false end
    local fresh = false
    if name == "ALifeTalkPeoplePage" then fresh = not cls.j2People and P.install()
    elseif J2.specs[name] and not rawget(cls, "j2Framed") then fresh = J2.frame(cls, J2.specs[name]) end
    if name == "ALifeTalkPeoplePage" then J2.tip(cls, J2.TIP_PEOPLE) elseif J2.specs[name] then J2.tip(cls, J2.TIP) end
    if fresh then pcall(page.layout, page); pcall(page.refresh, page) end
    return fresh
end
-- step 7: Help and the first-time tips point at the new parts
J2.HELP = { "Reading the journal", "Every tab starts with one line on what it's for; How it works opens its note. Right now: who and what is busy this minute (a pulsing dot when someone is at it). Needs you: at most one question from one of your people, answer Yes or Not now, and it says what came of it. Lately: what your camp really did, newest first. Now gathers every tab's question and everything lately. People: pick someone for their face, how they are toward you, their mood and how much you know, in words. Settings > Journal: new pages off brings the old ones back." }
J2.TIP = " <LINE> <LINE> <SIZE:small> On top of the tab: Right now (who is busy), Needs you (one question at a time) and Lately (what really got done)."
J2.TIP_PEOPLE = " <LINE> <LINE> <SIZE:small> Pick someone: their face, word cues (how they are toward you, their mood, how much you know), and tiles to talk, give an order, hand out a job or open their page."
function J2.addHelp()
    if type(M.winHelp) ~= "table" then return false end
    for _, e in ipairs(M.winHelp) do if e[1] == J2.HELP[1] then return true end end
    table.insert(M.winHelp, math.min(2, #M.winHelp + 1), J2.HELP)
    return true
end
-- the tab's first-time note (and its How it works) mentions the strip; once per class, only while journal2 is on
function J2.tip(cls, extra)
    if not J2.on() or type(cls) ~= "table" or rawget(cls, "j2Tipped") or type(cls.tipText) ~= "string" then return false end
    cls.j2Tipped = true
    cls.j2TipOld = cls.tipText
    cls.tipText = cls.tipText .. extra
    return true
end
function J2.install()
    local n = 0
    pcall(J2.addHelp)
    if J2.on() and type(M.pageClasses) == "table" then -- (first-time notes of the classes already made)
        if M.pageClasses.ALifeTalkPeoplePage then J2.tip(M.pageClasses.ALifeTalkPeoplePage, J2.TIP_PEOPLE) end
        for name in pairs(J2.specs) do if M.pageClasses[name] then J2.tip(M.pageClasses[name], J2.TIP) end end
    end
    if P.install() then n = n + 1 end
    for _, f in ipairs(J2.installers or {}) do local ok, y = pcall(f); if ok and y then n = n + 1 elseif not ok then logOnce("installer", y) end end
    return n
end
J2.installers = J2.installers or {}
function J2.addInstaller(f) J2.installers[#J2.installers + 1] = f end
local Events = ALifeSide.hooks("ui", "ALifeJournal2")
if type(Events) == "table" and Events.OnGameStart then
    Events.OnGameStart.Add(function()
        local n = J2.install()
        print("[ALifeJournal2] ready v" .. tostring(J2.VERSION) .. ": journal 2 " .. (J2.on() and "on" or "off") .. ", " .. n .. " pages")
    end)
end
return J2
