-- 4-Season Continental Climate Cycle (Phase 15).
-- Every 7 game-days the continent rotates through Spring, Summer, Autumn,
-- and Winter, reshaping water collection, train speed, fuel burn, workshop
-- pacing, contract payouts, winter commodity markets, and citizen morale.
local M = {}

local DAYS_PER_SEASON = 7
M.DAYS_PER_SEASON = DAYS_PER_SEASON

M.SEASONS = {
    {
        id = 'spring',
        name = 'Spring Thaw',
        water_mult = 1.25,
        speed_mult = 1.00,
        fuel_time_mult = 1.00,
        prod_mult = 1.00,
        contract_mult = 1.00,
        morale_hr = 0.5,
        thirst_hr = 0,
        summary = '+25% atmospheric water, +0.5/hr morale (mild rails)',
    },
    {
        id = 'summer',
        name = 'High Summer',
        water_mult = 0.75,
        speed_mult = 1.10,
        fuel_time_mult = 1.00,
        prod_mult = 1.00,
        contract_mult = 1.00,
        morale_hr = 0,
        thirst_hr = -0.4,
        summary = '+10% max train speed, -25% atmospheric water, +thirst',
    },
    {
        id = 'autumn',
        name = 'Autumn Harvest',
        water_mult = 1.00,
        speed_mult = 1.00,
        fuel_time_mult = 1.00,
        prod_mult = 1.25,
        contract_mult = 1.20,
        morale_hr = 0.25,
        thirst_hr = 0,
        summary = '+25% production speed, +20% city contract payouts (stockpile for winter!)',
    },
    {
        id = 'winter',
        name = 'The Long Frost',
        water_mult = 0.85,
        speed_mult = 0.85,
        fuel_time_mult = 0.80, -- engines burn through fuel 25% faster
        prod_mult = 1.00,
        contract_mult = 1.10,
        morale_hr = -1.0, -- mitigated by warming infrastructure
        thirst_hr = 0,
        winter_goods = {coal = 1.30, planks = 1.30, logs = 1.25},
        summary = '-15% train speed, +25% engine fuel burn, cold morale penalty (mitigated by heat/electrification), +30% coal/planks prices',
    },
}

local SEASONS_BY_ID = {}
for _, s in ipairs(M.SEASONS) do
    SEASONS_BY_ID[s.id] = s
end

local function ensure_state()
    if not S then return nil end
    S.seasons = S.seasons or {
        last_season_id = 'spring',
        override_id = nil,
    }
    return S.seasons
end

function M.get_day_number()
    local mins = (S and S.game_time) or 0
    return math.floor(mins / 1440) + 1
end

function M.get_current()
    local st = ensure_state()
    if st and st.override_id and SEASONS_BY_ID[st.override_id] then
        return SEASONS_BY_ID[st.override_id]
    end
    local day0 = math.max(0, M.get_day_number() - 1)
    local idx = (math.floor(day0 / DAYS_PER_SEASON) % #M.SEASONS) + 1
    return M.SEASONS[idx]
end

function M.get_day_in_season()
    local day0 = math.max(0, M.get_day_number() - 1)
    return (day0 % DAYS_PER_SEASON) + 1
end

function M.set_override(season_id)
    local st = ensure_state()
    if not st then return false end
    if season_id == nil then
        st.override_id = nil
        return true
    end
    if not SEASONS_BY_ID[season_id] then return false end
    st.override_id = season_id
    return true
end

function M.is_train_warmed()
    if not S then return false end
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.is_electrified and wonder.is_electrified() then
        return true
    end
    local ok_g, gov = pcall(require, 'train.governance')
    if ok_g and gov and gov.is_edict_active and gov.is_edict_active('festival_rations') then
        return true
    end
    for _, b in pairs(S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed then
            local id = b.p.id or b.p.title
            if id == 'bathhouse' or id == 'iron_cathedral' or id == 'pleasure_palace' then
                return true
            end
        end
    end
    return false
end

function M.get_water_multiplier() return M.get_current().water_mult end
function M.get_speed_multiplier() return M.get_current().speed_mult end
function M.get_fuel_time_multiplier() return M.get_current().fuel_time_mult end
function M.get_production_multiplier() return M.get_current().prod_mult end
function M.get_contract_multiplier() return M.get_current().contract_mult end

function M.get_trade_price_multiplier(resource)
    local s = M.get_current()
    if s.winter_goods and s.winter_goods[resource] then
        return s.winter_goods[resource]
    end
    return 1.0
end

function M.every_day()
    local st = ensure_state()
    if not st then return end
    local cur = M.get_current()
    if st.last_season_id ~= cur.id then
        st.last_season_id = cur.id
        local msg = string.format('Season Changed: %s — %s', cur.name, cur.summary)
        if NOTIFY then NOTIFY.new(msg, cur.id == 'winter' and 'warning' or 'info') end
        local ok_e, empire = pcall(require, 'train.empire')
        if ok_e and empire and empire.log_chronicle then
            empire.log_chronicle(msg)
        end
    end
end

function M.every_hour()
    if not S or not S.agents then return end
    local cur = M.get_current()
    local morale = cur.morale_hr or 0
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_active_crisis_cold_penalty then
        morale = morale + wonder.get_active_crisis_cold_penalty()
    end
    if morale < 0 and M.is_train_warmed() then
        morale = 0 -- warmed train shrugs off winter & Great Frost chill
    end
    local thirst = cur.thirst_hr or 0
    if morale == 0 and thirst == 0 then return end
    local nps = require 'agents.needs_properties_statuses'
    local ok_tr, traits = pcall(require, 'agents.traits')
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' then
            local a_morale = morale
            if cur.id == 'winter' and a_morale < 0 and ok_tr and traits and traits.is_cold_immune and traits.is_cold_immune(a) then
                a_morale = a_morale * 0.33 -- Cold-hardy citizens shrug off 67% of winter chill
            end
            if a_morale ~= 0 then nps.instant_need_change(a, 'happiness', a_morale) end
            if thirst ~= 0 then nps.instant_need_change(a, 'drinks', thirst) end
        end
    end
end

return M
