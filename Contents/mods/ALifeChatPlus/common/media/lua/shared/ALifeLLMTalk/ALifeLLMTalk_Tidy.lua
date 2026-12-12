-- A-Life Talk 0.5.2.2: SAVE TIDY. A lot of our per-person save data is written for every NPC that ever came near you
-- (personality, last seen, emotions, off-screen life, outfits, wounds, pair bonds, rumours ...). A-Life itself deletes
-- dead records (it keeps the newest 256) and removes people its squads let go - but our rows for them stayed in the
-- save forever, and several timers walk all of them (off-screen lives, rumours, opinion drift). On a long game that
-- grew the save and the cost of those loops without end.
-- Once per in-game day this drops rows of people who are GONE: no A-Life record any more, not in your people book,
-- not in your party / base / favourites / keep list / grudges / romance, not seen by you for 14 days. Anyone A-Life
-- still knows (alive, dormant, dead-but-kept) and anyone you know is never touched. Also bounded: the dead people's
-- clothes list (newest 60) and the final-deaths list (entries of long-gone people after 30 days once it has 300+).
-- Stage 9.5: book rows (the people book) are pruned by a second, sliced pass: setting tidyPruneMode = off / dry / on
-- (default dry: writes what it WOULD drop to Zomboid/Lua/ALifePruneDry.txt and changes nothing).
-- Setting: storeTidy (default true). Console: "[ALifeTalkLLM] tidy: ..." once per run.
require "ALifeNPCOverhaul/AA_Side"
local Events, ALifeHealth = ALifeSide.hooks("world", "ALifeLLMTalk_Tidy") -- pre-1.0 MP: one side switch (docs/PLAN-MP.md)
require "ALifeLLMTalk/ALifeLLMTalk_Main"
if type(ALifeLLMTalk) == "table" then ALifeLLMTalk._file = "Tidy"; if ALifeLLMTalk.fileBegin then ALifeLLMTalk.fileBegin("Tidy") end end

local M = ALifeLLMTalk
if type(M) ~= "table" then return end

local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function fn(t, name) return type(t) == "table" and type(t[name]) == "function" end
local function hours() local h = 0; pcall(function() h = getGameTime():getWorldAgeHours() end); return h end
local function bucket(name) return M.bucket(name) end

if M.settings.storeTidy == nil then M.settings.storeTidy = true end
if M.settings.tidyPruneMode == nil then M.settings.tidyPruneMode = "dry" end -- Stage 9.5: off / dry / on (loader: Ambient.lua)
if M.settings.cleanMarkup == nil then M.settings.cleanMarkup = true end   -- 0.5.2.3 (Main.lua)
if M.settings.reshowDedupe == nil then M.settings.reshowDedupe = true end -- 0.5.2.3 (Main.lua)
if M.settings.yieldBusy == nil then M.settings.yieldBusy = true end       -- 0.8.2.1 (Main.lua)
if M.settings.speechOnce == nil then M.settings.speechOnce = true end     -- 0.5.2.4 (Main.lua)
if M.settings.hookOnce == nil then M.settings.hookOnce = true end         -- 0.5.2.4 (Main.lua)
if M.settings.stopReAdders == nil then M.settings.stopReAdders = true end -- 0.5.2.4 (Main.lua)
if M.settings.fastReplyPoll == nil then M.settings.fastReplyPoll = true end -- 0.5.2.5 (Main.lua)
if M.settings.replyFirst == nil then M.settings.replyFirst = true end       -- 0.5.2.5 (Main.lua)
if M.settings.preemptStock == nil then M.settings.preemptStock = true end   -- 0.5.2.5 (Main.lua)
if M.settings.orderRule == nil then M.settings.orderRule = true end         -- 0.5.2.5 (Main.lua)
for _, k in ipairs({ "offDeath", "deathMerge", "toldDeath", "deathFacts", "bridgeVersionWarn" }) do -- 0.5.2.6 (OffDeath.lua, Main.lua)
    if M.settings[k] == nil then M.settings[k] = true end
end
for _, k in ipairs({ "jeemAware", "baseRepair", "partyWordsStrict" }) do -- 0.5.2.9 [pt266u] (Settlers.lua / Party.lua)
    if M.settings[k] == nil then M.settings[k] = true end
end
for _, k in ipairs({ "likesSaidOnly", "talkThread" }) do -- 0.5.2.8 [pt265u] (Bond.lua / Thread.lua)
    if M.settings[k] == nil then M.settings[k] = true end
end
for _, k in ipairs({ "uiFixedSize", "fixApology", "uiFancy", "uiWrap", "partnerLossTrauma", "lossTalk" }) do -- 0.5.2.7 (UIBond.lua / UI.lua / UIPage.lua / Bond.lua / UIStyle2)
    if M.settings[k] == nil then M.settings[k] = true end
end
for _, k in ipairs({ "sharedPast", "biteCore", "biteSpread", "uiWeb", "npcDialog" }) do -- 0.5.2.10 [pt270u] (Together / Bite / UIWeb / Dialogue)
    if M.settings[k] == nil then M.settings[k] = true end
end
if type(M.fileKeys) == "table" then
    for _, key in ipairs({ "sharedPast", "biteCore", "biteSpread", "uiWeb", "npcDialog", "jeemAware", "baseRepair", "partyWordsStrict", "likesSaidOnly", "talkThread", "uiFixedSize", "fixApology", "uiFancy", "uiWrap", "partnerLossTrauma", "lossTalk", "storeTidy", "tidyPruneMode", "cleanMarkup", "reshowDedupe", "yieldBusy", "speechOnce", "speechOnceMs", "hookOnce", "stopReAdders",
        "offDeath", "deathMerge", "toldDeath", "deathFacts", "bridgeVersionWarn" }) do
        local have = false
        for _, x in ipairs(M.fileKeys) do if x == key then have = true end end
        if not have then M.fileKeys[#M.fileKeys + 1] = key end
    end
end

M.tidyCfg = {
    everyH = 24, firstDelayMs = 300000, checkMs = 60000, seenKeepH = 24 * 14,
    -- uid -> row maps written automatically for NPCs near you
    perUid = { "persona", "seen", "outfitSeen", "emo", "life", "ptie", "grief", "wdet", "wown", "trauma", "drunk",
        "lifeTold", "topicsBy", "repMet", "ilog", "dlgIdx" }, -- dlgIdx: 0.5.2.10 (Dialogue.lua)
    -- pair key "a|b" maps
    perPair = { "pairs", "topicsPair", "dlg" }, -- dlg: 0.5.2.10 (Dialogue.lua)
    -- buckets whose people are protected (any uid string inside, keys or values)
    protect = { "book", "party", "settlers", "favorites", "keepMarks", "nemesis", "romance", "promises", "betrayal",
        "gifts", "playerNemesis", "keymem", "fakeNames", "npcBases", "deaths" },
    deadWearKeep = 60, finalKeepH = 24 * 30, finalMin = 300,
    -- Stage 9.5 (book pruning): everything below is a number you can change
    keepBuckets = { "party", "settlers", "favorites", "keepMarks", "nemesis", "romance", "promises", "betrayal",
        "gifts", "playerNemesis", "keymem", "fakeNames", "npcBases", "deaths" }, -- protect list minus "book"
    keepModData = { "ALifeQuests", "ALifeChatPlus_WorldMap", "ALifeChatPlus_Law" }, -- global ModData that names people
    pruneGoneH = 24 * 14, pruneMaxFrac = 0.30, pruneSlice = 200, dryMaxLines = 300, dryFile = "ALifePruneDry.txt", rowKB = 1.5,
}
M.tidyStats = { runs = 0, dropped = 0, last = nil }

local function looksUid(s) return type(s) == "string" and string.find(s, ":", 1, true) ~= nil and string.len(s) < 80 end
local function collect(t, out, depth)
    if depth > 4 or type(t) ~= "table" then return end
    for k, v in pairs(t) do
        if looksUid(k) then out[k] = true end
        if looksUid(v) then out[v] = true
        elseif type(v) == "table" then collect(v, out, depth + 1) end
    end
end

-- A-Life's registry, read-only existence check (peek = no deep copy); nil = not usable now
local function registry()
    local pa = PA()
    local reg = pa and pa.ActorRegistry
    if not (fn(reg, "peek") or fn(reg, "read")) then return nil end
    -- never tidy against an empty / not yet restored registry (that would look like "everyone is gone")
    local n = 0
    if fn(reg, "each") then pcall(reg.each, function() n = n + 1; return n >= 1 end)
    elseif type(reg.order) == "table" then n = #reg.order end
    if n == 0 then return nil end
    return reg
end
local function exists(reg, uid)
    local ok, r = pcall(fn(reg, "peek") and reg.peek or reg.read, tostring(uid))
    return ok and r ~= nil
end

----------------------------------------------------------------------------------------------------------------
-- Stage 9.5: book pruning. Runs once per tidy run (daily): the keep list is built once, then the book rows are checked
-- pruneSlice (200) per tick by the existing Tidy tick - a 10,000 row book takes ~50 ticks. Nothing here is per frame.
----------------------------------------------------------------------------------------------------------------
local function pruneMode()
    local m = M.settings.tidyPruneMode
    if m == "on" or m == "off" then return m end
    return "dry" -- anything else (a typo) is the safe mode
end
M.tidyPruneMode = pruneMode
local stopLogAt = {}
local function stopLog(key, msg) -- one line per reason per real hour (a stop that repeats every minute must not flood the log)
    local now = M.nowMs()
    if now - (stopLogAt[key] or -1e12) < 3600000 then return end
    stopLogAt[key] = now
    M.log("tidy: " .. msg)
end

-- every uid something live points at. One pcall around the whole build: any error = nil (and the run drops nothing).
function M.tidyKeepList()
    local cfg = M.tidyCfg
    local ok, res = pcall(function()
        local keep = {}
        for _, b in ipairs(cfg.keepBuckets) do collect(bucket(b), keep, 1) end
        local P = M.patch and M.patch()
        if fn(P, "store") then
            local pd = P.store()
            for _, k in ipairs({ "companions", "nemesis", "ordered", "shelter" }) do collect(pd[k], keep, 1) end
        end
        if type(ModData) == "table" and fn(ModData, "get") then
            for _, name in ipairs(cfg.keepModData) do
                local d = ModData.get(name) -- get, never getOrCreate: do not create empty stores
                if type(d) == "table" then collect(d, keep, 1) end
            end
        end
        -- open law cases sit on each camp's brain (b.brain.law), deeper than collect() reaches from npcBases
        for _, g in pairs(bucket("npcBases")) do
            if type(g) == "table" and type(g.brain) == "table" and type(g.brain.law) == "table" then collect(g.brain.law, keep, 1) end
        end
        if type(ALifeSide) == "table" and fn(ALifeSide, "each") and fn(ALifeSide, "keyOf") then
            ALifeSide.each(function(p) keep[tostring(ALifeSide.keyOf(p))] = true end)
        end
        for _, e in pairs(bucket("book")) do
            if type(e) == "table" then
                if e.movedTo ~= nil then keep[tostring(e.movedTo)] = true end
                if e.mergedInto ~= nil then keep[tostring(e.mergedInto)] = true end
            end
        end
        return keep
    end)
    if ok and type(res) == "table" then return res end
    return nil, tostring(res)
end

local job = nil
local function oneLine(x) return (string.gsub(tostring(x), "[%c]", " ")) end
local function pruneSummary(j, verb, n)
    local k = j.kept
    return "book prune (" .. j.mode .. "): " .. verb .. " " .. n .. " book rows (~" .. math.floor(n * M.tidyCfg.rowKB) .. " KB), kept " .. (j.total - #j.would)
        .. " (keep list " .. k.keep .. ", known " .. k.known .. ", still in A-Life " .. k.live .. ", gone under 14 days " .. k.recent .. ")"
end
local function pruneScanDone(j)
    local cfg = M.tidyCfg
    local n = #j.would
    if j.migrate then bucket("tidy").bookV = 2 end -- migration (goneH stamped on rows that lacked it) is complete
    local over = n > 0 and n > j.total * cfg.pruneMaxFrac
    M.tidyStats.prune = { mode = j.mode, would = n, total = j.total, over = over }
    if j.mode == "dry" then
        local lines = { "# A-Life NPC Overhaul: save prune DRY RUN. Nothing was changed. Rewritten at each daily tidy.",
            "# Would drop " .. n .. " of " .. j.total .. " book rows" .. (over and " (over " .. math.floor(cfg.pruneMaxFrac * 100) .. "%: a real run would skip this)" or "") .. "; first rows below (max " .. cfg.dryMaxLines .. " lines).",
            "# uid | name | days gone" }
        local book = bucket("book")
        for i = 1, math.min(n, cfg.dryMaxLines - #lines) do
            local uid = j.would[i]
            local e = book[uid]
            lines[#lines + 1] = oneLine(uid) .. " | " .. oneLine(type(e) == "table" and e.name or "?") .. " | " .. math.floor((j.h - (tonumber(type(e) == "table" and e.goneH) or j.h)) / 24)
        end
        M.writeFile(cfg.dryFile, table.concat(lines, "\n") .. "\n")
        M.log("tidy: " .. pruneSummary(j, "dry run: would drop", n) .. (over and " - over the limit, an 'on' run would skip it" or ""))
        job = nil
    elseif over then
        stopLog("many", "book prune: too many, skipped (would drop " .. n .. " of " .. j.total .. " book rows, over " .. math.floor(cfg.pruneMaxFrac * 100) .. "%)")
        job = nil
    elseif n == 0 then
        M.log("tidy: " .. pruneSummary(j, "dropped", 0))
        job = nil
    else
        j.phase, j.keys, j.i = "apply", j.would, 0
        if registry() == nil then stopLog("reg2", "book prune: A-Life's registry is not usable now, skipped"); job = nil end
    end
end
local function pruneSlice(j)
    local cfg = M.tidyCfg
    local book = bucket("book")
    local last = math.min(#j.keys, j.i + cfg.pruneSlice)
    if j.phase == "scan" then
        for i = j.i + 1, last do
            local uid = j.keys[i]
            local e = book[uid]
            if type(e) == "table" then
                if j.migrate and e.goneH == nil then e.goneH = j.nowReal end
                local gh = tonumber(e.goneH)
                if j.keep[uid] then j.kept.keep = j.kept.keep + 1
                elseif M.isKnownStrict(uid) then j.kept.known = j.kept.known + 1
                elseif exists(j.reg, uid) then j.kept.live = j.kept.live + 1
                elseif gh == nil or j.h - gh < cfg.pruneGoneH then j.kept.recent = j.kept.recent + 1
                else j.would[#j.would + 1] = uid end
            end
        end
        j.i = last
        if j.i >= #j.keys then pruneScanDone(j) end
    else -- apply (mode on only): re-check each row, it may have changed since the scan
        for i = j.i + 1, last do
            local uid = j.keys[i]
            local e = book[uid]
            local gh = type(e) == "table" and tonumber(e.goneH) or nil
            if gh ~= nil and j.h - gh >= cfg.pruneGoneH and not exists(j.reg, uid) and not M.isKnownStrict(uid) then
                book[uid] = nil
                j.dropped = j.dropped + 1
            end
        end
        j.i = last
        if j.i >= #j.keys then
            M.tidyStats.dropped = M.tidyStats.dropped + j.dropped
            M.log("tidy: " .. pruneSummary(j, "dropped", j.dropped))
            job = nil
        end
    end
end
function M.tidyPruneStart(reg, h, mode, opt)
    if job ~= nil then return end
    if type(ALifeSide) == "table" and fn(ALifeSide, "world") and not ALifeSide.world() then stopLog("client", "book prune: this is a client, skipped"); return end
    local keep, err = M.tidyKeepList()
    if keep == nil then stopLog("keep", "book prune: could not build the keep list (" .. tostring(err) .. "), dropped nothing"); return end
    local keys = {}
    for uid, e in pairs(bucket("book")) do if type(e) == "table" then keys[#keys + 1] = uid end end
    local st = bucket("tidy")
    if #keys == 0 then st.bookV = 2; return end
    job = { keys = keys, i = 0, keep = keep, reg = reg, h = h, mode = mode, phase = "scan", total = #keys, would = {}, dropped = 0,
        nowReal = hours(), migrate = (tonumber(st.bookV) or 0) < 2, kept = { keep = 0, known = 0, live = 0, recent = 0 } }
    if opt and (opt.sync or opt.now ~= nil) then -- tests / console: finish now instead of over many ticks
        local guard = 0
        while job ~= nil and guard < 100000 do guard = guard + 1; pruneSlice(job) end
    end
end
function M.tidyPruneStep() -- the tick calls this while a job is open
    if job == nil then return false end
    local ok, e = pcall(pruneSlice, job)
    if not ok then M.log("tidy error (book prune): " .. tostring(e)); job = nil end
    return true
end

function M.tidyRun(force)
    if M.settings.storeTidy == false and not force then return nil end
    local opt = type(force) == "table" and force or {}  -- Stage 9.5 test hook: M.tidyRun({ now = worldHours, sync = true })
    local reg = registry()
    if reg == nil then stopLog("reg", "A-Life's registry is empty or not loaded, tidy skipped"); return nil end
    local h = tonumber(opt.now) or hours()
    local cfg = M.tidyCfg
    local mode = pruneMode()
    local keep = nil
    if mode == "on" then keep = M.tidyKeepList() end -- nil (an error) = the old, wider protection below
    local strictKnown = keep ~= nil and M.isKnownStrict ~= nil
    if keep == nil then
        keep = {}
        for _, b in ipairs(cfg.protect) do pcall(collect, bucket(b), keep, 1) end
        pcall(function() local P = M.patch and M.patch(); if P and fn(P, "store") then local pd = P.store(); collect(pd.companions, keep, 1); collect(pd.nemesis, keep, 1); collect(pd.ordered, keep, 1); collect(pd.shelter, keep, 1) end end)
    end
    local seen = bucket("seen")
    local verdict = {}
    local function gone(uid)
        uid = tostring(uid)
        local v = verdict[uid]
        if v ~= nil then return v end
        v = true
        if keep[uid] or exists(reg, uid) then v = false
        else
            local s = seen[uid]
            if type(s) == "table" and h - (tonumber(s.h) or -1e9) < cfg.seenKeepH then v = false end
            local knownFn = strictKnown and M.isKnownStrict or M.isKnownPerson -- Stage 9.5: strict only in mode "on"
            if v and knownFn then local ok, k = pcall(knownFn, uid, nil); if ok and k then v = false end end
        end
        verdict[uid] = v
        return v
    end
    local dropped, by = 0, {}
    for _, name in ipairs(cfg.perUid) do
        local map = bucket(name)
        local drop = {}
        for uid in pairs(map) do if type(uid) == "string" and gone(uid) then drop[#drop + 1] = uid end end
        for _, uid in ipairs(drop) do map[uid] = nil end
        if #drop > 0 then by[#by + 1] = name .. " " .. #drop; dropped = dropped + #drop end
    end
    for _, name in ipairs(cfg.perPair) do
        local map = bucket(name)
        local drop = {}
        for key in pairs(map) do
            if type(key) == "string" then
                local a, b = string.match(key, "^(.-)|(.+)$")
                if a and b and (gone(a) or gone(b)) then drop[#drop + 1] = key end
            end
        end
        for _, key in ipairs(drop) do map[key] = nil end
        if #drop > 0 then by[#by + 1] = name .. " " .. #drop; dropped = dropped + #drop end
    end
    -- rumours: who knows them
    local rn = 0
    for _, r in ipairs(bucket("rumors")) do
        if type(r) == "table" and type(r.known) == "table" then
            local drop = {}
            for uid in pairs(r.known) do if gone(uid) then drop[#drop + 1] = uid end end
            for _, uid in ipairs(drop) do r.known[uid] = nil end
            rn = rn + #drop
        end
    end
    if rn > 0 then by[#by + 1] = "rumour listeners " .. rn; dropped = dropped + rn end
    -- dead people's clothes: newest few only
    local dw = bucket("deadWear")
    local rows = {}
    for uid, d in pairs(dw) do rows[#rows + 1] = { uid = uid, at = type(d) == "table" and tonumber(d.at) or -1e9 } end
    if #rows > cfg.deadWearKeep then
        table.sort(rows, function(x, y) if x.at ~= y.at then return x.at > y.at end; return tostring(x.uid) < tostring(y.uid) end)
        for i = cfg.deadWearKeep + 1, #rows do dw[rows[i].uid] = nil end
        by[#by + 1] = "dead clothes " .. (#rows - cfg.deadWearKeep); dropped = dropped + #rows - cfg.deadWearKeep
    end
    -- final deaths: A-Life no longer has the record (it can never come back under that uid), long ago, not someone you know
    pcall(function()
        local fd = M.finalStore and M.finalStore() or nil
        if type(fd) ~= "table" or type(fd.uids) ~= "table" then return end
        local n, old = 0, {}
        for uid, e in pairs(fd.uids) do
            n = n + 1
            local eh = type(e) == "table" and tonumber(e.h) or nil
            if eh ~= nil and h - eh >= cfg.finalKeepH and not keep[tostring(uid)] and not exists(reg, uid) then old[#old + 1] = uid end
        end
        if n >= cfg.finalMin and #old > 0 then
            for _, uid in ipairs(old) do fd.uids[uid] = nil end
            by[#by + 1] = "final-death entries " .. #old; dropped = dropped + #old
        end
    end)
    M.tidyStats.runs = M.tidyStats.runs + 1
    M.tidyStats.dropped = M.tidyStats.dropped + dropped
    M.tidyStats.last = by
    local st = bucket("tidy")
    st.h = hours() -- (a test "now" must not delay the real daily run)
    M.log("tidy: " .. (dropped > 0 and ("dropped " .. dropped .. " saved rows of people who are gone (" .. table.concat(by, ", ") .. ")")
        or "nothing to drop") .. "; people you know are never touched")
    if mode ~= "off" then
        local ok, e = pcall(M.tidyPruneStart, reg, h, mode, opt)
        if not ok then M.log("tidy error (book prune start): " .. tostring(e)) end
    end
    return dropped, by
end

if type(Events) == "table" and Events.OnTick then
    local startAt, lastCheck = nil, -1e12
    ALifeHealth.tickAdd("ALifeLLMTalk_Tidy", function()
        local now = M.nowMs()
        if startAt == nil then startAt = now end
        if M.tidyPruneStep() then return end -- Stage 9.5: an open book-prune job gets one 200-row slice per tick, nothing else runs
        if now - lastCheck < M.tidyCfg.checkMs or now - startAt < M.tidyCfg.firstDelayMs then return end
        lastCheck = now
        if M.settings.storeTidy == false then return end
        local st = bucket("tidy")
        if hours() - (tonumber(st.h) or -1e9) < M.tidyCfg.everyH then return end
        local ok, e = pcall(M.tidyRun)
        if not ok then M.log("tidy error: " .. tostring(e)); st.h = hours() end
    end)
end
