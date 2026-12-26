-- Frostpunk-Style Timed Emergency Protocols (Phase 16).
-- High-stakes 24-hour measures (48h cooldown) with tangible crisis utility
-- and real political/morale/fuel tradeoffs.
local M = {}

local DURATION_MINS = 24 * 60
local COOLDOWN_MINS = 48 * 60

M.PROTOCOLS = {
    {
        id = 'emergency_overclock',
        name = 'Emergency Overclock',
        desc = '24h: +60% prod & research, +25% engine power | Cost: -3/hr happiness, -10 Commons',
    },
    {
        id = 'emergency_rationing',
        name = 'Emergency Vault Rationing',
        desc = '24h: +80 clean water & +80 meat immediately | Cost: -2/hr happiness while active',
    },
    {
        id = 'martial_rail_law',
        name = 'Martial Rail Law',
        desc = '24h: Sweeps all dirt, negates faction penalties, +20% taxes | Cost: -25 rep, -15 Commons',
    },
    {
        id = 'full_steam_ahead',
        name = 'Full Steam Ahead',
        desc = '24h: +35% max train speed & ignores Winter slowdown | Cost: +30% engine fuel burn',
    },
}

local PROTOCOLS_BY_ID = {}
for _, p in ipairs(M.PROTOCOLS) do
    PROTOCOLS_BY_ID[p.id] = p
end

local function ensure_state()
    if not S then return nil end
    S.protocols = S.protocols or {
        active_until = {},
        cooldown_until = {},
    }
    S.protocols.active_until = S.protocols.active_until or {}
    S.protocols.cooldown_until = S.protocols.cooldown_until or {}
    return S.protocols
end

local function now_min()
    return (S and S.game_time) or 0
end

function M.is_active(id)
    local st = ensure_state()
    if not st then return false end
    return (st.active_until[id] or 0) > now_min()
end

function M.get_remaining_hours(id)
    local st = ensure_state()
    if not st then return 0 end
    local rem = (st.active_until[id] or 0) - now_min()
    return rem > 0 and math.ceil(rem / 60) or 0
end

function M.get_cooldown_hours(id)
    local st = ensure_state()
    if not st then return 0 end
    local rem = (st.cooldown_until[id] or 0) - now_min()
    return rem > 0 and math.ceil(rem / 60) or 0
end

local function deliver_emergency_goods(resource, amount)
    require('train.delivery').deliver_goods(resource, amount, 'emergency_protocol')
end

function M.activate(id)
    local def = PROTOCOLS_BY_ID[id]
    if not def then return false, 'protocol_invalid' end
    if M.is_active(id) then return false, 'protocol_already_active' end
    if M.get_cooldown_hours(id) > 0 then return false, 'protocol_on_cooldown' end
    local st = ensure_state()
    local now = now_min()
    st.active_until[id] = now + DURATION_MINS
    st.cooldown_until[id] = now + DURATION_MINS + COOLDOWN_MINS

    if id == 'emergency_rationing' then
        deliver_emergency_goods('water', 80)
        deliver_emergency_goods('meat', 80)
    elseif id == 'martial_rail_law' then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) - 25
        local ok_d, dirt = pcall(require, 'grid.dirt')
        local to_clean = {}
        for _, cell in pairs(S.grid or {}) do
            if cell and cell.dirt then
                to_clean[#to_clean + 1] = {cell.dirt.tile_x, cell.dirt.tile_y}
            end
        end
        if ok_d and dirt and dirt.remove_dirt then
            for _, pos in ipairs(to_clean) do
                dirt.remove_dirt(pos[1], pos[2])
            end
            if dirt.recount_dirt then dirt.recount_dirt() end
        else
            S.dirt_count = 0
        end
    end

    local msg = string.format('Emergency Protocol Enacted: %s (24h)!', def.name)
    if NOTIFY then NOTIFY.new(msg, 'warning') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(msg)
    end
    return true
end

function M.get_production_bonus() return M.is_active('emergency_overclock') and 0.60 or 0 end
function M.get_research_bonus() return M.is_active('emergency_overclock') and 0.60 or 0 end
function M.get_engine_power_multiplier() return M.is_active('emergency_overclock') and 1.25 or 1.0 end
function M.get_tax_bonus() return M.is_active('martial_rail_law') and 0.20 or 0 end
function M.is_faction_penalty_suppressed() return M.is_active('martial_rail_law') end
function M.get_speed_multiplier() return M.is_active('full_steam_ahead') and 1.35 or 1.0 end
function M.ignores_winter_slowdown() return M.is_active('full_steam_ahead') end
function M.get_fuel_time_multiplier() return M.is_active('full_steam_ahead') and 0.77 or 1.0 end

function M.get_commons_penalty()
    local pen = 0
    if M.is_active('emergency_overclock') then pen = pen - 10 end
    if M.is_active('martial_rail_law') then pen = pen - 15 end
    return pen
end

function M.every_hour()
    if not S or not S.agents then return end
    local delta = 0
    if M.is_active('emergency_overclock') then delta = delta - 3 end
    if M.is_active('emergency_rationing') then delta = delta - 2 end
    if delta == 0 then return end
    local nps = require 'agents.needs_properties_statuses'
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' then
            nps.instant_need_change(a, 'happiness', delta)
        end
    end
end

return M
