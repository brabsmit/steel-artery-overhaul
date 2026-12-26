local M = {}

local warehouse = require 'build.uniq.warehouse'
local weight = require 'train.weight'
local generated_names = require 'locale.generated_names'

-- Base prices in coins per unit, before region/size factors.
local BASE_PRICES = {
    iron_ore = 2,
    copper_ore = 2,
    gold_ore = 6,
    coal = 2,
    logs = 1,
    clay = 1,
    iron_ingots = 4,
    iron_plates = 6,
    iron_parts = 8,
    copper_parts = 6,
    planks = 2,
    glass = 6,
    ceramic = 4,
    water = 1,
    fish = 3,
    meat = 4,
    vegetables = 3,
    fruits = 3,
    gears = 10,
    furniture = 8,
}

-- Ordered list of 20 tradable core resources for the trade panel.
M.TRADE_RESOURCES = {
    'iron_ore', 'copper_ore', 'gold_ore', 'coal', 'logs', 'clay',
    'iron_ingots', 'iron_plates', 'iron_parts', 'copper_parts', 'planks',
    'glass', 'ceramic', 'water', 'fish', 'meat', 'vegetables',
    'fruits', 'gears', 'furniture',
}

function M.is_unlocked()
    local ok, research = pcall(require, 'build.uniq.research')
    return ok and research.is_unlocked('city_trade') == true
end

function M.is_at_city()
    return S.at_city ~= nil and S.train_state == 'stop' and (S.train_speed or 0) == 0
end

-- Check whether the train is stopped at a specific map city cell.
function M.is_at_this_city(cell)
    if not M.is_at_city() then
        return false
    end
    if not cell or not cell.city then
        return false
    end
    if S.at_city.cx ~= nil and S.at_city.cy ~= nil then
        return cell.cx == S.at_city.cx and cell.cy == S.at_city.cy
    end
    local cell_name = generated_names.get_city_name(cell.city, cell.region)
    return cell_name == S.at_city.name and cell.region == S.at_city.region
end

-- Abundance weight for a resource in a region's resource table:
-- the third tuple element ({min, max, weight}) when present,
-- 0.5 for plain-number entries (water/fish style), 0 when absent.
function M.get_region_weight(region, resource)
    local region_data = D and D.region_resource_data and D.region_resource_data[region]
    local resources = region_data and region_data.resources
    local entry = resources and resources[resource]
    if type(entry) == 'table' and type(entry[3]) == 'number' then
        return entry[3]
    end
    if entry ~= nil then
        return 0.5
    end
    return 0
end

function M.get_price_tier(resource, region)
    local weight = M.get_region_weight(region, resource)
    if weight >= 0.45 then
        return 'cheap'
    elseif weight <= 0.15 then
        return 'high'
    end
    return 'fair'
end

M.DEPOT_COST = 800

function M.get_city_key(city_or_cell)
    local src = city_or_cell or (S and S.at_city)
    if not src then return nil end
    if src.cx ~= nil and src.cy ~= nil then
        return string.format('%d_%d', math.floor(src.cx), math.floor(src.cy))
    end
    return tostring(src.name or '') .. ':' .. tostring(src.region or '')
end

function M.has_depot(city_or_cell)
    local key = M.get_city_key(city_or_cell)
    if not key or not S or type(S.city_depots) ~= 'table' then
        return false
    end
    return S.city_depots[key] == true
end

local function compute_side_multipliers(has_depot, city_or_cell)
    local gov_ok, governance = pcall(require, 'train.governance')
    local edict_buy_mult = (gov_ok and governance and governance.get_trade_buy_multiplier)
        and governance.get_trade_buy_multiplier() or 1.0
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local rep_buy_mult = (rep_ok and reputation and reputation.get_buy_multiplier)
        and reputation.get_buy_multiplier() or 1.0
    local rep_sell_mult = (rep_ok and reputation and reputation.get_sell_multiplier)
        and reputation.get_sell_multiplier() or 1.0
    local orig_ok, origins = pcall(require, 'train.origins')
    local orig_buy_mult = (orig_ok and origins and origins.get_buy_multiplier)
        and origins.get_buy_multiplier() or 1.0
    local orig_sell_bonus = (orig_ok and origins and origins.get_sell_bonus)
        and origins.get_sell_bonus() or 0
    local depot_buy_extra, depot_sell_extra = 1.0, 1.0
    if has_depot then
        local ch_ok, charters = pcall(require, 'train.charters')
        local dinfo = ch_ok and charters and charters.get_depot_tier_info and charters.get_depot_tier_info(city_or_cell)
        if dinfo then
            depot_buy_extra = dinfo.extra_buy_mult or 1.0
            depot_sell_extra = dinfo.extra_sell_mult or 1.0
        end
    end
    -- Keep buy discounts floored at 0.85 and sell bonuses capped at 0.82 so
    -- stacking buy perks or upgrading depots NEVER lowers sell prices and a
    -- structural spread (buy > sell) always holds without collapsing margins.
    local crisis_buy_mult = 1.0
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_active_crisis_buy_multiplier then
        crisis_buy_mult = wonder.get_active_crisis_buy_multiplier()
    end
    local raw_buy_mult = (has_depot and 0.90 or 1.0) * depot_buy_extra * edict_buy_mult * rep_buy_mult * orig_buy_mult * crisis_buy_mult
    local buy_mult = math.max(0.85, raw_buy_mult)

    local sell_mult = (has_depot and 0.74 or 0.68) * depot_sell_extra * (1.0 + orig_sell_bonus)
    local emp_ok, empire = pcall(require, 'train.empire')
    if emp_ok and empire and empire.get_bazaar_sell_multiplier then
        sell_mult = sell_mult * empire.get_bazaar_sell_multiplier()
    end
    sell_mult = sell_mult * rep_sell_mult
    sell_mult = math.min(0.82, sell_mult)
    return buy_mult, sell_mult
end

local function compute_region_factor(resource, region, size)
    local weight_val = M.get_region_weight(region, resource)
    local factor = math.clamp(1 + (0.3 - weight_val) * 2, 0.6, 1.8)
    if size == 'capital' then
        factor = factor * 0.9
    elseif size ~= 'large' then
        factor = factor * 1.1
    end
    return factor
end

function M.get_price(resource, region, size, side, city_or_cell)
    local base = BASE_PRICES[resource] or 0
    if base <= 0 then
        return 0
    end
    local factor = compute_region_factor(resource, region, size)
    local has_depot = city_or_cell ~= false and M.has_depot(city_or_cell)
    local mkt_ok, market = pcall(require, 'train.market')
    local city_key = city_or_cell ~= false and M.get_city_key(city_or_cell) or nil
    local mkt_mult = (mkt_ok and market and market.get_price_multiplier)
        and market.get_price_multiplier(city_key, resource) or 1.0
    local buy_mult, sell_mult = compute_side_multipliers(has_depot, city_or_cell)
    local buy_price = math.max(1, math.floor(base * factor * mkt_mult * buy_mult + 0.5))
    if side == 'sell' then
        local raw_sell = math.max(1, math.floor(base * factor * mkt_mult * sell_mult))
        return math.min(raw_sell, math.max(1, buy_price - (buy_price > 1 and 1 or 0)))
    end
    return buy_price
end

-- Exact total coin quote for buying or selling `amount` units along the city's
-- local supply/demand pressure curve. Used by buy(), sell(), max-qty helpers,
-- and Trade tab buttons so quoted and executed totals always match and bulk
-- same-city pump-and-dump is mathematically unprofitable.
function M.quote_order(resource, region, size, side, amount, city_or_cell)
    amount = math.floor(tonumber(amount) or 0)
    local base = BASE_PRICES[resource] or 0
    if amount <= 0 or base <= 0 then return 0 end
    local factor = compute_region_factor(resource, region, size)
    local has_depot = city_or_cell ~= false and M.has_depot(city_or_cell)
    local mkt_ok, market = pcall(require, 'train.market')
    local city_key = city_or_cell ~= false and M.get_city_key(city_or_cell) or nil
    local delta = side == 'sell' and -amount or amount
    local avg_mkt_mult = (mkt_ok and market and market.get_order_average_multiplier)
        and market.get_order_average_multiplier(city_key, resource, delta) or 1.0
    local buy_mult, sell_mult = compute_side_multipliers(has_depot, city_or_cell)
    local mid_total = amount * base * factor * avg_mkt_mult
    if side == 'sell' then
        local buy_equiv = math.max(amount, math.ceil(mid_total * buy_mult))
        local raw_sell = math.max(1, math.floor(mid_total * sell_mult))
        return math.min(raw_sell, math.max(1, buy_equiv - (buy_equiv > 1 and 1 or 0)))
    end
    return math.max(amount, math.ceil(mid_total * buy_mult))
end

local function get_warehouse_resource_capacity(b, resource)
    if not warehouse.is_warehouse(b) then return 0 end
    local slot_count = warehouse.get_resource_slot_count(b, resource)
    local slot_cap = (b.p and b.p.max_storage_resourses) or 0
    return slot_count * slot_cap
end

local function list_warehouses_with_resource(resource)
    local result = {}
    for _, b in pairs(S.buildings or {}) do
        if b.build_state == 'builded' and warehouse.is_warehouse(b) and warehouse.has_storage_type(b, resource) then
            result[#result + 1] = b
        end
    end
    table.sort(result, function(a, b) return (a.id or 0) < (b.id or 0) end)
    return result
end

function M.find_coins_warehouse()
    local best, best_coins = nil, -1
    for _, b in ipairs(list_warehouses_with_resource('coins')) do
        local coins = (b.storage and b.storage.coins) or 0
        if coins > best_coins then
            best, best_coins = b, coins
        end
    end
    return best
end

function M.get_total_coins()
    local total = 0
    for _, b in ipairs(list_warehouses_with_resource('coins')) do
        total = total + ((b.storage and b.storage.coins) or 0)
    end
    return total
end

function M.get_warehouse_stock(resource)
    local total = 0
    for _, b in ipairs(list_warehouses_with_resource(resource)) do
        total = total + warehouse.get_outgoing_amount(b, resource)
    end
    return total
end

local function touch(b)
    local ok, dirty = pcall(require, 'build.task_generation_dirty')
    if ok and dirty and dirty.touch_storage then
        dirty.touch_storage(b, 'trade')
    end
end

-- Plan how `amount` of `resource` fits across existing matching warehouses
-- plus free slots on other warehouses, without mutating state until committed.
local function plan_buy_targets(resource, amount)
    local plan = {}
    local remaining = amount
    local has_matching_warehouse = false

    for _, b in ipairs(list_warehouses_with_resource(resource)) do
        has_matching_warehouse = true
        if remaining <= 0 then break end
        local cap = get_warehouse_resource_capacity(b, resource)
        local stored = (b.storage and b.storage[resource]) or 0
        local room = math.max(0, cap - stored)
        if room > 0 then
            local take = math.min(room, remaining)
            plan[#plan + 1] = { b = b, amount = take, assign_slots = 0 }
            remaining = remaining - take
        end
    end

    if remaining > 0 then
        local candidates = {}
        for _, b in pairs(S.buildings or {}) do
            if b.build_state == 'builded' and warehouse.is_warehouse(b) and warehouse.has_free_slot(b) then
                candidates[#candidates + 1] = b
            end
        end
        table.sort(candidates, function(a, b) return (a.id or 0) < (b.id or 0) end)

        for _, b in ipairs(candidates) do
            if remaining <= 0 then break end
            local slot_cap = (b.p and b.p.max_storage_resourses) or 0
            if slot_cap > 0 then
                local free_slots = math.max(0, warehouse.get_slot_count(b) - warehouse.get_used_slot_count(b))
                local room = free_slots * slot_cap
                if room > 0 then
                    local take = math.min(room, remaining)
                    local needed_slots = math.ceil(take / slot_cap)
                    plan[#plan + 1] = { b = b, amount = take, assign_slots = needed_slots }
                    remaining = remaining - take
                end
            end
        end
    end

    if remaining > 0 then
        if has_matching_warehouse then
            return nil, 'trade_no_capacity'
        end
        return nil, 'trade_no_warehouse'
    end
    return plan, nil
end

local function check_gates(resource)
    if not M.is_unlocked() then
        return false, 'trade_research_required'
    end
    if not M.is_at_city() then
        return false, 'trade_not_at_city'
    end
    if not BASE_PRICES[resource] or BASE_PRICES[resource] <= 0 then
        return false, 'trade_not_tradable'
    end
    return true
end

function M.buy(resource, amount)
    local ok, err = check_gates(resource)
    if not ok then return false, err end
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return false, 'trade_bad_amount' end

    local coins_warehouses = list_warehouses_with_resource('coins')
    if #coins_warehouses == 0 then return false, 'trade_no_coins' end

    local total = M.quote_order(resource, S.at_city.region, S.at_city.size, 'buy', amount)
    if M.get_total_coins() < total then
        return false, 'trade_not_enough_coins'
    end

    local plan, target_err = plan_buy_targets(resource, amount)
    if not plan then return false, target_err end

    local remaining = total
    for _, cw in ipairs(coins_warehouses) do
        if remaining <= 0 then break end
        local avail = (cw.storage and cw.storage.coins) or 0
        if avail > 0 then
            local take = math.min(avail, remaining)
            cw.storage.coins = avail - take
            remaining = remaining - take
            weight.change('coins', take, 'remove', 'resources')
            touch(cw)
        end
    end

    for _, entry in ipairs(plan) do
        local target = entry.b
        if entry.assign_slots and entry.assign_slots > 0 then
            local slots = warehouse.get_storage_slots(target)
            local max_slots = warehouse.get_slot_count(target)
            local assigned = 0
            for slot = 1, max_slots do
                if assigned >= entry.assign_slots then break end
                if not slots[slot] then
                    if warehouse.set_storage_type(target, resource, slot) then
                        assigned = assigned + 1
                    end
                end
            end
        end
        target.storage = target.storage or {}
        target.storage[resource] = (target.storage[resource] or 0) + entry.amount
        weight.change(resource, entry.amount, 'add', 'resources')
        touch(target)
    end
    local mkt_ok, market = pcall(require, 'train.market')
    if mkt_ok and market and market.record_trade then
        market.record_trade(M.get_city_key(S.at_city), resource, amount)
    end
    return true
end

function M.sell(resource, amount)
    local ok, err = check_gates(resource)
    if not ok then return false, err end
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return false, 'trade_bad_amount' end

    local coins_warehouses = list_warehouses_with_resource('coins')
    if #coins_warehouses == 0 then return false, 'trade_no_coins' end

    local source_warehouses = list_warehouses_with_resource(resource)
    if M.get_warehouse_stock(resource) < amount then
        return false, 'trade_not_enough_stock'
    end

    local proceeds = M.quote_order(resource, S.at_city.region, S.at_city.size, 'sell', amount)

    -- Ensure coins warehouses have enough free slot capacity so
    -- proceeds are never silently trimmed on the next warehouse sync.
    local free_coin_space = 0
    for _, cw in ipairs(coins_warehouses) do
        local cap = get_warehouse_resource_capacity(cw, 'coins')
        local stored = (cw.storage and cw.storage.coins) or 0
        free_coin_space = free_coin_space + math.max(0, cap - stored)
    end
    if free_coin_space < proceeds then
        return false, 'trade_coins_full'
    end

    local remaining_goods = amount
    for _, sw in ipairs(source_warehouses) do
        if remaining_goods <= 0 then break end
        local avail = warehouse.get_outgoing_amount(sw, resource)
        if avail > 0 then
            local take = math.min(avail, remaining_goods)
            -- warehouse.consume_resource_amount already updates train weight.
            local removed = warehouse.consume_resource_amount(sw, resource, take)
            if removed > 0 then
                remaining_goods = remaining_goods - removed
                touch(sw)
            end
        end
    end

    local remaining_coins = proceeds
    for _, cw in ipairs(coins_warehouses) do
        if remaining_coins <= 0 then break end
        local cap = get_warehouse_resource_capacity(cw, 'coins')
        local stored = (cw.storage and cw.storage.coins) or 0
        local room = math.max(0, cap - stored)
        if room > 0 then
            local add = math.min(room, remaining_coins)
            cw.storage.coins = stored + add
            remaining_coins = remaining_coins - add
            weight.change('coins', add, 'add', 'resources')
            touch(cw)
        end
    end
    local mkt_ok, market = pcall(require, 'train.market')
    if mkt_ok and market and market.record_trade then
        market.record_trade(M.get_city_key(S.at_city), resource, -amount)
    end
    return true
end

function M.get_free_coins_capacity()
    local free = 0
    for _, cw in ipairs(list_warehouses_with_resource('coins')) do
        local cap = get_warehouse_resource_capacity(cw, 'coins')
        local stored = (cw.storage and cw.storage.coins) or 0
        free = free + math.max(0, cap - stored)
    end
    return free
end

function M.get_max_buy(resource)
    if not M.is_unlocked() or not M.is_at_city() then return 0 end
    local coins = M.get_total_coins()
    if coins <= 0 then return 0 end
    local total_room = 0
    for _, b in ipairs(list_warehouses_with_resource(resource)) do
        local room = math.max(0, get_warehouse_resource_capacity(b, resource) - ((b.storage and b.storage[resource]) or 0))
        total_room = total_room + room
    end
    for _, b in pairs(S.buildings or {}) do
        if b.build_state == 'builded' and warehouse.is_warehouse(b) and warehouse.has_free_slot(b) then
            local slot_cap = (b.p and b.p.max_storage_resourses) or 0
            local free_slots = math.max(0, warehouse.get_slot_count(b) - warehouse.get_used_slot_count(b))
            total_room = total_room + free_slots * slot_cap
        end
    end
    if total_room <= 0 then return 0 end
    local lo, hi = 0, total_room
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if M.quote_order(resource, S.at_city.region, S.at_city.size, 'buy', mid) <= coins then
            lo = mid
        else
            hi = mid - 1
        end
    end
    return lo
end

function M.get_max_sell(resource)
    if not M.is_unlocked() or not M.is_at_city() then return 0 end
    local stock = M.get_warehouse_stock(resource)
    local free_coins = M.get_free_coins_capacity()
    if stock <= 0 or free_coins <= 0 then return 0 end
    local lo, hi = 0, stock
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if M.quote_order(resource, S.at_city.region, S.at_city.size, 'sell', mid) <= free_coins then
            lo = mid
        else
            hi = mid - 1
        end
    end
    return lo
end

function M.debit_coins(amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return true end
    if M.get_total_coins() < amount then return false end
    local remaining = amount
    for _, cw in ipairs(list_warehouses_with_resource('coins')) do
        if remaining <= 0 then break end
        local avail = (cw.storage and cw.storage.coins) or 0
        if avail > 0 then
            local take = math.min(avail, remaining)
            cw.storage.coins = avail - take
            remaining = remaining - take
            weight.change('coins', take, 'remove', 'resources')
            touch(cw)
        end
    end
    return remaining == 0
end

function M.credit_coins_partial(amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return 0 end
    local remaining = amount
    for _, cw in ipairs(list_warehouses_with_resource('coins')) do
        if remaining <= 0 then break end
        local cap = get_warehouse_resource_capacity(cw, 'coins')
        local stored = (cw.storage and cw.storage.coins) or 0
        local room = math.max(0, cap - stored)
        if room > 0 then
            local add = math.min(room, remaining)
            cw.storage.coins = stored + add
            remaining = remaining - add
            weight.change('coins', add, 'add', 'resources')
            touch(cw)
        end
    end
    return amount - remaining
end

function M.credit_coins(amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return true end
    if M.get_free_coins_capacity() < amount then return false end
    return M.credit_coins_partial(amount) == amount
end

function M.debit_warehouse_stock(resource, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return true end
    if M.get_warehouse_stock(resource) < amount then return false end
    local remaining = amount
    for _, sw in ipairs(list_warehouses_with_resource(resource)) do
        if remaining <= 0 then break end
        local avail = warehouse.get_outgoing_amount(sw, resource)
        if avail > 0 then
            local take = math.min(avail, remaining)
            -- warehouse.consume_resource_amount already updates train weight.
            local removed = warehouse.consume_resource_amount(sw, resource, take)
            if removed > 0 then
                remaining = remaining - removed
                touch(sw)
            end
        end
    end
    return remaining == 0
end

function M.get_recruit_cost(race, size, city_or_cell)
    local base = 120
    if size == 'capital' then
        base = 100
    elseif size ~= 'large' then
        base = 140
    end
    if city_or_cell ~= false and M.has_depot(city_or_cell) then
        base = math.floor(base * 0.5)
    end
    return base
end

local function find_spawn_tile()
    local delivery = require 'train.delivery'
    return delivery.find_safe_drop_tile()
end

function M.recruit(race)
    if not M.is_at_city() then
        return false, 'trade_not_at_city'
    end
    local valid_races = {human = true, elf = true, orc = true}
    if not valid_races[race] then
        return false, 'trade_bad_race'
    end
    local coins_warehouses = list_warehouses_with_resource('coins')
    if #coins_warehouses == 0 then
        return false, 'trade_no_coins'
    end
    local cost = M.get_recruit_cost(race, S.at_city.size)
    if M.get_total_coins() < cost then
        return false, 'trade_not_enough_coins'
    end
    local AGENTS = require 'agents.AGENTS'
    local proto = AGENTS.get_prototype(race)
    if not proto then
        return false, 'trade_bad_race'
    end
    local tx, ty = find_spawn_tile()
    local agent = AGENTS.create(proto, tx, ty)
    if not agent then
        return false, 'trade_recruit_failed'
    end
    M.debit_coins(cost)
    return true, agent
end

function M.get_depot_cost()
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local mult = (rep_ok and reputation and reputation.get_depot_cost_multiplier)
        and reputation.get_depot_cost_multiplier() or 1.0
    return math.max(100, math.floor(M.DEPOT_COST * mult + 0.5))
end

-- Build a permanent Rail Depot at the city the train is currently stopped at.
function M.build_depot()
    if not M.is_at_city() then return false, 'trade_not_at_city' end
    local key = M.get_city_key(S.at_city)
    if not key then return false, 'trade_not_at_city' end
    S.city_depots = S.city_depots or {}
    if S.city_depots[key] then return false, 'depot_already_built' end
    if #list_warehouses_with_resource('coins') == 0 then return false, 'trade_no_coins' end
    local cost = M.get_depot_cost()
    if M.get_total_coins() < cost then return false, 'trade_not_enough_coins' end
    M.debit_coins(cost)
    S.city_depots[key] = true
    if NOTIFY and LI and LI.depot_built_notify then
        NOTIFY.new(string.format(LI.depot_built_notify, tostring(S.at_city.name or '')), 'info')
    end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle('Established permanent Rail Depot in ' .. tostring(S.at_city.name or ''))
    end
    return true
end

local function top_up_resource(resource, amount)
    local remaining = amount
    -- Prefer builded engines first, then warehouses holding a slot.
    for _, b in pairs(S.buildings or {}) do
        if remaining <= 0 then break end
        if b.build_state == 'builded' and b.p and b.p.engine and b.max_storage and b.max_storage[resource] then
            local stored = (b.storage and b.storage[resource]) or 0
            local room = math.max(0, b.max_storage[resource] - stored)
            if room > 0 then
                local add = math.min(room, remaining)
                b.storage[resource] = stored + add
                remaining = remaining - add
                weight.change(resource, add, 'add', 'resources')
                touch(b)
            end
        end
    end
    for _, b in ipairs(list_warehouses_with_resource(resource)) do
        if remaining <= 0 then break end
        local cap = get_warehouse_resource_capacity(b, resource)
        local stored = (b.storage and b.storage[resource]) or 0
        local room = math.max(0, cap - stored)
        if room > 0 then
            local add = math.min(room, remaining)
            b.storage[resource] = stored + add
            remaining = remaining - add
            weight.change(resource, add, 'add', 'resources')
            touch(b)
        end
    end
    return amount - remaining
end

function M.apply_depot_arrival_bonus()
    if not M.is_at_city() or not M.has_depot(S.at_city) then return 0, 0 end
    local key = M.get_city_key(S.at_city)
    local km = tonumber(S and S.distance_all_time_km) or 0
    if S.last_depot_refuel and S.last_depot_refuel.city_key == key and (km - (S.last_depot_refuel.km or 0)) < 10 then
        return 0, 0
    end
    S.last_depot_refuel = {city_key = key, km = km}
    local gov_ok, governance = pcall(require, 'train.governance')
    local extra_coal = (gov_ok and governance and governance.is_edict_active('merchant_charter')) and 50 or 0
    local coal_added = top_up_resource('coal', 100 + extra_coal)
    local water_added = top_up_resource('dirty_water', 250)
    if (coal_added > 0 or water_added > 0) and NOTIFY and LI and LI.depot_refuel_notify then
        NOTIFY.new(string.format(LI.depot_refuel_notify,
            tostring(S.at_city.name or ''), coal_added, water_added), 'info')
    end
    return coal_added, water_added
end

-- Standing auto-trade rules executed automatically on city arrival.
function M.get_auto_rule(resource)
    if not S or type(S.auto_trade_rules) ~= 'table' then return nil end
    return S.auto_trade_rules[resource]
end

function M.set_auto_rule(resource, buy_below, sell_above)
    S.auto_trade_rules = S.auto_trade_rules or {}
    if not buy_below and not sell_above then
        S.auto_trade_rules[resource] = nil
        return
    end
    S.auto_trade_rules[resource] = {
        buy_below = buy_below and math.max(1, math.floor(buy_below)) or nil,
        sell_above = sell_above and math.max(1, math.floor(sell_above)) or nil,
    }
end

function M.cycle_auto_rule(resource)
    local r = M.get_auto_rule(resource)
    if not r then
        M.set_auto_rule(resource, 200, nil)
    elseif r.buy_below and not r.sell_above then
        M.set_auto_rule(resource, nil, 400)
    elseif not r.buy_below and r.sell_above then
        M.set_auto_rule(resource, 200, 400)
    else
        M.set_auto_rule(resource, nil, nil)
    end
    return M.get_auto_rule(resource)
end

function M.run_auto_trade()
    if not M.is_unlocked() or not M.is_at_city() then return {} end
    if S.auto_trade_enabled == false then return {} end
    local rules = S.auto_trade_rules
    if type(rules) ~= 'table' or not next(rules) then return {} end

    local log = {}
    -- Sell excess first (frees capacity and earns coins for buys).
    for _, res in ipairs(M.TRADE_RESOURCES) do
        local rule = rules[res]
        if rule and rule.sell_above then
            local stock = M.get_warehouse_stock(res)
            if stock > rule.sell_above then
                local want = stock - rule.sell_above
                local qty = math.min(want, M.get_max_sell(res))
                if qty > 0 and M.sell(res, qty) then
                    log[#log + 1] = string.format('sold %d %s', qty, res)
                end
            end
        end
    end
    -- Buy deficits up to buy_below (preserving a 200c treasury safety reserve).
    local AUTO_BUY_RESERVE = 200
    for _, res in ipairs(M.TRADE_RESOURCES) do
        local rule = rules[res]
        if rule and rule.buy_below then
            local stock = M.get_warehouse_stock(res)
            if stock < rule.buy_below then
                local want = rule.buy_below - stock
                local qty = math.min(want, M.get_max_buy(res))
                while qty > 0 and (M.get_total_coins() - M.quote_order(res, S.at_city.region, S.at_city.size, 'buy', qty)) < AUTO_BUY_RESERVE do
                    qty = math.floor(qty * 0.5)
                end
                if qty > 0 and M.buy(res, qty) then
                    log[#log + 1] = string.format('bought %d %s', qty, res)
                end
            end
        end
    end
    if #log > 0 and NOTIFY and LI and LI.auto_trade_notify then
        NOTIFY.new(string.format(LI.auto_trade_notify,
            tostring(S.at_city.name or ''), table.concat(log, ', ')), 'info')
    end
    return log
end

return M
