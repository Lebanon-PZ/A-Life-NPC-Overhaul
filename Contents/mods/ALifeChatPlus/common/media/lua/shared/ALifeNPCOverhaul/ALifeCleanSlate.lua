-- A-Life NPC Overhaul pre-1.0: CLEAN SLATE START (sandbox page "NPC Overhaul: 0. Spawns").
--   Everyone starts the way you do. A-Life's faction loadouts (guns, ammo, armor, bags, medkits, pocket loot, the
--   gear that grows with the days) are not issued: an NPC gets the clothes on their back. Military people still wear
--   their uniform, but no vest, helmet plate or pack. When the world's vanilla Starter Kit is on (SandboxVars.StarterKit,
--   read in media/lua/shared/Items/SpawnItems.lua), they get the same kit you got: school bag on the back, baseball
--   bat, hammer, water bottle, crisps.
--   What they pick up after that is theirs: A-Life's own checkpoint (ShellState) keeps real gear across despawns.
--   Group sizes are a separate thing (ALifeSpawnGroups.lua), not tied to this switch.
-- Hooks (read in ProjectALifeNPCs 42.20): ProfileHydrator.plan (the gear plan, every hydrate), .medicalKitFor
-- (bandages / wipes), .ensurePocketLoot (wallet, pocket things).
-- Traders keep their stock (ensureTraderStock fails the whole hydrate without it). World side only.
require "ALifeNPCOverhaul/AA_Side"

ALifeCleanSlate = ALifeCleanSlate or {}
local C = ALifeCleanSlate
local TAG = "[ALifeCleanSlate]"
C.VERSION = ALifeSide.MOD_VERSION
C.metrics = C.metrics or { plans = 0, guns = 0, stripped = 0, kits = 0 }

-- sandbox key -> default (SandboxVars.ALifeChatPlus.*; read live, nothing copied)
C.DEFAULTS = {
    CleanSlate = false,          -- the switch
    CleanSlateArmor = false,     -- keep the armor in their uniform (vests, helmets)
    CleanSlateBags = false,      -- keep the bag / pack in their uniform
}
C.KIT = { bag = "Base.Bag_Schoolbag", melee = "Base.BaseballBat",
    items = { "Base.Hammer", "Base.WaterBottle", "Base.Crisps" } }

local function PA() return type(ProjectALife) == "table" and ProjectALife or nil end
local function fn(t, k) return type(t) == "table" and type(t[k]) == "function" end
local function log(msg) print(TAG .. " " .. tostring(msg)) end

function C.sv(key)
    local sv = type(SandboxVars) == "table" and SandboxVars.ALifeChatPlus or nil
    local v = type(sv) == "table" and sv[key] or nil
    if v == nil then v = C.DEFAULTS[key] end
    return v
end
function C.on() return C.sv("CleanSlate") == true end
-- the world's vanilla Starter Kit (sandbox "Starter kit")
function C.kitOn() return type(SandboxVars) == "table" and SandboxVars.StarterKit == true end

-- what a piece of clothing is (cached per type): armor = bullet defense > 0 (unverified on 42.21: Clothing method,
-- the same call A-Life's Armor.number makes), bag = an inventory container
C.kinds = C.kinds or {}
function C.kindOf(fullType)
    local k = C.kinds[fullType]
    if k ~= nil then return k end
    k = "cloth"
    if type(instanceItem) == "function" then
        local ok, item = pcall(instanceItem, fullType)
        if ok and item ~= nil then
            local okC, isBag = pcall(function() return item:IsInventoryContainer() end)
            if okC and isBag == true then k = "bag"
            elseif type(item.getBulletDefense) == "function" then
                local okB, d = pcall(item.getBulletDefense, item)
                if okB and (tonumber(d) or 0) > 0 then k = "armor" end
            end
        end
    end
    C.kinds[fullType] = k
    return k
end

-- the plan A-Life built -> the clothes on their back (+ the vanilla kit)
function C.strip(plan)
    if type(plan) ~= "table" then return plan end
    C.metrics.plans = C.metrics.plans + 1
    local w = type(plan.weapons) == "table" and plan.weapons or {}
    if w.primary ~= nil or w.secondary ~= nil then C.metrics.guns = C.metrics.guns + 1 end
    local kit = C.kitOn()
    plan.weapons = { melee = kit and C.KIT.melee or "Base.BareHands" }
    plan.weaponAttachments = {}
    plan.ammo = { primary = 0, secondary = 0 }
    plan.ammoMode = { primary = "rounds", secondary = "rounds" }
    plan.infiniteAmmo = false
    plan.firearmsAuthored = false
    plan.combatReady = false
    plan.extraItems = {}
    if type(plan.drop) == "table" then
        plan.drop.ammo = false
        plan.drop.magazineMax, plan.drop.magazineChance = 0, 0
        plan.drop.armorChance = 0
    end
    local keepArmor, keepBags = C.sv("CleanSlateArmor") == true, C.sv("CleanSlateBags") == true
    local out = {}
    for _, e in ipairs(type(plan.clothing) == "table" and plan.clothing or {}) do
        local t = type(e) == "table" and e.itemType or nil
        local k = type(t) == "string" and t ~= "" and C.kindOf(t) or "cloth"
        if (k == "armor" and not keepArmor) or (k == "bag" and (kit or not keepBags)) then
            C.metrics.stripped = C.metrics.stripped + 1
        else
            out[#out + 1] = e
        end
    end
    if kit then
        out[#out + 1] = { slot = "CleanSlateBack", itemType = C.KIT.bag }
        for _, t in ipairs(C.KIT.items) do plan.extraItems[#plan.extraItems + 1] = { itemType = t, count = 1 } end
        C.metrics.kits = C.metrics.kits + 1
    end
    plan.clothing = out
    return plan
end

function C.hook()
    local pa = PA()
    local H = pa and pa.ProfileHydrator or nil
    if not C.hookedPlan and fn(H, "plan") then
        local orig = H.plan
        H.plan = function(actor, ...)
            local plan, err = orig(actor, ...)
            if plan ~= nil and C.on() then
                local ok, res = pcall(C.strip, plan)
                if ok and type(res) == "table" then plan = res end
            end
            return plan, err
        end
        local kit = H.medicalKitFor
        if type(kit) == "function" then
            H.medicalKitFor = function(...)
                if C.on() then return {} end
                return kit(...)
            end
        end
        local pocket = H.ensurePocketLoot
        if type(pocket) == "function" then
            H.ensurePocketLoot = function(shell, plan, ...)
                if C.on() then return true, 0 end
                return pocket(shell, plan, ...)
            end
        end
        C.hookedPlan = true
    end
    return C.hookedPlan == true
end

function C.ready()
    C.hook()
    print(TAG .. " ready v" .. C.VERSION .. ": clean slate " .. (C.on() and "ON" or "off")
        .. " (starter kit " .. (C.kitOn() and "on" or "off") .. "), gear hook " .. (C.hookedPlan and "on" or "waiting"))
end

-- A-Life's server files load after shared: try now, again when the game starts (SP OnGameStart, server OnServerStarted)
if ALifeSide.world() then
    C.hook()
    ALifeSide.worldEvent("OnGameStart", C.ready)
    ALifeSide.worldEvent("OnServerStarted", C.ready)
end

return C
