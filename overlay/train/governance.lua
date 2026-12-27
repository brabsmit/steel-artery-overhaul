-- Songs of Syx-inspired Civic Governance for Steel Artery:
--   1. Imperial Rail Edicts (up to 2 active decrees with real tradeoffs)
--   2. Multi-Species Civic Harmony (Humans, Elves, Orcs each have distinct
--      civic desires; hitting >= 70% unlocks active empire-wide boons)
--   3. Mayor's Titles & Milestones (8 permanent deeds with tangible rewards)
local M = {}

local MAX_ACTIVE_EDICTS = 2
local THRIVING_THRESHOLD = 70

M.MAX_ACTIVE_EDICTS = MAX_ACTIVE_EDICTS
M.THRIVING_THRESHOLD = THRIVING_THRESHOLD

M.EDICTS = {
    {
        id = 'overdrive_shifts',
        name = 'Stakhanovite Shift Decree',
        desc = '+35% production speed across all workshops. Slightly lowers hourly citizen happiness (-1/hr).',
    },
    {
        id = 'festival_rations',
        name = 'Imperial Feast Decree',
        desc = '+4 hourly happiness for every citizen aboard. Costs 20 coins/day upkeep.',
        daily_cost = 20,
    },
    {
        id = 'merchant_charter',
        name = 'Free Merchant Guild Charter',
        desc = '-10% city buy prices, +20% contract payouts, and +50 bonus coal on depot refuel.',
    },
    {
        id = 'scholarly_patronage',
        name = 'Academy Patronage Decree',
        desc = '+50% research output in all Research Centers & Observatories. Costs 30 coins/day upkeep.',
        daily_cost = 30,
    },
    {
        id = 'iron_discipline',
        name = 'Iron Rail Discipline',
        desc = 'Automatically sweeps up to 2 stray dirt spots every hour to keep the train spotless.',
    },
    {
        id = 'open_carriages',
        name = 'Open-Door Asylum Decree',
        desc = 'Attracts a free new passenger aboard every 12 game-hours (up to 60 pop).',
    },
}

local EDICTS_BY_ID = {}
for _, e in ipairs(M.EDICTS) do
    EDICTS_BY_ID[e.id] = e
end

local function ensure_state()
    S.governance = S.governance or {
        active_edicts = {},
        edict_order = {},
        unlocked_titles = {},
        last_asylum_hour = 0,
    }
    S.governance.active_edicts = S.governance.active_edicts or {}
    S.governance.edict_order = S.governance.edict_order or {}
    S.governance.unlocked_titles = S.governance.unlocked_titles or {}
    return S.governance
end

function M.is_edict_active(id)
    if not S or type(S.governance) ~= 'table' or type(S.governance.active_edicts) ~= 'table' then
        return false
    end
    return S.governance.active_edicts[id] == true
end

function M.get_active_edict_count()
    local st = ensure_state()
    local n = 0
    for _, active in pairs(st.active_edicts) do
        if active then n = n + 1 end
    end
    return n
end

function M.get_max_active_edicts()
    local rep_ok, reputation = pcall(require, 'train.reputation')
    local extra = (rep_ok and reputation and reputation.get_extra_edict_slots)
        and reputation.get_extra_edict_slots() or 0
    return MAX_ACTIVE_EDICTS + extra
end

local function remove_edict_from_order(st, id)
    if type(st.edict_order) ~= 'table' then return end
    for i = #st.edict_order, 1, -1 do
        if st.edict_order[i] == id then
            table.remove(st.edict_order, i)
        end
    end
end

function M.enforce_edict_cap()
    if not S then return end
    local st = ensure_state()
    local max_slots = M.get_max_active_edicts()
    while M.get_active_edict_count() > max_slots do
        local dropped_id = nil
        -- Prefer revoking the most recently enacted edict first.
        for i = #st.edict_order, 1, -1 do
            local cid = st.edict_order[i]
            if st.active_edicts[cid] then
                dropped_id = cid
                table.remove(st.edict_order, i)
                break
            end
        end
        if not dropped_id then
            for i = #M.EDICTS, 1, -1 do
                local cid = M.EDICTS[i].id
                if st.active_edicts[cid] then
                    dropped_id = cid
                    break
                end
            end
        end
        if not dropped_id then break end
        st.active_edicts[dropped_id] = nil
        remove_edict_from_order(st, dropped_id)
        local def = EDICTS_BY_ID[dropped_id]
        if NOTIFY and def then
            NOTIFY.new('Imperial Edict revoked (rank too low): ' .. def.name, 'warning')
        end
    end
end

function M.toggle_edict(id)
    if not EDICTS_BY_ID[id] then return false, 'edict_invalid' end
    local st = ensure_state()
    -- Handle turning OFF an active edict before enforcing cap so revoking doesn't drop two edicts.
    if st.active_edicts[id] then
        st.active_edicts[id] = nil
        remove_edict_from_order(st, id)
        M.enforce_edict_cap()
        return true, false
    end
    M.enforce_edict_cap()
    if M.get_active_edict_count() >= M.get_max_active_edicts() then
        return false, 'edict_max_active'
    end
    st.active_edicts[id] = true
    remove_edict_from_order(st, id)
    table.insert(st.edict_order, id)
    return true, true
end

-- =========================================================================
-- Multi-Species Civic Harmony (Humans, Elves, Orcs)
-- =========================================================================
local SPECIES_TASTES = {
    human = {
        label = 'Humans',
        boon = '+15% research speed & +10% contract payouts',
        weights = {
            general_store = 25,
            tavern_restaurant = 25,
            social_center = 18,
            grand_observatory = 30,
            iron_cathedral = 30,
            rail_amphitheater = 25,
            grand_bazaar = 30,
            hall_of_justice = 25,
            pleasure_palace = 25,
            tax_office = 10,
            luxury_cabin = 15,
            research_center = 12,
        },
        depot_bonus = 20,
    },
    elf = {
        label = 'Elves',
        boon = '+20% research speed & +2 hourly Elf happiness',
        weights = {
            bathhouse = 28,
            verdant_dome = 35,
            luxury_cabin = 25,
            apothecary_clinic = 22,
            grand_observatory = 30,
            iron_cathedral = 30,
            hall_of_justice = 25,
            pleasure_palace = 30,
            sand_filter = 10,
            steam_distiller = 15,
        },
        clean_bonus = 20, -- when S.dirt_count <= 5
    },
    orc = {
        label = 'Orcs',
        boon = '+20% production speed across all workshops',
        weights = {
            industrial_furnace = 20,
            forge_workshop = 20,
            small_forge = 15,
            charcoal_kiln = 18,
            engine_t1 = 12,
            engine_t2 = 20,
            engine_t3 = 30,
            engine_t4 = 35,
            tavern_restaurant = 22,
            rail_amphitheater = 35,
            iron_cathedral = 25,
        },
    },
}

local function count_builded_by_title()
    local counts = {}
    local total = 0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed then
            local key = b.p.id or b.p.title
            if key then
                counts[key] = (counts[key] or 0) + 1
            end
            total = total + 1
        end
    end
    return counts, total
end

local function count_depots()
    local n = 0
    for _, owned in pairs(S and S.city_depots or {}) do
        if owned then n = n + 1 end
    end
    return n
end

local harmony_cache_S, harmony_cache_key, harmony_cache_val = nil, nil, nil

function M.compute_harmony()
    local b_rev = (T and T.building_structure_revision) or -1
    local ok_w, wonder = pcall(require, 'train.wonder')
    local w_bonus = (ok_w and wonder and wonder.get_harmony_bonus) and wonder.get_harmony_bonus() or 0
    local depots = count_depots()
    local is_clean = ((S and S.dirt_count) or 0) <= 5
    local key = string.format('%d:%d:%d:%s:%d', S and S.last_min or -1, b_rev, depots, tostring(is_clean), w_bonus)
    if harmony_cache_val and harmony_cache_S == S and harmony_cache_key == key then
        return harmony_cache_val
    end

    local counts = count_builded_by_title()
    local result = {}

    for race, spec in pairs(SPECIES_TASTES) do
        local score = 0
        for b_id, pts in pairs(spec.weights) do
            local c = counts[b_id] or 0
            if c > 0 then
                -- First instance gives full points, second gives half (rewards diversity).
                score = score + pts + (c > 1 and math.floor(pts * 0.5) or 0)
            end
        end
        if spec.depot_bonus and depots > 0 then
            score = score + math.min(spec.depot_bonus * 2, depots * spec.depot_bonus)
        end
        if spec.clean_bonus and is_clean then
            score = score + spec.clean_bonus
        end
        score = score + w_bonus
        score = math.min(100, score)
        result[race] = {
            race = race,
            label = spec.label,
            score = score,
            thriving = score >= THRIVING_THRESHOLD,
            boon = spec.boon,
        }
    end
    harmony_cache_S = S
    harmony_cache_key = key
    harmony_cache_val = result
    return result
end

-- Live empire multipliers consumed by production, research, trade, and contracts.
function M.get_production_multiplier()
    local mult = 1.0
    if M.is_edict_active('overdrive_shifts') then
        mult = mult + 0.35
    end
    local harmony = M.compute_harmony()
    if harmony.orc and harmony.orc.thriving then
        mult = mult + 0.20
    end
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_production_bonus then
        mult = mult + wonder.get_production_bonus()
    end
    local ok_f, factions = pcall(require, 'train.factions')
    if ok_f and factions and factions.get_production_bonus then
        mult = mult + factions.get_production_bonus()
    end
    local ok_p, protocols = pcall(require, 'train.protocols')
    if ok_p and protocols and protocols.get_production_bonus then
        mult = mult + protocols.get_production_bonus()
    end
    local ok_o, origins = pcall(require, 'train.origins')
    if ok_o and origins and origins.get_production_bonus then
        mult = mult + origins.get_production_bonus()
    end
    local ok_s, seasons = pcall(require, 'train.seasons')
    if ok_s and seasons and seasons.get_production_multiplier then
        mult = mult * seasons.get_production_multiplier()
    end
    return math.max(0.25, mult)
end

function M.get_research_multiplier()
    local mult = 1.0
    if M.is_edict_active('scholarly_patronage') then
        mult = mult + 0.50
    end
    local harmony = M.compute_harmony()
    if harmony.human and harmony.human.thriving then
        mult = mult + 0.15
    end
    if harmony.elf and harmony.elf.thriving then
        mult = mult + 0.20
    end
    local ok_w, wonder = pcall(require, 'train.wonder')
    if ok_w and wonder and wonder.get_research_bonus then
        mult = mult + wonder.get_research_bonus()
    end
    local ok_f, factions = pcall(require, 'train.factions')
    if ok_f and factions and factions.get_research_bonus then
        mult = mult + factions.get_research_bonus()
    end
    local ok_p, protocols = pcall(require, 'train.protocols')
    if ok_p and protocols and protocols.get_research_bonus then
        mult = mult + protocols.get_research_bonus()
    end
    local ok_o, origins = pcall(require, 'train.origins')
    if ok_o and origins and origins.get_research_bonus then
        mult = mult + origins.get_research_bonus()
    end
    return math.max(0.25, mult)
end

function M.get_contract_payout_multiplier()
    local mult = 1.0
    if M.is_edict_active('merchant_charter') then
        mult = mult + 0.20
    end
    local harmony = M.compute_harmony()
    if harmony.human and harmony.human.thriving then
        mult = mult + 0.10
    end
    local ok_f, factions = pcall(require, 'train.factions')
    if ok_f and factions and factions.get_contract_bonus then
        mult = mult + factions.get_contract_bonus()
    end
    local ok_o, origins = pcall(require, 'train.origins')
    if ok_o and origins and origins.get_contract_bonus then
        mult = mult + origins.get_contract_bonus()
    end
    local ok_s, seasons = pcall(require, 'train.seasons')
    if ok_s and seasons and seasons.get_contract_multiplier then
        mult = mult * seasons.get_contract_multiplier()
    end
    return math.max(0.50, mult)
end

function M.get_trade_buy_multiplier()
    return M.is_edict_active('merchant_charter') and 0.90 or 1.0
end

-- =========================================================================
-- Mayor's Titles & Milestones
-- =========================================================================
local function count_living_agents()
    local n = 0
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then n = n + 1 end
    end
    return n
end

local function spawn_free_citizen()
    local AGENTS = require 'agents.AGENTS'
    local delivery = require 'train.delivery'
    local tx, ty = delivery.find_safe_drop_tile()
    local races = {'human', 'elf', 'orc'}
    local st = ensure_state()
    st.asylum_seq = (st.asylum_seq or 0) + 1
    local race = races[((st.asylum_seq - 1) % #races) + 1]
    local proto = AGENTS.get_prototype(race)
    if proto then
        return AGENTS.create(proto, tx, ty)
    end
    return nil
end

local function grant_title_reward(reward)
    if not reward then return end
    local delivery = require 'train.delivery'
    if reward.coins and reward.coins > 0 then
        delivery.deliver_coins(reward.coins, 'title_reward')
    end
    if reward.rep and reward.rep ~= 0 then
        S.reputation = S.reputation or {}
        S.reputation.imperor = (S.reputation.imperor or 0) + reward.rep
    end
    if reward.research_points and reward.research_points > 0 then
        delivery.grant_research_points(reward.research_points)
    end
    if reward.citizens and reward.citizens > 0 then
        for _ = 1, reward.citizens do
            spawn_free_citizen()
        end
    end
end

M.TITLES = {
    {
        id = 'iron_pioneer',
        name = 'Iron Pioneer',
        goal = 'Operate 15 finished buildings',
        reward_text = '+200 coins',
        reward = {coins = 200},
        check = function(ctx) return ctx.total_buildings >= 15 end,
    },
    {
        id = 'master_architect',
        name = 'Master Rail Architect',
        goal = 'Operate 45 finished buildings',
        reward_text = '+1 research point',
        reward = {research_points = 1},
        check = function(ctx) return ctx.total_buildings >= 45 end,
    },
    {
        id = 'rail_baron',
        name = 'Rail Baron',
        goal = 'Establish a permanent City Rail Depot',
        reward_text = '+300 coins, +25 rep',
        reward = {coins = 300, rep = 25},
        check = function(ctx) return ctx.depots >= 1 end,
    },
    {
        id = 'merchant_prince',
        name = 'Merchant Prince',
        goal = 'Complete 3 City Contracts',
        reward_text = '+500 coins, +40 rep',
        reward = {coins = 500, rep = 40},
        check = function(ctx) return ((S and S.city_contracts_completed) or 0) >= 3 end,
    },
    {
        id = 'continental_explorer',
        name = 'Continental Explorer',
        goal = 'Travel 50 km along the rails',
        reward_text = '+1 research pt, +25 rep',
        reward = {research_points = 1, rep = 25},
        check = function() return ((S and S.distance_all_time_km) or 0) >= 50 end,
    },
    {
        id = 'beacon_of_harmony',
        name = 'Beacon of Harmony',
        goal = 'Bring any species to 70%+ Civic Harmony',
        reward_text = '+300 coins, +2 citizens',
        reward = {coins = 300, citizens = 2},
        check = function(ctx)
            return (ctx.harmony.human.thriving or ctx.harmony.elf.thriving or ctx.harmony.orc.thriving)
        end,
    },
    {
        id = 'grand_metropolis',
        name = 'Rolling Metropolis',
        goal = 'Reach 40 living citizens aboard',
        reward_text = '+2 research pts, +50 rep',
        reward = {research_points = 2, rep = 50},
        check = function(ctx) return ctx.population >= 40 end,
    },
    {
        id = 'sovereign_of_rails',
        name = 'Sovereign of the Steel Artery',
        goal = 'Build any Grand Monument (Observatory, Cathedral, Amphitheater, or Verdant Dome)',
        reward_text = '+1000 coins, +100 rep',
        reward = {coins = 1000, rep = 100},
        check = function(ctx)
            local c = ctx.counts
            return (c.grand_observatory or 0) + (c.iron_cathedral or 0)
                + (c.rail_amphitheater or 0) + (c.verdant_dome or 0) >= 1
        end,
    },
}

function M.is_title_unlocked(id)
    local st = ensure_state()
    return st.unlocked_titles[id] == true
end

function M.get_unlocked_title_count()
    local st = ensure_state()
    local n = 0
    for _, v in pairs(st.unlocked_titles) do
        if v then n = n + 1 end
    end
    return n
end

function M.check_titles()
    if not S then return {} end
    local st = ensure_state()
    local counts, total_buildings = count_builded_by_title()
    local ctx = {
        counts = counts,
        total_buildings = total_buildings,
        depots = count_depots(),
        harmony = M.compute_harmony(),
        population = count_living_agents(),
    }
    local newly_unlocked = {}
    for _, t in ipairs(M.TITLES) do
        if not st.unlocked_titles[t.id] and t.check(ctx) then
            st.unlocked_titles[t.id] = true
            grant_title_reward(t.reward)
            newly_unlocked[#newly_unlocked + 1] = t
            if NOTIFY and LI and LI.title_unlocked_notify then
                NOTIFY.new(string.format(LI.title_unlocked_notify, t.name, t.reward_text), 'info')
            end
            local ok_e, empire = pcall(require, 'train.empire')
            if ok_e and empire and empire.log_chronicle then
                empire.log_chronicle('Earned Imperial Title: ' .. t.name .. ' (' .. t.reward_text .. ')')
            end
        end
    end
    return newly_unlocked
end

-- Periodic hooks (called from EVERY.lua hourly & daily).
function M.every_hour()
    if not S then return end
    local st = ensure_state()
    local harmony = M.compute_harmony()

    local hap_delta = 0
    if M.is_edict_active('overdrive_shifts') then hap_delta = hap_delta - 1 end
    if M.is_edict_active('festival_rations') then hap_delta = hap_delta + 4 end

    for _, a in pairs(S.agents or {}) do
        if a and a.activity_state ~= 'dead' and a.needs and a.needs.happiness then
            local delta = hap_delta
            if (a.race == 'elf' or (a.p and a.p.race == 'elf')) and harmony.elf and harmony.elf.thriving then
                delta = delta + 2
            end
            if delta ~= 0 then
                a.needs.happiness.value = math.clamp((a.needs.happiness.value or 50) + delta, 0, 100)
            end
        end
    end

    if M.is_edict_active('iron_discipline') and (S.dirt_count or 0) > 0 then
        local ok_d, dirt = pcall(require, 'grid.dirt')
        if ok_d and dirt and dirt.remove_dirt then
            local cleaned = 0
            for _, cell in pairs(S.grid or {}) do
                if cell and cell.dirt then
                    dirt.remove_dirt(cell.dirt.tile_x, cell.dirt.tile_y)
                    cleaned = cleaned + 1
                    if cleaned >= 2 then break end
                end
            end
        end
    end

    if M.is_edict_active('open_carriages') then
        local hour = S.last_hour or 0
        if hour - (st.last_asylum_hour or 0) >= 12 and count_living_agents() < 60 then
            st.last_asylum_hour = hour
            spawn_free_citizen()
        end
    end

    M.enforce_edict_cap()
    M.check_titles()
end

function M.every_day()
    if not S then return end
    local st = ensure_state()
    M.enforce_edict_cap()

    local ok_t, trade = pcall(require, 'train.trade')
    if not (ok_t and trade and trade.debit_coins) then return end
    for _, e in ipairs(M.EDICTS) do
        if e.daily_cost and M.is_edict_active(e.id) then
            if not trade.debit_coins(e.daily_cost) then
                st.active_edicts[e.id] = nil
                if NOTIFY then NOTIFY.new('Edict suspended (insufficient treasury coins): ' .. e.name, 'warning') end
            end
        end
    end
end

return M
