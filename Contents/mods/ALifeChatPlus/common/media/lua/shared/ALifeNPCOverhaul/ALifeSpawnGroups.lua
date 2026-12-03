-- A-Life NPC Overhaul pre-1.0: SPAWN GROUPS (sandbox page "NPC Overhaul: 0. Spawns"). On its own, not part of Clean
-- Slate Start. Every setting defaults to A-Life's own behaviour.
--   Group range: SpawnGroupMin / SpawnGroupMax raise a faction's group range (A-Life's default is 4-6; 0 = keep
--   A-Life's). A faction A-Life wrote bigger keeps its bigger numbers. SpawnGroupGrowth adds people to both ends every
--   30 days of the world (groups that lasted have picked up stragglers). Never above A-Life's biggest group (24, or its
--   hostile-NPC limit) and never more than the population budget A-Life hands the spawn.
--   Bigger groups more often: A-Life picks a group size evenly between a faction's group min and max; SpawnBigGroups
--   leans that pick toward the max (0 = A-Life's even spread, 100 = nearly always the biggest). Sizes never leave
--   A-Life's range; the rest is A-Life's own tail of PartyPolicy.choose (multiplier, ceiling, funnel clamp, budget).
--   The lean works the same inside A-Life's small-crew range (1-3): factions A-Life writes as small crews only
--   (spawn.most <= 3, about half of them) only ever roll that range, so the lean is all they get.
--   Loners: A-Life's lone weight x SpawnLonerPct (100 = A-Life's odds, 0 = groups only), only for factions that can
--   spawn groups at all (a small-crew-only faction keeps its odds, or it would never spawn).
-- Hooks (read in ProjectALifeNPCs 42.20, shared/ProjectALife/Records/ALifePartyPolicy.lua): PartyPolicy.config (lone
-- weight), PartyPolicy.choose (size pick). Every spawn path uses them (encounters, offline squads, outposts).
-- World side only.
require "ALifeNPCOverhaul/AA_Side"

ALifeSpawnGroups = ALifeSpawnGroups or {}
local G = ALifeSpawnGroups
local TAG = "[ALifeSpawnGroups]"
G.VERSION = ALifeSide.MOD_VERSION
G.metrics = G.metrics or { leaned = 0 }

-- sandbox key -> default (SandboxVars.ALifeChatPlus.*; read live, nothing copied)
G.DEFAULTS = {
    SpawnBigGroups = 0,     -- how hard the group size pick leans to A-Life's biggest (0 = even, 100 = nearly always)
    SpawnLonerPct = 100,    -- how often a loner spawns instead of a group, x this % of A-Life's odds
    SpawnGroupMin = 0,      -- smallest group (0 = A-Life's own, 4)
    SpawnGroupMax = 0,      -- biggest group (0 = A-Life's own, 6)
    SpawnGroupGrowth = 0,   -- people added to both every 30 days of the world
}

local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end

function G.pct(key, lo, hi)
    local sv = type(SandboxVars) == "table" and SandboxVars.ALifeChatPlus or nil
    local v = tonumber(type(sv) == "table" and sv[key] or nil)
    if v == nil or v ~= v then v = G.DEFAULTS[key] end
    return math.max(lo, math.min(hi, v))
end
function G.lean() return G.pct("SpawnBigGroups", 0, 100) end
function G.loners() return G.pct("SpawnLonerPct", 0, 100) end

-- days since the world began (vanilla GameTime:getWorldAgeHours)
function G.worldDays()
    local h = 0
    pcall(function() h = getGameTime():getWorldAgeHours() end)
    return math.max(0, (tonumber(h) or 0) / 24)
end
function G.growth() return math.floor(G.worldDays() / 30 * G.pct("SpawnGroupGrowth", 0, 10)) end

function G.adjust(cfg)
    if type(cfg) ~= "table" or cfg.mode == "lone" then return cfg end
    if G.loners() ~= 100 then cfg.loneWeight = (tonumber(cfg.loneWeight) or 0) * G.loners() / 100 end
    local setMin, setMax, grow = G.pct("SpawnGroupMin", 0, 24), G.pct("SpawnGroupMax", 0, 24), G.growth()
    if setMin == 0 and setMax == 0 and grow == 0 then return cfg end
    local pp = PA() and PA().PartyPolicy or nil
    local top = fn(pp, "groupCeiling") and tonumber(pp.groupCeiling()) or 24
    local lo = math.max(tonumber(cfg.groupMin) or 4, setMin) + grow
    local hi = math.max(tonumber(cfg.groupMax) or lo, setMax) + grow
    cfg.groupMin = math.max(1, math.min(top, lo))
    cfg.groupMax = math.max(cfg.groupMin, math.min(top, hi))
    return cfg
end

function G.skew(v)
    local k = 1 + G.lean() / 100 * 5
    return 1 - (1 - math.max(0, math.min(0.999999999, v))) ^ k
end
function G.groupSize(pp, faction, roll, multiplier, available, size, kind)
    local cfg = pp.config(faction)
    local lone = kind == "lone"
    local lo, hi = tonumber(lone and cfg.loneMin or cfg.groupMin), tonumber(lone and cfg.loneMax or cfg.groupMax)
    if lo == nil or hi == nil or hi <= lo then return size end
    local v = nil
    if type(roll) == "function" then v = tonumber(roll()) end
    if v == nil and type(ZombRand) == "function" then v = ZombRand(1000000) / 1000000 end
    if v == nil then return size end
    local pick = lo + math.floor(G.skew(v) * (hi - lo + 1))
    multiplier = math.max(0.25, math.min(8, tonumber(multiplier) or 1))
    local ceiling = lone and tonumber(pp.bounds and pp.bounds.loneCeiling) or pp.groupCeiling()
    pick = math.max(lo, math.min(ceiling or hi, math.floor(pick * multiplier + 0.5)))
    if fn(pp, "funnelClamp") then pick = pp.funnelClamp(faction, pick) end
    local budget = tonumber(available)
    if budget == nil or budget ~= budget then budget = pp.groupCeiling() end
    budget = math.floor(math.max(0, math.min(400, budget)))
    G.metrics.leaned = G.metrics.leaned + 1
    return math.min(pick, budget)
end

function G.hook()
    if G.hooked then return true end
    local pp = PA() and PA().PartyPolicy or nil
    if not (fn(pp, "config") and fn(pp, "choose") and fn(pp, "groupCeiling")) then return false end
    local origC = pp.config
    pp.config = function(faction, ...)
        local cfg = origC(faction, ...)
        local ok, res = pcall(G.adjust, cfg)
        if ok and type(res) == "table" then cfg = res end
        return cfg
    end
    local origChoose = pp.choose
    pp.choose = function(faction, roll, multiplier, available, ...)
        local size, kind = origChoose(faction, roll, multiplier, available, ...)
        if (kind == "group" or kind == "lone") and (tonumber(size) or 0) > 0 and G.lean() > 0 then
            local ok, res = pcall(G.groupSize, pp, faction, roll, multiplier, available, size, kind)
            if ok and tonumber(res) then size = res end
        end
        return size, kind
    end
    G.hooked = true
    return true
end

function G.ready()
    G.hook()
    local function n(k) local v = G.pct(k, 0, 24); return v == 0 and "A-Life's" or tostring(v) end
    print(TAG .. " ready v" .. G.VERSION .. ": groups " .. n("SpawnGroupMin") .. " to " .. n("SpawnGroupMax")
        .. ", +" .. G.pct("SpawnGroupGrowth", 0, 10) .. " every 30 days, lean to bigger groups " .. G.lean()
        .. ", loners " .. G.loners() .. " pct of A-Life's odds, hook " .. (G.hooked and "on" or "waiting"))
end

if ALifeSide.world() then
    G.hook()
    ALifeSide.worldEvent("OnGameStart", G.ready)
    ALifeSide.worldEvent("OnServerStarted", G.ready)
end

return G
