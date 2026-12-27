-- Rail Baron Founding Charters / Starting Origins (Phase 17).
-- Lets the player choose one permanent founding identity for their rail-state
-- (selectable once per campaign in Directory -> Governance while Day <= 3,
-- or anytime in Sandbox/Freeplay), delivering immediate starting supplies plus
-- permanent empire-wide modifiers for high replayability.
local M = {}

M.MAX_SELECT_DAY = 3

M.ORIGINS = {
    {
        id = 'iron_syndicate',
        name = 'Iron Syndicate Charter',
        summary = '+15% workshop production, +20 Guild approval, starts with +150 iron parts & +100 coal',
        prod_bonus = 0.15,
        guild_bonus = 20,
        starter_goods = {iron_parts = 150, coal = 100},
    },
    {
        id = 'merchant_league',
        name = 'Grand Merchant League',
        summary = '-10% city buy, +10% sell, +15% contracts, +20 Syndicate approval, starts with +600 coins',
        buy_mult = 0.90,
        sell_bonus = 0.10,
        contract_bonus = 0.15,
        merchant_bonus = 20,
        starter_coins = 600,
    },
    {
        id = 'imperial_academy',
        name = 'Imperial Academy Expedition',
        summary = '+25% research speed, +35% citizen XP gain, +15 Commons approval, starts with +2 Research Points',
        research_bonus = 0.25,
        xp_mult = 1.35,
        commons_bonus = 15,
        starter_rp = 2,
    },
    {
        id = 'pioneer_guild',
        name = 'Sovereign Pioneer Guild',
        summary = '+12% max train speed, -10% fuel burn, +50 Emperor rep, +2 extra starting citizens',
        speed_mult = 1.12,
        fuel_time_mult = 1.11,
        starter_rep = 50,
        starter_citizens = 2,
    },
}

local ORIGINS_BY_ID = {}
for _, o in ipairs(M.ORIGINS) do
    ORIGINS_BY_ID[o.id] = o
end

local function ensure_state()
    if not S then return nil end
    if type(S.origin) ~= 'table' then
        S.origin = {selected_id = nil, prompted_day1 = false, warned_day3 = false}
    end
    return S.origin
end

function M.get_selected()
    local st = ensure_state()
    if not st or not st.selected_id then return nil end
    return ORIGINS_BY_ID[st.selected_id]
end

function M.can_choose()
    if not S then return false end
    if M.get_selected() ~= nil then return false end
    if S.is_sandbox_mode then return true end
    local day = math.floor((S.game_time or 0) / 1440) + 1
    local st = ensure_state()
    local max_day = (st and st.grace_until_day) or M.MAX_SELECT_DAY
    return day <= max_day
end

-- Called when a save finishes loading: grants legacy pre-v2.0 saves past Day 3
-- a one-time 2-day grace window to sign a Founding Charter, and prompts Day-1 players.
function M.maybe_prompt_charter()
    if not S then return end
    local st = ensure_state()
    if st.selected_id or not M.can_choose() or st.prompted_day1 then return end
    -- Defer until the Welcome popup ('msg') is closed so the toast doesn't cover it.
    if GAME and GAME.game_state == 'msg' then return end
    st.prompted_day1 = true
    if NOTIFY then
        if S.is_sandbox_mode then
            NOTIFY.new('Founding Charter available! Press F2 -> Governance to sign your Rail Baron Charter anytime in Freeplay.', 'info')
        else
            local max_day = st.grace_until_day or M.MAX_SELECT_DAY
            NOTIFY.new(string.format('Founding Charter available! Press F2 -> Governance to sign your Rail Baron Charter by Day %d.', max_day), 'info')
        end
    end
end

function M.on_game_loaded()
    if not S then return end
    local day = math.floor((S.game_time or 0) / 1440) + 1
    local was_missing = (S.origin == nil)
    local st = ensure_state()
    if was_missing and not st.selected_id and day > M.MAX_SELECT_DAY and not S.is_sandbox_mode then
        st.grace_until_day = day + 2
    end
    M.maybe_prompt_charter()
end

function M.every_day()
    if not S then return end
    local st = ensure_state()
    if not st or st.selected_id or S.is_sandbox_mode then return end
    local day = math.floor((S.game_time or 0) / 1440) + 1
    local max_day = st.grace_until_day or M.MAX_SELECT_DAY
    if day == max_day and not st.warned_day3 then
        st.warned_day3 = true
        if NOTIFY then
            NOTIFY.new('Final day to sign a Founding Charter! Open Directory (F2 -> Governance) today.', 'warning')
        end
    end
end

local function deliver_goods(resource, amount)
    require('train.delivery').deliver_goods(resource, amount, 'origin_charter')
end

function M.select_origin(id)
    local def = ORIGINS_BY_ID[id]
    if not def then return false, 'origin_invalid' end
    if M.get_selected() ~= nil then return false, 'origin_already_selected' end
    if not M.can_choose() then return false, 'origin_window_closed' end

    local st = ensure_state()
    st.selected_id = def.id
    local delivery = require 'train.delivery'

    if def.starter_goods then
        for res, amt in pairs(def.starter_goods) do
            delivery.deliver_goods(res, amt, 'origin_charter')
        end
    end
    if def.starter_coins and def.starter_coins > 0 then
        delivery.deliver_coins(def.starter_coins, 'origin_charter')
    end
    if def.starter_rp and def.starter_rp > 0 then
        delivery.grant_research_points(def.starter_rp)
    end
    if def.starter_rep and def.starter_rep ~= 0 then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + def.starter_rep
    end
    if def.starter_citizens and def.starter_citizens > 0 then
        local AGENTS = require 'agents.AGENTS'
        local tx, ty = delivery.find_safe_drop_tile()
        local races = {'human', 'elf', 'orc'}
        for i = 1, def.starter_citizens do
            local proto = AGENTS.get_prototype(races[((i - 1) % #races) + 1])
            if proto then AGENTS.create(proto, tx, ty) end
        end
    end

    local msg = string.format('Founding Charter Signed: %s! (%s)', def.name, def.summary)
    if NOTIFY then NOTIFY.new(msg, 'info') end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle then
        empire.log_chronicle(msg)
    end
    return true, def
end

function M.get_production_bonus()
    local o = M.get_selected()
    return (o and o.prod_bonus) or 0
end

function M.get_research_bonus()
    local o = M.get_selected()
    return (o and o.research_bonus) or 0
end

function M.get_buy_multiplier()
    local o = M.get_selected()
    return (o and o.buy_mult) or 1.0
end

function M.get_sell_bonus()
    local o = M.get_selected()
    return (o and o.sell_bonus) or 0
end

function M.get_contract_bonus()
    local o = M.get_selected()
    return (o and o.contract_bonus) or 0
end

function M.get_xp_multiplier()
    local o = M.get_selected()
    return (o and o.xp_mult) or 1.0
end

function M.get_speed_multiplier()
    local o = M.get_selected()
    return (o and o.speed_mult) or 1.0
end

function M.get_fuel_time_multiplier()
    local o = M.get_selected()
    return (o and o.fuel_time_mult) or 1.0
end

function M.get_faction_bonus(faction_id)
    local o = M.get_selected()
    if not o then return 0 end
    if faction_id == 'industrialists' then return o.guild_bonus or 0 end
    if faction_id == 'merchants' then return o.merchant_bonus or 0 end
    if faction_id == 'commons' then return o.commons_bonus or 0 end
    return 0
end

return M
