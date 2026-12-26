-- Spatial Carriage Specialization & Neighborhood Synergy (Phase 16).
-- Inspects every builded chassis car on the train and classifies specialized
-- carriages when matching buildings are zoned together:
--   * Industrial Forge Car (3+ workshops): +20% local production speed
--   * Civic Quarters Car (3+ cabins/services): +2/hr happiness for residents/staff
--   * Academy & Monument Car (2+ research/monuments): +25% local research & +25% XP
--   * Logistics & Depot Car (3+ warehouses/filters): -8% train effective weight (up to -24%)
--   * Engineering & Power Car (2+ engines/dynamos): +10% engine power output
local M = {}

local CATEGORIES = {
    industrial = {
        small_forge = true, forge_workshop = true, industrial_furnace = true,
        charcoal_kiln = true, carpenter_workshop = true, sawmill = true,
        stone_workshop = true, glass_workshop = true, ceramic_workshop = true,
        furniture_workshop = true, automaton_foundry = true, press_workshop = true,
        coin_mint = true, kitchen = true, bakery = true,
    },
    civic = {
        small_cabin = true, capsule_cabin = true, cabin_t1 = true, cabin_t2 = true,
        cabin_t3 = true, luxury_cabin = true, bathhouse = true, tavern_restaurant = true,
        general_store = true, apothecary_clinic = true, pleasure_palace = true,
        social_center = true, shower = true, eatery = true,
    },
    academy = {
        research_center = true, grand_observatory = true, iron_cathedral = true,
        rail_amphitheater = true, hall_of_justice = true, verdant_dome = true,
        grand_bazaar = true, tax_office = true,
    },
    logistics = {
        warehouse_t1 = true, warehouse_t2 = true, warehouse_compact = true,
        primitive_water_filter = true, sand_filter = true, steam_distiller = true,
        deaerator = true,
    },
    engineering = {
        engine_t1 = true, engine_t2 = true, engine_t3 = true, engine_t4 = true,
        dynamo_generator = true,
    },
}

-- Direct ID -> category lookup so explicit classifications (e.g., Dynamo,
-- Verdant Dome, Sand Filter) always win before any `b.p.production` fallback.
local ID_TO_CATEGORY = {}
for cat, set in pairs(CATEGORIES) do
    for bid in pairs(set) do
        ID_TO_CATEGORY[bid] = cat
    end
end

M.SPECS = {
    industrial = {
        id = 'industrial',
        name = 'Industrial Forge Car',
        min_count = 3,
        boon = '+20% local workshop production speed',
    },
    civic = {
        id = 'civic',
        name = 'Civic Quarters Car',
        min_count = 3,
        boon = '+2/hr morale for citizens on this carriage',
    },
    academy = {
        id = 'academy',
        name = 'Academy & Monument Car',
        min_count = 2,
        boon = '+25% local research output & +25% XP gain',
    },
    logistics = {
        id = 'logistics',
        name = 'Logistics & Cargo Car',
        min_count = 3,
        boon = '-8% effective train weight (braced cargo)',
    },
    engineering = {
        id = 'engineering',
        name = 'Engineering & Power Car',
        min_count = 2,
        boon = '+10% train engine power',
    },
}

local function building_id(b)
    return (b and b.p and (b.p.id or b.p.title)) or ''
end

local cache_state_ref = nil
local cache_min = nil
local cache_sig = nil
local cache_cars = nil

function M.invalidate()
    cache_cars = nil
end

local function compute_building_sig()
    if T and T.building_structure_revision ~= nil then
        return T.building_structure_revision
    end
    local n, active_n, freezed_n = 0, 0, 0
    for _, b in pairs(S and S.buildings or {}) do
        n = n + 1
        if b and b.build_state == 'builded' then
            active_n = active_n + 1
            if b.freezed then freezed_n = freezed_n + 1 end
        end
    end
    return n * 1000003 + active_n * 1009 + freezed_n
end

function M.compute()
    local cur_min = S and S.last_min or -1
    local sig = compute_building_sig()
    if cache_cars and cache_state_ref == S and cache_min == cur_min and cache_sig == sig then
        return cache_cars
    end

    local cars = {}
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and b.p.type == 'chassis' then
            local w = b.p.w or 10
            cars[#cars + 1] = {
                id = b.id,
                x1 = b.tile_x,
                x2 = b.tile_x + w, -- exclusive upper bound [x1, x2)
                w = w,
                counts = {industrial = 0, civic = 0, academy = 0, logistics = 0, engineering = 0},
                total_buildings = 0,
                spec = nil,
            }
        end
    end
    table.sort(cars, function(a, b) return a.x1 < b.x1 end)

    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed and b.p.type ~= 'chassis' then
            local bid = building_id(b)
            local cat = ID_TO_CATEGORY[bid]
            if not cat then
                if b.p.engine then
                    cat = 'engineering'
                elseif b.p.production then
                    cat = 'industrial'
                end
            end
            if cat then
                local cx = (b.tile_x or 0) + ((b.p.w or 1) * 0.5)
                for _, car in ipairs(cars) do
                    if cx >= car.x1 and cx < car.x2 then
                        car.counts[cat] = car.counts[cat] + 1
                        car.total_buildings = car.total_buildings + 1
                        break
                    end
                end
            end
        end
    end

    -- Determine dominant specialization per car
    for i, car in ipairs(cars) do
        car.index = i
        local best_spec, best_score = nil, 0
        for _, cat in ipairs({'engineering', 'academy', 'industrial', 'civic', 'logistics'}) do
            local spec = M.SPECS[cat]
            local c = car.counts[cat] or 0
            if c >= spec.min_count and c > best_score then
                best_spec = spec
                best_score = c
            end
        end
        car.spec = best_spec
    end
    cache_state_ref = S
    cache_min = cur_min
    cache_sig = sig
    cache_cars = cars
    return cars
end

function M.get_car_for_tile(tile_x)
    if not tile_x then return nil end
    for _, car in ipairs(M.compute()) do
        if tile_x >= car.x1 and tile_x < car.x2 then
            return car
        end
    end
    return nil
end

function M.get_building_production_multiplier(b)
    if not b then return 1.0 end
    local cx = (b.tile_x or 0) + ((b.p and b.p.w or 1) * 0.5)
    local car = M.get_car_for_tile(cx)
    if car and car.spec and car.spec.id == 'industrial' then
        return 1.20
    end
    return 1.0
end

function M.get_building_research_multiplier(b)
    if not b then return 1.0 end
    local cx = (b.tile_x or 0) + ((b.p and b.p.w or 1) * 0.5)
    local car = M.get_car_for_tile(cx)
    if car and car.spec and car.spec.id == 'academy' then
        return 1.25
    end
    return 1.0
end

function M.get_agent_xp_multiplier(a)
    if not a then return 1.0 end
    local car = M.get_car_for_tile(a.tile_x)
    if car and car.spec and car.spec.id == 'academy' then
        return 1.25
    end
    return 1.0
end

function M.get_weight_multiplier()
    local logistics_cars = 0
    for _, car in ipairs(M.compute()) do
        if car.spec and car.spec.id == 'logistics' then
            logistics_cars = logistics_cars + 1
        end
    end
    return math.max(0.76, 1.0 - logistics_cars * 0.08)
end

function M.get_power_multiplier()
    local eng_cars = 0
    for _, car in ipairs(M.compute()) do
        if car.spec and car.spec.id == 'engineering' then
            eng_cars = eng_cars + 1
        end
    end
    return 1.0 + math.min(0.30, eng_cars * 0.10)
end

function M.every_hour()
    if not S or not S.agents then return end
    local cars = M.compute()
    local civic_cars = {}
    for _, car in ipairs(cars) do
        if car.spec and car.spec.id == 'civic' then
            civic_cars[#civic_cars + 1] = car
        end
    end
    if #civic_cars == 0 then return end
    local nps = require 'agents.needs_properties_statuses'
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' and a.tile_x then
            for _, car in ipairs(civic_cars) do
                if a.tile_x >= car.x1 and a.tile_x < car.x2 then
                    nps.instant_need_change(a, 'happiness', 2.0)
                    break
                end
            end
        end
    end
end

return M
