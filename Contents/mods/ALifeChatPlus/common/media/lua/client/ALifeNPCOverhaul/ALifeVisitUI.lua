-- A-Life NPC Overhaul: the visit on screen (docs/PLAN-VISIT.md UI). Client only.
--   * questions on A-Life's answer strip (ids VISIT#..., tagged "DANA · FOOD"); a real stand-off parks ours
--   * a chip at the bottom: "Dana is looking around · uneasy", flashing what moved them; click = "Who sent you?"
--   * a mark over the visitor's head
-- CACHED: texts and widths are worked out only when the server sends a change; the body is looked up twice a second;
-- nothing is built per frame.
require "ALifeNPCOverhaul/AA_Side"
require "ALifeNPCOverhaul/ALifeCmd"
require "ALifeNPCOverhaul/ALifeFx"
pcall(require, "ProjectALife/UI2/ALifeUI2Answer")
pcall(require, "ISUI/ISPanel")

ALifeVisitUI = ALifeVisitUI or {}
local U = ALifeVisitUI
local TAG = "[ALifeVisitUI]"
U.visits = U.visits or {} -- uid -> { name, label, flashLabel, flashUntil, head, w, shell, shellAt }

local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function UA() return type(ProjectALife) == "table" and ProjectALife.UI2Answer or nil end
local function ms() local n = 0; pcall(function() n = getTimestampMs() end); return n end
local function ours(id) return string.sub(tostring(id or ""), 1, 6) == "VISIT#" end
U.ours = ours

----------------------------------------------------------------------------------------------------------------
-- the strip
----------------------------------------------------------------------------------------------------------------
function U.install()
    local A = UA()
    if type(A) ~= "table" or A._alnoVisit then return A ~= nil and A._alnoVisit == true end
    if type(A.clean) ~= "function" or type(A.sendChoice) ~= "function" or type(A.receive) ~= "function" then return false end
    A._alnoVisit = true
    local clean = A.clean
    A.clean = function(args, ...)
        local ask = clean(args, ...)
        if ask ~= nil and ours(ask.id) then ask.topic = args.topic; ask.autoOpen = true end
        return ask
    end
    if type(A.tagText) == "function" then
        local tag = A.tagText
        A.tagText = function(ask, ...)
            local t = tag(ask, ...)
            if ask ~= nil and ask.topic ~= nil and ours(ask.id) then
                if ask.tagWith == nil then ask.tagWith = t .. " · " .. string.upper(tostring(ask.topic)) end
                return ask.tagWith
            end
            return t
        end
    end
    local send = A.sendChoice
    A.sendChoice = function(ask, option, ...)
        if ask ~= nil and ours(ask.id) then
            ALifeCmd.send(ALifeSide.you(), "visitAnswer", { id = ask.id, option = option.id })
            if fn(ALifeStandoffAsk, "say") then pcall(ALifeStandoffAsk.say, ALifeStandoffAsk.label(option)) end
            return true
        end
        return send(ask, option, ...)
    end
    local receive = A.receive
    A.receive = function(module, command, args, ...)
        if module == "ProjectALife" and command == "standoffAsk" and A.ask ~= nil and ours(A.ask.id)
                and type(args) == "table" and not ours(args.id) then
            ALifeCmd.send(ALifeSide.you(), "visitPark", { id = A.ask.id })
        end
        return receive(module, command, args, ...)
    end
    print(TAG .. " ready v" .. tostring(ALifeSide.MOD_VERSION) .. ": visit questions on the answer strip")
    return true
end

----------------------------------------------------------------------------------------------------------------
-- the chip
----------------------------------------------------------------------------------------------------------------
local function measure(s)
    local ok, w = pcall(function() return getTextManager():MeasureStringX(UIFont.Small, s) end)
    return ok and w or #s * 7
end
local function relabel(c)
    local flashing = c.flash ~= nil
    c.label = flashing and (c.name .. " · " .. c.flash) or (c.name .. " is " .. c.doing .. " · " .. c.word)
    c.w = measure(c.label) + 20
    U.dirty = true
end
function U.chipData(p)
    local uid = tostring(p.uid)
    if p.gone then U.visits[uid] = nil; U.dirty = true; return end
    local c = U.visits[uid] or {}
    U.visits[uid] = c
    c.uid, c.name, c.word, c.doing, c.head = uid, tostring(p.name), tostring(p.word), tostring(p.doing), p.head ~= false
    if p.flash ~= nil then c.flash, c.flashUntil = tostring(p.flash), ms() + (tonumber(p.sec) or 4) * 1000 end
    relabel(c)
end

local ChipPanel = nil
local function panel()
    if U.panel ~= nil then return U.panel end
    if type(ISPanel) ~= "table" or type(ISPanel.derive) ~= "function" then return nil end
    ChipPanel = ISPanel:derive("ALifeVisitChip")
    function ChipPanel:prerender() end
    function ChipPanel:render()
        local c = U.shown
        if c == nil then return end
        if c.flash ~= nil and ms() >= c.flashUntil then c.flash = nil; relabel(c) end
        if U.dirty then U.place(c) end
        local A = UA()
        if A ~= nil and A.open == true then return end -- hidden while the strip is open
        local lit = c.flash ~= nil
        self:drawRect(0, 0, self.width, self.height, 0.72, 0.02, 0.03, 0.045)
        self:drawRectBorder(0, 0, self.width, self.height, 0.45, 0.2, 0.88, 0.95)
        self:drawText(c.label, 10, 4, lit and 1 or 0.9, lit and 0.82 or 0.96, lit and 0.4 or 0.97, 1, UIFont.Small)
    end
    function ChipPanel:onMouseUp()
        local c = U.shown
        local A = UA()
        if c ~= nil and not (A ~= nil and A.open == true) then ALifeCmd.send(ALifeSide.you(), "visitConfront", { uid = c.uid }) end
        return true
    end
    local p = ChipPanel:new(0, 0, 10, 24)
    p:initialise()
    p:addToUIManager()
    p:setVisible(false)
    if fn(p, "setAlwaysOnTop") then p:setAlwaysOnTop(true) end
    U.panel = p
    return p
end
function U.place(c)
    U.dirty = false
    local p = U.panel
    if p == nil then return end
    local sw, sh = 1920, 1080
    pcall(function() sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight() end)
    p:setX(math.floor((sw - c.w) / 2))
    p:setY(math.floor(sh * 0.84))
    p:setWidth(c.w)
    p:setHeight(24)
end
function U.refresh()
    local first = nil
    for _, c in pairs(U.visits) do if first == nil or c.uid < first.uid then first = c end end
    U.shown = first
    local p = first ~= nil and panel() or U.panel
    if p == nil then return end
    if first ~= nil then U.place(first) end
    p:setVisible(first ~= nil)
end

----------------------------------------------------------------------------------------------------------------
-- the head mark (the overlay's painter: only the screen position is worked out per frame)
----------------------------------------------------------------------------------------------------------------
local ICONS = { "media/ui/Moodles/32/Mood_Concentrating.png", "media/ui/ALifeTalk/follow.png" }
function U.paint(layer, now)
    local K = ALifeFx
    for uid, c in pairs(U.visits) do
        if c.head then
            if now - (c.shellAt or -1e12) >= 500 then
                c.shellAt, c.shell = now, nil
                pcall(function() c.shell = ProjectALife.Talk.shellFor(uid) end)
            end
            local sh = c.shell
            if sh ~= nil then
                local x, y, z = nil, nil, nil
                pcall(function() x, y, z = sh:getX(), sh:getY(), sh:getZ() end)
                local tex = K.texAny(ICONS)
                if x ~= nil and tex ~= nil then
                    local sx, sy, zoom = K.toScreen(x, y, z, 0)
                    if sx ~= nil and sx > -20 and sy > -20 and sx < layer.width + 20 and sy < layer.height + 20 then
                        local s = math.max(12, math.floor(20 / math.max(0.5, zoom or 1)))
                        local gy = sy - 120 / (zoom or 1) - s - 2
                        layer:drawRect(sx - s / 2 - 2, gy - 2, s + 4, s + 4, 0.55, 0.05, 0.12, 0.14)
                        layer:drawTextureScaledAspect(tex, sx - s / 2, gy, s, s, 0.95, 1, 1, 1)
                    end
                end
            end
        end
    end
end

ALifeCmd.onClient("visitAskOpen", function(p)
    pcall(U.install)
    local A = UA()
    if A ~= nil and type(p) == "table" then A.receive("ProjectALife", "standoffAsk", p) end
end)
ALifeCmd.onClient("visitAskClose", function(p)
    local A = UA()
    if A ~= nil and type(p) == "table" then A.receive("ProjectALife", "standoffAskClose", { id = p.id, reason = "answered" }) end
end)
ALifeCmd.onClient("visitChip", function(p)
    if type(p) ~= "table" or p.uid == nil then return end
    U.chipData(p)
    U.refresh()
end)

if type(ALifeFx) == "table" and fn(ALifeFx, "paint") then ALifeFx.paint("visitHead", U.paint) end
pcall(U.install)
if type(Events) == "table" and Events.OnGameStart ~= nil then Events.OnGameStart.Add(function() pcall(U.install) end) end
if type(Events) == "table" and Events.OnMainMenuEnter ~= nil then
    Events.OnMainMenuEnter.Add(function() U.visits, U.shown = {}, nil; if U.panel then U.panel:setVisible(false) end end)
end
print(TAG .. " loaded")
return U
