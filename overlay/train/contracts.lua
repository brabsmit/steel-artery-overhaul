-- Procedural regional city contracts (endless side quests).
-- Cities offer delivery contracts for resources scarce in their region,
-- paying a coin premium + Emperor reputation. Contracts refresh every
-- CONTRACT_REFRESH_DAYS game-days and respect S.no_side_quest_timer.
local M = {}

local trade = require 'train.trade'
local generated_names = require 'locale.generated_names'

local MAX_ACTIVE_CONTRACTS = 3
local CONTRACT_REFRESH_DAYS = 3
local CONTRACT_DURATION_DAYS = 5
local CONTRACT_REP_REWARD = 15

local CONTRACT_POOL = {
    {resource = 'iron_parts', base_amount = 60},
    {resource = 'iron_plates', base_amount = 80},
    {resource = 'copper_parts', base_amount = 60},
    {resource = 'planks', base_amount = 140},
    {resource = 'coal', base_amount = 120},
    {resource = 'water', base_amount = 160},
    {resource = 'glass', base_amount = 60},
    {resource = 'ceramic', base_amount = 80},
    {resource = 'gears', base_amount = 40},
    {resource = 'furniture', base_amount = 40},
    {resource = 'fish', base_amount = 90},
    {resource = 'meat', base_amount = 80},
    {resource = 'vegetables', base_amount = 90},
    {resource = 'fruits', base_amount = 90},
    {resource = 'iron_ingots', base_amount = 80},
}

local function ensure_state()
    S.city_contracts = S.city_contracts or {}
    S.city_contracts_seq = S.city_contracts_seq or 0
    S.city_contracts_completed = S.city_contracts_completed or 0
    S.city_contracts_done_keys = S.city_contracts_done_keys or {}
    local cur_window = math.floor(math.floor(((S and S.game_time) or 0) / 1440) / CONTRACT_REFRESH_DAYS)
    if S.city_contracts_done_window ~= cur_window then
        S.city_contracts_done_keys = {}
        S.city_contracts_done_window = cur_window
    end
    return S.city_contracts
end

local function hash_int(n)
    n = math.floor(n or 0)
    n = ((n * 1103515245) + 12345) % 2147483648
    return n
end

local function city_key(cell)
    if not cell then return '' end
    return string.format('%d_%d', math.floor(cell.cx or 0), math.floor(cell.cy or 0))
end

local function get_current_day()
    return math.floor(((S and S.game_time) or 0) / 1440)
end

-- Build 2 deterministic offers for `cell` in the current refresh window.
function M.get_city_offers(cell)
    if not cell or not cell.city then return {} end
    local region = cell.region or 'coast'
    local size = cell.city.size or 'small'
    local name = generated_names.get_city_name(cell.city, region)
    local window = math.floor(get_current_day() / CONTRACT_REFRESH_DAYS)
    local seed = hash_int(math.floor((cell.cx or 0) * 31 + (cell.cy or 0) * 97) + window * 7919)

    -- Prefer resources scarce in this region so hauling across regions pays off.
    local candidates = {}
    for _, item in ipairs(CONTRACT_POOL) do
        local weight = trade.get_region_weight(region, item.resource)
        if weight <= 0.25 then
            candidates[#candidates + 1] = item
        end
    end
    if #candidates < 2 then
        candidates = CONTRACT_POOL
    end

    local size_mult = size == 'capital' and 1.5 or (size == 'large' and 1.2 or 0.9)
    local offers = {}
    local used = {}
    for slot = 1, 2 do
        seed = hash_int(seed + slot * 131)
        local idx = (seed % #candidates) + 1
        local tries = 0
        while used[idx] and tries < #candidates do
            idx = (idx % #candidates) + 1
            tries = tries + 1
        end
        used[idx] = true
        local pick = candidates[idx]
        local amount = math.max(10, math.floor((pick.base_amount * size_mult) / 10 + 0.5) * 10)
    local unit_buy = trade.get_price(pick.resource, region, size, 'buy', false)
    local depot_mult = trade.has_depot(cell) and 1.25 or 1.0
    local gov_ok, governance = pcall(require, 'train.governance')
    local gov_mult = (gov_ok and governance and governance.get_contract_payout_multiplier)
        and governance.get_contract_payout_multiplier() or 1.0
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local rep_mult = (rep_ok and reputation and reputation.get_contract_multiplier)
        and reputation.get_contract_multiplier() or 1.0
    local reward_coins = math.max(50, math.floor(amount * unit_buy * 1.35 * depot_mult * gov_mult * rep_mult))
        local offer_key = string.format('%s:%d:%s', city_key(cell), window, pick.resource)
        offers[#offers + 1] = {
            offer_key = offer_key,
            city_name = name,
            region = region,
            size = size,
            cx = cell.cx,
            cy = cell.cy,
            resource = pick.resource,
            amount = amount,
            reward_coins = reward_coins,
            reward_rep = CONTRACT_REP_REWARD,
        }
    end
    return offers
end

function M.get_active()
    return ensure_state()
end

function M.is_offer_accepted(offer_key)
    local list = ensure_state()
    if offer_key and S.city_contracts_done_keys and S.city_contracts_done_keys[offer_key] then
        return true
    end
    for _, c in ipairs(list) do
        if c.offer_key == offer_key then
            return true
        end
    end
    return false
end

function M.accept(offer)
    if type(offer) ~= 'table' or not offer.resource or not offer.amount then
        return false, 'contract_invalid'
    end
    local list = ensure_state()
    if #list >= MAX_ACTIVE_CONTRACTS then
        return false, 'contract_max_active'
    end
    if offer.offer_key and M.is_offer_accepted(offer.offer_key) then
        return false, 'contract_already_accepted'
    end
    S.city_contracts_seq = (S.city_contracts_seq or 0) + 1
    local deadline = nil
    if not (S.no_side_quest_timer == true) then
        deadline = (S.game_time or 0) + CONTRACT_DURATION_DAYS * 1440
    end
    local entry = {
        id = S.city_contracts_seq,
        offer_key = offer.offer_key,
        city_name = offer.city_name,
        region = offer.region,
        size = offer.size,
        cx = offer.cx,
        cy = offer.cy,
        resource = offer.resource,
        amount = offer.amount,
        reward_coins = offer.reward_coins,
        reward_rep = offer.reward_rep or CONTRACT_REP_REWARD,
        accepted_at = S.game_time or 0,
        deadline = deadline,
    }
    list[#list + 1] = entry
    return true, entry
end

function M.is_at_contract_city(contract)
    if not contract or not trade.is_at_city() then return false end
    if S.at_city.cx ~= nil and contract.cx ~= nil then
        return S.at_city.cx == contract.cx and S.at_city.cy == contract.cy
    end
    return S.at_city.name == contract.city_name and S.at_city.region == contract.region
end

function M.can_complete(contract)
    if not contract then return false, 'contract_invalid' end
    if not M.is_at_contract_city(contract) then return false, 'trade_not_at_city' end
    if trade.get_warehouse_stock(contract.resource) < contract.amount then
        return false, 'trade_not_enough_stock'
    end
    if not trade.find_coins_warehouse() then
        return false, 'trade_no_coins'
    end
    if trade.get_free_coins_capacity() < contract.reward_coins then
        return false, 'trade_coins_full'
    end
    return true
end

function M.complete(contract_id)
    local list = ensure_state()
    local idx, contract = nil, nil
    for i, c in ipairs(list) do
        if c.id == contract_id then
            idx, contract = i, c
            break
        end
    end
    if not contract then return false, 'contract_not_found' end
    local ok, err = M.can_complete(contract)
    if not ok then return false, err end

    if not trade.debit_warehouse_stock(contract.resource, contract.amount) then
        return false, 'trade_not_enough_stock'
    end
    require('train.delivery').deliver_coins(contract.reward_coins, 'contract')
    S.reputation = S.reputation or {}
    S.reputation.imperor = (S.reputation.imperor or 0) + (contract.reward_rep or CONTRACT_REP_REWARD)
    S.city_contracts_completed = (S.city_contracts_completed or 0) + 1
    if contract.offer_key then
        S.city_contracts_done_keys = S.city_contracts_done_keys or {}
        S.city_contracts_done_keys[contract.offer_key] = true
    end
    table.remove(list, idx)
    if NOTIFY and LI and LI.contract_completed_notify then
        NOTIFY.new(string.format(LI.contract_completed_notify,
            tostring(contract.city_name or ''), contract.reward_coins, contract.reward_rep or CONTRACT_REP_REWARD), 'info')
    end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(string.format('Fulfilled contract in %s (+%d coins)', tostring(contract.city_name or ''), contract.reward_coins))
    end
    return true
end

function M.abandon(contract_id)
    local list = ensure_state()
    for i, c in ipairs(list) do
        if c.id == contract_id then
            table.remove(list, i)
            S.reputation = S.reputation or {}
            S.reputation.imperor = (S.reputation.imperor or 0) - 5
            if NOTIFY then
                NOTIFY.new(string.format('Abandoned contract for %s (-5 Emperor rep).', tostring(c.city_name or '')), 'warning')
            end
            return true
        end
    end
    return false
end

function M.every_minute()
    if not S or type(S.city_contracts) ~= 'table' or #S.city_contracts == 0 then
        return
    end
    if S.no_side_quest_timer == true then
        return
    end
    local now = S.game_time or 0
    for i = #S.city_contracts, 1, -1 do
        local c = S.city_contracts[i]
        if c.deadline and now >= c.deadline then
            table.remove(S.city_contracts, i)
            S.reputation = S.reputation or {}
            S.reputation.imperor = (S.reputation.imperor or 0) - 5
            if NOTIFY and LI and LI.contract_expired_notify then
                NOTIFY.new(string.format(LI.contract_expired_notify, tostring(c.city_name or '')) .. ' (-5 rep)', 'warning')
            end
        end
    end
end

return M
