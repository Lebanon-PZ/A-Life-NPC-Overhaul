-- Journal 2 (docs/PLAN-UI-JOURNAL-2.md), steps 4-6: the strip for every other tab (ALifeJournal2.frame): what the tab
-- is for, Right now, one Needs you ask, Lately. Each spec only READS what the tab's own systems already keep (shared
-- state / views); a Yes only calls what those systems already offer (MP-safe paths: bulkOrder, partyCommand, K.run).
-- Words, never numbers. Client only.
require "ALifeNPCOverhaul/ALifeJournal2"
local J2 = ALifeJournal2
local M = ALifeLLMTalk
if type(J2) ~= "table" or type(M) ~= "table" then return end
local tr = J2.tr
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function you() local p = nil; pcall(function() p = ALifeSide.you() end); return p end
local function openTab(id) return function() if type(ALifeJournalTabs) == "table" and fn(ALifeJournalTabs, "openHub") then ALifeJournalTabs.openHub(id) end end end
local function cap(s) s = tostring(s or ""); return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2) end
local function first(name) return string.match(tostring(name or ""), "^(%S+)") or tostring(name or "") end
J2.Tabs = J2.Tabs or {}
local T = J2.Tabs

----------------------------------------------------------------------------------------------------------------
-- step 4: Party, At home, Camp
----------------------------------------------------------------------------------------------------------------
-- the party rows (people with you, then settlers at home); nil when the party system is off
function T.rows(home)
    local get = M.partyRows or M.partyData
    if type(get) ~= "function" then return {} end
    local ok, rows = pcall(get, you())
    if not ok or type(rows) ~= "table" then return {} end
    local out = {}
    for _, r in ipairs(rows) do if type(r) == "table" and r.uid and ((r.atBase == true) == (home == true)) then out[#out + 1] = r end end
    return out
end
T.BAD_HURT = { bitten = true, bleeding = true, downed = true }
function T.hurtTone(r)
    local worst = nil
    for part in string.gmatch(tostring(r.hurt or ""), "[^,]+") do
        part = string.gsub(part, "^%s+", "")
        if T.BAD_HURT[part] then worst = "bad" elseif worst == nil then worst = "warn" end
    end
    if worst == nil and (tonumber(r.hp) or 100) < 50 then worst = "warn" end
    return worst
end
T.ORDER = { follow = "following you", hold = "holding where you left them", guard = "standing guard", base = "heading home" }
function T.partyNow()
    local lines = {}
    for _, r in ipairs(T.rows(false)) do
        local doing = (type(r.activity) == "string" and r.activity ~= "") and r.activity or T.ORDER[tostring(r.order)] or tr("WithYou", "with you")
        local where = (r.here == false) and (", " .. tr("OutOfSight", "out of sight")) or ""
        local hurt = (r.hurt and r.hurt ~= "") and (" (" .. r.hurt .. ")") or ""
        local tone = T.hurtTone(r)
        lines[#lines + 1] = { first(r.name) .. ": " .. string.lower(doing) .. where .. hurt, tone or "busy", tone == nil and r.activity ~= nil }
    end
    if #lines > 0 then return { lines = lines } end
    return { lines = {}, empty = { text = tr("PartyEmpty", "Nobody is with you. Ask someone you trust to come along: talk to them, or pick them on People."),
        btn = tr("PartyEmptyBtn", "People"), f = openTab("people") } }
end
-- someone with you is hurt badly: they ask you to stop (Yes = they hold here)
function T.partyNeeds()
    for _, r in ipairs(T.rows(false)) do
        if T.hurtTone(r) == "bad" then
            local nm = first(r.name)
            return { key = "hurt:" .. r.uid .. ":" .. tostring(r.hurt), who = nm, text = tr("HurtAsk", "I'm hurt bad. Can we stop so I can patch this up?"),
                yesLabel = tr("HurtYes", "Stop here"),
                yes = function()
                    if fn(M, "bulkOrder") then M.bulkOrder({ r.uid }, "wait") end
                    return tr("HurtDone", "You stop. {1} sits down to see to it.", nm)
                end }
        end
    end
    return nil
end
function T.homeNow()
    local rows = T.rows(true)
    if #rows == 0 then
        return { lines = {}, empty = { text = tr("HomeEmpty", "Nobody lives at your base yet. Someone who trusts you may move in if you ask them."),
            btn = tr("HomeEmptyBtn", "People"), f = openTab("people") } }
    end
    local lines = {}
    for _, r in ipairs(rows) do
        local act = (type(r.activity) == "string" and r.activity ~= "") and r.activity or nil
        local role = fn(M, "cpRoleOf") and M.cpRoleOf(r.uid) or nil
        local job = (role and role ~= "general" and M.cpRoleLabel and M.cpRoleLabel[role]) and (" (" .. string.lower(M.cpRoleLabel[role]) .. ")") or ""
        lines[#lines + 1] = { first(r.name) .. job .. ": " .. (act and string.lower(act) or tr("Idle", "nothing to do")), act and "busy" or "dim", act ~= nil }
    end
    return { lines = lines }
end
-- the Steward's books (what the camp knows it's short of); nil without a Steward
function T.steward()
    local ST = ALifeSteward
    if type(ST) ~= "table" or not fn(ST, "view") then return nil end
    local ok, v = pcall(ST.view, you())
    if not ok or type(v) ~= "table" or v.uid == nil then return nil end
    local d = ST.data()
    v.cues = fn(ST, "cues") and ST.cues(d.ledger, fn(ST, "look") and ST.look(v.uid) or nil) or {}
    v.today = type(d.report) == "table" and d.report or {}
    return v
end
function T.homeNeeds()
    local v = T.steward()
    if v then
        for _, c in ipairs(v.cues or {}) do
            if c.k == "beds" then
                return { key = "beds", who = v.name, text = cap(c.word) .. ". " .. tr("BedsAsk", "Want me to see about it?"),
                    yes = function() pcall(ALifeCampKit.run, "stewardPoke", you(), "beds"); return tr("SeeTo", "{1} will see to it.", v.name) end }
            end
        end
    end
    for _, r in ipairs(T.rows(true)) do
        local role = fn(M, "cpRoleOf") and M.cpRoleOf(r.uid) or "general"
        if role == "general" and (r.activity == nil or r.activity == "") then
            local nm = first(r.name)
            return { key = "idle:" .. r.uid, who = nm, text = tr("IdleAsk", "There's nothing for me to do here. Give me a job?"),
                yesLabel = tr("IdleYes", "Work tab"), yes = function() openTab("work")(); return tr("IdleDone", "You open the Work tab.") end }
        end
    end
    return nil
end
function T.campNow()
    local v = T.steward()
    if v == nil then
        return { lines = {}, empty = { text = tr("CampNoSteward", "Nobody keeps the camp's books, so nothing gets planned unless you do it. Name a Steward in the Work tab."),
            btn = tr("CampNoStewardBtn", "Work tab"), f = openTab("work") } }
    end
    local worst = v.cues[1]
    local tone = worst == nil and "good" or (worst.sev >= 3 and "bad" or (worst.sev >= 2 and "warn" or "dim"))
    local lines = { { first(v.name) .. ", " .. tr("Books", "who keeps the books") .. ": \"" .. tostring(v.words or "") .. "\"", tone, false } }
    for i = #v.today, math.max(1, #v.today - 2), -1 do lines[#lines + 1] = { tostring(v.today[i]), "busy", true } end
    return { lines = lines }
end
function T.campNeeds()
    local v = T.steward()
    if v == nil then return nil end
    local c = v.cues[1]
    if c == nil or c.sev < 2 then return nil end
    return { key = "cue:" .. c.k, who = first(v.name), text = cap(c.word) .. ". " .. tr("CueAsk", "Should I put people on it?"),
        yes = function() pcall(ALifeCampKit.run, "stewardPoke", you(), c.k); return tr("SeeTo", "{1} will see to it.", first(v.name)) end }
end

J2.spec("ALifeTalkPartyCards", { purpose = tr("PartyPurpose", "Who is with you, how they're holding up, and what they're doing."), icon = "party",
    now = T.partyNow, needs = T.partyNeeds, kinds = { order = true, fight = true, run = true }, share = 0.45 })
J2.spec("ALifeTalkHomeCards", { purpose = tr("HomePurpose", "The people who live at your base and what they do all day."), icon = "home",
    now = T.homeNow, needs = T.homeNeeds, kinds = { camp = true, build = true, farm = true, people = true }, share = 0.45 })
J2.spec("ALifeTalkCampHub", { purpose = tr("CampPurpose", "Your camp: what it's short of, what's being done about it, and what got done."), icon = "camp",
    now = T.campNow, needs = T.campNeeds, kinds = { camp = true, build = true, farm = true, run = true, trade = true } })

----------------------------------------------------------------------------------------------------------------
-- step 5: Work, Build, Trade
----------------------------------------------------------------------------------------------------------------
local function view(name)
    if type(ALifeRemote) ~= "table" or not fn(ALifeRemote, "get") then return {} end
    local ok, v = pcall(ALifeRemote.get, name, you())
    return ok and type(v) == "table" and v or {}
end
T.DIAL = { [0] = "off: people keep the jobs you gave them", [1] = "advising: they bring you ideas", [2] = "running the camp itself" }
function T.workNow()
    local rows = view("wkRows")
    local head, people = nil, {}
    for _, r in ipairs(rows) do if r.k == "head" then head = r elseif r.k == "p" then people[#people + 1] = r end end
    if #people == 0 then
        return { lines = {}, empty = { text = tr("WorkEmpty", "Nobody lives at your base yet, so there's no work to hand out."), btn = tr("HomeEmptyBtn", "People"), f = openTab("people") } }
    end
    local label = {}
    if head then
        local ids, labels = {}, {}
        for p in string.gmatch(tostring(head.works or ""), "[^|]+") do ids[#ids + 1] = p end
        for p in string.gmatch(tostring(head.labels or ""), "[^|]+") do labels[#labels + 1] = p end
        for i, id in ipairs(ids) do label[id] = labels[i] end
    end
    local lines = {}
    if head then lines[#lines + 1] = { tr("CampBrain", "The camp's brain is ") .. tostring(T.DIAL[tonumber(head.dial) or 0] or T.DIAL[0]) .. ".", head.brain and "busy" or "dim", head.brain == true } end
    local idle, busyN = {}, 0
    for _, p in ipairs(people) do
        local cur = p.cur and label[p.cur] or nil
        if cur and cur ~= "" then
            busyN = busyN + 1
            if busyN <= 3 then lines[#lines + 1] = { tostring(p.name) .. ": " .. string.lower(cur) .. (p.why and (" (" .. tostring(p.why) .. ")") or ""), p.near == false and "warn" or "busy", p.near ~= false } end
        else idle[#idle + 1] = tostring(p.name) end
    end
    if #idle > 0 then lines[#lines + 1] = { table.concat(idle, ", ") .. ": " .. tr("NoJob", "no job yet"), "dim", false } end
    return { lines = lines }
end
-- a lieutenant's call waiting on you (single player: answered here; MP: the card it raised already asks)
function T.workNeeds()
    if ALifeSide.mpClient() then return nil end
    local BR = ALifeBrain
    if type(BR) ~= "table" or not fn(BR, "youData") or not fn(BR, "youAnswer") then return nil end
    local ok, d = pcall(BR.youData)
    if not ok or type(d) ~= "table" or type(d.asks) ~= "table" then return nil end
    for id, a in pairs(d.asks) do
        if type(a) == "table" and a.shown then
            local by = J2.name(a.by) or tr("Someone", "Someone")
            return { key = "ask:" .. tostring(id), who = first(by), text = tostring(a.line), yesLabel = tr("DoIt", "Do it"), noLabel = tr("No", "No"),
                yes = function() local okA, done, msg = pcall(BR.youAnswer, id, "yes", you()); return okA and type(msg) == "string" and msg or tr("Decided", "Decided.") end,
                no = function() pcall(BR.youAnswer, id, "no", you()) end }
        end
    end
    return nil
end
-- the Work tab keeps a short text over its grid: both move down under the strip
function T.workShift(self, h)
    self.body:setY(self.body:getY() + h)
    if self.grid and self.grid.setY then
        self.grid:setY(self.grid:getY() + h); self.grid:setHeight(math.max(40, self.grid:getHeight() - h))
    elseif self.body then self.body:setHeight(math.max(40, self.body:getHeight() - h)) end
    pcall(function() self.body:updateScrollbars() end)
end

-- Build: the plans (ALifeGhost's copy: SP live, MP the server's list)
function T.plans()
    local G = ALifeGhost
    if type(G) ~= "table" then return {} end
    local ok, p = pcall(function() return fn(G, "refreshPlans") and G.refreshPlans() or G.plans end)
    return ok and type(p) == "table" and p or {}
end
local function some(n) if n <= 1 then return tr("One", "One") elseif n <= 3 then return tr("AFew", "A few") end return tr("Many", "Many") end
function T.buildNow()
    local plans = T.plans()
    if #plans == 0 then
        return { lines = {}, empty = { text = tr("BuildEmpty", "No plans. Pick something to build with the buttons above and place it at your base; the people who live there build it with what's in storage.") } }
    end
    local lines, waiting, stuck = {}, 0, 0
    for _, p in ipairs(plans) do
        local label = string.lower(tostring(p.label or p.type or "plan"))
        if p.state == "building" then
            local who = (p.builder and J2.name(p.builder)) or tr("Someone", "Someone")
            local frac = (math.max(0, (tonumber(p.stage) or 1) - 1) + 0.5) / math.max(1, tonumber(p.stages) or 1)
            if #lines < 3 then lines[#lines + 1] = { first(who) .. ": " .. tr("PuttingUp", "putting up the {1}", label), "busy", true, math.min(1, frac) } end
        elseif p.state == "blocked" then stuck = stuck + 1
        else waiting = waiting + 1 end
    end
    if stuck > 0 then lines[#lines + 1] = { some(stuck) .. " " .. (stuck == 1 and tr("PlanStuck", "plan is stuck") or tr("PlansStuck", "plans are stuck")), "warn", false } end
    if waiting > 0 then lines[#lines + 1] = { some(waiting) .. " " .. (waiting == 1 and tr("PlanWaits", "plan waits for free hands") or tr("PlansWait", "plans wait for free hands")), "dim", false } end
    return { lines = lines }
end
-- a plan stuck for lack of something: the builder says what (Yes = you'll bring it; nothing appears by itself)
function T.buildNeeds()
    for _, p in ipairs(T.plans()) do
        if p.state == "blocked" and p.needText then
            local who = (p.builder and J2.name(p.builder)) or nil
            local label = string.lower(tostring(p.label or "plan"))
            return { key = "need:" .. tostring(p.id) .. ":" .. tostring(p.needText), who = who and first(who) or tr("Builders", "Your builders"),
                text = tr("NeedAsk", "We can't finish the {1}. We need {2} in base storage.", label, tostring(p.needText)),
                yesLabel = tr("NeedYes", "I'll find it"),
                yes = function() return tr("NeedDone", "They'll carry on once it's in storage.") end }
        end
    end
    return nil
end
function T.buildShift(self, h)
    if self.list then self.list:setY(self.list:getY() + h); self.list:setHeight(math.max(40, self.list:getHeight() - h)) end
end

-- Trade: runs on the road and traders at your place (the Trade tab's own views)
function T.tradeNow()
    local lines = {}
    for _, r in ipairs(view("trRuns")) do
        if r.k == "r" and (r.mine or r.toYou) and #lines < 4 then
            local text
            if r.mine then
                text = (r.names ~= "" and r.names or tr("YourPeople", "Your people")) .. ": " .. tostring(r.state) .. tr("With", ", with ") .. tostring(r.cargo) .. ", " .. tostring(r.eta)
            else
                text = tr("TradersFrom", "Traders from {1}", r.from) .. ": " .. tostring(r.state) .. ", " .. tostring(r.eta)
            end
            lines[#lines + 1] = { text, r.overdue and "warn" or "busy", not r.overdue }
        end
    end
    for _, r in ipairs(view("trPost")) do
        if r.k == "trader" and #lines < 5 then lines[#lines + 1] = { tostring(r.name) .. ": " .. tostring(r.where), "good", true } end
    end
    if #lines > 0 then return { lines = lines } end
    return { lines = {}, empty = { text = tr("TradeEmpty", "Nobody is on the road for you. Send people with spare goods, or set up a trading post so traders come by.") } }
end
function T.tradeNeeds()
    for _, r in ipairs(view("trPost")) do
        if r.k == "trader" and r.where == "at your place" then
            return { key = "gate:" .. tostring(r.name), who = tostring(r.name), text = tr("GateAsk", "We're at your place. Come out and trade?"),
                yesLabel = tr("GateYes", "On my way"), yes = function() return tr("GateDone", "They wait for you at your place.") end }
        end
    end
    return nil
end
function T.tradeShift(self, h)
    if self.map and self.map.isVisible and self.map:isVisible() then
        self.map:setY(self.map:getY() + h)
        self.body:setY(self.body:getY() + h); self.body:setHeight(math.max(30, self.body:getHeight() - h))
    else
        self.body:setY(self.body:getY() + h); self.body:setHeight(math.max(40, self.body:getHeight() - h))
    end
    pcall(function() self.body:updateScrollbars() end)
end

J2.spec("ALifeTalkWorkPage", { purpose = tr("WorkPurpose", "Who does which job, and how much the camp decides for itself."), icon = "work",
    now = T.workNow, needs = T.workNeeds, kinds = { camp = true, order = true, fight = true }, shift = T.workShift, share = 0.45 })
J2.spec("ALifeTalkGhostPage", { purpose = tr("BuildPurpose", "What you've planned at your base, who's building it, and what's missing."), icon = "build",
    now = T.buildNow, needs = T.buildNeeds, kinds = { build = true }, shift = T.buildShift, share = 0.4, anchor = function(self) return self.list end })
local tradeSpec = { purpose = tr("TradePurpose", "Goods on the road, traders coming your way, and the deals you keep."), icon = "trade",
    now = T.tradeNow, needs = T.tradeNeeds, kinds = { trade = true, run = true }, shift = T.tradeShift, share = 0.4,
    anchor = function(self) if self.map and self.map.isVisible and self.map:isVisible() then return self.map end return nil end }
J2.spec("ALifeTalkTradeTab", tradeSpec)
J2.spec("ALifeTalkTradePage", tradeSpec)

----------------------------------------------------------------------------------------------------------------
-- step 6: Radio, Chronicle, AI, Now (the front page)
----------------------------------------------------------------------------------------------------------------
function T.rangeWord(r)
    r = tonumber(r)
    if r == nil then return nil end
    if r < 300 then return tr("RangeShort", "a few streets") elseif r < 1500 then return tr("RangeTown", "across town") elseif r < 5000 then return tr("RangeFar", "to the next towns") end
    return tr("RangeCounty", "across the county")
end
function T.radioNow()
    local p = you()
    local range = nil
    if fn(M, "rcRadio") then local ok, r = pcall(M.rcRadio, p); if ok then range = r end end
    local lines = {}
    if range == nil then
        return { lines = {}, empty = { text = tr("RadioNone", "No radio with you or next to you. Hold a walkie, or stand by a ham radio, to hear who's out there.") } }
    end
    lines[#lines + 1] = { tr("RadioReach", "Your radio reaches {1}.", T.rangeWord(range)), "good", false }
    for _, r in ipairs(view("radioNotebook")) do
        if #lines >= 4 then break end
        local who = (r.who ~= nil and r.who ~= "") and r.who or tr("Unknown", "unknown voices")
        lines[#lines + 1] = { tostring(r.mhz) .. ": " .. tostring(who) .. ", " .. tr("Heard", "heard {1}", r.last) .. ((r.said and r.said ~= "") and (": \"" .. tostring(r.said) .. "\"") or ""), "busy", false }
    end
    if #lines == 1 then lines[#lines + 1] = { tr("RadioQuiet", "Nothing in your notebook yet. Scan the dial: groups with radios talk on their own frequency."), "dim", false } end
    return { lines = lines }
end
-- a call for help you're hearing (single player: read here; unverified whose key the call keeps in MP, so MP skips)
function T.radioNeeds()
    local RD = ALifeRadioDistress
    if ALifeSide.mpClient() or type(RD) ~= "table" or not fn(RD, "open") then return nil end
    local ok, calls = pcall(RD.open)
    if not ok or type(calls) ~= "table" then return nil end
    local key = nil
    if type(ALifeRadioNotebook) == "table" and fn(ALifeRadioNotebook, "keyOf") then pcall(function() key = ALifeRadioNotebook.keyOf(you()) end) end
    for _, c in ipairs(calls) do
        if type(c.players) == "table" and key ~= nil and c.players[key] ~= nil then
            local where = fn(RD, "landmark") and select(2, pcall(RD.landmark, c)) or nil
            where = type(where) == "string" and where or tr("TheirPlace", "their place")
            return { key = "distress:" .. tostring(c.id), who = first(c.who or "Someone"), text = tr("HelpAsk", "Anyone out there? We need help at {1}!", where),
                yesLabel = tr("HelpYes", "I'm coming"), yes = function() return tr("HelpDone", "You head for {1}. Only being there and fighting counts.", where) end }
        end
    end
    return nil
end
function T.chronList()
    local U = ALifeChronicleUI
    if type(U) ~= "table" then return {} end
    local l = U.list
    if l == nil and fn(U, "refresh") then local ok, r = pcall(U.refresh); l = ok and r or nil end
    return type(l) == "table" and l or {}
end
function T.chronNow()
    local l = T.chronList()
    local e = l[#l]
    if e == nil then
        return { lines = {}, empty = { text = tr("ChronEmpty", "Nothing written yet. The camp's history fills in as things happen: who came, who fell, what you built.") } }
    end
    local chapter = tostring(e.season or "") .. (e.lead and (" - " .. tr("Under", "under {1}", e.lead)) or "")
    return { lines = { { tr("Chapter", "This chapter: {1}.", chapter), "dim", false },
        { tr("LastWritten", "Last written{1}: {2}", e.byName and (" " .. tr("By", "by {1}", e.byName)) or "", tostring(e.what)), "busy", false } } }
end
function T.chronLately()
    local l = T.chronList()
    local out = {}
    for i = #l - 1, math.max(1, #l - 4), -1 do local e = l[i]; out[#out + 1] = { h = e.h, k = e.big and "law" or "world", t = tostring(e.what) } end
    return out
end
-- the AI helper in plain words (AI is optional: off is said once, quietly, never asked about)
function T.aiState() local A = ALifeAISetup; return type(A) == "table" and A.last or nil end
function T.aiNow()
    local s = T.aiState()
    if s == nil then return { lines = { { tr("AIChecking", "Asking the AI helper how it's doing..."), "dim", true } } } end
    if s.power == "off" then return { lines = { { tr("AIOff", "The AI is off. People answer with their own plain words."), "dim", false } } } end
    local lines = {}
    if s.helper ~= "up" then
        lines[#lines + 1] = { tr("AIDown", "The AI helper isn't running on this PC."), "warn", false }
    elseif s.bridgeErr or s.talkErr then
        lines[#lines + 1] = { tr("AIErr", "The AI has a problem: {1}", tostring(s.bridgeErr or s.talkErr)), "bad", false }
    elseif s.talk == "ok" or s.bridge == "ok" then
        lines[#lines + 1] = { tr("AIUp", "Connected{1}. People answer in their own words.", s.modelName and (" (" .. tostring(s.modelName) .. ")") or ""), "good", false }
    else
        lines[#lines + 1] = { tr("AIStarting", "The AI helper is starting up."), "busy", true }
    end
    if type(s.job) == "table" and s.job.state == "run" then
        lines[#lines + 1] = { tr("AIJob", "Working on: {1}", tostring(s.job.action)), "busy", true, math.max(0.05, math.min(1, (tonumber(s.job.progress) or 0) / 100)) }
    end
    return { lines = lines }
end
function T.aiNeeds()
    local s = T.aiState()
    local K = M.aiSetupTab
    if s == nil or s.power == "off" or s.helper ~= "up" or not (s.bridgeErr or s.talkErr) or not fn(K, "doctor") then return nil end
    return { key = "ai:" .. tostring(s.bridgeErr or s.talkErr), text = tr("AIAsk", "Something's wrong with the AI. Run a Doctor check? It writes one file you can send with a bug report."),
        yesLabel = tr("AIYes", "Doctor check"), yes = function() pcall(K.doctor); return tr("AIDone", "Doctor check sent: Zomboid\\Lua\\alifeai_doctor.txt") end }
end
-- Now: the front page. Every tab's ask in one place (the first as a card, the rest as lines), and everything lately.
T.NOW_ORDER = { { "ALifeTalkPartyCards", "Party" }, { "ALifeTalkCampHub", "Camp" }, { "ALifeTalkHomeCards", "At home" }, { "ALifeTalkWorkPage", "Work" },
    { "ALifeTalkGhostPage", "Build" }, { "ALifeTalkTradeTab", "Trade" }, { "ALifeTalkRadioPage", "Radio" }, { "ALifeTalkAISetupPage", "AI" } }
function T.allNeeds()
    local out = {}
    for _, e in ipairs(T.NOW_ORDER) do
        local s = J2.specs[e[1]]
        if s and fn(s, "needs") then
            local ok, c = pcall(s.needs)
            if ok and type(c) == "table" then c.tab = e[2]; out[#out + 1] = c end
        end
    end
    return out
end
function T.nowNow(win)
    local all = T.allNeeds()
    win.j2all = all
    local lines = {}
    for i = 2, #all do
        local c = all[i]
        lines[#lines + 1] = { tostring(c.tab) .. ": " .. (c.who and (tostring(c.who) .. ": ") or "") .. tostring(c.text), "warn", false }
    end
    if #all == 0 then lines[#lines + 1] = { tr("AllQuiet", "Nothing needs you right now."), "good", false } end
    return { lines = lines }
end
function T.nowNeeds(win) local all = win and win.j2all or T.allNeeds(); return all[1] end

J2.spec("ALifeTalkRadioPage", { purpose = tr("RadioPurpose", "Who you can hear and reach on the radio, and who's calling."), icon = "radio",
    now = T.radioNow, needs = T.radioNeeds, kinds = { world = true }, share = 0.45 })
J2.spec("ALifeTalkChroniclePage", { purpose = tr("ChronPurpose", "The camp's history, told by the people who were there."), icon = "chronicle",
    now = T.chronNow, lately = T.chronLately, share = 0.35 })
J2.spec("ALifeTalkAISetupPage", { purpose = tr("AIPurpose", "The optional AI that lets people answer in their own words. Everything works without it."), icon = "ai",
    now = T.aiNow, needs = T.aiNeeds, lately = function() return {} end, share = 0.3 })
J2.spec("ALifeTalkNowPage", { purpose = tr("NowPurpose", "What needs you and what happened lately, from every tab."), icon = "now",
    now = T.nowNow, needs = T.nowNeeds, lately = function() return J2.lately(nil, 8) end, latelyN = 8, share = 0.6 })

return T
