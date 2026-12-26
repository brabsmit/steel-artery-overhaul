-- Imperial Standing Tiers & Spendable Reputation Favors.
-- Gives S.reputation.imperor deep mechanical meaning across the entire
-- game (both positive standing perks and negative Outlaw consequences),
-- plus flat-cost repeatable Imperial Favors for late-game reputation.
local M = {}

M.TIERS = {
    {
        id = 'outlaw',
        name = 'Imperial Outlaw',
        min_rep = -999999,
        max_rep = -51,
        buy_mult = 1.20,
        sell_mult = 0.85,
        contract_mult = 0.80,
        depot_cost_mult = 1.50,
        tribute_mult = 0.75,
        expedition_cost_mult = 1.25,
        extra_edicts = 0,
        daily_stipend = 0,
        summary = '+20% buy, -15% sell, -20% contracts, +50% depot cost',
    },
    {
        id = 'neutral',
        name = 'Neutral Mayor',
        min_rep = -50,
        max_rep = 99,
        buy_mult = 1.00,
        sell_mult = 1.00,
        contract_mult = 1.00,
        depot_cost_mult = 1.00,
        tribute_mult = 1.00,
        expedition_cost_mult = 1.00,
        extra_edicts = 0,
        daily_stipend = 0,
        summary = 'Standard Imperial rates (reach 100 rep for Favored Steward)',
    },
    {
        id = 'favored',
        name = 'Favored Steward',
        min_rep = 100,
        max_rep = 299,
        buy_mult = 0.95,
        sell_mult = 1.05,
        contract_mult = 1.10,
        depot_cost_mult = 0.90,
        tribute_mult = 1.00,
        expedition_cost_mult = 1.00,
        extra_edicts = 0,
        daily_stipend = 0,
        summary = '-5% buy, +5% sell, +10% contracts, -10% depot cost',
    },
    {
        id = 'magnate',
        name = 'Imperial Magnate',
        min_rep = 300,
        max_rep = 699,
        buy_mult = 0.90,
        sell_mult = 1.10,
        contract_mult = 1.20,
        depot_cost_mult = 0.75,
        tribute_mult = 1.25,
        expedition_cost_mult = 0.75,
        extra_edicts = 0,
        daily_stipend = 0,
        summary = '-10% buy, +10% sell, +20% contracts, -25% depot/exp cost, +25% tribute',
    },
    {
        id = 'viceroy',
        name = 'Grand Viceroy',
        min_rep = 700,
        max_rep = 9999999,
        buy_mult = 0.85,
        sell_mult = 1.15,
        contract_mult = 1.35,
        depot_cost_mult = 0.65,
        tribute_mult = 1.50,
        expedition_cost_mult = 0.50,
        extra_edicts = 1,
        daily_stipend = 150,
        summary = '+1 Edict slot (3 max), -15% buy/+15% sell, +35% contracts, 50% exp, +150c/day stipend',
    },
}

function M.get_reputation()
    if not S or type(S.reputation) ~= 'table' then return 0 end
    return tonumber(S.reputation.imperor) or 0
end

function M.get_tier(rep_override)
    local rep = rep_override ~= nil and rep_override or M.get_reputation()
    for _, tier in ipairs(M.TIERS) do
        if rep >= tier.min_rep and rep <= tier.max_rep then
            return tier
        end
    end
    return M.TIERS[2]
end

function M.get_next_tier(rep_override)
    local cur = M.get_tier(rep_override)
    for i, tier in ipairs(M.TIERS) do
        if tier.id == cur.id then
            return M.TIERS[i + 1]
        end
    end
    return nil
end

function M.get_buy_multiplier() return M.get_tier().buy_mult end
function M.get_sell_multiplier() return M.get_tier().sell_mult end
function M.get_contract_multiplier() return M.get_tier().contract_mult end
function M.get_depot_cost_multiplier() return M.get_tier().depot_cost_mult end
function M.get_tribute_multiplier() return M.get_tier().tribute_mult end
function M.get_expedition_cost_multiplier() return M.get_tier().expedition_cost_mult end
function M.get_extra_edict_slots() return M.get_tier().extra_edicts end
function M.get_daily_stipend() return M.get_tier().daily_stipend end

-- =========================================================================
-- Flat-Cost Spendable Imperial Favors (3-day per-favor cooldown)
-- =========================================================================
local FAVOR_COOLDOWN_MINS = 3 * 1440

local function ensure_favor_cooldowns()
    if not S then return {} end
    S.favor_cooldowns = S.favor_cooldowns or {}
    return S.favor_cooldowns
end

function M.get_favor_cooldown_hours(id)
    local cds = ensure_favor_cooldowns()
    local rem = (cds[id] or 0) - ((S and S.game_time) or 0)
    return rem > 0 and math.ceil(rem / 60) or 0
end

local function mark_favor_used(id)
    local cds = ensure_favor_cooldowns()
    cds[id] = ((S and S.game_time) or 0) + FAVOR_COOLDOWN_MINS
end

local function spend_reputation(cost)
    if M.get_reputation() < cost then return false end
    S.reputation = S.reputation or {}
    S.reputation.imperor = (S.reputation.imperor or 0) - cost
    return true
end

local function deliver_goods(resource, amount)
    require('train.delivery').deliver_goods(resource, amount, 'imperial_favor')
end

local function log_favor(text)
    if NOTIFY then NOTIFY.new(text, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(text)
    end
end

M.FAVORS = {
    {
        id = 'imperial_shipment',
        name = 'Imperial Supply Drop',
        rep_cost = 60,
        desc = '60 rep -> +150 iron parts, +150 plates, +100 coal, +60 gears',
        can_use = function() return M.get_reputation() >= 60 end,
        apply = function()
            if not spend_reputation(60) then return false, 'favor_need_rep' end
            deliver_goods('iron_parts', 150)
            deliver_goods('iron_plates', 150)
            deliver_goods('coal', 100)
            deliver_goods('gears', 60)
            log_favor('Imperial Supply Drop arrived (+150 parts, +150 plates, +100 coal, +60 gears).')
            return true
        end,
    },
    {
        id = 'rush_expeditions',
        name = 'Imperial Express Dispatch',
        rep_cost = 50,
        desc = '50 rep -> Instantly complete all active scouting expeditions',
        can_use = function()
            if M.get_reputation() < 50 then return false end
            local empire = require 'train.empire'
            return #empire.get_active_expeditions() > 0
        end,
        apply = function()
            local empire = require 'train.empire'
            local active = empire.get_active_expeditions()
            if #active == 0 then return false, 'favor_no_expeditions' end
            if not spend_reputation(50) then return false, 'favor_need_rep' end
            local now = (S.game_time or 0) - 1
            for _, exp in ipairs(active) do
                exp.return_at = now
            end
            empire.every_minute()
            log_favor('Imperial Express Dispatch rushed all field expeditions home!')
            return true
        end,
    },
    {
        id = 'free_depot_charter',
        name = 'Royal Depot Charter',
        rep_cost = 120,
        desc = '120 rep -> Establish a Rail Depot at your current city for 0 coins',
        can_use = function()
            if M.get_reputation() < 120 then return false end
            local trade = require 'train.trade'
            return trade.is_at_city() and not trade.has_depot(S.at_city)
        end,
        apply = function()
            local trade = require 'train.trade'
            if not trade.is_at_city() then return false, 'trade_not_at_city' end
            if trade.has_depot(S.at_city) then return false, 'depot_already_built' end
            if not spend_reputation(120) then return false, 'favor_need_rep' end
            local key = trade.get_city_key(S.at_city)
            S.city_depots = S.city_depots or {}
            S.city_depots[key] = true
            log_favor('Royal Depot Charter established a free Rail Depot in ' .. tostring(S.at_city.name or '') .. '!')
            return true
        end,
    },
    {
        id = 'research_grant',
        name = 'Imperial Royal Grant',
        rep_cost = 100,
        desc = '100 rep -> +2 Research Points immediately',
        can_use = function() return M.get_reputation() >= 100 end,
        apply = function()
            if not spend_reputation(100) then return false, 'favor_need_rep' end
            require('train.delivery').grant_research_points(2)
            log_favor('Imperial Royal Grant awarded +2 research points!')
            return true
        end,
    },
    {
        id = 'imperial_pardon',
        name = 'Purchase Imperial Pardon',
        coin_cost = 500,
        desc = '500 coins (when rep < 0) -> Restore +100 Emperor reputation',
        can_use = function()
            local trade = require 'train.trade'
            return M.get_reputation() < 0 and trade.get_total_coins() >= 500
        end,
        apply = function()
            if M.get_reputation() >= 0 then return false, 'favor_not_negative_rep' end
            local trade = require 'train.trade'
            if trade.get_total_coins() < 500 then return false, 'trade_not_enough_coins' end
            trade.debit_coins(500)
            S.reputation = S.reputation or {}
            S.reputation.imperor = (S.reputation.imperor or 0) + 100
            log_favor('Purchased an Imperial Pardon (500 coins -> +100 Emperor reputation).')
            return true
        end,
    },
}

local FAVORS_BY_ID = {}
for _, f in ipairs(M.FAVORS) do
    FAVORS_BY_ID[f.id] = f
end

function M.use_favor(id)
    local f = FAVORS_BY_ID[id]
    if not f then return false, 'favor_invalid' end
    if id ~= 'imperial_pardon' and M.get_favor_cooldown_hours(id) > 0 then
        return false, 'favor_on_cooldown'
    end
    local ok, err = f.apply()
    if ok and id ~= 'imperial_pardon' then
        mark_favor_used(id)
    end
    return ok, err
end

return M
