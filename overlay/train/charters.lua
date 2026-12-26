-- Rail Depot Upgrades (Tier 1 -> Tier 2 Regional Hub -> Tier 3 Imperial Terminal)
-- & Scheduled Imperial Passenger Express (Phase 16).
local M = {}

M.DEPOT_TIERS = {
    [1] = {
        tier = 1,
        name = 'Rail Depot (Tier I)',
        daily_coins = 100,
        daily_coal = 20,
        daily_parts = 0,
        daily_gears = 0,
        daily_rep = 0,
        extra_buy_mult = 1.00,
        extra_sell_mult = 1.00,
        upgrade_cost = 1200,
    },
    [2] = {
        tier = 2,
        name = 'Regional Rail Hub (Tier II)',
        daily_coins = 220,
        daily_coal = 40,
        daily_parts = 20,
        daily_gears = 0,
        daily_rep = 0,
        extra_buy_mult = 0.95,
        extra_sell_mult = 1.05,
        upgrade_cost = 2500,
    },
    [3] = {
        tier = 3,
        name = 'Imperial Rail Terminal (Tier III)',
        daily_coins = 400,
        daily_coal = 60,
        daily_parts = 40,
        daily_gears = 20,
        daily_rep = 10,
        extra_buy_mult = 0.90,
        extra_sell_mult = 1.10,
        upgrade_cost = nil,
    },
}

local function ensure_state()
    if not S then return nil end
    S.depot_tiers = S.depot_tiers or {}
    S.charters = S.charters or {
        express_enabled = false,
        last_express_city = nil,
        last_express_km = 0,
        total_express_coins = 0,
    }
    return S.charters
end

function M.get_depot_tier(city_or_cell)
    local trade = require 'train.trade'
    local key = trade.get_city_key(city_or_cell)
    if not key or not S or type(S.city_depots) ~= 'table' or not S.city_depots[key] then
        return 0
    end
    ensure_state()
    local t = tonumber(S.depot_tiers[key]) or 1
    return math.max(1, math.min(3, t))
end

function M.get_depot_tier_info(city_or_cell)
    local t = M.get_depot_tier(city_or_cell)
    return M.DEPOT_TIERS[t]
end

function M.get_upgrade_cost(city_or_cell)
    local info = M.get_depot_tier_info(city_or_cell)
    if not info or not info.upgrade_cost then return nil end
    local ok_r, rep = pcall(require, 'train.reputation')
    local mult = (ok_r and rep and rep.get_depot_cost_multiplier) and rep.get_depot_cost_multiplier() or 1.0
    return math.max(200, math.floor(info.upgrade_cost * mult + 0.5))
end

function M.upgrade_depot(city_or_cell)
    local trade = require 'train.trade'
    local target = city_or_cell or (S and S.at_city)
    if not target then return false, 'trade_not_at_city' end
    local key = trade.get_city_key(target)
    if not key or not trade.has_depot(target) then return false, 'depot_not_owned' end
    local cur = M.get_depot_tier(target)
    if cur >= 3 then return false, 'depot_max_tier' end
    local cost = M.get_upgrade_cost(target)
    if trade.get_total_coins() < cost then return false, 'trade_not_enough_coins' end
    trade.debit_coins(cost)
    ensure_state()
    S.depot_tiers[key] = cur + 1
    local next_info = M.DEPOT_TIERS[cur + 1]
    local msg = string.format('Upgraded %s to %s!', tostring(target.name or key), next_info.name)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(msg)
    end
    return true, cur + 1
end

function M.get_network_daily_totals()
    local coins, coal, parts, gears, rep, count, tier_sum = 0, 0, 0, 0, 0, 0, 0
    if not S or type(S.city_depots) ~= 'table' then
        return coins, coal, parts, gears, rep, count, tier_sum
    end
    ensure_state()
    for key, owned in pairs(S.city_depots) do
        if owned then
            count = count + 1
            local t = math.max(1, math.min(3, tonumber(S.depot_tiers[key]) or 1))
            tier_sum = tier_sum + t
            local info = M.DEPOT_TIERS[t]
            coins = coins + info.daily_coins
            coal = coal + info.daily_coal
            parts = parts + info.daily_parts
            gears = gears + info.daily_gears
            rep = rep + info.daily_rep
        end
    end
    return coins, coal, parts, gears, rep, count, tier_sum
end

-- Imperial Passenger Express: toggleable network charter once you own 2+ Depots.
function M.is_express_enabled()
    local st = ensure_state()
    return st and st.express_enabled == true or false
end

function M.toggle_express()
    local st = ensure_state()
    if not st then return false, 'charter_no_state' end
    local _, _, _, _, _, count = M.get_network_daily_totals()
    if not st.express_enabled and count < 2 then
        return false, 'charter_need_two_depots'
    end
    st.express_enabled = not st.express_enabled
    return true, st.express_enabled
end

function M.on_city_arrival(city)
    if not city or not M.is_express_enabled() then return 0 end
    local trade = require 'train.trade'
    if not trade.has_depot(city) then return 0 end
    local st = ensure_state()
    local key = trade.get_city_key(city)
    local _, _, _, _, _, count, tier_sum = M.get_network_daily_totals()
    if count < 2 then return 0 end
    local km = tonumber(S and S.distance_all_time_km) or 0
    -- Prevent re-docking or 0-km ping-pong spam: require >= 10 km since last payout
    -- (except the very first express arrival after enabling).
    if st.last_express_city ~= nil and (km - (st.last_express_km or 0)) < 10 then
        return 0
    end
    local fare = math.floor(45 * tier_sum)
    if fare > 0 then
        require('train.delivery').deliver_coins(fare, 'passenger_express')
        st.last_express_city = key
        st.last_express_km = km
        st.total_express_coins = (st.total_express_coins or 0) + fare
        local msg = string.format('Imperial Passenger Express docked at %s: +%d ticket coins!',
            tostring(city.name or ''), fare)
        if NOTIFY then NOTIFY.new(msg, 'info') end
        local ok_e, empire = pcall(require, 'train.empire')
        if ok_e and empire and empire.log_chronicle then
            empire.log_chronicle(msg)
        end
        return fare
    end
    return 0
end

return M
