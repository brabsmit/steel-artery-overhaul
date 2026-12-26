-- Dynamic Supply-and-Demand City Markets & Continental Market Waves (Phase 15).
-- 1. Local City Pressure: Buying large quantities pushes that city's price up
--    (scarcity); dumping large quantities pushes it down (glut). Pressure
--    decays 15% per day back toward 0, rewarding real multi-city trade loops.
-- 2. Continental Market Waves: Every 3 game-days (after Day 2) a continent-wide
--    economic shift boosts or discounts entire commodity classes.
local M = {}

local PRESSURE_PER_UNIT = 0.0015
local MIN_PRESSURE = -0.35
local MAX_PRESSURE = 0.45
local DAILY_DECAY = 0.85

M.WAVES = {
    {
        id = 'steady',
        name = 'Steady Imperial Markets',
        desc = 'Balanced supply and demand across the continent.',
        mods = {},
    },
    {
        id = 'iron_boom',
        name = 'Ironworks Boom',
        desc = 'Industrial demand surges: iron parts, plates, ingots & gears +35%.',
        mods = {iron_parts = 1.35, iron_plates = 1.35, iron_ingots = 1.30, gears = 1.35},
    },
    {
        id = 'coal_shortage',
        name = 'Continental Coal Shortage',
        desc = 'Fuel reserves are strained: coal +45%, logs +30%.',
        mods = {coal = 1.45, logs = 1.30},
    },
    {
        id = 'harvest_bounty',
        name = 'Bumper Harvest',
        desc = 'Abundant regional harvests: fish, meat, vegetables & fruits -30%.',
        mods = {fish = 0.70, meat = 0.70, vegetables = 0.70, fruits = 0.70},
    },
    {
        id = 'building_frenzy',
        name = 'Imperial Construction Frenzy',
        desc = 'Cities are expanding: planks, glass, ceramic & furniture +35%.',
        mods = {planks = 1.35, glass = 1.35, ceramic = 1.35, furniture = 1.35},
    },
    {
        id = 'gold_rush',
        name = 'Frontier Ore Rush',
        desc = 'Smelters bid high for raw ores: gold, iron & copper ore +35%.',
        mods = {gold_ore = 1.35, iron_ore = 1.35, copper_ore = 1.35},
    },
}

local WAVES_BY_ID = {}
for _, w in ipairs(M.WAVES) do
    WAVES_BY_ID[w.id] = w
end

local function ensure_state()
    if not S then return nil end
    S.market = S.market or {
        pressure = {},
        wave_id = 'steady',
        last_wave_window = 0,
    }
    S.market.pressure = S.market.pressure or {}
    return S.market
end

function M.get_wave()
    local st = ensure_state()
    if not st then return M.WAVES[1] end
    return WAVES_BY_ID[st.wave_id] or M.WAVES[1]
end

function M.set_wave(wave_id)
    if not WAVES_BY_ID[wave_id] then return false end
    local st = ensure_state()
    if not st then return false end
    st.wave_id = wave_id
    return true
end

function M.get_local_pressure(city_key, resource)
    local st = ensure_state()
    if not st or not city_key or not resource then return 0 end
    local city_tbl = st.pressure[city_key]
    return (city_tbl and city_tbl[resource]) or 0
end

-- Called AFTER a buy (+qty) or sell (-qty) clears at a city.
function M.record_trade(city_key, resource, delta_qty)
    local st = ensure_state()
    if not st or not city_key or not resource then return end
    local qty = tonumber(delta_qty) or 0
    if qty == 0 then return end
    st.pressure[city_key] = st.pressure[city_key] or {}
    local cur = st.pressure[city_key][resource] or 0
    local next_p = math.max(MIN_PRESSURE, math.min(MAX_PRESSURE, cur + qty * PRESSURE_PER_UNIT))
    st.pressure[city_key][resource] = next_p
end

function M.get_price_multiplier(city_key, resource)
    local wave = M.get_wave()
    local wave_mult = (wave.mods and wave.mods[resource]) or 1.0
    local local_p = city_key and M.get_local_pressure(city_key, resource) or 0
    local ok_s, seasons = pcall(require, 'train.seasons')
    local season_mult = (ok_s and seasons and seasons.get_trade_price_multiplier)
        and seasons.get_trade_price_multiplier(resource) or 1.0
    return math.max(0.50, math.min(2.00, wave_mult * (1.0 + local_p) * season_mult))
end

-- Exact average of clamp(base * (1 + p), 0.50, 2.00) over the pressure interval [p_start, p_end].
local function avg_clamped_pressure_interval(base, p_start, p_end)
    local a = math.min(p_start, p_end)
    local b = math.max(p_start, p_end)
    local span = b - a
    if span <= 1e-12 or base <= 0 then
        return math.max(0.50, math.min(2.00, base * (1.0 + a)))
    end
    local p_lo = 0.50 / base - 1.0
    local p_hi = 2.00 / base - 1.0
    local integral = 0
    local hi1 = math.min(b, p_lo)
    if hi1 > a then
        integral = integral + 0.50 * (hi1 - a)
    end
    local lo2 = math.max(a, p_lo)
    local hi2 = math.min(b, p_hi)
    if hi2 > lo2 then
        integral = integral + base * (1.0 + (lo2 + hi2) * 0.5) * (hi2 - lo2)
    end
    local lo3 = math.max(a, p_hi)
    if b > lo3 then
        integral = integral + 2.00 * (b - lo3)
    end
    return integral / span
end

-- Exact average market multiplier integrated per-unit along the clamped local
-- pressure curve for an order of `delta_qty` (+qty for buy, -qty for sell).
-- Exact piecewise integration guarantees split orders and bulk orders integrate
-- identically in reverse, eliminating both bulk and split pump-and-dump exploits.
function M.get_order_average_multiplier(city_key, resource, delta_qty)
    local wave = M.get_wave()
    local wave_mult = (wave.mods and wave.mods[resource]) or 1.0
    local ok_s, seasons = pcall(require, 'train.seasons')
    local season_mult = (ok_s and seasons and seasons.get_trade_price_multiplier)
        and seasons.get_trade_price_multiplier(resource) or 1.0
    local base = wave_mult * season_mult
    local qty = math.abs(tonumber(delta_qty) or 0)
    local p0 = city_key and M.get_local_pressure(city_key, resource) or 0
    if not city_key or qty <= 0 then
        return math.max(0.50, math.min(2.00, base * (1.0 + p0)))
    end
    if delta_qty > 0 then
        local max_ramp = math.max(0, (MAX_PRESSURE - p0) / PRESSURE_PER_UNIT)
        if qty <= max_ramp then
            return avg_clamped_pressure_interval(base, p0, p0 + qty * PRESSURE_PER_UNIT)
        end
        local ramp_part = max_ramp > 0 and (max_ramp * avg_clamped_pressure_interval(base, p0, MAX_PRESSURE)) or 0
        local tail_mult = math.max(0.50, math.min(2.00, base * (1.0 + MAX_PRESSURE)))
        return (ramp_part + (qty - max_ramp) * tail_mult) / qty
    else
        local max_ramp = math.max(0, (p0 - MIN_PRESSURE) / PRESSURE_PER_UNIT)
        if qty <= max_ramp then
            return avg_clamped_pressure_interval(base, p0 - qty * PRESSURE_PER_UNIT, p0)
        end
        local ramp_part = max_ramp > 0 and (max_ramp * avg_clamped_pressure_interval(base, MIN_PRESSURE, p0)) or 0
        local tail_mult = math.max(0.50, math.min(2.00, base * (1.0 + MIN_PRESSURE)))
        return (ramp_part + (qty - max_ramp) * tail_mult) / qty
    end
end

function M.every_day()
    local st = ensure_state()
    if not st then return end

    -- Decay local city pressure toward equilibrium (0) each day.
    for ck, res_tbl in pairs(st.pressure) do
        local any_left = false
        for res, val in pairs(res_tbl) do
            local decayed = val * DAILY_DECAY
            if math.abs(decayed) < 0.01 then
                res_tbl[res] = nil
            else
                res_tbl[res] = decayed
                any_left = true
            end
        end
        if not any_left then
            st.pressure[ck] = nil
        end
    end

    -- Rotate continental wave every 3 game-days (after initial steady days 1-2).
    local day = math.floor(((S and S.game_time) or 0) / 1440) + 1
    local window = math.floor((day - 1) / 3)
    if window > 0 and window ~= (st.last_wave_window or 0) then
        st.last_wave_window = window
        -- Pick from active waves (indices 2..#M.WAVES)
        local active_count = #M.WAVES - 1
        local idx = ((window - 1) % active_count) + 2
        local next_wave = M.WAVES[idx]
        if next_wave and next_wave.id ~= st.wave_id then
            st.wave_id = next_wave.id
            local msg = string.format('Market Wave: %s — %s', next_wave.name, next_wave.desc)
            if NOTIFY then NOTIFY.new(msg, 'info') end
            local ok_e, empire = pcall(require, 'train.empire')
            if ok_e and empire and empire.log_chronicle then
                empire.log_chronicle(msg)
            end
        end
    end
end

return M
