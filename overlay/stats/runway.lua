-- Train-wide vital supply runway & engine fuel refill forecast.
local M = {}

local engine_fuel = require 'build.engine_fuel'

local FOOD_RESOURCES = {'fish', 'meat', 'vegetables', 'fruits'}

local function sum_train_resource(resource)
    local total = 0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.storage and b.storage[resource] then
            total = total + b.storage[resource]
        end
    end
    return total
end

function M.compute_snapshot()
    local pop = 0
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then pop = pop + 1 end
    end

    local water = sum_train_resource('water')
    local dirty_water = sum_train_resource('dirty_water')
    local coal = sum_train_resource('coal')
    local logs = sum_train_resource('logs')
    local coins = sum_train_resource('coins')
    local food = 0
    for _, res in ipairs(FOOD_RESOURCES) do
        food = food + sum_train_resource(res)
    end

    -- Calibrated daily per-citizen consumption heuristic (water ~5.5/day, food ~3.5/day).
    local water_days = pop > 0 and (water / (pop * 5.5)) or 99
    local food_days = pop > 0 and (food / (pop * 3.5)) or 99

    -- Engine fuel cycle capacity across builded engines.
    local engine_count = 0
    local coal_per_cycle = 0
    local logs_per_cycle = 0
    local dwater_per_cycle = 0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.p.engine and b.build_state == 'builded' then
            engine_count = engine_count + 1
            local opts = engine_fuel.get_options(b)
            local primary = opts[1] or {}
            coal_per_cycle = coal_per_cycle + (primary.coal or 0)
            dwater_per_cycle = dwater_per_cycle + (primary.dirty_water or 0)
            if opts[2] and opts[2].logs then
                logs_per_cycle = logs_per_cycle + opts[2].logs
            end
        end
    end

    local fuel_cycles = 0
    if engine_count > 0 then
        local coal_cycles = coal_per_cycle > 0 and math.floor(coal / coal_per_cycle) or 0
        local log_cycles = logs_per_cycle > 0 and math.floor(logs / logs_per_cycle) or 0
        local dw_cycles = dwater_per_cycle > 0 and math.floor(dirty_water / dwater_per_cycle) or 99
        fuel_cycles = math.min(coal_cycles + log_cycles, dw_cycles)
    end

    return {
        population = pop,
        water = water,
        water_days = water_days,
        food = food,
        food_days = food_days,
        coal = coal,
        logs = logs,
        dirty_water = dirty_water,
        coins = coins,
        engine_count = engine_count,
        fuel_cycles = fuel_cycles,
    }
end

return M
