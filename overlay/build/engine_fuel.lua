-- Engine fuel options. `engine.fuel` is the primary fuel map
-- (resource -> amount, consumed atomically to refill
-- `engine.engine_time`). `engine.fuel_alternatives` is an optional
-- array of additional fuel maps that buy the same `engine_time`;
-- the engine uses the first option fully stocked in its storage.
-- Pure helpers, no requires: safe to use from build, task
-- generation, stats, and UI code without cycles.
local M = {}

-- Accepts either a placed building (b.p.engine) or a prototype
-- definition table (b.engine), as used by the build card.
function M.get_options(b)
    local engine = b and (b.p and b.p.engine or b.engine)
    if not engine then return {} end
    local options = {}
    if type(engine.fuel) == 'table' and next(engine.fuel) then
        options[#options + 1] = engine.fuel
    end
    if type(engine.fuel_alternatives) == 'table' then
        for _, alternative in ipairs(engine.fuel_alternatives) do
            if type(alternative) == 'table' and next(alternative) then
                options[#options + 1] = alternative
            end
        end
    end
    return options
end

-- resource -> largest amount required by any fuel option. Used for
-- storage caps, delivery-task signatures, and fuel-type inventories.
function M.get_union(b)
    local union = {}
    for _, fuel in ipairs(M.get_options(b)) do
        for resource, amount in pairs(fuel) do
            if type(amount) == 'number' and (union[resource] == nil or amount > union[resource]) then
                union[resource] = amount
            end
        end
    end
    return union
end

function M.is_stocked(b, fuel)
    if not b or not b.storage or type(fuel) ~= 'table' then return false end
    for resource, value in pairs(fuel) do
        if not b.storage[resource] or b.storage[resource] < value then
            return false
        end
    end
    return true
end

-- First fully stocked fuel option, primary preferred.
function M.find_stocked(b)
    for _, fuel in ipairs(M.get_options(b)) do
        if M.is_stocked(b, fuel) then
            return fuel
        end
    end
    return nil
end

local function has_train_supply(resource)
    if type(S) ~= 'table' then return false end
    for _, building in pairs(S.buildings or {}) do
        if building and building.storage and (building.storage[resource] or 0) > 0 then
            return true
        end
    end
    for _, item in pairs(S.items or {}) do
        if item and item.storage and (item.storage[resource] or 0) > 0 then
            return true
        end
    end
    return false
end

-- Choose which fuel map haulers should deliver to `b`.
-- Avoids hoarding alternative fuel (e.g. 500 logs) inside an engine
-- that is already supplied with primary fuel (coal):
--   1. If an option is already fully stocked, keep requesting it.
--   2. Otherwise pick the first option (primary preferred) whose
--      exclusive resources exist somewhere on the train.
--   3. If no option has any exclusive supply yet, request the union
--      so whichever fuel the player obtains first gets delivered.
function M.get_delivery_fuel(b)
    local options = M.get_options(b)
    if #options <= 1 then
        return options[1] or {}
    end

    local stocked = M.find_stocked(b)
    if stocked then
        return stocked
    end

    -- Resources that appear in every option (e.g. dirty_water) don't
    -- distinguish between primary and alternative fuels.
    local shared = {}
    for resource in pairs(options[1]) do
        local in_all = true
        for i = 2, #options do
            if not options[i][resource] then
                in_all = false
                break
            end
        end
        if in_all then
            shared[resource] = true
        end
    end

    for _, fuel in ipairs(options) do
        local has_exclusive = false
        local all_exclusive_available = true
        for resource in pairs(fuel) do
            if not shared[resource] then
                has_exclusive = true
                if not has_train_supply(resource) then
                    all_exclusive_available = false
                    break
                end
            end
        end
        if has_exclusive and all_exclusive_available then
            return fuel
        end
    end

    return M.get_union(b)
end

return M
