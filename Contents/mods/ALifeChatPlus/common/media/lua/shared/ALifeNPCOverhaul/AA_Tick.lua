-- A-Life NPC Overhaul: TICK GOVERNOR. A-Life Talk had ~55 separate OnTick hooks (hundreds of Lua calls a second).
-- They now share ONE hook that runs them round-robin under a small time budget per frame. Most of them already only
-- act every N ticks, so the only effect is that background talk / mood / social checks happen a little less often.
ALifeTick = ALifeTick or { list = {}, idx = 0, budgetMs = 2, minPerTick = 3, maxPerTick = 12 }
local T = ALifeTick
local function now() return type(getTimestampMs) == "function" and getTimestampMs() or 0 end

function T.add(fn)
    if type(fn) ~= "function" then return end
    for _, f in ipairs(T.list) do if f == fn then return end end
    T.list[#T.list + 1] = fn
end

function T.remove(fn)
    for i = #T.list, 1, -1 do if T.list[i] == fn then table.remove(T.list, i) end end
end

-- audit M11: failures are counted per handler. Each handler's first error is logged with its name; one that fails
-- maxFails times in a row is switched off for the session (a success in between resets the count).
T.maxFails = T.maxFails or 5
T.fails = T.fails or setmetatable({}, { __mode = "k" })
T.logged = T.logged or setmetatable({}, { __mode = "k" })
local function nameOf(f)
    local H = ALifeHealth
    local l = type(H) == "table" and type(H.labelOf) == "table" and H.labelOf[f] or nil
    return l and tostring(l) or "unnamed"
end
local function fail(f, e)
    local c = (T.fails[f] or 0) + 1
    T.fails[f] = c
    if not T.logged[f] then T.logged[f] = true; print("[ALifeNPCOverhaul] tick handler error (" .. nameOf(f) .. "): " .. tostring(e)) end
    if c >= T.maxFails then
        T.remove(f)
        T.fails[f] = nil
        print("[ALifeNPCOverhaul] tick handler " .. nameOf(f) .. " failed " .. c .. " times in a row, off for this session: " .. tostring(e))
    end
end

local function run()
    local n = #T.list
    if n == 0 then return end
    local start, done = now(), 0
    while done < n and done < T.maxPerTick do
        T.idx = T.idx % n + 1
        local f = T.list[T.idx]
        if f then
            local ok, e = pcall(f)
            if not ok then
                fail(f, e)
            elseif T.fails[f] then
                T.fails[f] = nil
            end
        end
        done = done + 1
        n = #T.list
        if done >= T.minPerTick and now() - start >= T.budgetMs then break end
    end
end

if not T.__hooked and Events and Events.OnTick then
    T.__hooked = true
    if type(ALifeHealth) == "table" then ALifeHealth.add(Events.OnTick, "background ticks (all)", run) else Events.OnTick.Add(run) end
end
