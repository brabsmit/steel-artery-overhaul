-- Songs of Syx-inspired Imperial Rail-Empire layer:
--   1. Daily Civic Taxation (tiered tax rates + Tax Office & Hall of Justice bonuses)
--   2. Regional Rail Depot Tribute (daily passive coins + specialty goods per depot)
--   3. Off-Map Rail Scouting Expeditions (timed missions returning with treasure/recruits)
--   4. Imperial Chronicle (timestamped living history log of your rail-state)
local M = {}

local MAX_ACTIVE_EXPEDITIONS = 2
local MAX_CHRONICLE_ENTRIES = 40

M.MAX_ACTIVE_EXPEDITIONS = MAX_ACTIVE_EXPEDITIONS

M.TAX_TIERS = {
    {id = 'none',     label = 'No Tax (0c/pop)',       per_pop = 0,  hap_hr =  1, needs_research = false},
    {id = 'light',    label = 'Light Tax (6c/pop)',    per_pop = 6,  hap_hr =  0, needs_research = false},
    {id = 'standard', label = 'Imperial Tax (12c/pop)', per_pop = 12, hap_hr = -1, needs_research = true},
    {id = 'heavy',    label = 'Heavy Tithe (20c/pop)', per_pop = 20, hap_hr = -3, needs_research = true},
}

local TAX_BY_ID = {}
for _, t in ipairs(M.TAX_TIERS) do
    TAX_BY_ID[t.id] = t
end

M.EXPEDITIONS = {
    {
        id = 'prospector_survey',
        name = 'Prospector Survey',
        cost = 150,
        duration_hours = 12,
        desc = '150c, 12h -> +100 iron ore, +80 coal, +30 gold ore',
        rewards = {resources = {iron_ore = 100, coal = 80, gold_ore = 30}},
    },
    {
        id = 'ruin_excavation',
        name = 'Ancient Ruin Excavation',
        cost = 300,
        duration_hours = 24,
        desc = '300c, 24h -> +700 coins & +2 research points',
        rewards = {coins = 700, research_points = 2},
    },
    {
        id = 'diplomatic_envoy',
        name = 'Diplomatic Trade Envoy',
        cost = 200,
        duration_hours = 16,
        desc = '200c, 16h -> +45 Emperor rep, +40 fabrics, +30 gears',
        rewards = {rep = 45, resources = {fabrics = 40, gears = 30}},
    },
    {
        id = 'recruiting_drive',
        name = 'Regional Recruiting Drive',
        cost = 250,
        duration_hours = 12,
        desc = '250c, 12h -> +3 skilled new citizens aboard',
        rewards = {citizens = 3},
    },
}

local EXPEDITIONS_BY_ID = {}
for _, e in ipairs(M.EXPEDITIONS) do
    EXPEDITIONS_BY_ID[e.id] = e
end

local function ensure_state()
    S.empire = S.empire or {
        tax_tier = 'light',
        expeditions = {},
        expedition_seq = 0,
        expeditions_completed = 0,
        chronicle = {},
        total_taxes_collected = 0,
        total_tribute_collected = 0,
    }
    S.empire.expeditions = S.empire.expeditions or {}
    S.empire.chronicle = S.empire.chronicle or {}
    return S.empire
end

-- =========================================================================
-- Imperial Chronicle
-- =========================================================================
local function format_timestamp()
    local mins = math.floor((S and S.game_time) or 0)
    local day = math.floor(mins / 1440) + 1
    local rem = mins % 1440
    local hh = math.floor(rem / 60)
    local mm = rem % 60
    return string.format('Day %d, %02d:%02d', day, hh, mm)
end

function M.log_chronicle(text)
    if not S or type(text) ~= 'string' or text == '' then return end
    local st = ensure_state()
    table.insert(st.chronicle, 1, {
        time = format_timestamp(),
        text = text,
    })
    while #st.chronicle > MAX_CHRONICLE_ENTRIES do
        table.remove(st.chronicle)
    end
end

function M.get_chronicle()
    if not S then return {} end
    return ensure_state().chronicle
end

-- =========================================================================
-- Building Counts & Empire Bonuses
-- =========================================================================
local function count_building_type(id)
    local n = 0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed and (b.p.id == id or b.p.title == id) then
            n = n + 1
        end
    end
    return n
end

function M.has_grand_bazaar()
    return count_building_type('grand_bazaar') > 0
end

function M.get_bazaar_sell_multiplier()
    local mult = M.has_grand_bazaar() and 1.15 or 1.0
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_trade_sell_bonus then
        mult = mult + wonder.get_trade_sell_bonus()
    end
    local ok_f, factions = pcall(require, 'train.factions')
    if ok_f and factions and factions.get_trade_sell_bonus then
        mult = mult + factions.get_trade_sell_bonus()
    end
    return mult
end

function M.get_tax_multiplier()
    local offices = math.min(3, count_building_type('tax_office')) -- capped at 3 offices (+60% max)
    local halls = count_building_type('hall_of_justice')
    local mult = 1.0 + offices * 0.20 + (halls > 0 and 0.25 or 0)
    local ok_p, protocols = pcall(require, 'train.protocols')
    if ok_p and protocols and protocols.get_tax_bonus then
        mult = mult + protocols.get_tax_bonus()
    end
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_tax_multiplier then
        mult = mult * wonder.get_tax_multiplier()
    end
    local ok_tr, traits = pcall(require, 'agents.traits')
    if ok_tr and traits and traits.get_total_tax_bonus_multiplier then
        mult = mult * traits.get_total_tax_bonus_multiplier()
    end
    return mult
end

-- =========================================================================
-- Taxation & Regional Rail Depot Tribute
-- =========================================================================
function M.get_tax_tier()
    local st = ensure_state()
    return TAX_BY_ID[st.tax_tier] or TAX_BY_ID.light
end

function M.set_tax_tier(tier_id)
    local tier = TAX_BY_ID[tier_id]
    if not tier then return false, 'tax_invalid' end
    if tier.needs_research then
        local ok, research = pcall(require, 'build.uniq.research')
        if not (ok and research and research.is_unlocked('taxes')) then
            return false, 'tax_research_required'
        end
    end
    local st = ensure_state()
    local cur_day = math.floor(((S and S.game_time) or 0) / 1440) + 1
    if not (S and S.is_sandbox_mode) and cur_day > 1 and st.tax_tier ~= tier_id
        and st.last_tax_change_day == cur_day then
        return false, 'tax_already_changed_today'
    end
    st.tax_tier = tier_id
    st.last_tax_change_day = cur_day
    return true
end

function M.estimate_daily_tax()
    local pop = 0
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then pop = pop + 1 end
    end
    local tier = M.get_tax_tier()
    return math.floor(pop * tier.per_pop * M.get_tax_multiplier() + 0.5)
end

function M.count_depots()
    local n = 0
    for _, owned in pairs(S and S.city_depots or {}) do
        if owned then n = n + 1 end
    end
    return n
end

local function deliver_goods(resource, amount)
    local stored, dropped = require('train.delivery').deliver_goods(resource, amount, 'empire')
    return stored + dropped
end

local function spawn_citizens(count)
    local AGENTS = require 'agents.AGENTS'
    local delivery = require 'train.delivery'
    local tx, ty = delivery.find_safe_drop_tile()
    local races = {'human', 'elf', 'orc'}
    local n = 0
    for i = 1, count do
        local proto = AGENTS.get_prototype(races[((math.floor(S.game_time or 0) + i) % 3) + 1])
        if proto and AGENTS.create(proto, tx, ty) then n = n + 1 end
    end
    return n
end

function M.estimate_daily_tribute()
    local base_coins, coal_amt, parts_amt, gears_amt, rep_amt = 0, 0, 0, 0, 0
    local ch_ok, charters = pcall(require, 'train.charters')
    if ch_ok and charters and charters.get_network_daily_totals then
        base_coins, coal_amt, parts_amt, gears_amt, rep_amt = charters.get_network_daily_totals()
    else
        local depots = M.count_depots()
        base_coins, coal_amt = depots * 100, depots * 20
    end
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local trib_mult = (rep_ok and reputation and reputation.get_tribute_multiplier)
        and reputation.get_tribute_multiplier() or 1.0
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_tax_multiplier then
        trib_mult = trib_mult * wonder.get_tax_multiplier()
    end
    if ok_w and wonder and wonder.get_active_crisis_tribute_multiplier then
        trib_mult = trib_mult * wonder.get_active_crisis_tribute_multiplier()
    end
    local stipend = (rep_ok and reputation and reputation.get_daily_stipend)
        and reputation.get_daily_stipend() or 0
    local tribute_coins = math.floor(base_coins * trib_mult + 0.5)
    return tribute_coins, coal_amt, stipend, parts_amt, gears_amt, rep_amt
end

function M.collect_daily_revenue()
    if not S then return 0, 0, 0 end
    local st = ensure_state()
    local delivery = require 'train.delivery'

    local tax_coins = M.estimate_daily_tax()
    if tax_coins > 0 then
        local c_in, c_drop = delivery.deliver_coins(tax_coins, 'daily_tax')
        st.total_taxes_collected = (st.total_taxes_collected or 0) + c_in + c_drop
    end

    local depots = M.count_depots()
    local tribute_coins, coal_amt, stipend, parts_amt, gears_amt, rep_amt = M.estimate_daily_tribute()
    if tribute_coins > 0 then
        local t_in, t_drop = delivery.deliver_coins(tribute_coins, 'depot_tribute')
        st.total_tribute_collected = (st.total_tribute_collected or 0) + t_in + t_drop
    end
    -- Always deliver depot tribute goods regardless of coin storage capacity.
    if coal_amt and coal_amt > 0 then deliver_goods('coal', coal_amt) end
    if parts_amt and parts_amt > 0 then deliver_goods('iron_parts', parts_amt) end
    if gears_amt and gears_amt > 0 then deliver_goods('gears', gears_amt) end
    if rep_amt and rep_amt > 0 then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + rep_amt
    end

    if stipend > 0 then
        local s_in, s_drop = delivery.deliver_coins(stipend, 'imperial_stipend')
        st.total_tribute_collected = (st.total_tribute_collected or 0) + s_in + s_drop
    end

    if tax_coins > 0 or tribute_coins > 0 or stipend > 0 then
        local extra = ''
        if stipend > 0 then extra = extra .. string.format(', +%d Imperial stipend', stipend) end
        if rep_amt and rep_amt > 0 then extra = extra .. string.format(', +%d Terminal rep', rep_amt) end
        local msg = string.format('Daily Treasury: +%d tax coins, +%d depot tribute (%d depots)%s',
            tax_coins, tribute_coins, depots, extra)
        M.log_chronicle(msg)
        if NOTIFY then NOTIFY.new(msg, 'info') end
    end
    return tax_coins, tribute_coins, stipend
end

-- =========================================================================
-- Off-Map Rail Scouting Expeditions
-- =========================================================================
function M.get_active_expeditions()
    return ensure_state().expeditions
end

function M.get_expedition_cost(def)
    if type(def) == 'string' then def = EXPEDITIONS_BY_ID[def] end
    if not def then return 0 end
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local mult = (rep_ok and reputation and reputation.get_expedition_cost_multiplier)
        and reputation.get_expedition_cost_multiplier() or 1.0
    return math.max(25, math.floor(def.cost * mult + 0.5))
end

function M.launch_expedition(exp_id)
    local def = EXPEDITIONS_BY_ID[exp_id]
    if not def then return false, 'expedition_invalid' end
    local st = ensure_state()
    if #st.expeditions >= MAX_ACTIVE_EXPEDITIONS then
        return false, 'expedition_max_active'
    end
    local trade = require 'train.trade'
    local cost = M.get_expedition_cost(def)
    if trade.get_total_coins() < cost then
        return false, 'trade_not_enough_coins'
    end
    trade.debit_coins(cost)
    st.expedition_seq = (st.expedition_seq or 0) + 1
    local entry = {
        id = st.expedition_seq,
        type_id = def.id,
        name = def.name,
        started_at = S.game_time or 0,
        return_at = (S.game_time or 0) + def.duration_hours * 60,
    }
    st.expeditions[#st.expeditions + 1] = entry
    M.log_chronicle(string.format('Dispatched %s (%d coins, %dh)', def.name, cost, def.duration_hours))
    return true, entry
end

local function finish_expedition(entry)
    local def = EXPEDITIONS_BY_ID[entry.type_id]
    if not def then return end
    local delivery = require 'train.delivery'
    local r = def.rewards or {}
    local parts = {}
    if r.coins and r.coins > 0 then
        delivery.deliver_coins(r.coins, 'expedition')
        parts[#parts + 1] = string.format('+%d coins', r.coins)
    end
    if r.research_points and r.research_points > 0 then
        delivery.grant_research_points(r.research_points)
        parts[#parts + 1] = string.format('+%d research pts', r.research_points)
    end
    if r.rep and r.rep ~= 0 then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + r.rep
        parts[#parts + 1] = string.format('+%d rep', r.rep)
    end
    if r.citizens and r.citizens > 0 then
        local spawned = spawn_citizens(r.citizens)
        parts[#parts + 1] = string.format('+%d citizens', spawned)
    end
    if r.resources then
        for res, amt in pairs(r.resources) do
            deliver_goods(res, amt)
            parts[#parts + 1] = string.format('+%d %s', amt, res)
        end
    end
    local st = ensure_state()
    st.expeditions_completed = (st.expeditions_completed or 0) + 1
    local summary = string.format('%s returned: %s', def.name, table.concat(parts, ', '))
    M.log_chronicle(summary)
    if NOTIFY then NOTIFY.new(summary, 'info') end
end

function M.every_minute()
    if not S or type(S.empire) ~= 'table' or type(S.empire.expeditions) ~= 'table' then return end
    local now = S.game_time or 0
    for i = #S.empire.expeditions, 1, -1 do
        local exp = S.empire.expeditions[i]
        if now >= (exp.return_at or 0) then
            table.remove(S.empire.expeditions, i)
            finish_expedition(exp)
        end
    end
end

function M.every_hour()
    if not S then return end
    local tier = M.get_tax_tier()
    if tier.hap_hr ~= 0 then
        for _, a in pairs(S.agents or {}) do
            if a and a.activity_state ~= 'dead' and a.needs and a.needs.happiness then
                a.needs.happiness.value = math.clamp((a.needs.happiness.value or 50) + tier.hap_hr, 0, 100)
            end
        end
    end
end

function M.every_day()
    M.collect_daily_revenue()
end

return M
