-- Political Factions & Civic Approval (Phase 15).
-- Three internal rail-state factions react dynamically to your taxes,
-- edicts, buildings, cleanliness, depots, and Imperial reputation:
--   1. The Industrialists (Guild of Iron & Steam)
--   2. The Merchant Syndicate
--   3. The Civic Commons (Citizens & Scholars)
-- Loyal (>= 70%) grants strong empire-wide boons; Discontent (< 30%)
-- imposes real friction. Each faction also offers a repeatable Appeasement
-- concession to manage political balance.
local M = {}

local LOYAL_THRESHOLD = 70
local DISCONTENT_THRESHOLD = 30
local BOOST_DURATION_MINS = 3 * 1440 -- 3 game-days

M.LOYAL_THRESHOLD = LOYAL_THRESHOLD
M.DISCONTENT_THRESHOLD = DISCONTENT_THRESHOLD

local function ensure_state()
    if not S then return nil end
    S.factions = S.factions or {
        boosts = {},
    }
    S.factions.boosts = S.factions.boosts or {}
    return S.factions
end

local function get_active_boost(faction_id)
    local st = ensure_state()
    if not st then return 0 end
    local b = st.boosts[faction_id]
    if not b then return 0 end
    if (S.game_time or 0) > (b.until_min or 0) then
        st.boosts[faction_id] = nil
        return 0
    end
    return b.amount or 0
end

local function count_buildings(ids)
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    local n = 0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed then
            local key = b.p.id or b.p.title
            if set[key] then n = n + 1 end
        end
    end
    return n
end

local function get_tax_id()
    local ok, empire = pcall(require, 'train.empire')
    if ok and empire and empire.get_tax_tier then
        return empire.get_tax_tier().id
    end
    return 'light'
end

local function is_edict(id)
    local ok, gov = pcall(require, 'train.governance')
    return ok and gov and gov.is_edict_active and gov.is_edict_active(id) == true
end

local fac_cache_S, fac_cache_key, fac_cache_val = nil, nil, nil

function M.compute_all()
    local tax = get_tax_id()
    local dirt = (S and S.dirt_count) or 0
    local ok_r, rep_mod = pcall(require, 'train.reputation')
    local rep = (ok_r and rep_mod and rep_mod.get_reputation) and rep_mod.get_reputation() or 0
    local ok_o, origins = pcall(require, 'train.origins')
    local orig_id = (ok_o and origins and origins.get_selected and origins.get_selected() and origins.get_selected().id) or ''
    local ok_p, protocols = pcall(require, 'train.protocols')
    local p_pen = (ok_p and protocols and protocols.get_commons_penalty) and protocols.get_commons_penalty() or 0
    local ok_w, wonder = pcall(require, 'train.wonder')
    local cr_pen = (ok_w and wonder and wonder.get_active_crisis_commons_penalty) and wonder.get_active_crisis_commons_penalty() or 0
    local b_rev = (T and T.building_structure_revision) or -1
    local b_ind = get_active_boost('industrialists')
    local b_mer = get_active_boost('merchants')
    local b_com = get_active_boost('commons')
    local e_mask = (is_edict('overdrive_shifts') and 1 or 0)
        + (is_edict('iron_discipline') and 2 or 0)
        + (is_edict('merchant_charter') and 4 or 0)
        + (is_edict('festival_rations') and 8 or 0)
        + (is_edict('scholarly_patronage') and 16 or 0)
    local ok_t, trade = pcall(require, 'train.trade')
    local coins = (ok_t and trade and trade.get_total_coins) and trade.get_total_coins() or 0
    local rich_coins = coins >= 1500 and 1 or 0
    local depots = 0
    for _, owned in pairs(S and S.city_depots or {}) do
        if owned then depots = depots + 1 end
    end
    local key = string.format('%d:%s:%d:%d:%s:%d:%d:%d:%d:%d:%d:%d:%d:%d',
        S and S.last_min or -1, tax, dirt, rep, orig_id, p_pen, cr_pen, b_rev, b_ind, b_mer, b_com, e_mask, rich_coins, depots)
    if fac_cache_val and fac_cache_S == S and fac_cache_key == key then
        return fac_cache_val
    end

    local orig_ind = (ok_o and origins and origins.get_faction_bonus) and origins.get_faction_bonus('industrialists') or 0
    local orig_mer = (ok_o and origins and origins.get_faction_bonus) and origins.get_faction_bonus('merchants') or 0
    local orig_com = (ok_o and origins and origins.get_faction_bonus) and origins.get_faction_bonus('commons') or 0

    -- 1. The Industrialists
    local ind = 50 + orig_ind
    local heavy_ind = count_buildings({'industrial_furnace', 'forge_workshop', 'automaton_foundry', 'dynamo_generator', 'engine_t3', 'engine_t4'})
    ind = ind + math.min(25, heavy_ind * 8)
    if is_edict('overdrive_shifts') then ind = ind + 15 end
    if is_edict('iron_discipline') then ind = ind + 5 end
    if tax == 'none' then ind = ind + 5
    elseif tax == 'standard' then ind = ind - 8
    elseif tax == 'heavy' then ind = ind - 25 end
    ind = math.max(0, math.min(100, ind + b_ind))

    -- 2. The Merchant Syndicate
    local mer = 50 + orig_mer
    mer = mer + math.min(24, depots * 12)
    if count_buildings({'grand_bazaar'}) > 0 then mer = mer + 15 end
    if is_edict('merchant_charter') then mer = mer + 15 end
    if rep >= 100 then mer = mer + 10 elseif rep < -50 then mer = mer - 20 end
    if coins >= 1500 then mer = mer + 8 end
    if tax == 'heavy' then mer = mer - 20 elseif tax == 'standard' then mer = mer - 5 end
    mer = math.max(0, math.min(100, mer + b_mer))

    -- 3. The Civic Commons
    local com = 50 + orig_com
    local civic_b = count_buildings({'bathhouse', 'verdant_dome', 'iron_cathedral', 'rail_amphitheater', 'pleasure_palace', 'grand_observatory', 'apothecary_clinic', 'hall_of_justice'})
    com = com + math.min(25, civic_b * 8)
    if is_edict('festival_rations') then com = com + 15 end
    if is_edict('scholarly_patronage') then com = com + 10 end
    if is_edict('overdrive_shifts') then com = com - 12 end
    if tax == 'none' then com = com + 10
    elseif tax == 'standard' then com = com - 10
    elseif tax == 'heavy' then com = com - 25 end
    if dirt <= 5 then com = com + 5 elseif dirt >= 20 then com = com - 15 end
    com = com + p_pen + cr_pen
    com = math.max(0, math.min(100, com + b_com))

    local function band(v)
        if v >= LOYAL_THRESHOLD then return 'loyal'
        elseif v < DISCONTENT_THRESHOLD then return 'discontent'
        else return 'neutral' end
    end

    local result = {
        industrialists = {
            id = 'industrialists',
            name = 'Guild of Iron & Steam',
            approval = ind,
            status = band(ind),
            boon = '+15% production speed & -10% fuel burn',
            penalty = '-15% production slowdown',
            action_name = 'Host Guild Expo',
            action_cost = 250,
            action_desc = '250c -> +25 Guild approval for 3 days & +40 XP to all workers',
            on_cooldown = b_ind > 0,
        },
        merchants = {
            id = 'merchants',
            name = 'The Merchant Syndicate',
            approval = mer,
            status = band(mer),
            boon = '+15% city sell prices & +15% contract payouts',
            penalty = '-10% contract payouts',
            action_name = 'Free Port Concession',
            action_cost = 200,
            action_desc = '200c -> +25 Syndicate approval for 3 days & +15 Emperor rep',
            on_cooldown = b_mer > 0,
        },
        commons = {
            id = 'commons',
            name = 'The Civic Commons',
            approval = com,
            status = band(com),
            boon = '+2/hr citizen happiness & +15% research speed',
            penalty = '-2/hr civic unrest',
            action_name = 'Declare Civic Holiday',
            action_cost = 250,
            action_desc = '250c -> +25 Commons approval for 3 days & +15 happiness to all citizens',
            on_cooldown = b_com > 0,
        },
    }
    fac_cache_S = S
    fac_cache_key = key
    fac_cache_val = result
    return result
end

function M.appease(faction_id)
    local all = M.compute_all()
    local f = all[faction_id]
    if not f then return false, 'faction_invalid' end
    if get_active_boost(faction_id) > 0 then
        return false, 'faction_already_appeased'
    end
    local trade = require 'train.trade'
    if trade.get_total_coins() < f.action_cost then
        return false, 'trade_not_enough_coins'
    end
    trade.debit_coins(f.action_cost)
    local st = ensure_state()
    st.boosts[faction_id] = {
        amount = 25,
        until_min = (S.game_time or 0) + BOOST_DURATION_MINS,
    }
    if faction_id == 'industrialists' then
        local vet = require 'agents.veterancy'
        for _, a in pairs(S and S.agents or {}) do
            if a and a.activity_state ~= 'dead' then vet.award_xp(a, 40) end
        end
    elseif faction_id == 'merchants' then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + 15
    elseif faction_id == 'commons' then
        local nps = require 'agents.needs_properties_statuses'
        for _, a in pairs(S and S.agents or {}) do
            if a and a.activity_state ~= 'dead' then nps.instant_need_change(a, 'happiness', 15) end
        end
    end
    local msg = string.format('%s appeased via %s (+25 approval for 3 days)!', f.name, f.action_name)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(msg)
    end
    return true
end

-- Live empire-wide multipliers
local function is_penalty_suppressed()
    local ok_p, protocols = pcall(require, 'train.protocols')
    return ok_p and protocols and protocols.is_faction_penalty_suppressed and protocols.is_faction_penalty_suppressed() == true
end

function M.get_production_bonus()
    local ind = M.compute_all().industrialists
    if ind.status == 'loyal' then return 0.15 end
    if ind.status == 'discontent' and not is_penalty_suppressed() then return -0.15 end
    return 0
end

function M.get_fuel_time_multiplier()
    local ind = M.compute_all().industrialists
    if ind.status == 'loyal' then return 1.11 end -- ~10% less fuel burned per km
    return 1.0
end

function M.get_trade_sell_bonus()
    local mer = M.compute_all().merchants
    if mer.status == 'loyal' then return 0.15 end
    return 0
end

function M.get_contract_bonus()
    local mer = M.compute_all().merchants
    if mer.status == 'loyal' then return 0.15 end
    if mer.status == 'discontent' and not is_penalty_suppressed() then return -0.10 end
    return 0
end

function M.get_research_bonus()
    local com = M.compute_all().commons
    if com.status == 'loyal' then return 0.15 end
    return 0
end

function M.every_hour()
    if not S or not S.agents then return end
    local com = M.compute_all().commons
    local delta = 0
    if com.status == 'loyal' then delta = 2
    elseif com.status == 'discontent' and not is_penalty_suppressed() then delta = -2 end
    if delta == 0 then return end
    local nps = require 'agents.needs_properties_statuses'
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' then
            nps.instant_need_change(a, 'happiness', delta)
        end
    end
end

return M
