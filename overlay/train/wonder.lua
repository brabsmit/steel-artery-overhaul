-- Endgame Pinnacle:
--   1. Train Electrification (dynamo_generator) & Automaton Force Multiplier (automaton_foundry)
--   2. 5-Stage Continental Mega-Project: The Imperial Sovereign Wonder
--   3. Golden Age Ascension + Infinite Imperial Prestige Ranks
--   4. 4 High-Stakes Continental Crises (late-game imperial challenges)
local M = {}

local trade = require 'train.trade'

M.WONDER_STAGES = {
    {
        stage = 1,
        name = 'Stage I — Survey the Continental Meridian',
        desc = 'Chart every mountain pass and establish the imperial rail meridian.',
        research_required = 'smelting',
        coins = 1000,
        resources = {iron_parts = 200, glass = 100},
        reward_text = '+50 Emperor rep, +2 research points',
        on_complete = function()
            S.reputation = S.reputation or {}
            S.reputation.imperor = (S.reputation.imperor or 0) + 50
            require('train.delivery').grant_research_points(2)
        end,
    },
    {
        stage = 2,
        name = 'Stage II — Forge the Sovereign Spine',
        desc = 'Reinforce the core couplings for continental mega-train loads.',
        research_required = 'drive_system_t2',
        coins = 2000,
        resources = {iron_plates = 400, gears = 200, copper_parts = 200},
        reward_text = 'Permanent +15% empire production speed',
    },
    {
        stage = 3,
        name = 'Stage III — Electrify the Grand Concourse',
        desc = 'Run high-voltage brass conduits from bridge to caboose.',
        research_required = 'drive_system_t3',
        coins = 3500,
        resources = {coal = 300, glass = 200, ceramic = 150},
        reward_text = 'Permanent +20% empire research speed',
    },
    {
        stage = 4,
        name = 'Stage IV — Crown the Rolling Capital',
        desc = 'Adorn the grand halls in marble, silk, and gilded timber.',
        research_required = 'electricity',
        coins = 5000,
        resources = {furniture = 300, fabrics = 200, gold_ore = 150},
        reward_text = 'Permanent +25 Civic Harmony to all 3 species',
    },
    {
        stage = 5,
        name = 'Stage V — Proclaim the Sovereign Rail-Empire',
        desc = 'Unite the continent under your moving capital and ascend into a Golden Age.',
        research_required = 'drive_system_t4',
        coins = 8000,
        depots_required = 3,
        resources = {iron_parts = 500, gears = 200},
        reward_text = 'GOLDEN AGE: +50% production, research, taxes & tribute + Infinite Prestige Ranks!',
        on_complete = function()
            S.reputation = S.reputation or {}
            S.reputation.imperor = (S.reputation.imperor or 0) + 250
        end,
    },
}

M.CRISES = {
    {
        id = 'great_frost',
        name = 'The Great Continental Frost',
        desc = 'Blizzards threaten to freeze the Imperial trunk lines. Supply 300 coal & 200 planks.',
        resources = {coal = 300, planks = 200},
        reward_coins = 1800,
        reward_rep = 100,
        reward_rp = 2,
    },
    {
        id = 'imperial_famine',
        name = 'Provincial Famine Relief',
        desc = 'Eastern provinces face winter famine. Deliver 350 food (fish/meat/veg/fruits).',
        food_required = 350,
        reward_coins = 2200,
        reward_rep = 120,
        reward_citizens = 4,
    },
    {
        id = 'iron_embargo',
        name = 'Break the Iron Syndicate Embargo',
        desc = 'Break a rogue guild blockade with 300 iron parts & 150 gears.',
        resources = {iron_parts = 300, gears = 150},
        reward_coins = 2500,
        reward_rep = 100,
        permanent_trade_bonus = true,
    },
    {
        id = 'railhead_rebellion',
        name = 'Pacify the Railhead Uprising',
        desc = 'Fund Imperial peacekeeping across the frontier (1,500 coins).',
        coins = 1500,
        reward_coins = 2200,
        reward_rep = 150,
        reward_rp = 2,
    },
}

local CRISES_BY_ID = {}
for _, c in ipairs(M.CRISES) do
    CRISES_BY_ID[c.id] = c
end

local FOOD_KEYS = {'fish', 'meat', 'vegetables', 'fruits'}

local function ensure_state()
    S.endgame = S.endgame or {
        wonder_stage = 0, -- 0..5 (5 = Golden Age complete)
        prestige_rank = 0,
        completed_crises = {},
        trade_embargo_broken = false,
        active_crisis = nil, -- { id = ..., started_day = ..., deadline_day = ... }
        last_crisis_day = 0,
    }
    S.endgame.completed_crises = S.endgame.completed_crises or {}
    return S.endgame
end

local function has_building(id)
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed
            and (b.p.id == id or b.p.title == id) then
            return true
        end
    end
    return false
end

-- =========================================================================
-- Endgame Powerups & Multipliers
-- =========================================================================
function M.is_electrified()
    return has_building('dynamo_generator')
end

function M.has_automatons()
    return has_building('automaton_foundry')
end

function M.get_wonder_stage()
    if not S or type(S.endgame) ~= 'table' then return 0 end
    return S.endgame.wonder_stage or 0
end

function M.is_golden_age()
    return M.get_wonder_stage() >= #M.WONDER_STAGES
end

function M.get_prestige_rank()
    if not S or type(S.endgame) ~= 'table' then return 0 end
    return S.endgame.prestige_rank or 0
end

function M.get_production_bonus()
    local bonus = 0
    if M.has_automatons() then bonus = bonus + 0.25 end
    if M.is_electrified() then bonus = bonus + 0.30 end
    if M.get_wonder_stage() >= 2 then bonus = bonus + 0.15 end
    if M.is_golden_age() then bonus = bonus + 0.50 end
    bonus = bonus + M.get_prestige_rank() * 0.10
    return bonus
end

function M.get_research_bonus()
    local bonus = 0
    if M.is_electrified() then bonus = bonus + 0.30 end
    if M.get_wonder_stage() >= 3 then bonus = bonus + 0.20 end
    if M.is_golden_age() then bonus = bonus + 0.50 end
    bonus = bonus + M.get_prestige_rank() * 0.10
    return bonus
end

function M.get_engine_power_multiplier()
    local mult = 1.0
    if M.is_electrified() then mult = mult + 0.15 end
    if M.is_golden_age() then mult = mult + 0.15 end
    return mult
end

function M.get_harmony_bonus()
    return M.get_wonder_stage() >= 4 and 25 or 0
end

function M.get_tax_multiplier()
    local mult = 1.0
    if M.is_golden_age() then mult = mult + 0.50 end
    mult = mult + M.get_prestige_rank() * 0.15
    return mult
end

function M.get_trade_sell_bonus()
    if S and S.endgame and S.endgame.trade_embargo_broken then
        return 0.10
    end
    return 0
end

-- =========================================================================
-- Sovereign Wonder Progression + Infinite Prestige Ranks
-- =========================================================================
local function count_depots()
    local n = 0
    for _, v in pairs(S and S.city_depots or {}) do
        if v then n = n + 1 end
    end
    return n
end

function M.get_next_wonder_stage()
    local cur = M.get_wonder_stage()
    return M.WONDER_STAGES[cur + 1]
end

function M.can_advance_wonder()
    local next_def = M.get_next_wonder_stage()
    if not next_def then return false, 'wonder_complete' end
    if next_def.research_required then
        local ok_r, research = pcall(require, 'build.uniq.research')
        if not (ok_r and research and research.is_unlocked and research.is_unlocked(next_def.research_required)) then
            return false, 'wonder_need_research'
        end
    end
    if next_def.depots_required and count_depots() < next_def.depots_required then
        return false, 'wonder_need_depots'
    end
    if next_def.coins and trade.get_total_coins() < next_def.coins then
        return false, 'trade_not_enough_coins'
    end
    for res, amt in pairs(next_def.resources or {}) do
        if trade.get_warehouse_stock(res) < amt then
            return false, 'trade_not_enough_stock'
        end
    end
    return true
end

function M.advance_wonder()
    local ok, err = M.can_advance_wonder()
    if not ok then return false, err end
    local next_def = M.get_next_wonder_stage()
    if next_def.coins then trade.debit_coins(next_def.coins) end
    for res, amt in pairs(next_def.resources or {}) do
        trade.debit_warehouse_stock(res, amt)
    end
    local st = ensure_state()
    st.wonder_stage = next_def.stage
    if next_def.on_complete then next_def.on_complete() end

    local msg = string.format('Sovereign Wonder %s COMPLETE! (%s)', next_def.name, next_def.reward_text)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(msg)
    end
    return true, next_def
end

function M.get_next_prestige_cost()
    local rank = M.get_prestige_rank()
    return {
        coins = 5000 + rank * 2500,
        iron_parts = 300 + rank * 150,
        gears = 150 + rank * 75,
    }
end

function M.advance_prestige()
    if not M.is_golden_age() then return false, 'prestige_need_golden_age' end
    local cost = M.get_next_prestige_cost()
    if trade.get_total_coins() < cost.coins then return false, 'trade_not_enough_coins' end
    if trade.get_warehouse_stock('iron_parts') < cost.iron_parts
        or trade.get_warehouse_stock('gears') < cost.gears then
        return false, 'trade_not_enough_stock'
    end
    trade.debit_coins(cost.coins)
    trade.debit_warehouse_stock('iron_parts', cost.iron_parts)
    trade.debit_warehouse_stock('gears', cost.gears)
    local st = ensure_state()
    st.prestige_rank = (st.prestige_rank or 0) + 1
    S.reputation = S.reputation or {}
    S.reputation.imperor = (S.reputation.imperor or 0) + 100
    local msg = string.format('Ascended to Imperial Prestige Rank %d! (+10%% prod/research, +15%% taxes)', st.prestige_rank)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then empire.log_chronicle(msg) end
    return true, st.prestige_rank
end

-- =========================================================================
-- Living Continental Crises (Eruptions, Active Pressures & Hero Bonuses)
-- =========================================================================
local CRISIS_DURATION_DAYS = 5
local CRISIS_COOLDOWN_DAYS = 10

local function get_current_day()
    return math.floor(((S and S.game_time) or 0) / 1440) + 1
end

function M.get_active_crisis()
    if not S or type(S.endgame) ~= 'table' or type(S.endgame.active_crisis) ~= 'table' then
        return nil
    end
    local ac = S.endgame.active_crisis
    local def = CRISES_BY_ID[ac.id]
    if not def or M.is_crisis_completed(ac.id) then
        S.endgame.active_crisis = nil
        return nil
    end
    return def, ac
end

function M.get_active_crisis_days_left()
    local def, ac = M.get_active_crisis()
    if not def or not ac then return 0 end
    return math.max(0, (ac.deadline_day or 0) - get_current_day())
end

function M.get_active_crisis_cold_penalty()
    local def = M.get_active_crisis()
    return (def and def.id == 'great_frost') and -0.5 or 0
end

function M.get_active_crisis_commons_penalty()
    local def = M.get_active_crisis()
    return (def and def.id == 'imperial_famine') and -15 or 0
end

function M.get_active_crisis_buy_multiplier()
    local def = M.get_active_crisis()
    return (def and def.id == 'iron_embargo') and 1.15 or 1.0
end

function M.get_active_crisis_tribute_multiplier()
    local def = M.get_active_crisis()
    return (def and def.id == 'railhead_rebellion') and 0.80 or 1.0
end

function M.trigger_crisis(id)
    local st = ensure_state()
    local target = id and CRISES_BY_ID[id] or nil
    if not target then
        for _, c in ipairs(M.CRISES) do
            if not st.completed_crises[c.id] then
                target = c
                break
            end
        end
    end
    if not target or st.completed_crises[target.id] then return false end
    local day = get_current_day()
    st.active_crisis = {
        id = target.id,
        started_day = day,
        deadline_day = day + CRISIS_DURATION_DAYS,
    }
    st.last_crisis_day = day
    local msg = string.format('CONTINENTAL CRISIS ERUPTED: %s! Resolve in Directory -> Endgame within %d days for +25%% Hero Bonus.',
        target.name, CRISIS_DURATION_DAYS)
    if NOTIFY then NOTIFY.new(msg, 'warning') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then empire.log_chronicle(msg) end
    return true, target
end

function M.every_day()
    if not S then return end
    local st = ensure_state()
    local day = get_current_day()
    local def, ac = M.get_active_crisis()
    if def and ac and day > (ac.deadline_day or 0) then
        st.active_crisis = nil
        st.last_crisis_day = day
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) - 25
        local msg = string.format('Continental Crisis Unresolved: %s subsided (-25 Emperor rep).', def.name)
        if NOTIFY then NOTIFY.new(msg, 'warning') end
        local ok_e, empire = pcall(require, 'train.empire')
        if ok_e and empire and empire.log_chronicle then empire.log_chronicle(msg) end
        return
    end
    if not def and not S.is_sandbox_mode then
        local ready = day >= 10 or count_depots() >= 1 or (st.wonder_stage or 0) >= 1
        local cooled = (st.last_crisis_day or 0) == 0 or (day - (st.last_crisis_day or 0)) >= CRISIS_COOLDOWN_DAYS
        if ready and cooled then
            M.trigger_crisis(nil)
        end
    end
end

local function get_total_warehouse_food()
    local sum = 0
    for _, k in ipairs(FOOD_KEYS) do
        sum = sum + trade.get_warehouse_stock(k)
    end
    return sum
end

function M.is_crisis_completed(id)
    local st = ensure_state()
    return st.completed_crises[id] == true
end

function M.can_resolve_crisis(id)
    local def = CRISES_BY_ID[id]
    if not def then return false, 'crisis_invalid' end
    if M.is_crisis_completed(id) then return false, 'crisis_already_done' end
    if def.coins and trade.get_total_coins() < def.coins then
        return false, 'trade_not_enough_coins'
    end
    if def.food_required and get_total_warehouse_food() < def.food_required then
        return false, 'trade_not_enough_stock'
    end
    for res, amt in pairs(def.resources or {}) do
        if trade.get_warehouse_stock(res) < amt then
            return false, 'trade_not_enough_stock'
        end
    end
    return true
end

function M.resolve_crisis(id)
    local ok, err = M.can_resolve_crisis(id)
    if not ok then return false, err end
    local def = CRISES_BY_ID[id]
    if def.coins then trade.debit_coins(def.coins) end
    for res, amt in pairs(def.resources or {}) do
        trade.debit_warehouse_stock(res, amt)
    end
    if def.food_required then
        local rem = def.food_required
        for _, k in ipairs(FOOD_KEYS) do
            if rem <= 0 then break end
            local avail = trade.get_warehouse_stock(k)
            if avail > 0 then
                local take = math.min(avail, rem)
                trade.debit_warehouse_stock(k, take)
                rem = rem - take
            end
        end
    end

    local st = ensure_state()
    local delivery = require 'train.delivery'
    local is_hero = st.active_crisis and st.active_crisis.id == id
    local hero_mult = is_hero and 1.25 or 1.0
    st.completed_crises[id] = true
    if is_hero then
        st.active_crisis = nil
        st.last_crisis_day = get_current_day()
    end
    local reward_coins = math.floor(((def.reward_coins or 0) * hero_mult) + 0.5)
    local reward_rep = math.floor(((def.reward_rep or 0) * hero_mult) + 0.5)
    if reward_coins > 0 then
        delivery.deliver_coins(reward_coins, 'crisis_reward')
    end
    if reward_rep > 0 then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + reward_rep
    end
    if def.reward_rp and def.reward_rp > 0 then
        delivery.grant_research_points(def.reward_rp)
    end
    if def.permanent_trade_bonus then
        st.trade_embargo_broken = true
    end
    if def.reward_citizens and def.reward_citizens > 0 then
        local AGENTS = require 'agents.AGENTS'
        local tx, ty = delivery.find_safe_drop_tile()
        local races = {'human', 'elf', 'orc'}
        for i = 1, def.reward_citizens do
            local proto = AGENTS.get_prototype(races[(i % 3) + 1])
            if proto then AGENTS.create(proto, tx, ty) end
        end
    end

    local hero_tag = is_hero and ' [HERO +25%]' or ''
    local msg = string.format('Continental Crisis Resolved%s: %s! (+%dc, +%d rep)',
        hero_tag, def.name, reward_coins, reward_rep)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then empire.log_chronicle(msg) end
    return true
end

return M
