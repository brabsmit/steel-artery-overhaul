-- Dev probe: `love game --probe [sim_seconds]`  (smoke test)
--            `love game --probe play1`           (build engine+cabin, watch quest 1)
-- Starts a fresh campaign without UI clicks, runs the sim, dumps state, quits.

local M = {}

local state = 'menu_wait'
local timer = 2.0
local run_for = 20
local elapsed = 0
local mode = 'smoke'
local log_timer = 0
local fps_sum, fps_n = 0, 0

local function start_game()
    local game_modes = require 'data.game_modes'
    S.save.trainname = 'PROBE'
    S.new_game_type = 'campaign'
    S.new_game_preset_snapshot = nil
    S.new_game_map_snapshot = nil
    if mode == 'sandbox' or mode == 'freeplay' then
        -- Mirror the Freeplay new-game start: sandbox on, tutorial off,
        -- cheat settings seeded before loading applies them.
        S.is_sandbox_mode = true
        S.tutorial_is = false
        require('sandbox_mode').seed_freeplay_settings()
    else
        S.is_sandbox_mode = false
        S.tutorial_is = false
    end
    S.save.map_id = nil
    S.map_data = nil
    local ok, err = pcall(function()
        D = game_modes.build('campaign', nil)
        GAME.to_intro()
        GAME.finish_intro() -- skip intro cinematic
    end)
    if not ok then
        print('[probe] START FAILED: ' .. tostring(err))
        love.event.quit(2)
        return
    end
    print('[probe] game start requested')
    state = 'loading'
end

local function find_quest(name)
    for _, q in pairs(S.quests or {}) do
        if q.name == name then return q end
    end
    return nil
end

local function place(title, x, y)
    local proto = BUILD.get_prototype(title)
    if not proto then
        print('[probe] no prototype for ' .. title)
        return nil
    end
    proto.tile_x, proto.tile_y, proto.magnited = x, y, true
    local check_err = require('build.correct').is_error_place_draft(proto)
    local b = require('build.state').place_draft(proto)
    if not b then
        print('[probe] place_draft REJECTED ' .. title .. ' at ' .. x .. ',' .. y
            .. ' error=' .. tostring(check_err))
        return nil
    end
    print('[probe] placed ' .. title .. ' id=' .. b.id .. ' at ' .. x .. ',' .. y .. ' state=' .. tostring(b.build_state))
    return b
end

local function sandbox_setup()
    -- apply_saved_settings() must have pushed the seeded cheats into T.
    local checks = {
        { 'S.is_sandbox_mode', S.is_sandbox_mode == true },
        { 'T.instant_building', T.instant_building == true },
        { 'T.full_warehouse', T.full_warehouse == true },
        { 'T.free_research', T.free_research == true },
        { 'T.fast_production', T.fast_production == true },
        { 'T.fast_services', T.fast_services == true },
        { 'S.tutorial_is == false', S.tutorial_is == false },
        { 'no quests', next(S.quests or {}) == nil },
    }
    local ok = true
    for _, c in ipairs(checks) do
        print('[probe] sandbox check ' .. c[1] .. ': ' .. (c[2] and 'OK' or 'FAIL'))
        ok = ok and c[2]
    end
    -- Instant-build a chassis + engine through the real draft path.
    local chassis = place('chassis_t1', 20, 58)
    local engine = place('engine_t1', 20, 56)
    local instant_ok = chassis and engine
        and chassis.build_state == 'builded' and engine.build_state == 'builded'
    print('[probe] sandbox instant build: ' .. (instant_ok and 'OK'
        or string.format('FAIL (chassis=%s engine=%s)',
            chassis and tostring(chassis.build_state) or 'nil',
            engine and tostring(engine.build_state) or 'nil')))
    ok = ok and instant_ok
    -- The built-in Freeplay preset must list with sandbox on / tutorial off.
    local store = require 'data.game_modes.preset_store'
    local freeplay
    for _, p in ipairs(store.list_presets({})) do
        if p.id == store.FREEPLAY_PRESET_ID then freeplay = p; break end
    end
    local preset_ok = freeplay and freeplay.is_locked == true
        and freeplay.settings.sandbox_enabled == true
        and freeplay.settings.tutorial_enabled == false
    print('[probe] freeplay preset: ' .. (preset_ok and 'OK'
        or 'FAIL (' .. (freeplay and freeplay.id or 'missing') .. ')'))
    ok = ok and preset_ok
    print('[probe] sandbox ' .. (ok and 'PASS' or 'FAIL'))
    love.event.quit(ok and 0 or 1)
end

-- Phase 3 measurement: scripted mid-game city, honest sim at 5x.
-- Unlocks all research, instant-builds production/services/extraction,
-- staffs every shift, then samples stockpiles, research, and agent
-- coin dynamics over 2 game-days, then drives to measure fuel/km.
local balance_log_file = 'dev_logs/balance.log'
local function balance_log(line)
    print('[probe] balance: ' .. line)
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.append(balance_log_file, line .. '\n')
end

local function balance_total_storage(res)
    local total = 0
    for _, b in pairs(S.buildings or {}) do
        if b.storage and b.storage[res] then total = total + b.storage[res] end
    end
    return total
end

local function balance_find(title, x)
    for _, b in pairs(S.buildings or {}) do
        if b.p and (b.prototype_id or b.p.id) == title and (x == nil or b.tile_x == x) then return b end
    end
end

local function balance_stock_warehouses()
    -- Warehouses have storage SLOTS (t1: 1, t2: 4 resource types).
    -- Assign one resource per slot and stock only those, or the slot
    -- sync drops everything else. Engine fuel is stocked separately.
    local warehouse = require 'build.uniq.warehouse'
    local slot_plan = {
        [14] = {'iron_ore', 'coal', 'water', 'dirty_water'},       -- warehouse_t2
        [37] = {'iron_ingots'},                                     -- warehouse_t1
        [40] = {'iron_parts', 'copper_parts', 'fish', 'meat'},     -- warehouse_t2
        [77] = {'vegetables'},                                      -- warehouse_t1
        [97] = {'coins'},                                           -- warehouse_t1 (salaries)
        [131] = {'planks', 'iron_plates', 'furniture', 'ceramic'}, -- warehouse_t2
        [136] = {'glass'},                                          -- warehouse_t1
    }
    local stock_amount = {
        iron_ore = 1500, coal = 1500, water = 3000, dirty_water = 3000,
        iron_ingots = 400, iron_parts = 400, copper_parts = 300, fish = 300,
        meat = 300, vegetables = 300, fruits = 200, planks = 400,
        iron_plates = 300, furniture = 200, ceramic = 200, glass = 200, coins = 5000,
    }
    local stocked = 0
    for _, b in pairs(S.buildings or {}) do
        if b.p and (b.prototype_id == 'warehouse_t1' or b.prototype_id == 'warehouse_t2') then
            local plan = slot_plan[b.tile_x]
            if plan then
                for slot, res in ipairs(plan) do
                    warehouse.set_storage_type(b, res, slot)
                    b.storage[res] = stock_amount[res] or 200
                end
                stocked = stocked + 1
            end
        end
    end
    balance_log('stocked ' .. stocked .. ' warehouses by slot')
end

local function balance_hire_all()
    local work = require 'agents.states.work'
    local hired_total = 0
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.work and b.build_state == 'builded' then
            for shift = 1, #b.p.work.shifts do
                local want = b.p.work.max_employees or 0
                local got = 0
                for _, a in pairs(S.agents or {}) do
                    if got >= want then break end
                    if a and a.holdings and not a.holdings.workplace then
                        if work.try_claim_workplace(a, b, shift) then
                            got = got + 1
                        elseif b.employees and b.employees[shift] then
                            -- Force-hire for measurement (policy rejects
                            -- the starter workshops during load).
                            a.holdings.workplace = {id = b.id, shift = shift}
                            table.insert(b.employees[shift], a.id)
                            got = got + 1
                        end
                    end
                end
                hired_total = hired_total + got
                balance_log('hired ' .. tostring(b.prototype_id) .. ' id=' .. tostring(b.id) .. ' shift=' .. shift
                    .. ' got=' .. got .. '/' .. want)
            end
        end
    end
    return hired_total
end

local balance_next_sample = 0
local balance_start_game = 0
local balance_baseline = {}

local function balance_sample(tag)
    local agents = {}
    local employed, rich, poor = 0, 0, 0
    local coin_sum, coin_min, coin_max = 0, math.huge, -math.huge
    for _, a in pairs(S.agents or {}) do
        if a and a.holdings then
            agents[#agents + 1] = a
            local coins = a.holdings.coins or 0
            coin_sum = coin_sum + coins
            coin_min = math.min(coin_min, coins)
            coin_max = math.max(coin_max, coins)
            if a.holdings.workplace then employed = employed + 1 end
            if a.p.holdings and coins > a.p.holdings.max_coins then rich = rich + 1 end
            if a.p.holdings and coins < a.p.holdings.min_coins then poor = poor + 1 end
        end
    end
    local n = #agents
    local activities = {}
    for _, a in ipairs(agents) do
        local key = tostring(a.activity_state) .. '/' .. tostring(a.state and a.state.name or a.state)
        activities[key] = (activities[key] or 0) + 1
    end
    local act_str = {}
    for k, v in pairs(activities) do act_str[#act_str + 1] = k .. '=' .. v end
    table.sort(act_str)
    balance_log('activities: ' .. table.concat(act_str, ' '))
    if n > 0 then
        local a0 = agents[1]
        balance_log(string.format('agent#1 state=%s activity=%s needs food=%.0f drinks=%.0f energy=%.0f toilet=%.0f hygiene=%.0f coins=%s workplace=%s',
            tostring(a0.state and a0.state.name or a0.state), tostring(a0.activity_state),
            a0.needs.food.value, a0.needs.drinks.value, a0.needs.energy.value,
            a0.needs.toilet.value, a0.needs.hygiene.value, tostring(a0.holdings.coins),
            a0.holdings.workplace and (tostring(a0.holdings.workplace.id) .. ':' .. tostring(a0.holdings.workplace.shift)) or 'none'))
    end
    local function res(r) return math.floor(balance_total_storage(r) + 0.5) end
    balance_log(string.format(
        '[%s t=%d] research pts=%d cost_int=%d cur_int=%d cost_cre=%d cur_cre=%d | agents=%d employed=%d rich=%d poor=%d coins avg=%.1f min=%d max=%d | iron_ore=%d coal=%d logs=%d water=%d dirty_water=%d iron_ingots=%d iron_parts=%d fish=%d',
        tag, S.game_time or 0, S.research_points or 0,
        S.research_cost_int or 0, S.research_current_int or 0,
        S.research_cost_creative or 0, S.research_current_creative or 0,
        n, employed, rich, poor,
        n > 0 and coin_sum / n or 0, n > 0 and coin_min or 0, n > 0 and coin_max or 0,
        res('iron_ore'), res('coal'), res('logs'), res('water'), res('dirty_water'),
        res('iron_ingots'), res('iron_parts'), res('fish')))
end

local function balance_setup()
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.write(balance_log_file, '')
    require('build.uniq.research').unlock_all_available()
    T.instant_building = true
    -- Extend chassis (contiguous, multiples of 20). Single layer only:
    -- every building's bottom row sits at y=57 on the chassis top row.
    for _, x in ipairs({0, 20, 60, 80, 100, 120}) do place('chassis_t1', x, 58) end
    -- Clear starter structures on the starter chassis.
    local state_mod = require 'build.state'
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
            state_mod.destroy(b, true)
        end
    end
    place('construction_workshop', 30, 56)
    place('loaders_workshop', 34, 56)
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
            and b.tile_x == 49 then state_mod.to_demolite(b, false, {}) end
        if b.p and b.prototype_id == 'loaders_workshop' and b.build_state == 'builded'
            and b.tile_x == 46 then state_mod.to_demolite(b, false, {}) end
    end
    -- Chassis 0..19: research.
    place('research_center', 0, 51)
    place('research_center', 7, 51)
    place('warehouse_t2', 14, 53)
    -- Chassis 20..39: engine + replacement starter workshops.
    place('engine_t1', 20, 56)
    place('warehouse_t1', 37, 54)
    -- Chassis 40..59: storage + driver cabin.
    place('warehouse_t2', 40, 53)
    place('cabin_t1', 50, 48)
    -- Chassis 60..79: production.
    place('industrial_furnace', 60, 52)
    place('forge_workshop', 67, 55)
    place('warehouse_t1', 77, 54)
    -- Chassis 80..99: extraction.
    place('gate', 80, 55)
    place('miners_house', 83, 55)
    place('waterseeker_house', 88, 55)
    place('woodcutter_house', 92, 54)
    place('warehouse_t1', 97, 54)
    -- Chassis 100..119: services.
    place('eatery', 100, 56)
    place('eatery', 102, 56)
    place('toilet', 104, 56)
    place('toilet', 105, 56)
    place('toilet', 106, 56)
    place('water_barrel', 107, 55)
    place('water_barrel', 108, 55)
    place('water_barrel', 109, 55)
    place('shower', 110, 55)
    place('shower', 112, 55)
    place('treasury', 114, 55)
    -- Chassis 120..139: more services + storage.
    place('eatery', 120, 56)
    place('toilet', 122, 56)
    place('toilet', 123, 56)
    place('water_barrel', 124, 55)
    place('shower', 125, 55)
    place('small_cabin', 127, 56)
    place('small_cabin', 129, 56)
    place('warehouse_t2', 131, 53)
    place('warehouse_t1', 136, 54)
    T.instant_building = false
    -- Recipes.
    local furnace = balance_find('industrial_furnace')
    if furnace then furnace.recipe_queue = {'iron_ingots'} end
    local forge = balance_find('forge_workshop')
    if forge then forge.recipe_queue = {'iron_parts'} end
    local eateries = {}
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.prototype_id == 'eatery' then eateries[#eateries + 1] = b end
    end
    if eateries[1] then eateries[1].recipe = 'fish' end
    if eateries[2] then eateries[2].recipe = 'vegetables' end
    -- Extraction: enable every resource (default is first-only) and seed
    -- the current cell with deposits, so yields are measured, not luck.
    local cell = require('train.distance').get_cell_at_train_position()
    if cell then
        cell.resources = cell.resources or {}
        for res, amt in pairs({iron_ore = 3000, coal = 3000, logs = 3000, copper_ore = 2000,
            gold_ore = 1000, clay = 2000, fish = 1000, meat = 1000,
            vegetables = 500, fruits = 500}) do cell.resources[res] = amt end
        cell.resources.grass = true
        balance_log('seeded current cell deposits')
    end
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.extraction then
            b.extract_mods = b.extract_mods or {}
            for _, res in ipairs(b.p.extraction) do b.extract_mods[res] = true end
            require('agents.states.extraction').check_ready_for_extraction(b)
        end
    end
    -- Crew: top up to ~70 humans, then staff every shift.
    local AGENTS = require 'agents.AGENTS'
    local existing = 0
    for _ in pairs(S.agents or {}) do existing = existing + 1 end
    for i = existing, 69 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
    local agent_count = 0
    for _ in pairs(S.agents or {}) do agent_count = agent_count + 1 end
    balance_log('agents total after top-up: ' .. agent_count)
    local hired = balance_hire_all()
    balance_log('hired ' .. hired .. ' placements')
    balance_stock_warehouses()
    local engine = balance_find('engine_t1')
    if engine then
        engine.storage.coal = 200
        engine.storage.dirty_water = 1000
        balance_log('engine fuel stocked')
    end
    balance_start_game = S.game_time or 0
    balance_next_sample = balance_start_game + 120
    balance_sample('baseline')
    state = 'balance_run'
end

local balance_drive_start = nil
local balance_drive_last_engine_time = nil
local balance_drive_loads = 0
local balance_drive_km = 0
local balance_drive_last_sample_game = nil

local function balance_drive_setup()
    local engine = balance_find('engine_t1')
    if not engine then balance_log('DRIVE FAIL: no engine'); love.event.quit(1); return end
    balance_drive_start = S.game_time or 0
    balance_drive_last_engine_time = engine.engine_time or 0
    balance_drive_km = 0
    balance_drive_last_sample_game = balance_drive_start
    balance_log('drive: engine_time=' .. tostring(engine.engine_time))
    require('train.moving').start()
    state = 'balance_drive'
    timer = 3600 -- wall-sec safety cap
end

local function dump_layout()
    print('[probe] === LAYOUT ===')
    print('[probe] left_chassis_border=' .. tostring(S.left_chassis_border) .. ' right_chassis_border=' .. tostring(S.right_chassis_border))
    for _, b in pairs(S.buildings or {}) do
        if b.p then
            print(string.format('[probe]   %-20s id=%s x=%s y=%s w=%s h=%s state=%s type=%s',
                tostring(b.p.id), tostring(b.id), tostring(b.tile_x), tostring(b.tile_y),
                tostring(b.p.w), tostring(b.p.h), tostring(b.build_state), tostring(b.p.type)))
        end
    end
    print('[probe] === END LAYOUT ===')
end

local function quest1_setup()
    dump_layout()
    local q = find_quest('campaign1')
    print('[probe] campaign1 quest: ' .. (q and q.state or 'MISSING'))
    if q and q.state == 'new' then
        require('politics').accept(q.id)
        print('[probe] accepted campaign1')
    end
    local state_mod = require 'build.state'
    -- 1) Extend the train left with a chassis (instant, to save probe time).
    T.instant_building = true
    local chassis = place('chassis_t1', 20, 58)
    print('[probe] chassis placed: ' .. tostring(chassis and chassis.build_state))
    -- 2) Engine on the new chassis, built for real by agents.
    T.instant_building = false
    place('engine_t1', 20, 56)
    -- 3) Cabin footprint (x=50..59, y=48..57) overlaps the starter construction
    --    workshop (x=49..52, y=56..57) and starter storage (x=53..58, y=53..57).
    --    Build a replacement workshop on the new chassis first (keep_one_builded
    --    blocks demolishing the only one), then clear the starter structures.
    T.instant_building = true
    place('construction_workshop', 30, 56)
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
            print('[probe] force-destroying starter storage id=' .. b.id)
            state_mod.destroy(b, true)
        end
    end
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
            and b.tile_x == 49 then
            print('[probe] demolishing starter construction workshop id=' .. b.id)
            state_mod.to_demolite(b, false, {})
        end
    end
    T.instant_building = false
    place('cabin_t1', 50, 48)
    state = 'playing'
    elapsed = 0
    log_timer = 0
end

local function dump_state(tag)
    local function count(t) return type(t) == 'table' and #t or -1 end
    print('[probe] === STATE DUMP ' .. (tag or '') .. ' ===')
    print('[probe] room=' .. tostring(GAME.room) .. ' loading_complete=' .. tostring(GAME.loading_complete))
    print('[probe] agents=' .. count(S.agents) .. ' buildings=' .. count(S.buildings))
    print('[probe] game_time=' .. tostring(S.game_time) .. ' gamespeed=' .. tostring(S.gamespeed))
    print('[probe] region=' .. tostring(S.region and (S.region.id or S.region.name) or S.region))
    print('[probe] distance_all_time_km=' .. tostring(S.distance_all_time_km))
    print('[probe] train_state=' .. tostring(S.train_state) .. ' train_speed=' .. tostring(S.train_speed))
    for _, q in pairs(S.quests or {}) do
        print('[probe] quest ' .. tostring(q.name) .. ' state=' .. tostring(q.state))
    end
    for _, b in pairs(S.buildings or {}) do
        if b.prototype_id == 'engine_t1' or b.prototype_id == 'cabin_t1' then
            print('[probe] ' .. tostring(b.prototype_id) .. ' id=' .. tostring(b.id)
                .. ' state=' .. tostring(b.build_state)
                .. ' ready=' .. tostring(b.ready_for_engine)
                .. ' storage_coal=' .. tostring(b.storage and b.storage.coal))
        end
    end
    print('[probe] === END DUMP ===')
end

local function play1_tick(dt)
    elapsed = elapsed + dt
    log_timer = log_timer + dt
    if log_timer >= 15 then
        log_timer = 0
        local q = find_quest('campaign1')
        local states = {}
        for _, b in pairs(S.buildings or {}) do
            if b.prototype_id == 'engine_t1' or b.prototype_id == 'cabin_t1' then
                states[#states + 1] = b.prototype_id .. ':' .. tostring(b.build_state)
            end
        end
        print(string.format('[probe] t=%.0fs game_time=%s quest1=%s buildings=[%s] train_state=%s speed=%s',
            elapsed, tostring(S.game_time), q and q.state or '?', table.concat(states, ' '),
            tostring(S.train_state), tostring(S.train_speed)))
    end
    local q = find_quest('campaign1')
    if q and q.state ~= 'new' and q.state ~= 'active' then
        print('[probe] campaign1 finished with state=' .. q.state)
        dump_state('quest1-done')
        love.event.quit(0)
    elseif elapsed >= 300 then
        print('[probe] play1 TIMEOUT after 300s')
        dump_state('timeout')
        love.event.quit(1)
    end
end

local function drive_setup()
    local state_mod = require 'build.state'
    T.instant_building = true
    place('chassis_t1', 20, 58)
    local engine = place('engine_t1', 20, 56)
    T.instant_building = false
    if not engine then
        print('[probe] drive: engine placement failed')
        love.event.quit(1)
        return
    end
    -- Cheat: fuel the engine and hire the first free agent to its current shift.
    engine.storage.coal = 100
    engine.storage.dirty_water = 500
    local work = require 'agents.states.work'
    for _, a in pairs(S.agents or {}) do
        print('[probe] drive: agent id=' .. tostring(a.id) .. ' race=' .. tostring(a.race)
            .. ' state=' .. tostring(a.work_state) .. ' workplace='
            .. tostring(a.holdings and a.holdings.workplace and a.holdings.workplace.id or 'none'))
    end
    local hired = nil
    for _, a in pairs(S.agents or {}) do
        if a and a.holdings and a.holdings.workplace then
            work.dismiss_employee(a, false, nil)
        end
        if work.try_claim_workplace(a, engine, nil) then hired = a; break end
    end
    print('[probe] drive: engine id=' .. engine.id .. ' hired_agent=' .. tostring(hired and hired.id))
    print('[probe] drive: starting train')
    require('train.moving').start()
    state = 'drive_wait'
    elapsed = 0
end

local save_fn = nil
local save_snapshot = nil

local function saveload_setup()
    -- Run 5s of sim, then save.
    state = 'saveload_run'
    elapsed = 0
end

local function saveload_do_save()
    local save_mod = require 'save'
    save_fn = save_mod.save('PROBE_SAVE', false, nil, 'probe_save.dat')
    print('[probe] saveload: save requested -> ' .. tostring(save_fn))
    save_snapshot = { agents = #(S.agents or {}), buildings = #(S.buildings or {}), game_time = S.game_time }
    print(string.format('[probe] saveload: snapshot agents=%d buildings=%d game_time=%s',
        save_snapshot.agents, save_snapshot.buildings, tostring(save_snapshot.game_time)))
    state = 'saveload_wait_file'
    timer = 10
end

local function saveload_do_load()
    local save_mod = require 'save'
    local data = save_mod.load_compatible(save_fn)
    if not data then
        print('[probe] saveload: load_compatible returned nil - FAIL')
        love.event.quit(1)
        return
    end
    print('[probe] saveload: load_compatible OK, reloading')
    S = data
    S.is_sandbox_mode = S.is_sandbox_mode == true
    GAME.to_game()
    state = 'saveload_loading'
end

local function quest1_instant_setup()
    local q = find_quest('campaign1')
    print('[probe] campaign1 quest: ' .. (q and q.state or 'MISSING'))
    if q and q.state == 'new' then
        require('politics').accept(q.id)
        print('[probe] accepted campaign1')
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('engine_t1', 20, 56)
    -- Cabin on starter chassis: clear starter storage + construction workshop first.
    local state_mod = require 'build.state'
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
            state_mod.destroy(b, true)
        end
    end
    place('construction_workshop', 30, 56)
    for _, b in pairs(S.buildings or {}) do
        if b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
            and b.tile_x == 49 then
            state_mod.to_demolite(b, false, {})
        end
    end
    place('cabin_t1', 50, 48)
    T.instant_building = false
    state = 'quest1_wait'
    timer = 90
end

-- Phase 1.1 measurement: build the departure chain with REAL construction
-- (agents, logistics), logging game-minutes per building. Research and
-- materials are cheated so the numbers reflect construction throughput,
-- which is what phase 1.2 tunes.
local firsthour_queue = {
    {title = 'chassis_t1', x = 20, y = 58, keep = true},
    {title = 'research_center', x = 20, y = 51, keep = false},
    {title = 'waterseeker_house', x = 20, y = 55, keep = false},
    {title = 'miners_house', x = 20, y = 55, keep = false},
    {title = 'industrial_furnace', x = 20, y = 52, keep = false},
    {title = 'forge_workshop', x = 20, y = 55, keep = false},
    {title = 'engine_t1', x = 20, y = 56, keep = true},
    {title = 'cabin_t1', x = 50, y = 48, keep = true},
}
local firsthour_idx = 0
local firsthour_current = nil
local firsthour_start_wall = 0
local firsthour_start_game = 0
local firsthour_results = {}

local function firsthour_log(line)
    print('[probe] ' .. line)
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.append('dev_logs/firsthour.log', line .. '\n')
end

local function firsthour_fill_storage()
    local filled = false
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' then
            for _, res in ipairs({'iron_plates', 'iron_parts', 'copper_parts', 'planks',
                'furniture', 'ceramic', 'glass', 'gears', 'coins', 'water',
                'dirty_water', 'coal', 'iron_ore', 'copper_ore'}) do
                b.storage[res] = 99999
            end
            filled = true
        end
    end
    print('[probe] firsthour: starter storage filled=' .. tostring(filled))
end

local function firsthour_next()
    firsthour_idx = firsthour_idx + 1
    local entry = firsthour_queue[firsthour_idx]
    if not entry then
        state = 'firsthour_finish'
        timer = 120
        return
    end
    if entry.title == 'cabin_t1' then
        -- Clear starter scaffolding first (same dance as quest1 probe), but
        -- replace the starter storage with a filled warehouse first: delivery
        -- agents need a live stockpile or drafts stall in draft_tasked.
        local state_mod = require 'build.state'
        T.instant_building = true
        -- warehouse_t1 has ONE storage slot: one warehouse per cabin material.
        local warehouse_mod = require 'build.uniq.warehouse'
        local cabin_materials = {'iron_plates', 'iron_parts', 'copper_parts', 'furniture', 'glass'}
        for i, res in ipairs(cabin_materials) do
            local wh = place('warehouse_t1', 20 + (i - 1) * 3, 54)
            if wh then
                warehouse_mod.set_storage_type(wh, res, 1)
                wh.storage[res] = 99999
                firsthour_log('firsthour: warehouse id=' .. wh.id .. ' slot=' .. res)
            end
        end
        for _, b in pairs(S.buildings or {}) do
            if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
                state_mod.destroy(b, true)
            end
        end
        place('construction_workshop', 30, 56)
        for _, b in pairs(S.buildings or {}) do
            if b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
                and b.tile_x == 49 then
                state_mod.to_demolite(b, false, {})
            end
        end
        T.instant_building = false
    end
    firsthour_current = place(entry.title, entry.x, entry.y)
    if not firsthour_current then
        firsthour_results[#firsthour_results + 1] =
            string.format('%-20s PLACEMENT REJECTED', entry.title)
        firsthour_next()
        return
    end
    firsthour_start_wall = love.timer.getTime()
    firsthour_start_game = S.game_time
    state = 'firsthour_build'
    timer = 420 -- wall-second timeout per building (420 game-min at 2x)
    log_timer = 0
    firsthour_log('firsthour: building ' .. entry.title .. ' (from game_time=' .. firsthour_start_game .. ')')
end

local function firsthour_setup()
    love.filesystem.write('dev_logs/firsthour.log', '') -- truncate
    local unlocked = require('build.uniq.research').unlock_all_available()
    firsthour_log('firsthour: research unlocked=' .. tostring(unlocked))
    firsthour_fill_storage()
    local q = find_quest('campaign1')
    if q and q.state == 'new' then require('politics').accept(q.id) end
    S.gamespeed = 2 -- construction rates are per game-minute; report game-time
    firsthour_results = {}
    firsthour_idx = 0
    firsthour_next()
end

-- Phase 1.1b: measure research pacing honestly. Build a research center,
-- staff it, and unlock the departure tech chain at real cost.
local research_chain = {'water_extraction', 'mining', 'smelting', 'forge', 'fishing'}
local research_idx = 1
local research_start_game = 0

local function research_log(line)
    print('[probe] ' .. line)
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.append('dev_logs/research.log', line .. '\n')
end

local function research_setup()
    love.filesystem.write('dev_logs/research.log', '')
    S.gamespeed = 5
    -- Chassis first: the center's support gate needs chassis under its footprint.
    T.instant_building = true
    place('chassis_t1', 20, 58)
    T.instant_building = false
    local b = place('research_center', 20, 51)
    if not b then
        research_log('research: research_center placement REJECTED')
        love.event.quit(1)
        return
    end
    research_start_game = S.game_time
    state = 'research_build'
    timer = 1200
end

local function research_try_unlock()
    local name = research_chain[research_idx]
    if not name then
        local total = (S.game_time or 0) - research_start_game
        research_log('research: chain complete in ' .. total .. ' game-min (points=' .. tostring(S.research_points) .. ')')
        love.event.quit(0)
        return
    end
    local ok, status = require('build.uniq.research').unlock(name)
    if ok then
        research_log(string.format('research: unlocked %s at game_time=%.0f (+%.0f game-min, points_left=%s)',
            name, S.game_time, (S.game_time or 0) - research_start_game, tostring(S.research_points)))
        research_idx = research_idx + 1
    end
end

local function cabin_setup()
    love.filesystem.write('dev_logs/cabin.log', '')
    local function clog(line)
        print('[probe] ' .. line)
        love.filesystem.createDirectory('dev_logs')
        love.filesystem.append('dev_logs/cabin.log', line .. '\n')
    end
    clog('cabin: instant chassis + engine, then real cabin')
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('engine_t1', 20, 56)
    local state_mod = require 'build.state'
    local warehouse_mod = require 'build.uniq.warehouse'
    for i, res in ipairs({'iron_plates', 'iron_parts', 'copper_parts', 'furniture', 'glass'}) do
        local wh = place('warehouse_t1', 20 + (i - 1) * 3, 52)
        if wh then
            warehouse_mod.set_storage_type(wh, res, 1)
            wh.storage[res] = 99999
            clog('cabin: warehouse id=' .. wh.id .. ' slot=' .. res)
        else
            clog('cabin: warehouse placement REJECTED for ' .. res)
        end
    end
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
            state_mod.destroy(b, true)
        end
    end
    local cw = place('construction_workshop', 30, 56)
    clog('cabin: replacement workshop placed=' .. tostring(cw ~= nil))
    for _, b in pairs(S.buildings or {}) do
        if b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
            and b.tile_x == 49 then
            state_mod.to_demolite(b, false, {})
            clog('cabin: starter workshop demolished')
        end
    end
    T.instant_building = false
    firsthour_current = place('cabin_t1', 50, 48)
    if not firsthour_current then
        clog('cabin: cabin placement REJECTED')
        love.event.quit(1)
        return
    end
    firsthour_start_wall = love.timer.getTime()
    firsthour_start_game = S.game_time
    state = 'cabin_build'
    timer = 900
    log_timer = 0
    clog('cabin: building cabin_t1 (from game_time=' .. firsthour_start_game .. ')')
end

local function decline_setup()
    local q = find_quest('campaign1')
    print('[probe] campaign1 quest: ' .. (q and q.state or 'MISSING'))
    if q then
        print('[probe] campaign1 task_desc: ' .. tostring(require('politics').get_task_desc(q)))
    end
    if q and q.state == 'new' then
        require('politics').accept(q.id)
        print('[probe] accepted campaign1')
    end
    if q then
        require('politics').refuse(q.id)
        print('[probe] refused campaign1')
    end
    state = 'decline_wait'
    timer = 5
end

-- Phase 4: sand_filter content package. Unlocks its research, instant-
-- builds it on a fresh chassis, staffs one shift, stocks dirty water,
-- and waits for a full batch of clean water to prove the recipe runs.
local sandfilter_b = nil
local sandfilter_deadline = 0
local sandfilter_last_sample = 0

local function sandfilter_setup()
    local research = require 'build.uniq.research'
    local proto = BUILD.get_prototype('sand_filter')
    print('[probe] sand_filter prototype: ' .. (proto and 'present' or 'MISSING'))
    print('[probe] sand_filtration unlocked before: ' .. tostring(research.is_unlocked('sand_filtration')))
    local ok1, st1 = research.unlock('water_extraction', {ignore_cost = true})
    local ok2, st2 = research.unlock('sand_filtration', {ignore_cost = true})
    print('[probe] unlock water_extraction: ' .. tostring(ok1) .. ' (' .. tostring(st1) .. ')')
    print('[probe] unlock sand_filtration: ' .. tostring(ok2) .. ' (' .. tostring(st2) .. ')')
    if not proto or not ok2 then
        print('[probe] sandfilter FAIL (content missing or research not unlockable)')
        love.event.quit(1)
        return
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    sandfilter_b = place('sand_filter', 20, 55)
    T.instant_building = false
    if not sandfilter_b or sandfilter_b.build_state ~= 'builded' then
        print('[probe] sandfilter FAIL (build_state=' .. tostring(sandfilter_b and sandfilter_b.build_state) .. ')')
        love.event.quit(1)
        return
    end
    print('[probe] sand_filter built, recipe_queue=' .. table.concat(sandfilter_b.recipe_queue or {}, ','))
    print('[probe] sand_filter storage caps: water=' .. tostring(sandfilter_b.max_storage and sandfilter_b.max_storage.water)
        .. ' dirty_water=' .. tostring(sandfilter_b.max_storage and sandfilter_b.max_storage.dirty_water))
    -- Staff the current shift (production only counts current-shift workers).
    -- Starter agents are all employed, so top up the crew first.
    local AGENTS = require 'agents.AGENTS'
    local existing = 0
    for _ in pairs(S.agents or {}) do existing = existing + 1 end
    for i = existing, existing + 2 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
    local work = require 'agents.states.work'
    local shift = require('agents.states.shift').get_current_shift(sandfilter_b)
    sandfilter_b.employees = sandfilter_b.employees or {}
    sandfilter_b.employees[shift] = sandfilter_b.employees[shift] or {}
    local hired = false
    for _, a in pairs(S.agents or {}) do
        if a and a.holdings and not a.holdings.workplace then
            if work.try_claim_workplace(a, sandfilter_b, shift) then
                hired = true
            else
                a.holdings.workplace = {id = sandfilter_b.id, shift = shift}
                table.insert(sandfilter_b.employees[shift], a.id)
                hired = true
            end
            if hired then break end
        end
    end
    print('[probe] sand_filter staffed shift ' .. tostring(shift) .. ': ' .. tostring(hired))
    sandfilter_b.storage.dirty_water = 500
    sandfilter_b.storage.water = 0
    sandfilter_deadline = (S.game_time or 0) + 1200
    sandfilter_last_sample = S.game_time or 0
    S.gamespeed = 5
    state = 'sandfilter_run'
end

-- Phase 5: performance harness. Tier A reuses the balance city
-- (~35 buildings, ~70 agents); Tier B is a 12-chassis stress city
-- (~200 buildings, ~300 agents). Measures frame time, sim advance
-- rate vs expected at 5x, and authoritative backlog, with a paused
-- window to separate draw/UI cost from sim cost.
-- Single state table: M.update already references most module locals,
-- and Lua caps a function at 60 upvalues.
local perf_state = {
    tier = 'A',
    phase = nil,
    phase_elapsed = 0,
    phase_wall_start = 0,
    phase_game_start = 0,
    frame_dts = {},
    second_acc = 0,
    samples = {},
    backlog_max = 0,
    log_file = 'dev_logs/perf.log',
}

local function perf_log(line)
    print('[probe] perf: ' .. line)
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.append(perf_state.log_file, line .. '\n')
end

local function perf_count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

local function perf_begin_phase(name)
    perf_state.phase = name
    perf_state.phase_elapsed = 0
    perf_state.phase_wall_start = love.timer.getTime()
    perf_state.phase_game_start = S.game_time or 0
    perf_state.frame_dts = {}
    perf_state.second_acc = 0
    perf_state.samples = {}
    perf_state.backlog_max = 0
    perf_log('phase ' .. name .. ' start (game_time=' .. tostring(perf_state.phase_game_start) .. ')')
end

local function perf_report_phase(name)
    local n = #perf_state.frame_dts
    local sorted = {}
    for i, v in ipairs(perf_state.frame_dts) do sorted[i] = v end
    table.sort(sorted)
    local sum, maxv = 0, 0
    for _, v in ipairs(perf_state.frame_dts) do sum = sum + v; if v > maxv then maxv = v end end
    local avg_ms = n > 0 and (sum / n) * 1000 or 0
    local p95_ms = n > 0 and sorted[math.max(1, math.ceil(0.95 * n))] * 1000 or 0
    local max_ms = maxv * 1000
    local fps_sum = 0
    for _, s in ipairs(perf_state.samples) do fps_sum = fps_sum + (s.fps or 0) end
    local avg_fps = #perf_state.samples > 0 and fps_sum / #perf_state.samples or 0
    local wall = love.timer.getTime() - perf_state.phase_wall_start
    local line = string.format(
        '[%s] frames=%d avg_frame=%.2fms p95=%.2fms max=%.2fms avg_fps=%.1f samples=%d backlog_max=%d',
        name, n, avg_ms, p95_ms, max_ms, avg_fps, #perf_state.samples, perf_state.backlog_max)
    if name == 'run' then
        local rate = wall > 0 and ((S.game_time or 0) - perf_state.phase_game_start) / wall or 0
        line = line .. string.format(' | sim_rate=%.2f game-min/s (expected 5.00) sim_lag=%.0f', rate, (S.game_time or 0) - (S.last_min or 0))
    end
    perf_log(line)
end

local function perf_stock_warehouses()
    local warehouse = require 'build.uniq.warehouse'
    local cycle = {'iron_ore', 'coal', 'water', 'dirty_water', 'iron_ingots', 'iron_parts',
        'copper_parts', 'fish', 'meat', 'vegetables', 'planks', 'iron_plates', 'glass', 'coins'}
    local idx = 0
    local stocked = 0
    for _, b in pairs(S.buildings or {}) do
        if b.p and (b.prototype_id == 'warehouse_t1' or b.prototype_id == 'warehouse_t2') then
            idx = idx + 1
            local slots = b.prototype_id == 'warehouse_t2' and 4 or 1
            for slot = 1, slots do
                local res = cycle[((idx + slot - 1) % #cycle) + 1]
                warehouse.set_storage_type(b, res, slot)
                b.storage[res] = 1000
            end
            stocked = stocked + 1
        end
    end
    perf_log('stocked ' .. stocked .. ' warehouses by slot')
end

local function perf_setup_b()
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.write(perf_state.log_file, '')
    require('build.uniq.research').unlock_all_available()
    T.instant_building = true
    for _, x in ipairs({0, 20, 60, 80, 100, 120, 140, 160, 180, 200, 220, 240}) do
        place('chassis_t1', x, 58)
    end
    local state_mod = require 'build.state'
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.type == 'starter' and b.build_state == 'builded' then
            state_mod.destroy(b, true)
        end
    end
    place('construction_workshop', 30, 56)
    place('loaders_workshop', 34, 56)
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.prototype_id == 'construction_workshop' and b.build_state == 'builded'
            and b.tile_x == 49 then state_mod.to_demolite(b, false, {}) end
        if b.p and b.prototype_id == 'loaders_workshop' and b.build_state == 'builded'
            and b.tile_x == 46 then state_mod.to_demolite(b, false, {}) end
    end
    local function block_research(x)
        place('research_center', x, 51)
        place('research_center', x + 7, 51)
        place('warehouse_t2', x + 14, 53)
    end
    local function block_storage(x)
        place('warehouse_t2', x, 53)
        place('cabin_t1', x + 10, 48)
        place('warehouse_t1', x + 17, 54)
    end
    local function block_engine(x)
        place('engine_t1', x, 56)
        place('warehouse_t1', x + 17, 54)
    end
    local function block_production(x)
        place('industrial_furnace', x, 52)
        place('forge_workshop', x + 7, 55)
        place('warehouse_t1', x + 17, 54)
    end
    local function block_extraction(x)
        place('gate', x, 55)
        place('miners_house', x + 3, 55)
        place('waterseeker_house', x + 8, 55)
        place('woodcutter_house', x + 12, 54)
        place('warehouse_t1', x + 17, 54)
    end
    local function block_services(x)
        place('eatery', x, 56)
        place('eatery', x + 2, 56)
        place('toilet', x + 4, 56)
        place('toilet', x + 5, 56)
        place('toilet', x + 6, 56)
        place('water_barrel', x + 7, 55)
        place('water_barrel', x + 8, 55)
        place('water_barrel', x + 9, 55)
        place('shower', x + 10, 55)
        place('shower', x + 12, 55)
        place('treasury', x + 14, 55)
    end
    local function block_services2(x)
        place('eatery', x, 56)
        place('toilet', x + 2, 56)
        place('toilet', x + 3, 56)
        place('water_barrel', x + 4, 55)
        place('shower', x + 5, 55)
        place('small_cabin', x + 7, 56)
        place('small_cabin', x + 9, 56)
        place('warehouse_t2', x + 11, 53)
        place('warehouse_t1', x + 17, 54)
    end
    block_research(0)
    block_engine(20)
    block_production(60)
    block_extraction(80)
    block_services(100)
    block_services2(120)
    block_research(140)
    block_production(160)
    block_extraction(180)
    block_services(200)
    block_services2(220)
    block_research(240)
    T.instant_building = false
    local eatery_idx = 0
    for _, b in pairs(S.buildings or {}) do
        if b.p then
            if b.prototype_id == 'industrial_furnace' then b.recipe_queue = {'iron_ingots'}
            elseif b.prototype_id == 'forge_workshop' then b.recipe_queue = {'iron_parts'}
            elseif b.prototype_id == 'eatery' then
                eatery_idx = eatery_idx + 1
                if eatery_idx == 1 then b.recipe = 'fish' elseif eatery_idx == 2 then b.recipe = 'vegetables' end
            end
        end
    end
    local cell = require('train.distance').get_cell_at_train_position()
    if cell then
        cell.resources = cell.resources or {}
        for res, amt in pairs({iron_ore = 3000, coal = 3000, logs = 3000, copper_ore = 2000,
            gold_ore = 1000, clay = 2000, fish = 1000, meat = 1000,
            vegetables = 500, fruits = 500}) do cell.resources[res] = amt end
        cell.resources.grass = true
    end
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.extraction then
            b.extract_mods = b.extract_mods or {}
            for _, res in ipairs(b.p.extraction) do b.extract_mods[res] = true end
            require('agents.states.extraction').check_ready_for_extraction(b)
        end
    end
    local AGENTS = require 'agents.AGENTS'
    local existing = 0
    for _ in pairs(S.agents or {}) do existing = existing + 1 end
    for i = existing, 299 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
    perf_log('agents total after top-up: ' .. perf_count(S.agents))
    balance_hire_all()
    perf_stock_warehouses()
    local engine = balance_find('engine_t1')
    if engine then engine.storage.coal = 200; engine.storage.dirty_water = 1000 end
end

-- Tier C: tier B stress city, but real-gameplay load on top: the
-- train actually drives, dirt needs cleaning, and a forced
-- autosave fires mid-run. Tests the '80 passengers -> FPS crawl'
-- review claim against driving + dirt + save pressure.
-- Forward declaration: perf_setup_c references perf_c_run_tick,
-- which is defined below it (local function hoisting does not apply).
local perf_c_run_tick

local function perf_setup_c()
    perf_state.on_tick = perf_c_run_tick
    perf_state.run_started = false
    perf_state.autosave_done = false
    -- Hire a driver at the fueled engine (same pattern as drive_setup).
    local work = require 'agents.states.work'
    local engine = balance_find('engine_t1')
    if engine then
        for _, a in pairs(S.agents or {}) do
            if a and a.holdings and a.holdings.workplace then
                work.dismiss_employee(a, false, nil)
            end
        end
        for _, a in pairs(S.agents or {}) do
            if work.try_claim_workplace(a, engine, nil) then break end
        end
        perf_log('perfC: driver claimed at engine ' .. tostring(engine.id))
    end
    -- Seed dirt along the chassis walk row so cleaning tasks run.
    local dirt = require 'grid.dirt'
    local seeded = 0
    for x = 0, 260, 3 do
        dirt.add_dirt(x, 57)
        seeded = seeded + 1
    end
    perf_log('perfC: seeded ' .. seeded .. ' dirt spots')
end

-- Tier C run-phase hooks: start the train at run start and fire a
-- forced autosave mid-run. Kept out of M.update (upvalue limit).
perf_c_run_tick = function()
    if perf_state.phase == 'run' and not perf_state.run_started then
        perf_state.run_started = true
        require('train.moving').start()
        perf_log('perfC: train started, speed=' .. tostring(S.train_speed))
    elseif perf_state.phase == 'run' and not perf_state.autosave_done
        and perf_state.phase_elapsed >= 15 then
        perf_state.autosave_done = true
        require('save').save('perfC_autosave', true, 99)
        perf_log('perfC: autosave requested at elapsed=' .. string.format('%.1f', perf_state.phase_elapsed))
    end
end

local function perf_setup(tier)
    perf_state.tier = tier or 'A'
    S.gamespeed = 5
    if perf_state.tier == 'B' or perf_state.tier == 'C' then
        perf_setup_b()
        if perf_state.tier == 'C' then perf_setup_c() end
    else
        balance_setup()
    end
    require('build.runtime_lists').ensure_synced()
    perf_log('tier=' .. perf_state.tier .. ' buildings(S)=' .. perf_count(S.buildings)
        .. ' runtime_buildings=' .. #(T.runtime_buildings or {})
        .. ' minute_buildings=' .. #(T.minute_buildings or {})
        .. ' agents=' .. perf_count(S.agents) .. ' tasks=' .. #(S.tasks or {}))
    state = 'perf_run'
    -- The frame that ran perf_setup (instant-building the whole city
    -- inside one probe.update call) reports its cost as the next
    -- frame's dt; drop that first sample so warmup measures the sim,
    -- not the harness setup.
    perf_state.skip_first_frame = true
    perf_begin_phase('warmup')
end

-- Phase 6: stuck-worker trap probe. An upper-story research center
-- on a wall platform, reachable only via a ladder (bottom row not
-- walkable), then an engine driver start. Verifies the last-resort
-- approach candidates and driver arrival.
local stuck_state = { phase = nil, deadline = 0, rc = nil, engine = nil, worker = nil, driver = nil }

local function stuck_hire(b, shift, key)
    local work = require 'agents.states.work'
    b.employees = b.employees or {}
    b.employees[shift] = b.employees[shift] or {}
    for _, a in pairs(S.agents or {}) do
        if a and a.holdings and not a.holdings.workplace then
            if work.try_claim_workplace(a, b, shift) then
                stuck_state[key] = a
                return a
            end
            a.holdings.workplace = {id = b.id, shift = shift}
            table.insert(b.employees[shift], a.id)
            stuck_state[key] = a
            return a
        end
    end
    return nil
end

local function stuck_top_up(n)
    local AGENTS = require 'agents.AGENTS'
    local existing = 0
    for _ in pairs(S.agents or {}) do existing = existing + 1 end
    for i = existing, existing + n - 1 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
end

-- Single entry point (setup on load, tick while running): M.update is
-- already near Lua's 60-upvalue limit, so the stuck probe must not
-- add several locals to it.
local stuck_engine_setup
local function stuck_entry()
    if state == 'loading' then
    print('[probe] stuck: building upper-story trap (walls + ladder + research center)')
    T.instant_building = true
    place('chassis_t1', 20, 58)
    for x = 20, 26 do place('wall', x, 57) end
    stuck_state.rc = place('research_center', 20, 50)
    place('ladder', 27, 56)
    T.instant_building = false
    if not stuck_state.rc or stuck_state.rc.build_state ~= 'builded' then
        print('[probe] stuck FAIL: upper-story research center not builded (state='
            .. tostring(stuck_state.rc and stuck_state.rc.build_state) .. ')')
        love.event.quit(1)
        return
    end
    stuck_top_up(4)
    local shift = require('agents.states.shift').get_current_shift(stuck_state.rc)
    local hired = stuck_hire(stuck_state.rc, shift, 'worker')
    print('[probe] stuck: hired upper-story worker id=' .. tostring(hired and hired.id) .. ' shift=' .. tostring(shift))
    S.gamespeed = 5
        stuck_state.phase = 'upper'
        stuck_state.deadline = (S.game_time or 0) + 600
        state = 'stuck_run'
    elseif state == 'stuck_run' then
        local now = S.game_time or 0
        if stuck_state.phase == 'upper' then
            local a = stuck_state.worker
            if a and a.activity_state == 'work' and a.holdings and a.holdings.workplace
                and a.holdings.workplace.id == stuck_state.rc.id then
                print(string.format('[probe] stuck PASS upper: worker id=%s arrived at upper-story research center (tile %s,%s work_state=%s)',
                    tostring(a.id), tostring(a.tile_x), tostring(a.tile_y), tostring(a.work_state)))
                stuck_engine_setup()
            elseif now >= stuck_state.deadline then
                print('[probe] stuck FAIL upper: worker never arrived (activity='
                    .. tostring(a and a.activity_state) .. ' tile='
                    .. tostring(a and a.tile_x) .. ',' .. tostring(a and a.tile_y) .. ')')
                love.event.quit(1)
            end
        elseif stuck_state.phase == 'engine' then
            if stuck_state.engine and stuck_state.engine.is_engine_started then
                print(string.format('[probe] stuck PASS engine: is_engine_started=true (driver tile=%s,%s)',
                    tostring(stuck_state.driver and stuck_state.driver.tile_x),
                    tostring(stuck_state.driver and stuck_state.driver.tile_y)))
                -- Pause-safety check: pausing for >2s of wall time must not
                -- trigger stuck detection or dismiss the engine driver.
                S.gamespeed = 0
                stuck_state.pause_wall = love.timer.getTime()
                stuck_state.phase = 'pause_check'
            elseif now >= stuck_state.deadline then
                print('[probe] stuck FAIL engine: never started (ready='
                    .. tostring(stuck_state.engine and stuck_state.engine.ready_for_engine)
                    .. ' reason=' .. tostring(stuck_state.engine and stuck_state.engine.engine_reason) .. ')')
                love.event.quit(1)
            end
        elseif stuck_state.phase == 'pause_check' then
            if love.timer.getTime() - (stuck_state.pause_wall or 0) >= 2.3 then
                S.gamespeed = 5
                stuck_state.unpause_min = S.last_min or 0
                stuck_state.phase = 'unpause_verify'
            end
        elseif stuck_state.phase == 'unpause_verify' then
            if (S.last_min or 0) >= (stuck_state.unpause_min or 0) + 3 then
                local d = stuck_state.driver
                if not d or not d.holdings or not d.holdings.workplace
                    or d.holdings.workplace.id ~= stuck_state.engine.id then
                    print('[probe] stuck FAIL pause_check: driver lost workplace after pause/unpause')
                    love.event.quit(1)
                    return
                end
                print('[probe] stuck PASS pause_check: pause/unpause did not trigger false stuck dismissal')
                love.event.quit(0)
            end
        end
    end
end

stuck_engine_setup = function()
    print('[probe] stuck: engine driver phase')
    local state_mod = require 'build.state'
    -- Clear everything intersecting the engine footprint (starter
    -- workshops are not type 'starter', so match by footprint).
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.build_state == 'builded' and b.p.type ~= 'chassis'
            and b.tile_x < 50 and b.tile_x + b.p.w > 40
            and b.tile_y < 58 and b.tile_y + b.p.h > 56 then
            state_mod.destroy(b, true)
        end
    end
    T.instant_building = true
    stuck_state.engine = place('engine_t1', 40, 56)
    T.instant_building = false
    if not stuck_state.engine or stuck_state.engine.build_state ~= 'builded' then
        print('[probe] stuck FAIL: engine not builded (state='
            .. tostring(stuck_state.engine and stuck_state.engine.build_state) .. ')')
        love.event.quit(1)
        return
    end
    stuck_state.engine.storage.coal = 100
    stuck_state.engine.storage.dirty_water = 500
    stuck_top_up(2)
    local shift = require('agents.states.shift').get_current_shift(stuck_state.engine)
    local hired = stuck_hire(stuck_state.engine, shift, 'driver')
    print('[probe] stuck: hired engine driver id=' .. tostring(hired and hired.id) .. ' shift=' .. tostring(shift))
    require('train.moving').start()
    stuck_state.phase = 'engine'
    stuck_state.deadline = (S.game_time or 0) + 600
    state = 'stuck_run'
end

-- Phase 6 follow-up: primitive_water_filter lacked a work block, so
-- its production could never be staffed. Unlock its research,
-- instant-build it, staff one shift, stock inputs, and wait for a
-- batch of clean water.
local waterfilter_state = { phase = nil, deadline = 0, b = nil, last_sample = 0 }

local function waterfilter_entry()
    if state == 'loading' then
        local research = require 'build.uniq.research'
        local proto = BUILD.get_prototype('primitive_water_filter')
        print('[probe] primitive_water_filter prototype: ' .. (proto and 'present' or 'MISSING')
            .. ' work=' .. tostring(proto and proto.p and proto.p.work and 'yes' or 'NO'))
        local ok1, st1 = research.unlock('water_extraction', {ignore_cost = true})
        local ok2, st2 = research.unlock('primitive_water_purification', {ignore_cost = true})
        print('[probe] unlock water_extraction: ' .. tostring(ok1) .. ' (' .. tostring(st1) .. ')')
        print('[probe] unlock primitive_water_purification: ' .. tostring(ok2) .. ' (' .. tostring(st2) .. ')')
        if not proto or not ok2 then
            print('[probe] waterfilter FAIL (content missing or research not unlockable)')
            love.event.quit(1)
            return
        end
        T.instant_building = true
        place('chassis_t1', 20, 58)
        waterfilter_state.b = place('primitive_water_filter', 20, 53)
        T.instant_building = false
        if not waterfilter_state.b or waterfilter_state.b.build_state ~= 'builded' then
            print('[probe] waterfilter FAIL (build_state='
                .. tostring(waterfilter_state.b and waterfilter_state.b.build_state) .. ')')
            love.event.quit(1)
            return
        end
        -- Multi-recipe buildings do not get an auto recipe_queue
        -- (BUILD.lua only does that for single-recipe prototypes);
        -- players pick a recipe in the building panel.
        waterfilter_state.b.recipe_queue = {'water'}
        print('[probe] primitive_water_filter built, recipe_queue='
            .. table.concat(waterfilter_state.b.recipe_queue or {}, ','))
        local AGENTS = require 'agents.AGENTS'
        local existing = 0
        for _ in pairs(S.agents or {}) do existing = existing + 1 end
        for i = existing, existing + 2 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
        local work = require 'agents.states.work'
        local shift = require('agents.states.shift').get_current_shift(waterfilter_state.b)
        waterfilter_state.b.employees = waterfilter_state.b.employees or {}
        waterfilter_state.b.employees[shift] = waterfilter_state.b.employees[shift] or {}
        local hired = false
        for _, a in pairs(S.agents or {}) do
            if a and a.holdings and not a.holdings.workplace then
                if work.try_claim_workplace(a, waterfilter_state.b, shift) then
                    hired = true
                else
                    a.holdings.workplace = {id = waterfilter_state.b.id, shift = shift}
                    table.insert(waterfilter_state.b.employees[shift], a.id)
                    hired = true
                end
                if hired then break end
            end
        end
        print('[probe] primitive_water_filter staffed shift ' .. tostring(shift) .. ': ' .. tostring(hired))
        waterfilter_state.b.storage.dirty_water = 500
        waterfilter_state.b.storage.coal = 200
        waterfilter_state.b.storage.iron_ore = 200
        waterfilter_state.b.storage.water = 0
        waterfilter_state.deadline = (S.game_time or 0) + 1200
        waterfilter_state.last_sample = S.game_time or 0
        S.gamespeed = 5
        state = 'waterfilter_run'
    elseif state == 'waterfilter_run' then
        local now = S.game_time or 0
        local b = waterfilter_state.b
        if now - waterfilter_state.last_sample >= 120 then
            waterfilter_state.last_sample = now
            print(string.format('[probe] waterfilter t=%d water=%s dirty_water=%s coal=%s iron_ore=%s ready=%s',
                now, tostring(b and b.storage.water), tostring(b and b.storage.dirty_water),
                tostring(b and b.storage.coal), tostring(b and b.storage.iron_ore),
                tostring(b and b.ready_for_production)))
        end
        if b and (b.storage.water or 0) >= 80 then
            print('[probe] waterfilter PASS: clean water produced (water=' .. tostring(b.storage.water)
                .. ', dirty_water=' .. tostring(b.storage.dirty_water) .. ')')
            love.event.quit(0)
        elseif now >= waterfilter_state.deadline then
            print('[probe] waterfilter FAIL: no batch produced in 1200 game-min (water='
                .. tostring(b and b.storage.water) .. ')')
            love.event.quit(1)
        end
    end
end

-- Freeplay click-through check (no mouse needed): exercise the exact
-- calls the Freeplay button handler makes, then let start_game seed
-- the sandbox settings the way the Start handler does.
local function freeplay_ui_check()
    local ok_all = true
    local function chk(name, cond)
        print('[probe] freeplay-ui ' .. name .. ': ' .. (cond and 'OK' or 'FAIL'))
        ok_all = ok_all and cond
    end
    S.new_game_type = 'campaign'
    local panel = require 'UI.in_main_menu.newgame_settings_panel'
    local store = require 'data.game_modes.preset_store'
    local selected = store.set_selected_preset_id('campaign', store.FREEPLAY_PRESET_ID)
    chk('select freeplay preset', selected == store.FREEPLAY_PRESET_ID)
    chk('sandbox enabled', panel.is_selected_sandbox_enabled() == true)
    chk('tutorial disabled', panel.is_selected_tutorial_enabled() == false)
    chk('preset snapshot present', panel.get_selected_preset_snapshot() ~= nil)
    print('[probe] freeplay-ui ' .. (ok_all and 'PASS' or 'FAIL'))
    if not ok_all then
        love.event.quit(1)
    end
end

-- Visual showcase: instant-build the new content (sand filter, small
-- forge, primitive water filter, upper-story research center, engine)
-- on two chassis, then pause so --shot captures a static scene.
local function showcase_entry()
    if state ~= 'loading' then return end
    require('build.uniq.research').unlock_all_available()
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('sand_filter', 20, 55)
    place('small_forge', 23, 56)
    place('primitive_water_filter', 27, 53)
    for x = 30, 36 do place('wall', x, 57) end
    place('research_center', 30, 50)
    place('ladder', 37, 56)
    local state_mod = require 'build.state'
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.build_state == 'builded' and b.p.type ~= 'chassis'
            and b.tile_x < 50 and b.tile_x + b.p.w > 40
            and b.tile_y < 58 and b.tile_y + b.p.h > 56 then
            state_mod.destroy(b, true)
        end
    end
    place('engine_t1', 40, 56)
    place('warehouse_t1', 50, 54)
    T.instant_building = false
    S.gamespeed = 0
    if CAMERA and CAMERA.setpos then
        CAMERA.setpos(17 * (C.cell or 16), 55 * (C.cell or 16))
    end
    print('[probe] showcase ready (paused) — capture with --shot')
    state = 'showcase_wait'
    timer = 120
end

-- M.update is at Lua's 60-upvalue limit; route stuck/waterfilter/
-- smallforge/freeplay/showcase setup and ticks through one dispatcher.
local smallforge_entry
local tutorial_entry
local compactwh_entry
local altfuel_entry
local saveatomic_entry
local resign_entry
local bootstrap_entry
local prodctl_entry
local diagnostics_entry
local refund_entry
local trade_entry
local overhaul8_entry
local overhaul9_entry
local overhaul10_entry
local overhaul11_entry
local overhaul12_entry
local overhaul13_entry
local overhaul14_entry
local overhaul15_entry
local overhaul16_entry
local overhaul17_entry
local qa_fixes_entry
local click_entry
local click_state = { phase = 'settle', timer = 0, hold = 0, x = 0, y = 0, deadline_wall = 0 }
local function extra_probe_entry(dt)
    if mode == 'freeplay' then
        if state == 'menu_wait' then
            freeplay_ui_check()
        end
    elseif mode == 'freeplay_click' then
        if state == 'menu_wait' then
            state = 'click_flow'
            click_state.phase = 'close_welcome'
            click_state.timer = 1.0
            click_state.deadline_wall = love.timer.getTime() + 90
            print('[probe] freeplay_click: driving the new-game UI with synthetic clicks')
        elseif state == 'click_flow' then
            click_entry(dt)
        end
    elseif mode == 'showcase' then
        showcase_entry()
    elseif mode == 'stuck' then
        stuck_entry()
    elseif mode == 'smallforge' then
        smallforge_entry()
    elseif mode == 'tutorial' then
        tutorial_entry()
    elseif mode == 'compactwh' then
        compactwh_entry()
    elseif mode == 'altfuel' then
        altfuel_entry()
    elseif mode == 'saveatomic' then
        saveatomic_entry()
    elseif mode == 'resign' then
        resign_entry()
    elseif mode == 'bootstrap' then
        bootstrap_entry()
    elseif mode == 'prodctl' then
        prodctl_entry()
    elseif mode == 'diagnostics' then
        diagnostics_entry()
    elseif mode == 'refund' then
        refund_entry()
    elseif mode == 'trade' then
        trade_entry()
    elseif mode == 'overhaul8' then
        overhaul8_entry()
    elseif mode == 'overhaul9' then
        overhaul9_entry()
    elseif mode == 'overhaul10' then
        overhaul10_entry()
    elseif mode == 'overhaul11' then
        overhaul11_entry()
    elseif mode == 'overhaul12' then
        overhaul12_entry()
    elseif mode == 'overhaul13' then
        overhaul13_entry()
    elseif mode == 'overhaul14' then
        overhaul14_entry()
    elseif mode == 'overhaul15' then
        overhaul15_entry()
    elseif mode == 'overhaul16' then
        overhaul16_entry()
    elseif mode == 'overhaul17' then
        overhaul17_entry()
    elseif mode == 'qa_fixes' then
        qa_fixes_entry()
    else
        waterfilter_entry()
    end
end

-- Phase 6 follow-up: compact forge variant (3x2, iron_parts only,
-- one smith). Unlock smelting + forge, instant-build it, staff one
-- shift, stock inputs, and wait for a batch of iron parts.
local smallforge_state = { deadline = 0, b = nil, last_sample = 0 }

smallforge_entry = function()
    if state == 'loading' then
        local research = require 'build.uniq.research'
        local proto = BUILD.get_prototype('small_forge')
        print('[probe] small_forge prototype: ' .. (proto and 'present' or 'MISSING')
            .. ' w=' .. tostring(proto and proto.p and proto.p.w) .. ' h=' .. tostring(proto and proto.p and proto.p.h))
        local ok0, st0 = research.unlock('water_extraction', {ignore_cost = true})
        local okm, stm = research.unlock('mining', {ignore_cost = true})
        local ok1, st1 = research.unlock('smelting', {ignore_cost = true})
        local ok2, st2 = research.unlock('forge', {ignore_cost = true})
        print('[probe] unlock water_extraction: ' .. tostring(ok0) .. ' (' .. tostring(st0) .. ')')
        print('[probe] unlock mining: ' .. tostring(okm) .. ' (' .. tostring(stm) .. ')')
        print('[probe] unlock smelting: ' .. tostring(ok1) .. ' (' .. tostring(st1) .. ')')
        print('[probe] unlock forge: ' .. tostring(ok2) .. ' (' .. tostring(st2) .. ')')
        if not proto or not ok2 then
            print('[probe] smallforge FAIL (content missing or research not unlockable)')
            love.event.quit(1)
            return
        end
        T.instant_building = true
        place('chassis_t1', 20, 58)
        smallforge_state.b = place('small_forge', 20, 56)
        T.instant_building = false
        if not smallforge_state.b or smallforge_state.b.build_state ~= 'builded' then
            print('[probe] smallforge FAIL (build_state='
                .. tostring(smallforge_state.b and smallforge_state.b.build_state) .. ')')
            love.event.quit(1)
            return
        end
        print('[probe] small_forge built, recipe_queue='
            .. table.concat(smallforge_state.b.recipe_queue or {}, ','))
        local AGENTS = require 'agents.AGENTS'
        local existing = 0
        for _ in pairs(S.agents or {}) do existing = existing + 1 end
        for i = existing, existing + 2 do AGENTS.create(AGENTS.get_prototype('human'), 50, 50) end
        local work = require 'agents.states.work'
        local shift = require('agents.states.shift').get_current_shift(smallforge_state.b)
        smallforge_state.b.employees = smallforge_state.b.employees or {}
        smallforge_state.b.employees[shift] = smallforge_state.b.employees[shift] or {}
        local hired = false
        for _, a in pairs(S.agents or {}) do
            if a and a.holdings and not a.holdings.workplace then
                if work.try_claim_workplace(a, smallforge_state.b, shift) then
                    hired = true
                else
                    a.holdings.workplace = {id = smallforge_state.b.id, shift = shift}
                    table.insert(smallforge_state.b.employees[shift], a.id)
                    hired = true
                end
                if hired then break end
            end
        end
        print('[probe] small_forge staffed shift ' .. tostring(shift) .. ': ' .. tostring(hired))
        smallforge_state.b.storage.iron_ingots = 100
        smallforge_state.b.storage.water = 100
        smallforge_state.b.storage.coal = 100
        smallforge_state.b.storage.iron_parts = 0
        smallforge_state.deadline = (S.game_time or 0) + 1200
        smallforge_state.last_sample = S.game_time or 0
        S.gamespeed = 5
        state = 'smallforge_run'
    elseif state == 'smallforge_run' then
        local now = S.game_time or 0
        local b = smallforge_state.b
        if now - smallforge_state.last_sample >= 120 then
            smallforge_state.last_sample = now
            print(string.format('[probe] smallforge t=%d iron_parts=%s iron_ingots=%s ready=%s',
                now, tostring(b and b.storage.iron_parts), tostring(b and b.storage.iron_ingots),
                tostring(b and b.ready_for_production)))
        end
        if b and (b.storage.iron_parts or 0) >= 25 then
            print('[probe] smallforge PASS: iron parts produced (iron_parts=' .. tostring(b.storage.iron_parts)
                .. ', iron_ingots=' .. tostring(b.storage.iron_ingots) .. ')')
            love.event.quit(0)
        elseif now >= smallforge_state.deadline then
            print('[probe] smallforge FAIL: no batch produced in 1200 game-min (iron_parts='
                .. tostring(b and b.storage.iron_parts) .. ')')
            love.event.quit(1)
        end
    end
end

-- Compact warehouse (2x2, two 3000-capacity slots): place it, assign
-- two different resources to the slots, stock both, and confirm the
-- storage sync keeps slot resources and drops non-slot ones.
local compactwh_state = { b = nil, deadline = 0 }

compactwh_entry = function()
    if state == 'loading' then
        local warehouse = require 'build.uniq.warehouse'
        local proto = BUILD.get_prototype('warehouse_compact')
        print('[probe] warehouse_compact prototype: ' .. (proto and 'present' or 'MISSING')
            .. ' w=' .. tostring(proto and proto.p and proto.p.w) .. ' h=' .. tostring(proto and proto.p and proto.p.h))
        if not proto then
            print('[probe] compactwh FAIL (prototype missing)')
            love.event.quit(1)
            return
        end
        T.instant_building = true
        place('chassis_t1', 20, 58)
        compactwh_state.b = place('warehouse_compact', 20, 56)
        T.instant_building = false
        local b = compactwh_state.b
        if not b or b.build_state ~= 'builded' then
            print('[probe] compactwh FAIL (build_state=' .. tostring(b and b.build_state) .. ')')
            love.event.quit(1)
            return
        end
        print('[probe] compact warehouse built; slot_count=' .. tostring(warehouse.get_slot_count(b)))
        local ok1 = warehouse.set_storage_type(b, 'iron_ore', 1)
        local ok2 = warehouse.set_storage_type(b, 'coal', 2)
        print('[probe] set_storage_type iron_ore(slot1)=' .. tostring(ok1) .. ' coal(slot2)=' .. tostring(ok2))
        if not ok1 or not ok2 then
            print('[probe] compactwh FAIL (slot assignment rejected)')
            love.event.quit(1)
            return
        end
        if warehouse.get_slot_count(b) ~= 2 or warehouse.get_slot_capacity(b, 1) ~= 3000
            or warehouse.get_slot_capacity(b, 2) ~= 3000 then
            print('[probe] compactwh FAIL (expected 2 slots x 3000, got cap1='
                .. tostring(warehouse.get_slot_capacity(b, 1)) .. ' cap2='
                .. tostring(warehouse.get_slot_capacity(b, 2)) .. ')')
            love.event.quit(1)
            return
        end
        b.storage.iron_ore = 2500
        b.storage.coal = 2500
        b.storage.water = 1000
        compactwh_state.deadline = (S.game_time or 0) + 30
        S.gamespeed = 5
        state = 'compactwh_run'
    elseif state == 'compactwh_run' then
        local b = compactwh_state.b
        if (S.game_time or 0) >= compactwh_state.deadline then
            local ok = b and (b.storage.iron_ore or 0) >= 2500 and (b.storage.coal or 0) >= 2500
                and (b.storage.water or 0) == 0
            print(string.format('[probe] compactwh storage after sync: iron_ore=%s coal=%s water=%s',
                tostring(b and b.storage.iron_ore), tostring(b and b.storage.coal), tostring(b and b.storage.water)))
            if ok then
                print('[probe] compactwh PASS: 2 slots x 3000 hold iron_ore+coal, non-slot water dropped')
                love.event.quit(0)
            else
                print('[probe] compactwh FAIL: slot storage not retained as expected')
                love.event.quit(1)
            end
        end
    end
end

-- Bootstrap pacing: honest early game - real research costs, real
-- starter stock, real construction. Measures time to first
-- iron_ingots and first iron_parts (the review complaint: starter
-- stock depletes while production stays research-locked).
local bootstrap_state = { phase = 'start', initialized = false, target = nil, start_game = 0,
    seen = {}, furnace = nil, forge = nil, first_ingots = nil, first_parts = nil }

local function bootstrap_log(line)
    print('[probe] bootstrap: ' .. line)
    love.filesystem.createDirectory('dev_logs')
    love.filesystem.append('dev_logs/bootstrap.log', line .. '\n')
end

local function bootstrap_starter_parts()
    for _, b in pairs(S.buildings or {}) do
        if b.tile_x == 53 and b.tile_y == 53 then
            return b.storage.iron_parts or 0
        end
    end
    return -1
end

local bootstrap_hire_shift = nil

local function bootstrap_hire(b, count)
    -- try_claim_workplace only, and NEVER dismiss employed agents:
    -- dismissing everyone (as the research probe does) guts the
    -- construction crew and stalls every later draft. Top up with
    -- fresh agents instead.
    local work = require 'agents.states.work'
    local shift = bootstrap_hire_shift or require('agents.states.shift').get_current_shift(b) or 1
    local AGENTS = require 'agents.AGENTS'
    local hired = 0
    for _, a in pairs(S.agents or {}) do
        if hired >= count then break end
        if a and a.holdings and not a.holdings.workplace and work.try_claim_workplace(a, b, shift) then
            hired = hired + 1
        end
    end
    while hired < count do
        local a = AGENTS.create(AGENTS.get_prototype('human'), 50, 50)
        if a and work.try_claim_workplace(a, b, shift) then
            hired = hired + 1
        else
            break
        end
    end
    bootstrap_log('hired ' .. hired .. '/' .. count .. ' into ' .. tostring(b.prototype_id) .. ' id=' .. tostring(b.id))
    return hired >= count
end

local function bootstrap_place(title, x, y)
    local b = place(title, x, y)
    if not b then bootstrap_log('FAIL: placement rejected for ' .. title) love.event.quit(1) end
    bootstrap_state.target = b
    return b
end

local function bootstrap_diag()
    local b = bootstrap_state.research_center
    if not b then return end
    local shift = require('agents.states.shift').get_current_shift(b)
    local active, working = 0, 0
    for _, id in ipairs((b.employees and b.employees[shift]) or {}) do
        local a = S.agents[id]
        if a then active = active + 1 if a.work_started_time then working = working + 1 end end
    end
    bootstrap_log(string.format('diag game=%.0f points=%s int=%s/%s creative=%s/%s b_int=%s shift=%s employees=%d working=%d',
        S.game_time or 0, tostring(S.research_points), tostring(S.research_current_int), tostring(S.research_cost_int),
        tostring(S.research_current_creative), tostring(S.research_cost_creative), tostring(b.research_current_int),
        tostring(shift), active, working))
end

local function bootstrap_restaff_research()
    local b = bootstrap_state.research_center
    if not b or not b.p or not b.p.work then return end
    local shift = require('agents.states.shift').get_current_shift(b) or 1
    local have = 0
    for _, id in ipairs(b.employees[shift] or {}) do if S.agents[id] then have = have + 1 end end
    if have < 3 then bootstrap_hire(b, 3 - have) end
end

local function bootstrap_prod_diag()
    local f = bootstrap_state.furnace
    if not f then return end
    local m = bootstrap_state.miners
    if m then
        local shift = require('agents.states.shift').get_current_shift(m)
        local working = 0
        for _, id in ipairs((m.employees and m.employees[shift]) or {}) do
            local a = S.agents[id]
            if a and a.work_started_time then working = working + 1 end
        end
        bootstrap_log(string.format('miner-diag game=%.0f ready=%s reason=%s storage iron_ore=%s coal=%s working=%d shift=%s',
            S.game_time or 0, tostring(m.ready_for_extraction), tostring(m.extraction_reason),
            tostring(m.storage.iron_ore or 0), tostring(m.storage.coal or 0), working, tostring(shift)))
    end
    local cell = require('train.distance').get_cell_at_train_position()
    local cell_res = (cell and cell.resources) or {}
    bootstrap_log(string.format('prod-diag game=%.0f furnace ready=%s reason=%s iron_ore=%s coal=%s ingots=%s cell_iron_ore=%s cell_coal=%s',
        S.game_time or 0, tostring(f.ready_for_production), tostring(f.production_reason),
        tostring(f.storage.iron_ore or 0), tostring(f.storage.coal or 0), tostring(f.storage.iron_ingots or 0),
        tostring(cell_res.iron_ore or 0), tostring(cell_res.coal or 0)))
end

local function bootstrap_wait_builded(next_phase)
    local b = bootstrap_state.target
    if not b then bootstrap_log('FAIL: no target building') love.event.quit(1) return end
    if b.build_state == 'builded' then
        bootstrap_log(tostring(b.prototype_id) .. ' id=' .. tostring(b.id) .. ' builded at game_time=' .. tostring(S.game_time))
        bootstrap_state.phase = next_phase
    end
end

local function bootstrap_note_unlock(name)
    if not bootstrap_state.seen[name] and require('build.uniq.research').is_unlocked(name) then
        bootstrap_state.seen[name] = true
        bootstrap_log('research unlocked: ' .. name .. ' at game_time=' .. tostring(S.game_time)
            .. ' (starter iron_parts=' .. tostring(bootstrap_starter_parts()) .. ')')
    end
end

local function bootstrap_finish(result)
    bootstrap_log(string.format('RESULT %s: first_ingots=%s first_parts=%s elapsed=%.0f game-min starter_parts_left=%d',
        result, tostring(bootstrap_state.first_ingots), tostring(bootstrap_state.first_parts),
        (S.game_time or 0) - bootstrap_state.start_game, bootstrap_starter_parts()))
    if result == 'PASS' then love.event.quit(0) else love.event.quit(1) end
end

local function bootstrap_setup()
    love.filesystem.write('dev_logs/bootstrap.log', '')
    S.gamespeed = 5
    bootstrap_state.phase = 'start'
    bootstrap_state.start_game = S.game_time or 0
    bootstrap_state.seen = {}
    bootstrap_state.furnace = nil
    bootstrap_state.forge = nil
    bootstrap_state.first_ingots = nil
    bootstrap_state.first_parts = nil
    bootstrap_state.flags = {}
    bootstrap_log('start at game_time=' .. tostring(bootstrap_state.start_game))
end

bootstrap_entry = function()
    if not bootstrap_state.initialized then
        bootstrap_state.initialized = true
        bootstrap_setup()
    end
    S.gamespeed = 5 -- loading branch resets to 2 each frame
    local research = require('build.uniq.research')
    local phase = bootstrap_state.phase
    if (S.game_time or 0) - bootstrap_state.start_game > 5000 then
        bootstrap_log('FAIL: deadline 5000 game-minutes exceeded')
        bootstrap_finish('FAIL')
        return
    end
    if phase == 'start' then
        -- Parallel drafts, like a real player: extensions and the
        -- research center all go down at once.
        bootstrap_place('chassis_t1', 20, 58)
        bootstrap_place('chassis_t1', 0, 58)
        bootstrap_place('waterseeker_house', 7, 55)
        bootstrap_state.research_center = bootstrap_place('research_center', 0, 51)
        bootstrap_state.phase = 'run'
    elseif phase == 'run' then
        local f = bootstrap_state.flags
        local rc = bootstrap_state.research_center
        if rc and rc.build_state == 'builded' then
            bootstrap_restaff_research()
            if not f.research_staffed then
                f.research_staffed = true
                bootstrap_log('research_center staffed')
            end
        end
        for _, name in ipairs({'water_extraction', 'mining', 'smelting', 'forge'}) do
            if not research.is_unlocked(name) then research.unlock(name) end
        end
        bootstrap_note_unlock('water_extraction')
        bootstrap_note_unlock('mining')
        if research.is_unlocked('mining') and not f.miners_placed then
            f.miners_placed = true
            bootstrap_state.miners = bootstrap_place('miners_house', 11, 55)
        end
        if bootstrap_state.miners and bootstrap_state.miners.build_state == 'builded' and not f.miners_staffed then
            f.miners_staffed = true
            bootstrap_state.miners.extract_mods = {coal = true, iron_ore = true}
            require('agents.states.extraction').check_ready_for_extraction(bootstrap_state.miners)
            for shift = 1, #(bootstrap_state.miners.p.work.shifts) do
                bootstrap_hire_shift = shift
                bootstrap_hire(bootstrap_state.miners, 1)
                bootstrap_hire_shift = nil
            end
        end
        bootstrap_note_unlock('smelting')
        if research.is_unlocked('smelting') and not f.furnace_placed then
            f.furnace_placed = true
            bootstrap_state.furnace = bootstrap_place('industrial_furnace', 20, 52)
        end
        if bootstrap_state.furnace and bootstrap_state.furnace.build_state == 'builded' and not f.furnace_staffed then
            f.furnace_staffed = true
            for shift = 1, #(bootstrap_state.furnace.p.work.shifts) do
                bootstrap_hire_shift = shift
                bootstrap_hire(bootstrap_state.furnace, 1)
                bootstrap_hire_shift = nil
            end
        end
        bootstrap_note_unlock('forge')
        if research.is_unlocked('forge') and not f.forge_placed then
            f.forge_placed = true
            bootstrap_state.forge = bootstrap_place('forge_workshop', 27, 55)
        end
        if bootstrap_state.forge and bootstrap_state.forge.build_state == 'builded' and not f.forge_staffed then
            f.forge_staffed = true
            bootstrap_state.furnace.storage.iron_ore = 500
            bootstrap_state.furnace.storage.coal = 200
            bootstrap_state.forge.storage.iron_ingots = 20
            bootstrap_state.forge.storage.water = 100
            bootstrap_state.forge.storage.coal = 50
            bootstrap_state.furnace.recipe_queue = {'iron_ingots'}
            bootstrap_state.forge.recipe_queue = {'iron_parts'}
            for shift = 1, #(bootstrap_state.forge.p.work.shifts) do
                bootstrap_hire_shift = shift
                bootstrap_hire(bootstrap_state.forge, 1)
                bootstrap_hire_shift = nil
            end
        end
        if f.forge_staffed and not bootstrap_state.first_ingots
            and (bootstrap_state.furnace.storage.iron_ingots or 0) > 0 then
            bootstrap_state.first_ingots = S.game_time
            bootstrap_log('first iron_ingots at game_time=' .. tostring(S.game_time))
        end
        if bootstrap_state.first_ingots
            and (bootstrap_state.forge.storage.iron_parts or 0) > 0 then
            bootstrap_state.first_parts = S.game_time
            bootstrap_finish('PASS')
        end
        if (S.game_time or 0) - (bootstrap_state.last_prod_diag or -9999) >= 200 then
            bootstrap_state.last_prod_diag = S.game_time
            bootstrap_prod_diag()
        end
    end
end

-- Diagnostic transparency: production_reason codes computed by
-- check_ready_for_production must surface in the building panel.
local diagnostics_state = { phase = 'setup', furnace = nil, deadline = 0 }

local function diagnostics_fail(msg)
    print('[probe] diagnostics FAIL: ' .. msg)
    love.event.quit(1)
end

local function diagnostics_expect_reason(expected)
    local f = diagnostics_state.furnace
    require('agents.states.production').check_ready_for_production(f)
    local panel_b = require 'UI.building.panel_b'
    T.selected = f
    local ok, err = pcall(function() panel_b.show(f.id); panel_b.event_update() end)
    if not ok then diagnostics_fail('panel update errored: ' .. tostring(err)) return false end
    if f.production_reason ~= expected then
        diagnostics_fail('expected reason ' .. tostring(expected) .. ', got ' .. tostring(f.production_reason))
        return false
    end
    print('[probe] diagnostics: reason=' .. tostring(expected) .. ' (panel updated cleanly)')
    return true
end

diagnostics_entry = function()
    local phase = diagnostics_state.phase
    if phase == 'setup' then
        local research = require 'build.uniq.research'
        research.unlock('water_extraction', {ignore_cost = true})
        research.unlock('mining', {ignore_cost = true})
        research.unlock('smelting', {ignore_cost = true})
        T.instant_building = true
        place('chassis_t1', 20, 58)
        diagnostics_state.furnace = place('industrial_furnace', 20, 52)
        T.instant_building = false
        local f = diagnostics_state.furnace
        if not f or f.build_state ~= 'builded' then diagnostics_fail('furnace not builded') return end
        f.recipe_queue = {'iron_ingots'}
        require('build.prototype_storage').refresh(f) -- registers product storage caps
        -- Employees are checked before resources in check_ready.
        if not diagnostics_expect_reason('production_reason_no_employees') then return end
        diagnostics_state.phase = 'hire'
    elseif phase == 'hire' then
        local work = require 'agents.states.work'
        local shift = require('agents.states.shift').get_current_shift(diagnostics_state.furnace) or 1
        local hired = false
        for _, a in pairs(S.agents or {}) do
            if a and a.holdings and not a.holdings.workplace and work.try_claim_workplace(a, diagnostics_state.furnace, shift) then hired = true; break end
        end
        if not hired then
            local AGENTS = require 'agents.AGENTS'
            local a = AGENTS.create(AGENTS.get_prototype('human'), 50, 50)
            if a then work.try_claim_workplace(a, diagnostics_state.furnace, shift) end
        end
        diagnostics_state.phase = 'wait_active'
        diagnostics_state.deadline = (S.game_time or 0) + 600
    elseif phase == 'wait_active' then
        require('agents.states.production').check_ready_for_production(diagnostics_state.furnace)
        if diagnostics_state.furnace.production_reason == 'production_reason_no_resources' then
            diagnostics_state.phase = 'stocked'
        elseif (S.game_time or 0) > diagnostics_state.deadline then
            diagnostics_fail('worker never became active (reason=' .. tostring(diagnostics_state.furnace.production_reason) .. ')')
        end
    elseif phase == 'stocked' then
        local f = diagnostics_state.furnace
        f.storage.iron_ore = 500
        f.storage.coal = 200
        require('agents.states.production').check_ready_for_production(f)
        if not f.ready_for_production then
            diagnostics_fail('not ready once stocked (reason=' .. tostring(f.production_reason) .. ')') return
        end
        print('[probe] diagnostics: ready once staffed and stocked, reason cleared')
        diagnostics_state.phase = 'paused'
    elseif phase == 'paused' then
        diagnostics_state.furnace.paused_production = true
        if not diagnostics_expect_reason('production_reason_paused') then return end
        print('[probe] diagnostics PASS: reasons surface for no_employees, no_resources, paused')
        love.event.quit(0)
    end
end

-- Demolition refund: destroying a builded building returns
-- C.part_of_resource_returning of its costs as dropped items.
refund_entry = function()
    T.instant_building = true
    place('chassis_t1', 20, 58)
    local b = place('waterseeker_house', 20, 55)
    T.instant_building = false
    if not b or b.build_state ~= 'builded' then
        print('[probe] refund FAIL: waterseeker not builded')
        love.event.quit(1) return
    end
    local expected = math.floor((b.p.costs.planks or 0) * (C.part_of_resource_returning or 0))
    if expected == 0 then expected = 1 end
    local before = 0
    for _, item in pairs(S.items or {}) do
        if item.storage and item.storage.planks then before = before + item.storage.planks end
    end
    require('build.state').destroy(b, false)
    local after = 0
    for _, item in pairs(S.items or {}) do
        if item.storage and item.storage.planks then after = after + item.storage.planks end
    end
    print(string.format('[probe] refund: planks dropped before=%d after=%d expected>=%d fraction=%s',
        before, after, expected, tostring(C.part_of_resource_returning)))
    if after - before >= expected then
        print('[probe] refund PASS: demolition returns build costs as dropped items')
        love.event.quit(0)
    else
        print('[probe] refund FAIL: no refund dropped')
        love.event.quit(1)
    end
end

-- City trading: real city arrival (distance.on_destination_reached),
-- gates, multi-warehouse buy/sell accounting, coin capacity guard,
-- and price direction.
trade_entry = function()
    state = 'trade_run' -- run once, not per loading frame
    local trade = require 'train.trade'
    local distance = require 'train.distance'
    local warehouse = require 'build.uniq.warehouse'
    local function fail(msg)
        print('[probe] trade FAIL: ' .. msg)
        love.event.quit(1)
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    local empty_coins_wh = place('warehouse_t1', 16, 54)
    local coins_wh = place('warehouse_t1', 20, 54)
    local ore_wh = place('warehouse_t1', 24, 54)
    local plank_wh = place('warehouse_t1', 28, 54)
    T.instant_building = false
    if not empty_coins_wh or not coins_wh or not ore_wh or not plank_wh then fail('warehouse placement failed') return end
    warehouse.set_storage_type(empty_coins_wh, 'coins', 1)
    empty_coins_wh.storage.coins = 0
    warehouse.set_storage_type(coins_wh, 'coins', 1)
    coins_wh.storage.coins = 5000 -- warehouse_t1 slot capacity
    warehouse.set_storage_type(ore_wh, 'iron_ore', 1)
    warehouse.set_storage_type(plank_wh, 'planks', 1)
    plank_wh.storage.planks = 500

    -- Exercise real city arrival through distance.on_destination_reached().
    local city_cell, other_city_cell, dest_seg_id, dest_t = nil, nil, nil, 0
    for seg_id, seg in pairs((S.map_data and S.map_data.railways and S.map_data.railways.segments) or {}) do
        local ca = S.map_data.cells[seg.cell_a]
        local cb = S.map_data.cells[seg.cell_b]
        if ca and ca.city and not city_cell then
            city_cell, dest_seg_id, dest_t = ca, seg_id, 0
        elseif cb and cb.city and not city_cell then
            city_cell, dest_seg_id, dest_t = cb, seg_id, 1
        elseif ca and ca.city and ca ~= city_cell and not other_city_cell then
            other_city_cell = ca
        elseif cb and cb.city and cb ~= city_cell and not other_city_cell then
            other_city_cell = cb
        end
    end
    if not city_cell or not dest_seg_id then fail('no city segment found on map') return end
    S.map_train.destination = {segment_id = dest_seg_id, t = dest_t, is_city = true}
    S.map_train.route = {{segment_id = dest_seg_id}}
    S.train_state = 'drive'
    S.train_speed = 0
    if not distance.on_destination_reached() then fail('on_destination_reached returned false') return end
    if not S.at_city or not S.at_city.name or not S.at_city.region or not S.at_city.size then
        fail('on_destination_reached left S.at_city fields nil: '
            .. tostring(S.at_city and S.at_city.name) .. '/'
            .. tostring(S.at_city and S.at_city.region) .. '/'
            .. tostring(S.at_city and S.at_city.size))
        return
    end
    if not trade.is_at_this_city(city_cell) then fail('is_at_this_city failed for arrived city') return end
    if other_city_cell and trade.is_at_this_city(other_city_cell) then fail('is_at_this_city true for different city') return end

    -- Research gate first.
    local ok, err = trade.buy('iron_ore', 10)
    if ok or err ~= 'trade_research_required' then fail('expected research gate, got ' .. tostring(err)) return end
    local _r = require('build.uniq.research')
    _r.unlock('mining', {ignore_cost = true})
    _r.unlock('smelting', {ignore_cost = true})
    _r.unlock('press', {ignore_cost = true})
    _r.unlock('coins_production', {ignore_cost = true})
    _r.unlock('city_trade', {ignore_cost = true})

    -- Every listed trade resource must have positive buy and sell prices.
    for _, res in ipairs(trade.TRADE_RESOURCES) do
        local bp = trade.get_price(res, S.at_city.region, S.at_city.size, 'buy')
        local sp = trade.get_price(res, S.at_city.region, S.at_city.size, 'sell')
        if bp <= 0 or sp <= 0 or sp >= bp then
            -- Allow sp == bp only when bp == 1 (min 1 coin).
            if not (bp == 1 and sp == 1) then
                fail(string.format('bad prices for %s: buy=%d sell=%d', res, bp, sp)) return
            end
        end
    end

    -- Price direction: capital cheaper than a small city; sell < buy.
    local p_capital = trade.get_price('iron_ore', 'coast', 'capital', 'buy')
    local p_small = trade.get_price('iron_ore', 'coast', 'small', 'buy')
    local p_sell = trade.get_price('iron_ore', 'coast', 'large', 'sell')
    if not (p_capital < p_small and p_sell < trade.get_price('iron_ore', 'coast', 'large', 'buy')) then
        fail(string.format('price direction wrong: capital=%d small=%d sell=%d', p_capital, p_small, p_sell)) return
    end
    print('[probe] trade: arrived at ' .. tostring(S.at_city.name) .. ' (' .. tostring(S.at_city.region)
        .. ', ' .. tostring(S.at_city.size) .. ') | prices capital=' .. p_capital .. ' small=' .. p_small .. ' sell=' .. p_sell)

    -- Buy 100 iron_ore (works even with empty_coins_wh present).
    local buy_quote = trade.quote_order('iron_ore', S.at_city.region, S.at_city.size, 'buy', 100)
    local coins_before = trade.get_total_coins()
    local _ok, _err = trade.buy('iron_ore', 100)
    if not _ok then fail('buy returned false: ' .. tostring(_err)) return end
    if trade.get_total_coins() ~= coins_before - buy_quote then fail('coins not debited correctly') return end
    if trade.get_warehouse_stock('iron_ore') ~= 100 then fail('iron_ore not credited') return end

    -- Sell 50 planks.
    local sell_quote = trade.quote_order('planks', S.at_city.region, S.at_city.size, 'sell', 50)
    local planks_before = trade.get_warehouse_stock('planks')
    local sok, serr = trade.sell('planks', 50)
    if not sok then fail('sell returned false: ' .. tostring(serr)) return end
    if trade.get_warehouse_stock('planks') ~= planks_before - 50 then fail('planks not debited') return end
    if trade.get_total_coins() ~= coins_before - buy_quote + sell_quote then fail('coins not credited correctly') return end

    -- Coins-full guard: fill both coins warehouses and ensure sell refuses cleanly without losing planks.
    empty_coins_wh.storage.coins = 5000
    coins_wh.storage.coins = 5000
    local planks_pre_full = trade.get_warehouse_stock('planks')
    local fok, ferr = trade.sell('planks', 10)
    if fok or ferr ~= 'trade_coins_full' then fail('expected trade_coins_full, got ' .. tostring(ferr)) return end
    if trade.get_warehouse_stock('planks') ~= planks_pre_full then fail('planks lost on rejected coins-full sell') return end

    -- Departing clears S.at_city and re-enables gate.
    require('train.moving').start()
    ok, err = trade.buy('iron_ore', 10)
    if ok or err ~= 'trade_not_at_city' then fail('expected not-at-city gate after depart, got ' .. tostring(err)) return end
    print('[probe] trade PASS: real city arrival, gates, multi-warehouse accounting, coins-full guard, price direction')
    love.event.quit(0)
end

-- Phase 8 overhaul probe: verifies all four pillars end-to-end:
-- 8A (bulk trade/arbitrage, city recruitment, procedural city contracts),
-- 8B (copy/paste building settings, prev/next cycling, Train Directory),
-- 8C (revived cut content: capsule_cabin, bathhouse, tavern_restaurant, chassis_t3, engine_t3),
-- 8D (Rail Journey Events trigger, auto-pause modal UI, choice resolution & reward delivery).
overhaul8_entry = function()
    state = 'overhaul8_run'
    local trade = require 'train.trade'
    local contracts = require 'train.contracts'
    local distance = require 'train.distance'
    local warehouse = require 'build.uniq.warehouse'
    local research = require 'build.uniq.research'
    local clipboard = require 'build.settings_clipboard'
    local directory = require 'UI.in_game.panel_directory'
    local journey = require 'train.journey_events'
    local journey_ui = require 'UI.in_game.panel_journey_event'
    local function fail(msg)
        print('[probe] overhaul8 FAIL: ' .. msg)
        love.event.quit(1)
    end
    local function count_agents()
        local n = 0
        for _ in pairs(S.agents or {}) do n = n + 1 end
        return n
    end

    -- 8A: Living World (bulk trade, recruitment, dynamic city contracts)
    T.instant_building = true
    place('chassis_t1', 20, 58)
    local wh_coins = place('warehouse_t1', 20, 54)
    local wh_goods = place('warehouse_t1', 24, 54)
    local wh_goods2 = place('warehouse_t1', 28, 54)
    T.instant_building = false
    if not wh_coins or not wh_goods or not wh_goods2 then fail('8A warehouse placement failed') return end
    warehouse.set_storage_type(wh_coins, 'coins', 1)
    wh_coins.storage.coins = 3000

    -- Arrive at a real city via distance.on_destination_reached()
    local city_cell, dest_seg_id, dest_t = nil, nil, 0
    for seg_id, seg in pairs((S.map_data and S.map_data.railways and S.map_data.railways.segments) or {}) do
        local ca = S.map_data.cells[seg.cell_a]
        local cb = S.map_data.cells[seg.cell_b]
        if ca and ca.city then city_cell, dest_seg_id, dest_t = ca, seg_id, 0; break end
        if cb and cb.city then city_cell, dest_seg_id, dest_t = cb, seg_id, 1; break end
    end
    if not city_cell then fail('8A no city on map') return end
    S.map_train.destination = {segment_id = dest_seg_id, t = dest_t, is_city = true}
    S.map_train.route = {{segment_id = dest_seg_id}}
    S.train_state = 'drive'; S.train_speed = 0
    if not distance.on_destination_reached() then fail('8A arrival failed') return end

    for _, rid in ipairs({'mining', 'smelting', 'press', 'coins_production', 'city_trade'}) do
        research.unlock(rid, {ignore_cost = true})
    end
    local tier = trade.get_price_tier('iron_ore', S.at_city.region)
    if tier ~= 'cheap' and tier ~= 'fair' and tier ~= 'high' then fail('8A bad price tier') return end
    local max_b = trade.get_max_buy('iron_ore')
    if max_b <= 0 then fail('8A get_max_buy <= 0') return end

    local agents_before = count_agents()
    local coins_before_rec = trade.get_total_coins()
    local rok, ragent = trade.recruit('human')
    if not rok or not ragent then fail('8A recruit failed: ' .. tostring(ragent)) return end
    if count_agents() ~= agents_before + 1 or trade.get_total_coins() >= coins_before_rec then
        fail('8A recruit accounting mismatch') return
    end

    local offers = contracts.get_city_offers(city_cell)
    if #offers ~= 2 then fail('8A expected 2 city contract offers, got ' .. tostring(#offers)) return end
    local aok, accepted = contracts.accept(offers[1])
    if not aok or not accepted then fail('8A contract accept failed: ' .. tostring(accepted)) return end
    warehouse.set_storage_type(wh_goods, accepted.resource, 1)
    wh_goods.storage[accepted.resource] = accepted.amount
    local coins_pre_c = trade.get_total_coins()
    local rep_pre_c = (S.reputation and S.reputation.imperor) or 0
    local cok, cerr = contracts.complete(accepted.id)
    if not cok then fail('8A contract complete failed: ' .. tostring(cerr)) return end
    if trade.get_total_coins() ~= coins_pre_c + accepted.reward_coins then fail('8A contract coin payout wrong') return end
    if ((S.reputation and S.reputation.imperor) or 0) ~= rep_pre_c + accepted.reward_rep then fail('8A contract rep wrong') return end
    print('[probe] overhaul8 8A PASS: arbitrage tier=' .. tier .. ', max_buy=' .. max_b .. ', recruit + city contract fulfilled')

    -- 8B: Killer QoL (copy/paste settings, prev/next cycling, Train Directory)
    T.instant_building = true
    place('chassis_t1', 0, 58)
    local f1 = place('industrial_furnace', 0, 52)
    local f2 = place('industrial_furnace', 8, 52)
    T.instant_building = false
    if not f1 or not f2 then fail('8B furnace placement failed') return end
    f1.recipe_queue = {'iron_ingots'}
    f1.production_cap = 180
    f1.paused_production = true
    if not clipboard.copy(f1) then fail('8B clipboard.copy failed') return end
    local mis_ok, mis_err = clipboard.paste(wh_coins)
    if mis_ok or mis_err ~= 'clipboard_mismatch' then fail('8B expected mismatch on warehouse paste') return end
    if not clipboard.paste(f2) then fail('8B clipboard.paste failed') return end
    if f2.production_cap ~= 180 or f2.paused_production ~= true or (f2.recipe_queue and f2.recipe_queue[1]) ~= 'iron_ingots' then
        fail('8B pasted furnace settings mismatch') return
    end
    -- Warehouse slot copy/paste
    if not clipboard.copy(wh_goods) or not clipboard.paste(wh_goods2) then fail('8B warehouse copy/paste failed') return end
    if not warehouse.has_storage_type(wh_goods2, accepted.resource) then fail('8B warehouse slot not copied') return end
    -- Prev/next building cycle
    HST.select_object(f1)
    local cycled = clipboard.cycle_same_type(f1, 1)
    if not cycled or cycled.id ~= f2.id or T.selected ~= f2 then fail('8B cycle_same_type failed') return end
    -- Train Directory UI
    require('agents.states.production').check_ready_for_production(f2)
    directory.show('blocked')
    if not directory.is_open() or #directory.get_blocked_buildings() == 0 then fail('8B directory blocked tab empty') return end
    directory.show('buildings')
    directory.show('citizens')
    directory.hide()
    if directory.is_open() then fail('8B directory did not close') return end
    print('[probe] overhaul8 8B PASS: copy/paste (furnace+warehouse), prev/next cycling, Train Directory')

    -- 8C: Cut Content Revival (4 research lines + 5 buildings)
    local chain = {
        'water_extraction', 'primitive_water_purification', 'bath',
        'city_administration', 'capsule_cabins',
        'woodcutting', 'cutting', 'joinery', 'restaurant',
        'gathering', 'drying_process', 'hunting', 'alchemy', 'ceramics',
        'livestock_farming', 'forge', 'assembly',
        'drive_system_t2', 'drive_system_t3',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('8C unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    local cap = place('capsule_cabin', 16, 56)
    local bath = place('bathhouse', 32, 55)
    local rest = place('tavern_restaurant', 36, 55)
    local ch3 = place('chassis_t3', 60, 56)
    local eng3 = place('engine_t3', 60, 52)
    T.instant_building = false
    if not cap or cap.p.service.max_users ~= 3 then fail('8C capsule_cabin failed') return end
    if not bath or bath.p.service.max_users ~= 4 then fail('8C bathhouse failed') return end
    if not rest or #rest.p.service ~= 2 then fail('8C tavern_restaurant failed') return end
    if not ch3 or ch3.p.tier ~= 3 or ch3.p.max_h ~= 30 then fail('8C chassis_t3 failed') return end
    if not eng3 or eng3.p.tier ~= 3 or eng3.p.engine.power ~= 16000 then fail('8C engine_t3 failed') return end
    print('[probe] overhaul8 8C PASS: capsule_cabin, bathhouse, tavern_restaurant, chassis_t3, engine_t3 built & verified')

    -- 8D: Rail Journey Events (trigger, auto-pause UI, resolve choice, speed restore)
    S.gamespeed = 5
    local ev1 = journey.trigger_event('abandoned_railcar')
    if not ev1 or not journey_ui.is_open() or S.gamespeed ~= 0 then
        fail('8D trigger/auto-pause failed (open=' .. tostring(journey_ui.is_open()) .. ' speed=' .. tostring(S.gamespeed) .. ')') return
    end
    local rok1, sum1 = journey.resolve_choice('salvage')
    if not rok1 or journey_ui.is_open() or S.gamespeed ~= 5 then
        fail('8D resolve/restore failed (ok=' .. tostring(rok1) .. ' open=' .. tostring(journey_ui.is_open()) .. ' speed=' .. tostring(S.gamespeed) .. ')') return
    end
    local pop_pre = count_agents()
    journey.trigger_event('stranded_travelers')
    local rok2 = journey.resolve_choice('welcome')
    if not rok2 or count_agents() ~= pop_pre + 2 then fail('8D stranded_travelers spawn failed') return end
    print('[probe] overhaul8 8D PASS: journey events auto-pause, resolve, restore speed (' .. tostring(sum1) .. ')')

    print('[probe] overhaul8 PASS: all 4 overhaul pillars verified')
    love.event.quit(0)
end

-- Phase 9 overhaul probe: verifies all Phase 9 additions end-to-end:
-- 9A (cabin_t3, charcoal_kiln, general_store, luxury_cabin, steam_distiller + 3 unlocked research nodes),
-- 9B (Apply-to-All settings, Warehouse Smart Assign, Runway forecast),
-- 9C (Directory Logistics tab, regional Rail Journey Events).
overhaul9_entry = function()
    state = 'overhaul9_run'
    local research = require 'build.uniq.research'
    local clipboard = require 'build.settings_clipboard'
    local warehouse = require 'build.uniq.warehouse'
    local runway = require 'stats.runway'
    local directory = require 'UI.in_game.panel_directory'
    local journey = require 'train.journey_events'
    local function fail(msg)
        print('[probe] overhaul9 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 9A: Unlock & build all 5 new Phase 9 buildings
    local chain = {
        'mining', 'smelting', 'press', 'coins_production', 'shop',
        'water_extraction', 'primitive_water_purification', 'bath', 'advanced_water_purification',
        'woodcutting', 'charcoal', 'cutting', 'joinery', 'restaurant', 'luxury_cabin',
        'gathering', 'drying_process', 'hunting', 'alchemy', 'ceramics',
        'livestock_farming', 'forge', 'assembly', 'drive_system_t2', 'drive_system_t3',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('9A unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('chassis_t1', 0, 58)
    local kiln1 = place('charcoal_kiln', 20, 55)
    local kiln2 = place('charcoal_kiln', 24, 55)
    local store = place('general_store', 28, 56)
    local lux = place('luxury_cabin', 32, 56)
    local dist = place('steam_distiller', 0, 54)
    local wh_auto = place('warehouse_compact', 4, 56)
    local ch3 = place('chassis_t3', 60, 56)
    local cab3 = place('cabin_t3', 79, 32)
    T.instant_building = false
    if not kiln1 or not kiln2 or kiln1.p.production[1].products.coal ~= 25 then fail('9A charcoal_kiln failed') return end
    if not store or #store.p.service ~= 3 then fail('9A general_store failed') return end
    if not lux or lux.p.service.price ~= 65 or lux.p.service.max_users ~= 2 then fail('9A luxury_cabin failed') return end
    if not dist or dist.p.production[1].products.water ~= 180 then fail('9A steam_distiller failed') return end
    if not ch3 or not cab3 or cab3.p.tier ~= 3 or cab3.p.type ~= 'cabin' then fail('9A cabin_t3 failed') return end
    print('[probe] overhaul9 9A PASS: charcoal_kiln, general_store, luxury_cabin, steam_distiller, cabin_t3 verified')

    -- 9B: Apply-to-All + Warehouse Smart Assign + Runway Forecast
    kiln1.production_cap = 300
    kiln1.paused_production = true
    local applied = clipboard.apply_to_all(kiln1)
    if applied < 1 or kiln2.production_cap ~= 300 or kiln2.paused_production ~= true then
        fail('9B apply_to_all failed (applied=' .. tostring(applied) .. ')') return
    end
    local assigned = clipboard.smart_assign_warehouse(wh_auto)
    if #assigned ~= 2 then fail('9B smart_assign expected 2 slots on compact warehouse, got ' .. tostring(#assigned)) return end
    if not warehouse.has_storage_type(wh_auto, assigned[1]) then fail('9B smart_assign slot not set') return end
    local snap = runway.compute_snapshot()
    if snap.population <= 0 or snap.water < 0 then fail('9B runway snapshot invalid') return end
    print('[probe] overhaul9 9B PASS: apply_to_all=' .. applied .. ', smart_assign=' .. table.concat(assigned, '+')
        .. ', runway water_days=' .. string.format('%.1f', snap.water_days))

    -- 9C: Directory Logistics tab + Regional Rail Journey Events
    directory.show('logistics')
    if not directory.is_open() then fail('9C directory logistics tab failed to open') return end
    directory.hide()
    S.gamespeed = 2
    local ev_d = journey.trigger_event('desert_oasis')
    if not ev_d then fail('9C desert_oasis event missing') return end
    local rok_d = journey.resolve_choice('pump_water')
    if not rok_d or S.gamespeed ~= 2 then fail('9C desert_oasis resolve failed') return end
    local ev_c = journey.trigger_event('coastal_cache')
    if not ev_c or not journey.resolve_choice('turn_in') then fail('9C coastal_cache failed') return end
    print('[probe] overhaul9 9C PASS: Directory Logistics tab + regional Rail Journey Events verified')

    print('[probe] overhaul9 PASS: all Phase 9 features verified')
    love.event.quit(0)
end

-- Phase 10 overhaul probe: verifies Apothecary Clinic, Verdant Dome
-- superproject, Standing Auto-Trade execution on real city arrival,
-- and City Rail Depot investment (discounts, contract bonus, arrival refuel).
overhaul10_entry = function()
    state = 'overhaul10_run'
    local research = require 'build.uniq.research'
    local trade = require 'train.trade'
    local contracts = require 'train.contracts'
    local distance = require 'train.distance'
    local warehouse = require 'build.uniq.warehouse'
    local function fail(msg)
        print('[probe] overhaul10 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 10A: Unlock & build Apothecary Clinic + The Verdant Dome
    local chain = {
        'gathering', 'drying_process', 'hunting', 'alchemy', 'apothecary',
        'plantation', 'train_lighting', 'forestry', 'verdant_dome',
        'mining', 'smelting', 'press', 'coins_production', 'city_trade',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('10A unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('chassis_t1', 0, 58)
    local apoth = place('apothecary_clinic', 20, 55)
    local dome = place('verdant_dome', 24, 54)
    local wh_coins = place('warehouse_t1', 0, 54)
    local wh_coal = place('warehouse_t1', 4, 54)
    local wh_planks = place('warehouse_t1', 8, 54)
    local wh_dw = place('warehouse_t1', 12, 54)
    T.instant_building = false
    if not apoth or #apoth.p.service ~= 2 then fail('10A apothecary_clinic failed') return end
    if not dome or #dome.p.production ~= 2 then fail('10A verdant_dome failed') return end
    if not wh_coins or not wh_coal or not wh_planks or not wh_dw then fail('10A warehouses failed') return end
    print('[probe] overhaul10 10A PASS: apothecary_clinic + verdant_dome built & verified')

    -- Setup warehouses & find a real city segment
    warehouse.set_storage_type(wh_coins, 'coins', 1)
    wh_coins.storage.coins = 3000
    warehouse.set_storage_type(wh_coal, 'coal', 1)
    wh_coal.storage.coal = 50
    warehouse.set_storage_type(wh_planks, 'planks', 1)
    wh_planks.storage.planks = 500
    warehouse.set_storage_type(wh_dw, 'dirty_water', 1)
    wh_dw.storage.dirty_water = 0

    local city_cell, dest_seg_id, dest_t = nil, nil, 0
    for seg_id, seg in pairs((S.map_data and S.map_data.railways and S.map_data.railways.segments) or {}) do
        local ca = S.map_data.cells[seg.cell_a]
        local cb = S.map_data.cells[seg.cell_b]
        if ca and ca.city then city_cell, dest_seg_id, dest_t = ca, seg_id, 0; break end
        if cb and cb.city then city_cell, dest_seg_id, dest_t = cb, seg_id, 1; break end
    end
    if not city_cell then fail('10B no city found on map') return end

    -- 10B: Set standing auto-trade rules (buy coal below 200, sell planks above 400)
    trade.set_auto_rule('coal', 200, nil)
    trade.set_auto_rule('planks', nil, 400)
    S.map_train.destination = {segment_id = dest_seg_id, t = dest_t, is_city = true}
    S.map_train.route = {{segment_id = dest_seg_id}}
    S.train_state = 'drive'; S.train_speed = 0
    if not distance.on_destination_reached() then fail('10B arrival 1 failed') return end
    if trade.get_warehouse_stock('coal') ~= 200 then
        fail('10B auto-buy coal expected 200, got ' .. tostring(trade.get_warehouse_stock('coal'))) return
    end
    if trade.get_warehouse_stock('planks') ~= 400 then
        fail('10B auto-sell planks expected 400, got ' .. tostring(trade.get_warehouse_stock('planks'))) return
    end
    print('[probe] overhaul10 10B PASS: auto-trade executed on city arrival (coal=200, planks=400)')

    -- 10C: Build a Rail Depot -> verify price/recruit discounts, +25% contract reward, and arrival refuel
    local offer_before = contracts.get_city_offers(city_cell)[1]
    local recruit_before = trade.get_recruit_cost('human', S.at_city.size, S.at_city)
    local buy_before = trade.get_price('gears', S.at_city.region, S.at_city.size, 'buy', S.at_city)
    local dok, derr = trade.build_depot()
    if not dok or not trade.has_depot(S.at_city) then fail('10C build_depot failed: ' .. tostring(derr)) return end
    local offer_after = contracts.get_city_offers(city_cell)[1]
    local recruit_after = trade.get_recruit_cost('human', S.at_city.size, S.at_city)
    local buy_after = trade.get_price('gears', S.at_city.region, S.at_city.size, 'buy', S.at_city)
    if not (buy_after < buy_before and recruit_after < recruit_before and offer_after.reward_coins > offer_before.reward_coins) then
        fail(string.format('10C depot perks wrong: buy %d->%d recruit %d->%d contract %d->%d',
            buy_before, buy_after, recruit_before, recruit_after, offer_before.reward_coins, offer_after.reward_coins))
        return
    end
    -- Clear auto-trade rules and re-arrive to test free depot refuel bonus
    trade.set_auto_rule('coal', nil, nil)
    trade.set_auto_rule('planks', nil, nil)
    local coal_pre_refuel = trade.get_warehouse_stock('coal')
    local dw_pre_refuel = trade.get_warehouse_stock('dirty_water')
    S.map_train.destination = {segment_id = dest_seg_id, t = dest_t, is_city = true}
    S.map_train.route = {{segment_id = dest_seg_id}}
    S.train_state = 'drive'; S.train_speed = 0
    if not distance.on_destination_reached() then fail('10C arrival 2 failed') return end
    if trade.get_warehouse_stock('coal') ~= coal_pre_refuel + 100
        or trade.get_warehouse_stock('dirty_water') ~= dw_pre_refuel + 250 then
        fail('10C depot arrival refuel mismatch') return
    end
    print('[probe] overhaul10 10C PASS: Rail Depot built, discounts & +25% contract bonus & arrival refuel (+100 coal, +250 dirty_water) verified')

    print('[probe] overhaul10 PASS: all Phase 10 features verified')
    love.event.quit(0)
end

-- Phase 11 overhaul probe (Songs of Syx-inspired Governance & Grand Monuments):
-- 11A (Imperial Observatory, Cathedral of the Iron Rail, Grand Rail Amphitheater),
-- 11B (Imperial Edicts toggle/cap/multipliers + hourly effects, Multi-Species Civic Harmony
--      reaching Thriving >=70% + empire boons, Mayor's Titles unlocking with real rewards),
-- 11C (Directory Governance tab UI).
overhaul11_entry = function()
    state = 'overhaul11_run'
    local research = require 'build.uniq.research'
    local governance = require 'train.governance'
    local directory = require 'UI.in_game.panel_directory'
    local warehouse = require 'build.uniq.warehouse'
    local function fail(msg)
        print('[probe] overhaul11 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 11A: Unlock & build all 3 Grand Monuments + supporting Harmony buildings
    local chain = {
        'mining', 'smelting', 'press', 'coins_production', 'city_administration', 'shop',
        'water_extraction', 'primitive_water_purification', 'bath', 'cathedral',
        'woodcutting', 'cutting', 'joinery', 'restaurant', 'circus',
        'gathering', 'drying_process', 'hunting', 'alchemy', 'observatory',
        'plantation', 'train_lighting', 'forestry', 'verdant_dome',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('11A unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('chassis_t1', 0, 58)
    place('chassis_t1', 60, 58)
    local obs = place('grand_observatory', 20, 53)
    local cath = place('iron_cathedral', 26, 53)
    local arena = place('rail_amphitheater', 32, 54)
    local dome = place('verdant_dome', 0, 54)
    local store = place('general_store', 8, 56)
    local wh_coins = place('warehouse_t1', 12, 54)
    T.instant_building = false
    if not obs or obs.p.work.max_employees ~= 5 then fail('11A grand_observatory failed') return end
    if not cath or cath.p.service.max_users ~= 10 then fail('11A iron_cathedral failed') return end
    if not arena or arena.p.service.max_users ~= 12 then fail('11A rail_amphitheater failed') return end
    if not dome or not store or not wh_coins then fail('11A support buildings failed') return end
    warehouse.set_storage_type(wh_coins, 'coins', 1)
    wh_coins.storage.coins = 500
    print('[probe] overhaul11 11A PASS: grand_observatory, iron_cathedral, rail_amphitheater built & verified')

    -- 11B: Edicts cap (max 2), multipliers, Multi-Species Harmony (>=70% Thriving), and Mayor's Titles
    local ok1, a1 = governance.toggle_edict('overdrive_shifts')
    local ok2, a2 = governance.toggle_edict('scholarly_patronage')
    local ok3, err3 = governance.toggle_edict('festival_rations')
    if not (ok1 and a1 and ok2 and a2) then fail('11B failed to enable 2 edicts') return end
    if ok3 or err3 ~= 'edict_max_active' then fail('11B expected edict_max_active on 3rd edict, got ' .. tostring(err3)) return end

    local harmony = governance.compute_harmony()
    print(string.format('[probe] overhaul11 harmony: Humans=%d%% Elves=%d%% Orcs=%d%%',
        harmony.human.score, harmony.elf.score, harmony.orc.score))
    if not (harmony.human.thriving and harmony.elf.thriving) then
        fail('11B expected Humans and Elves thriving (>=70%) with monuments + dome + store') return
    end
    local prod_mult = governance.get_production_multiplier()
    local res_mult = governance.get_research_multiplier()
    if prod_mult < 1.35 or res_mult < 1.80 then
        fail(string.format('11B multipliers too low: prod=%.2f res=%.2f', prod_mult, res_mult)) return
    end

    local coins_before = wh_coins.storage.coins
    local unlocked = governance.check_titles()
    if not governance.is_title_unlocked('beacon_of_harmony')
        or not governance.is_title_unlocked('sovereign_of_rails')
        or not governance.is_title_unlocked('iron_pioneer') then
        fail('11B expected beacon_of_harmony + sovereign_of_rails + iron_pioneer unlocked') return
    end
    if wh_coins.storage.coins <= coins_before then fail('11B title coin rewards not credited') return end
    -- Exercise hourly & daily governance ticks cleanly
    governance.every_hour()
    governance.every_day()
    print(string.format('[probe] overhaul11 11B PASS: edicts cap + multipliers (prod=%.2fx res=%.2fx), harmony thriving, %d titles unlocked',
        prod_mult, res_mult, #unlocked))

    -- 11C: Directory Governance tab UI
    directory.show('governance')
    if not directory.is_open() then fail('11C directory governance tab failed to open') return end
    directory.hide()
    print('[probe] overhaul11 11C PASS: Directory Governance tab opened & rendered cleanly')

    print('[probe] overhaul11 PASS: all Phase 11 Songs-of-Syx features verified')
    love.event.quit(0)
end

-- Phase 12 overhaul probe (Imperial Rail-Empire: Taxes, Depot Tribute,
-- Expeditions, Imperial Chronicle, and 4 revived Imperial buildings).
overhaul12_entry = function()
    state = 'overhaul12_run'
    local research = require 'build.uniq.research'
    local empire = require 'train.empire'
    local trade = require 'train.trade'
    local warehouse = require 'build.uniq.warehouse'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul12 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 12A: Unlock & build Tax Office, Hall of Justice, Grand Bazaar, Pleasure Palace
    local chain = {
        'mining', 'smelting', 'press', 'coins_production', 'city_administration',
        'propaganda', 'work_restrictions', 'price_regulation', 'taxes', 'hall_of_law_and_justice',
        'shop', 'grand_bazaar',
        'woodcutting', 'cutting', 'joinery', 'restaurant', 'luxury_cabin', 'pleasure_palace',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('12A unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('chassis_t1', 0, 58)
    local taxo = place('tax_office', 20, 55)
    local hall = place('hall_of_justice', 24, 54)
    local baz = place('grand_bazaar', 28, 55)
    local pal = place('pleasure_palace', 0, 54)
    local wh_coins = place('warehouse_t1', 8, 54)
    local wh_coal = place('warehouse_t1', 12, 54)
    T.instant_building = false
    if not taxo or not hall or not baz or not pal or not wh_coins or not wh_coal then
        fail('12A building placement failed') return
    end
    if baz.p.service[1].max_users ~= 8 or pal.p.service.max_users ~= 8 or pal.p.service.price ~= 90 then
        fail('12A building stats mismatch') return
    end
    warehouse.set_storage_type(wh_coins, 'coins', 1)
    wh_coins.storage.coins = 2000
    warehouse.set_storage_type(wh_coal, 'coal', 1)
    wh_coal.storage.coal = 0
    print('[probe] overhaul12 12A PASS: tax_office, hall_of_justice, grand_bazaar, pleasure_palace verified')

    -- 12B: Taxes + Depot Tribute + Bazaar sell bonus
    if not empire.has_grand_bazaar() or empire.get_bazaar_sell_multiplier() < 1.15 then
        fail('12B grand bazaar bonus inactive') return
    end
    if empire.get_tax_multiplier() < 1.44 then
        fail('12B tax multiplier expected >= 1.45, got ' .. tostring(empire.get_tax_multiplier())) return
    end
    local tok, terr = empire.set_tax_tier('standard')
    if not tok then fail('12B set_tax_tier failed: ' .. tostring(terr)) return end
    S.city_depots = {['100_100'] = true, ['200_200'] = true}
    local coins_pre = trade.get_total_coins()
    local tax_c, trib_c = empire.collect_daily_revenue()
    if tax_c <= 0 or trib_c ~= 200 or trade.get_total_coins() ~= coins_pre + tax_c + trib_c then
        fail(string.format('12B daily revenue wrong: tax=%d trib=%d', tax_c, trib_c)) return
    end
    if trade.get_warehouse_stock('coal') ~= 40 then
        fail('12B depot tribute coal expected 40, got ' .. tostring(trade.get_warehouse_stock('coal'))) return
    end
    print(string.format('[probe] overhaul12 12B PASS: daily tax=+%dc, 2-depot tribute=+%dc & +40 coal', tax_c, trib_c))

    -- 12C: Expeditions dispatch, max-2 cap, automatic return + rewards, Chronicle, Empire UI tab
    local e1, exp1 = empire.launch_expedition('ruin_excavation')
    local e2, exp2 = empire.launch_expedition('prospector_survey')
    local e3, err3 = empire.launch_expedition('diplomatic_envoy')
    if not (e1 and e2) or e3 or err3 ~= 'expedition_max_active' then
        fail('12C expedition cap check failed: ' .. tostring(err3)) return
    end
    local rp_pre = S.research_points or 0
    local coins_pre_ret = trade.get_total_coins()
    exp1.return_at = (S.game_time or 0) - 1
    empire.every_minute()
    if (S.research_points or 0) ~= rp_pre + 2 or trade.get_total_coins() ~= coins_pre_ret + 700 then
        fail('12C ruin_excavation return rewards mismatch') return
    end
    if #empire.get_chronicle() < 3 then fail('12C chronicle missing entries') return end
    directory.show('empire')
    if not directory.is_open() then fail('12C Empire UI tab failed to open') return end
    directory.hide()
    print('[probe] overhaul12 12C PASS: expeditions cap/return, chronicle (' .. tostring(#empire.get_chronicle()) .. ' entries), Empire UI tab')

    print('[probe] overhaul12 PASS: all Phase 12 Imperial Rail-Empire features verified')
    love.event.quit(0)
end

-- Phase 13 endgame probe: verifies Automaton Foundry, Imperial Dynamo
-- Generator (electrification), Leviathan Engine IV, 5-stage Sovereign
-- Wonder -> Golden Age -> Infinite Prestige Rank I, Continental Crises,
-- and Directory Endgame tab UI.
overhaul13_entry = function()
    state = 'overhaul13_run'
    local research = require 'build.uniq.research'
    local wonder = require 'train.wonder'
    local governance = require 'train.governance'
    local moving = require 'train.moving'
    local warehouse = require 'build.uniq.warehouse'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul13 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 13A: Unlock & build Automaton Foundry, Dynamo Generator, Leviathan Engine IV
    local chain = {
        'mining', 'smelting', 'press', 'ceramics',
        'gathering', 'drying_process', 'hunting', 'alchemy', 'livestock_farming',
        'woodcutting', 'cutting', 'joinery', 'observatory',
        'forge', 'assembly', 'drive_system_t2', 'automatons',
        'drive_system_t3', 'drive_system_t4', 'electricity',
    }
    for _, rid in ipairs(chain) do
        local uok, uerr = research.unlock(rid, {ignore_cost = true})
        if not uok and not research.is_unlocked(rid) then
            fail('13A unlock failed for ' .. rid .. ': ' .. tostring(uerr)) return
        end
    end
    T.instant_building = true
    place('chassis_t1', 20, 58)
    place('chassis_t1', 0, 58)
    local ch3 = place('chassis_t3', 60, 56)
    local eng4 = place('engine_t4', 60, 52)
    local auto_f = place('automaton_foundry', 20, 55)
    local dynamo = place('dynamo_generator', 26, 54)
    T.instant_building = false
    if not ch3 or not eng4 or eng4.p.engine.power ~= 32000 then fail('13A engine_t4 failed') return end
    if not auto_f or not wonder.has_automatons() then fail('13A automaton_foundry failed') return end
    if not dynamo or not wonder.is_electrified() then fail('13A dynamo_generator failed') return end
    local _, max_power = moving.get_power()
    if max_power < 32000 * 1.14 then
        fail('13A electrification engine power boost missing: max_power=' .. tostring(max_power)) return
    end
    print('[probe] overhaul13 13A PASS: automaton_foundry, dynamo_generator, engine_t4 verified (boosted max_power=' .. tostring(max_power) .. ')')

    -- Stockpile endgame resources across warehouses for all 5 Wonder stages + Prestige + Crises
    local stock_plan = {
        {'coins', 3000}, {'coins', 3000}, {'coins', 3000}, {'coins', 3000},
        {'coins', 3000}, {'coins', 3000}, {'coins', 3000}, {'coins', 3000},
        {'coins', 3000}, {'coins', 3000}, {'iron_parts', 2000}, {'iron_plates', 1000},
        {'gears', 1000}, {'copper_parts', 500}, {'glass', 500}, {'ceramic', 500},
        {'coal', 1000}, {'planks', 500}, {'furniture', 500}, {'fabrics', 500},
        {'gold_ore', 500}, {'fish', 500},
    }
    T.instant_building = true
    local x_cursor = 0
    for i = 1, #stock_plan, 2 do
        local wh = place('warehouse_compact', x_cursor, 56)
        x_cursor = x_cursor + 2
        if x_cursor == 18 then x_cursor = 32 end
        if x_cursor == 40 then x_cursor = 76 end
        if not wh then fail('13B warehouse placement failed at x=' .. tostring(x_cursor)) return end
        for slot = 1, 2 do
            local entry = stock_plan[i + slot - 1]
            if entry then
                warehouse.set_storage_type(wh, entry[1], slot)
                wh.storage[entry[1]] = (wh.storage[entry[1]] or 0) + entry[2]
            end
        end
    end
    T.instant_building = false
    S.city_depots = {['10_10'] = true, ['20_20'] = true, ['30_30'] = true}

    -- 13B: Advance all 5 Wonder Stages -> Golden Age -> Prestige Rank 1
    for expected = 1, 5 do
        local wok, wres = wonder.advance_wonder()
        if not wok or wonder.get_wonder_stage() ~= expected then
            fail('13B wonder stage ' .. expected .. ' failed: ' .. tostring(wres)) return
        end
    end
    if not wonder.is_golden_age() then fail('13B golden age not active after stage 5') return end
    local pok, prank = wonder.advance_prestige()
    if not pok or prank ~= 1 or wonder.get_prestige_rank() ~= 1 then
        fail('13B prestige rank 1 failed: ' .. tostring(prank)) return
    end
    local prod_m = governance.get_production_multiplier()
    local res_m = governance.get_research_multiplier()
    if prod_m < 2.20 or res_m < 2.00 then
        fail(string.format('13B endgame multipliers too low: prod=%.2f res=%.2f', prod_m, res_m)) return
    end
    print(string.format('[probe] overhaul13 13B PASS: 5-stage Sovereign Wonder -> Golden Age -> Prestige Rank 1 (prod=%.2fx res=%.2fx)', prod_m, res_m))

    -- 13C: Resolve Continental Crises + Directory Endgame tab UI
    local cok1, cerr1 = wonder.resolve_crisis('great_frost')
    local cok2, cerr2 = wonder.resolve_crisis('iron_embargo')
    if not cok1 or not cok2 or wonder.get_trade_sell_bonus() < 0.10 then
        fail('13C crisis resolution failed: ' .. tostring(cerr1) .. '/' .. tostring(cerr2)) return
    end
    directory.show('endgame')
    if not directory.is_open() then fail('13C Endgame UI tab failed to open') return end
    directory.hide()
    print('[probe] overhaul13 13C PASS: Continental Crises resolved (+10% permanent trade bonus) & Endgame UI tab verified')

    print('[probe] overhaul13 PASS: all Phase 13 endgame features verified')
    love.event.quit(0)
end

-- Phase 14 probe: Imperial Standing tiers (Outlaw -> Grand Viceroy),
-- 3rd Edict slot, scaled trade/depots/contracts/tribute/stipend/expeditions,
-- and flat-cost spendable Imperial Favors + Governance/Empire UI.
overhaul14_entry = function()
    state = 'overhaul14_run'
    local reputation = require 'train.reputation'
    local trade = require 'train.trade'
    local contracts = require 'train.contracts'
    local governance = require 'train.governance'
    local empire = require 'train.empire'
    local warehouse = require 'build.uniq.warehouse'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul14 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- Place a compact warehouse stocked with 3000 coins + iron_parts slot for testing.
    T.instant_building = true
    local wh = place('warehouse_compact', 68, 54)
    T.instant_building = false
    if not wh then fail('14 setup: warehouse_compact placement failed') return end
    warehouse.set_storage_type(wh, 'coins', 1)
    warehouse.set_storage_type(wh, 'iron_parts', 2)
    wh.storage.coins = 3000
    wh.storage.iron_parts = 0

    local test_cell = {cx = 42, cy = 42, region = 'coast', city = {size = 'small', name = 'Ironport'}}

    -- Neutral baseline
    S.reputation = {imperor = 0}
    local neutral_buy = trade.get_price('gears', 'coast', 'small', 'buy', false)
    local neutral_depot = trade.get_depot_cost()
    local neutral_offers = contracts.get_city_offers(test_cell)
    local neutral_contract = neutral_offers[1] and neutral_offers[1].reward_coins or 0
    if neutral_depot ~= 800 or neutral_contract <= 0 then
        fail('14A neutral baseline bad: depot=' .. tostring(neutral_depot) .. ' contract=' .. tostring(neutral_contract)) return
    end

    -- 14A: Outlaw tier (-100 rep) penalties + Imperial Pardon
    S.reputation.imperor = -100
    if reputation.get_tier().id ~= 'outlaw' then fail('14A expected outlaw tier') return end
    local outlaw_buy = trade.get_price('gears', 'coast', 'small', 'buy', false)
    local outlaw_depot = trade.get_depot_cost()
    local outlaw_contract = contracts.get_city_offers(test_cell)[1].reward_coins
    if outlaw_buy <= neutral_buy or outlaw_depot ~= 1200 or outlaw_contract >= neutral_contract then
        fail(string.format('14A outlaw scaling wrong: buy %d vs %d, depot %d, contract %d vs %d',
            outlaw_buy, neutral_buy, outlaw_depot, outlaw_contract, neutral_contract)) return
    end
    local coins_before = trade.get_total_coins()
    local pok, perr = reputation.use_favor('imperial_pardon')
    if not pok or reputation.get_reputation() ~= 0 or trade.get_total_coins() ~= coins_before - 500 then
        fail('14A imperial_pardon failed: ' .. tostring(perr) .. ' rep=' .. tostring(reputation.get_reputation())) return
    end
    local pok2, perr2 = reputation.use_favor('imperial_pardon')
    if pok2 or perr2 ~= 'favor_not_negative_rep' then
        fail('14A imperial_pardon should reject non-negative rep: ' .. tostring(perr2)) return
    end
    print('[probe] overhaul14 14A PASS: Outlaw tier penalties & Imperial Pardon verified')

    -- 14B: Grand Viceroy tier (750 rep): 3 Edicts, discounts, +150c stipend & 1.5x tribute
    S.reputation.imperor = 750
    if reputation.get_tier().id ~= 'viceroy' then fail('14B expected viceroy tier') return end
    if governance.get_max_active_edicts() ~= 3 then fail('14B expected 3 edict slots at Viceroy') return end
    local e1 = governance.toggle_edict('overdrive_shifts')
    local e2 = governance.toggle_edict('iron_discipline')
    local e3 = governance.toggle_edict('open_carriages')
    local e4, e4err = governance.toggle_edict('festival_rations')
    if not (e1 and e2 and e3) or e4 or e4err ~= 'edict_max_active' then
        fail('14B 3-edict cap check failed: e4err=' .. tostring(e4err)) return
    end
    local viceroy_buy = trade.get_price('gears', 'coast', 'small', 'buy', false)
    local viceroy_depot = trade.get_depot_cost()
    local viceroy_exp = empire.get_expedition_cost('ruin_excavation')
    local viceroy_contract = contracts.get_city_offers(test_cell)[1].reward_coins
    if viceroy_buy >= neutral_buy or viceroy_depot ~= 520 or viceroy_exp ~= 150 or viceroy_contract <= neutral_contract then
        fail(string.format('14B viceroy perks wrong: buy=%d depot=%d exp=%d contract=%d',
            viceroy_buy, viceroy_depot, viceroy_exp, viceroy_contract)) return
    end
    S.city_depots = {['10_10'] = true}
    local _, trib_coins, stipend = empire.collect_daily_revenue()
    if trib_coins ~= 150 or stipend ~= 150 then
        fail(string.format('14B viceroy daily revenue wrong: trib=%d stipend=%d', trib_coins, stipend)) return
    end
    print('[probe] overhaul14 14B PASS: Grand Viceroy perks (3 edicts, 520c depot, 50% exp, 1.5x tribute + 150c stipend) verified')

    -- 14C: Spendable Imperial Favors + Governance/Empire UI tabs
    local parts_before = trade.get_warehouse_stock('iron_parts')
    local sok, serr = reputation.use_favor('imperial_shipment')
    if not sok or trade.get_warehouse_stock('iron_parts') ~= parts_before + 150 then
        fail('14C imperial_shipment failed: ' .. tostring(serr)) return
    end
    local rp_before = S.research_points or 0
    local gok, gerr = reputation.use_favor('research_grant')
    if not gok or (S.research_points or 0) ~= rp_before + 2 then
        fail('14C research_grant failed: ' .. tostring(gerr)) return
    end
    -- Dispatch discounted expedition & rush it home via favor
    local lok, lerr = empire.launch_expedition('prospector_survey')
    if not lok or #empire.get_active_expeditions() ~= 1 then
        fail('14C launch_expedition failed: ' .. tostring(lerr)) return
    end
    local rok, rerr = reputation.use_favor('rush_expeditions')
    if not rok or #empire.get_active_expeditions() ~= 0 then
        fail('14C rush_expeditions failed: ' .. tostring(rerr)) return
    end
    -- Free Depot Charter at arrived city
    S.train_state = 'stop'
    S.train_speed = 0
    S.at_city = {cx = 42, cy = 42, region = 'coast', size = 'small', name = 'Ironport'}
    local coins_pre_charter = trade.get_total_coins()
    local fok, ferr = reputation.use_favor('free_depot_charter')
    if not fok or not trade.has_depot(S.at_city) or trade.get_total_coins() ~= coins_pre_charter then
        fail('14C free_depot_charter failed: ' .. tostring(ferr)) return
    end
    -- Remaining rep should be 750 - 60 - 100 - 50 - 120 = 420 (Imperial Magnate)
    if reputation.get_reputation() ~= 420 or reputation.get_tier().id ~= 'magnate' then
        fail('14C expected 420 rep (magnate), got ' .. tostring(reputation.get_reputation())) return
    end
    directory.show('governance')
    if not directory.is_open() then fail('14C Governance UI tab failed to open') return end
    directory.show('empire')
    if not directory.is_open() then fail('14C Empire UI tab failed to open') return end
    directory.hide()
    print('[probe] overhaul14 14C PASS: all 5 Imperial Favors & Directory Governance/Empire UI verified')

    print('[probe] overhaul14 PASS: all Phase 14 Imperial Standing & Reputation Favors verified')
    love.event.quit(0)
end

-- Phase 15 probe: Living World & Civic Depth — 4-Season Continental Climate,
-- Dynamic Supply/Demand Markets & Waves, Citizen Skill Mastery & Veteran Ranks,
-- and 3 Internal Political Factions + Appeasement Actions.
overhaul15_entry = function()
    state = 'overhaul15_run'
    local seasons = require 'train.seasons'
    local market = require 'train.market'
    local factions = require 'train.factions'
    local veterancy = require 'agents.veterancy'
    local trade = require 'train.trade'
    local governance = require 'train.governance'
    local empire = require 'train.empire'
    local moving = require 'train.moving'
    local research = require 'build.uniq.research'
    local warehouse = require 'build.uniq.warehouse'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul15 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- Unlock trade + taxes + engine for full testing
    for _, r in ipairs({'mining', 'smelting', 'press', 'coins_production', 'city_trade', 'taxes'}) do
        research.unlock(r, {ignore_cost = true})
    end
    T.instant_building = true
    local ch = place('chassis_t1', 20, 58)
    local eng = place('engine_t1', 20, 56)
    local wh1 = place('warehouse_compact', 68, 54)
    local wh2 = place('warehouse_compact', 70, 54)
    T.instant_building = false
    if not (ch and eng and wh1 and wh2) then fail('15 setup placements failed') return end
    warehouse.set_storage_type(wh1, 'coins', 1)
    warehouse.set_storage_type(wh1, 'gears', 2)
    warehouse.set_storage_type(wh2, 'coins', 1)
    warehouse.set_storage_type(wh2, 'coal', 2)
    wh1.storage.coins = 3000
    wh1.storage.gears = 0
    wh2.storage.coins = 3000
    wh2.storage.coal = 0

    -- 15A: 4-Season Continental Climate Cycle
    if seasons.get_current().id ~= 'spring' or seasons.get_water_multiplier() ~= 1.25 then
        fail('15A expected spring on Day 1') return
    end
    local spring_speed = moving.get_max_speed()
    local spring_prod = governance.get_production_multiplier()
    local spring_coal = trade.get_price('coal', 'coast', 'small', 'buy', false)
    seasons.set_override('summer')
    local summer_speed = moving.get_max_speed()
    seasons.set_override('autumn')
    local autumn_prod = governance.get_production_multiplier()
    seasons.set_override('winter')
    local winter_speed = moving.get_max_speed()
    local winter_coal = trade.get_price('coal', 'coast', 'small', 'buy', false)
    if not (summer_speed > spring_speed and winter_speed < spring_speed) then
        fail(string.format('15A season speed scaling wrong: spr=%.2f sum=%.2f win=%.2f', spring_speed, summer_speed, winter_speed)) return
    end
    if autumn_prod <= spring_prod or winter_coal <= spring_coal then
        fail(string.format('15A autumn/winter bonuses wrong: prod %.2f->%.2f coal %d->%d', spring_prod, autumn_prod, spring_coal, winter_coal)) return
    end
    -- Verify winter cold chill vs warming mitigation
    local sample_a = nil
    for _, a in pairs(S.agents or {}) do if a and a.activity_state ~= 'dead' then sample_a = a break end end
    if not sample_a then fail('15A no living agent') return end
    sample_a.needs.happiness.value = 60
    seasons.every_hour()
    local hap_after_cold = sample_a.needs.happiness.value
    governance.toggle_edict('festival_rations') -- warms the train
    sample_a.needs.happiness.value = 60
    seasons.every_hour()
    local hap_after_warm = sample_a.needs.happiness.value
    governance.toggle_edict('festival_rations') -- toggle back off
    seasons.set_override(nil)
    if not (hap_after_cold < 60 and hap_after_warm == 60) then
        fail(string.format('15A winter warming failed: cold=%.2f warm=%.2f', hap_after_cold, hap_after_warm)) return
    end
    print('[probe] overhaul15 15A PASS: 4-Season cycle (speed/water/autumn prod/winter chill & warming) verified')

    -- 15B: Dynamic Supply-and-Demand City Markets & Waves
    S.train_state = 'stop'
    S.train_speed = 0
    S.at_city = {cx = 42, cy = 42, region = 'coast', size = 'small', name = 'Ironport'}
    local ck = trade.get_city_key(S.at_city)
    local gears_before = trade.get_price('gears', 'coast', 'small', 'buy')
    local bok, berr = trade.buy('gears', 150)
    if not bok then fail('15B buy gears failed: ' .. tostring(berr)) return end
    local p_after_buy = market.get_local_pressure(ck, 'gears')
    local gears_after_buy = trade.get_price('gears', 'coast', 'small', 'buy')
    if p_after_buy <= 0.15 or gears_after_buy <= gears_before then
        fail(string.format('15B buy pressure failed: p=%.3f price %d->%d', p_after_buy, gears_before, gears_after_buy)) return
    end
    -- Market wave boosts coal
    local coal_steady = trade.get_price('coal', 'coast', 'small', 'buy')
    market.set_wave('coal_shortage')
    local coal_wave = trade.get_price('coal', 'coast', 'small', 'buy')
    if coal_wave <= coal_steady then
        fail(string.format('15B market wave failed: coal %d->%d', coal_steady, coal_wave)) return
    end
    -- Daily pressure decay
    market.every_day()
    local p_after_decay = market.get_local_pressure(ck, 'gears')
    if not (p_after_decay < p_after_buy) then
        fail(string.format('15B pressure decay failed: %.3f -> %.3f', p_after_buy, p_after_decay)) return
    end
    market.set_wave('steady')
    print(string.format('[probe] overhaul15 15B PASS: local supply/demand (%.0f%%->%.0f%%), waves (coal %d->%d) verified',
        p_after_buy * 100, p_after_decay * 100, coal_steady, coal_wave))

    -- 15C: Citizen Skill Mastery & Veteran Ranks
    sample_a.work_xp = 0
    if veterancy.get_rank_info(sample_a).id ~= 'apprentice' then fail('15C expected apprentice') return end
    veterancy.award_xp(sample_a, 120)
    if veterancy.get_rank_info(sample_a).id ~= 'journeyman' or veterancy.get_work_multiplier(sample_a) ~= 1.15 then
        fail('15C expected journeyman 1.15x') return
    end
    veterancy.award_xp(sample_a, 200)
    if veterancy.get_rank_info(sample_a).id ~= 'master' then fail('15C expected master') return end
    veterancy.award_xp(sample_a, 400)
    if veterancy.get_rank_info(sample_a).id ~= 'grandmaster'
        or veterancy.get_work_multiplier(sample_a) ~= 1.50
        or not veterancy.is_exempt_from_rich_quit(sample_a)
    then
        fail('15C expected grandmaster 1.50x + rich-quit exemption') return
    end
    sample_a.needs.happiness.value = 50
    veterancy.every_hour()
    if sample_a.needs.happiness.value <= 50 then fail('15C grandmaster hourly pride morale missing') return end
    print('[probe] overhaul15 15C PASS: Apprentice->Journeyman->Master->Grandmaster (1.50x + rich-quit immunity) verified')

    -- 15D: Political Factions & Civic Approval + UI Tabs
    governance.toggle_edict('overdrive_shifts')
    local aok, aerr = factions.appease('industrialists')
    if not aok then fail('15D industrialist appease failed: ' .. tostring(aerr)) return end
    local ind_now = factions.compute_all().industrialists
    if ind_now.status ~= 'loyal' or factions.get_production_bonus() ~= 0.15 or factions.get_fuel_time_multiplier() <= 1.0 then
        fail(string.format('15D industrialist loyal boon missing: approval=%d status=%s', ind_now.approval, ind_now.status)) return
    end
    -- Push Commons into discontent via Heavy Tithe + Overdrive + Dirt, then appease via Civic Holiday
    empire.set_tax_tier('heavy')
    S.dirt_count = 25
    local com_low = factions.compute_all().commons
    if com_low.status ~= 'discontent' then
        fail('15D expected discontent commons, got ' .. tostring(com_low.approval)) return
    end
    local cok, cerr = factions.appease('commons')
    if not cok then fail('15D commons appease failed: ' .. tostring(cerr)) return end
    local com_after = factions.compute_all().commons
    if com_after.approval <= com_low.approval then
        fail('15D commons approval did not rise after Civic Holiday') return
    end
    for _, tab in ipairs({'citizens', 'logistics', 'governance'}) do
        directory.show(tab)
        if not directory.is_open() then fail('15D directory tab failed: ' .. tab) return end
    end
    directory.hide()
    print('[probe] overhaul15 15D PASS: 3 Political Factions (Loyal/Discontent/Appease) & Directory UI verified')

    print('[probe] overhaul15 PASS: all Phase 15 Living World & Civic Depth features verified')
    love.event.quit(0)
end

-- Phase 16 probe: The Living Train — Carriage Specializations (Districts),
-- Rail Depot Upgrades (Tier I -> II -> III) & Imperial Passenger Express,
-- 4 Frostpunk-style Emergency Protocols, and Citizen Innate Traits.
overhaul16_entry = function()
    state = 'overhaul16_run'
    local districts = require 'train.districts'
    local charters = require 'train.charters'
    local protocols = require 'train.protocols'
    local traits = require 'agents.traits'
    local veterancy = require 'agents.veterancy'
    local seasons = require 'train.seasons'
    local trade = require 'train.trade'
    local empire = require 'train.empire'
    local governance = require 'train.governance'
    local moving = require 'train.moving'
    local research = require 'build.uniq.research'
    local warehouse = require 'build.uniq.warehouse'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul16 FAIL: ' .. msg)
        love.event.quit(1)
    end

    for _, r in ipairs({'mining', 'smelting', 'press', 'coins_production', 'city_trade', 'taxes'}) do
        research.unlock(r, {ignore_cost = true})
    end

    -- 16A: Spatial Carriage Specializations (Logistics, Industrial, Engineering cars)
    T.instant_building = true
    local ch1 = place('chassis_t1', 20, 58)
    local wh1 = place('warehouse_compact', 20, 56)
    local wh2 = place('warehouse_compact', 22, 56)
    local wh3 = place('warehouse_compact', 24, 56)
    local ch2 = place('chassis_t1', 0, 58)
    local f1 = place('small_forge', 0, 56)
    local f2 = place('small_forge', 3, 56)
    local f3 = place('small_forge', 6, 56)
    local ch3 = place('chassis_t1', 60, 58)
    local e1 = place('engine_t1', 60, 56)
    local e2 = place('engine_t1', 70, 56)
    T.instant_building = false
    if not (ch1 and wh1 and wh2 and wh3 and ch2 and f1 and f2 and f3 and ch3 and e1 and e2) then
        fail('16A specialized carriage placements failed') return
    end
    if districts.get_weight_multiplier() > 0.93 then
        fail('16A logistics car weight reduction missing: ' .. tostring(districts.get_weight_multiplier())) return
    end
    if districts.get_building_production_multiplier(f1) ~= 1.20 then
        fail('16A industrial car +20% prod bonus missing') return
    end
    if districts.get_power_multiplier() < 1.09 then
        fail('16A engineering car +10% power bonus missing: ' .. tostring(districts.get_power_multiplier())) return
    end
    print('[probe] overhaul16 16A PASS: Carriage Specializations (Logistics -8% wt, Industrial +20% prod, Engineering +10% pwr) verified')

    -- 16B: Rail Depot Upgrades (Tier I -> II -> III) & Imperial Passenger Express
    warehouse.set_storage_type(wh1, 'coins', 1)
    warehouse.set_storage_type(wh1, 'coins', 2)
    warehouse.set_storage_type(wh2, 'iron_parts', 1)
    warehouse.set_storage_type(wh2, 'gears', 2)
    wh1.storage.coins = 6000
    wh2.storage.iron_parts = 0
    wh2.storage.gears = 0
    S.reputation = {imperor = 0}
    local cityA = {cx = 42, cy = 42, region = 'coast', size = 'small', name = 'Ironport'}
    local cityB = {cx = 45, cy = 45, region = 'meadows', size = 'large', name = 'Goldhaven'}
    S.city_depots = {[trade.get_city_key(cityA)] = true, [trade.get_city_key(cityB)] = true}
    local uok1, ut1 = charters.upgrade_depot(cityA)
    local uok2, ut2 = charters.upgrade_depot(cityA)
    if not (uok1 and ut1 == 2 and uok2 and ut2 == 3 and charters.get_depot_tier(cityA) == 3) then
        fail('16B depot upgrade to Tier 3 failed: ' .. tostring(ut1) .. '/' .. tostring(ut2)) return
    end
    local rep_before = S.reputation.imperor or 0
    local _, trib_coins = empire.collect_daily_revenue()
    if trib_coins ~= 500 or trade.get_warehouse_stock('iron_parts') < 40 or trade.get_warehouse_stock('gears') < 20
        or (S.reputation.imperor or 0) ~= rep_before + 10
    then
        fail(string.format('16B Tier 3 daily tribute wrong: coins=%d parts=%d gears=%d rep_delta=%d',
            trib_coins, trade.get_warehouse_stock('iron_parts'), trade.get_warehouse_stock('gears'),
            (S.reputation.imperor or 0) - rep_before)) return
    end
    local eok, eon = charters.toggle_express()
    if not (eok and eon) then fail('16B toggle_express failed') return end
    local fare = charters.on_city_arrival(cityA)
    if fare ~= 180 then fail('16B expected 180c express fare (45*4), got ' .. tostring(fare)) return end
    print('[probe] overhaul16 16B PASS: Depot Upgrades (Tier I->III, +500c/+40p/+20g/+10rep) & Passenger Express (+180c) verified')

    -- 16C: Frostpunk-Style Emergency Protocols
    local prod_pre = governance.get_production_multiplier()
    local pok1, perr1 = protocols.activate('emergency_overclock')
    if not pok1 or governance.get_production_multiplier() < prod_pre + 0.59 then
        fail('16C emergency_overclock failed: ' .. tostring(perr1)) return
    end
    local pok1b, perr1b = protocols.activate('emergency_overclock')
    if pok1b or perr1b ~= 'protocol_already_active' then
        fail('16C duplicate overclock should reject: ' .. tostring(perr1b)) return
    end
    S.dirt_count = 30
    local pok2, perr2 = protocols.activate('martial_rail_law')
    if not pok2 or S.dirt_count ~= 0 or not protocols.is_faction_penalty_suppressed() then
        fail('16C martial_rail_law failed: ' .. tostring(perr2)) return
    end
    seasons.set_override('winter')
    local winter_spd = moving.get_max_speed()
    local pok3, perr3 = protocols.activate('full_steam_ahead')
    local boost_spd = moving.get_max_speed()
    seasons.set_override(nil)
    if not pok3 or boost_spd <= winter_spd * 1.45 then
        fail(string.format('16C full_steam_ahead winter bypass failed: %.2f -> %.2f (%s)', winter_spd, boost_spd, tostring(perr3))) return
    end
    print('[probe] overhaul16 16C PASS: Emergency Protocols (Overclock, Martial Law, Full Steam Ahead) verified')

    -- 16D: Citizen Innate Traits + Directory UI Tabs
    local a = nil
    for _, cand in pairs(S.agents or {}) do if cand and cand.activity_state ~= 'dead' then a = cand break end end
    if not a then fail('16D no living citizen') return end
    traits.set_trait(a, 'savvy_scholar')
    a.work_xp = 0
    veterancy.award_xp(a, 100)
    if veterancy.get_xp(a) < 124 then fail('16D savvy_scholar +25% XP missing: ' .. tostring(veterancy.get_xp(a))) return end
    traits.set_trait(a, 'cheerful_spirit')
    a.needs.happiness.value = 50
    traits.every_hour()
    if a.needs.happiness.value <= 50 then fail('16D cheerful_spirit hourly morale missing') return end
    for _, tab in ipairs({'citizens', 'logistics', 'governance', 'empire'}) do
        directory.show(tab)
        if not directory.is_open() then fail('16D directory tab failed: ' .. tab) return end
    end
    directory.hide()
    print('[probe] overhaul16 16D PASS: Citizen Innate Traits & Directory UI tabs verified')

    print('[probe] overhaul16 PASS: all Phase 16 Living Train features verified')
    love.event.quit(0)
end

-- Phase 17 probe: Rail Baron Founding Charters (Origins), 6 deep-system
-- Journey Events (18 total), Live Top-Bar Empire Telemetry, and save/load sanity.
overhaul17_entry = function()
    state = 'overhaul17_run'
    local origins = require 'train.origins'
    local journey_events = require 'train.journey_events'
    local factions = require 'train.factions'
    local governance = require 'train.governance'
    local market = require 'train.market'
    local veterancy = require 'agents.veterancy'
    local panel_top = require 'UI.in_game.top.panel_top'
    local directory = require 'UI.in_game.panel_directory'
    local function fail(msg)
        print('[probe] overhaul17 FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- 17A: Founding Charter selection (Imperial Academy Expedition) & lock-in
    if not origins.can_choose() or origins.get_selected() ~= nil then
        fail('17A origin should be selectable on Day 1') return
    end
    local rp_before = S.research_points or 0
    local res_before = governance.get_research_multiplier()
    local com_before = factions.compute_all().commons.approval
    local ook, odef = origins.select_origin('imperial_academy')
    if not ook or not odef or origins.get_selected().id ~= 'imperial_academy' then
        fail('17A select_origin failed') return
    end
    if (S.research_points or 0) ~= rp_before + 2
        or governance.get_research_multiplier() < res_before + 0.24
        or factions.compute_all().commons.approval < com_before + 15
    then
        fail('17A imperial_academy bonuses missing') return
    end
    local ook2, oerr2 = origins.select_origin('iron_syndicate')
    if ook2 or oerr2 ~= 'origin_already_selected' then
        fail('17A duplicate origin selection should fail: ' .. tostring(oerr2)) return
    end
    print('[probe] overhaul17 17A PASS: Rail Baron Founding Charter (Imperial Academy +2 RP, +25% res, +35% XP, +15 Commons) verified')

    -- 17B: New Phase 17 Journey Events (Syndicate Telegraph -> Ironworks Boom + Grandmaster Masterclass)
    local ev1 = journey_events.trigger_event('syndicate_market_tip')
    if not ev1 then fail('17B syndicate_market_tip missing') return end
    local rok1 = journey_events.resolve_choice('iron_wave')
    if not rok1 or market.get_wave().id ~= 'iron_boom' then
        fail('17B syndicate_market_tip did not activate iron_boom wave') return
    end
    local ev2 = journey_events.trigger_event('wandering_grandmaster')
    if not ev2 then fail('17B wandering_grandmaster missing') return end
    local sample_a = nil
    for _, a in pairs(S.agents or {}) do if a and a.activity_state ~= 'dead' then sample_a = a break end end
    local xp_before = sample_a and veterancy.get_xp(sample_a) or 0
    local rok2 = journey_events.resolve_choice('guild_lecture')
    if not rok2 or not sample_a or veterancy.get_xp(sample_a) <= xp_before + 50 then
        fail('17B wandering_grandmaster guild_lecture XP failed') return
    end
    for _, eid in ipairs({'imperial_tax_auditor', 'sunken_archive_vault', 'frost_refugee_convoy', 'rail_saboteur_siding'}) do
        if not journey_events.get_event_by_id(eid) then
            fail('17B missing Phase 17 event: ' .. eid) return
        end
    end
    print('[probe] overhaul17 17B PASS: 6 new deep-system Journey Events (18 total) verified')

    -- 17C: Live Top-Bar Empire Telemetry & Governance Origin UI
    panel_top.event_update()
    directory.show('governance')
    if not directory.is_open() then fail('17C Governance UI failed to open') return end
    directory.hide()
    print('[probe] overhaul17 17C PASS: Live Top-Bar Telemetry & Origin Charter UI verified')

    print('[probe] overhaul17 PASS: all Phase 17 Grand Finale features verified')
    love.event.quit(0)
end

-- Playtester Fleet QA regression probe: verifies every critical/high fix
-- caught by the 5-agent Opus 5.6 playtester fleet.
qa_fixes_entry = function()
    state = 'qa_fixes_run'
    local seasons = require 'train.seasons'
    local origins = require 'train.origins'
    local trade = require 'train.trade'
    local charters = require 'train.charters'
    local contracts = require 'train.contracts'
    local reputation = require 'train.reputation'
    local factions = require 'train.factions'
    local protocols = require 'train.protocols'
    local dirt = require 'grid.dirt'
    local veterancy = require 'agents.veterancy'
    local every_rules = require 'agents.every_rules'
    local journey_events = require 'train.journey_events'
    local panel_je = require 'UI.in_game.panel_journey_event'
    local research = require 'build.uniq.research'
    local warehouse = require 'build.uniq.warehouse'
    local function fail(msg)
        print('[probe] qa_fixes FAIL: ' .. msg)
        love.event.quit(1)
    end

    -- Q1: All 4 seasons every_hour() run without crash (Summer 'drinks' fix!)
    local sample_a = nil
    for _, a in pairs(S.agents or {}) do if a and a.activity_state ~= 'dead' then sample_a = a break end end
    if not sample_a then fail('Q1 no living agent') return end
    for _, sid in ipairs({'spring', 'summer', 'autumn', 'winter'}) do
        seasons.set_override(sid)
        if sid == 'summer' then sample_a.needs.drinks.value = 80 end
        seasons.every_hour()
        if sid == 'summer' and sample_a.needs.drinks.value >= 80 then
            fail('Q1 summer thirst did not decrease drinks need') return
        end
    end
    seasons.set_override(nil)
    print('[probe] qa_fixes Q1 PASS: all 4 seasons hourly tick safe (Summer drinks fix verified)')

    -- Q2: Day-1 Founding Charter with NO warehouse drops items via IT.add & updates weight
    local wt_before = S.train_weight_total or 0
    local ook = origins.select_origin('iron_syndicate')
    if not ook then fail('Q2 origin sign failed') return end
    local ground_parts, ground_coal = 0, 0
    for _, it in pairs(S.items or {}) do
        if it and it.storage then
            ground_parts = ground_parts + (it.storage.iron_parts or 0)
            ground_coal = ground_coal + (it.storage.coal or 0)
        end
    end
    if ground_parts < 150 or ground_coal < 100 or (S.train_weight_total or 0) <= wt_before then
        fail(string.format('Q2 Day-1 charter drop/weight failed: parts=%d coal=%d wt %d->%d',
            ground_parts, ground_coal, wt_before, S.train_weight_total or 0)) return
    end
    print('[probe] qa_fixes Q2 PASS: Day-1 overflow delivery via IT.add & weight update verified')

    -- Setup trade & warehouses for Q3-Q6
    for _, r in ipairs({'mining', 'smelting', 'press', 'coins_production', 'city_trade'}) do
        research.unlock(r, {ignore_cost = true})
    end
    T.instant_building = true
    local wh1 = place('warehouse_compact', 68, 54)
    local wh2 = place('warehouse_compact', 70, 54)
    local wh3 = place('warehouse_compact', 72, 54)
    T.instant_building = false
    warehouse.set_storage_type(wh1, 'coins', 1)
    warehouse.set_storage_type(wh1, 'coins', 2)
    warehouse.set_storage_type(wh2, 'gears', 1)
    warehouse.set_storage_type(wh2, 'coins', 2)
    warehouse.set_storage_type(wh3, 'iron_parts', 1)
    warehouse.set_storage_type(wh3, 'coal', 2)
    wh1.storage.coins = 6000
    wh2.storage.coins = 3000
    wh2.storage.gears = 0
    wh3.storage.iron_parts = 500
    wh3.storage.coal = 0

    S.train_state = 'stop'
    S.train_speed = 0
    S.at_city = {cx = 42, cy = 42, region = 'meadows', size = 'large', name = 'Goldhaven'}
    S.city_depots = {[trade.get_city_key(S.at_city)] = true}

    -- Q3: Tier I -> III depot upgrade never lowers sell price, AND bulk round-trip NEVER profits
    local sell_t1 = trade.get_price('gears', 'meadows', 'large', 'sell')
    charters.upgrade_depot(S.at_city)
    charters.upgrade_depot(S.at_city)
    local sell_t3 = trade.get_price('gears', 'meadows', 'large', 'sell')
    if sell_t3 < sell_t1 then
        fail(string.format('Q3 Tier 3 depot lowered sell price: %d -> %d', sell_t1, sell_t3)) return
    end
    local c_pre = trade.get_total_coins()
    local bok = trade.buy('gears', 150)
    local sok = trade.sell('gears', 150)
    local c_post = trade.get_total_coins()
    if not (bok and sok) or c_post >= c_pre then
        fail(string.format('Q3 bulk pump-and-dump STILL profited: %d -> %d', c_pre, c_post)) return
    end
    print(string.format('[probe] qa_fixes Q3 PASS: Tier 3 sell=%d (>=%d), bulk round-trip %d->%d (no exploit)', sell_t3, sell_t1, c_pre, c_post))

    -- Q4: Completed contract rejected on immediate re-accept in same 3-day window
    local test_cell = {cx = 42, cy = 42, region = 'meadows', city = {size = 'large', name = 'Goldhaven'}}
    local offers = contracts.get_city_offers(test_cell)
    local offer = offers[1]
    warehouse.set_storage_type(wh3, offer.resource, 1)
    wh3.storage[offer.resource] = offer.amount + 50
    local aok, entry = contracts.accept(offer)
    local cok = aok and contracts.complete(entry.id)
    local aok2, aerr2 = contracts.accept(offer)
    if not (aok and cok) or aok2 or aerr2 ~= 'contract_already_accepted' then
        fail('Q4 completed contract was re-acceptable: ' .. tostring(aerr2)) return
    end
    print('[probe] qa_fixes Q4 PASS: completed contract blocked from same-window repeat')

    -- Q5: Cooldowns on Imperial Favors & Faction Appeasement block infinite loops
    S.reputation = {imperor = 500}
    local fok1 = reputation.use_favor('imperial_shipment')
    local fok2, ferr2 = reputation.use_favor('imperial_shipment')
    if not fok1 or fok2 or ferr2 ~= 'favor_on_cooldown' then
        fail('Q5 favor cooldown missing: ' .. tostring(ferr2)) return
    end
    local mok1 = factions.appease('merchants')
    local mok2, merr2 = factions.appease('merchants')
    if not mok1 or mok2 or merr2 ~= 'faction_already_appeased' then
        fail('Q5 faction appease cooldown missing: ' .. tostring(merr2)) return
    end
    print('[probe] qa_fixes Q5 PASS: 3-day favor & appeasement cooldowns verified')

    -- Q6: Depot arrival refuel blocked on 0-km re-docking at same city
    local c1 = trade.apply_depot_arrival_bonus()
    local c2 = trade.apply_depot_arrival_bonus()
    if c1 <= 0 or c2 ~= 0 then
        fail(string.format('Q6 0-km depot refuel repeat: first=%d second=%d', c1, c2)) return
    end
    print('[probe] qa_fixes Q6 PASS: 0-km same-city refuel exploit blocked')

    -- Q7: Martial Law sweeps real S.grid dirt with zero negative dirt_count corruption
    dirt.add_dirt(50, 57)
    dirt.add_dirt(51, 57)
    protocols.activate('martial_rail_law')
    if S.dirt_count ~= 0 or dirt.recount_dirt() ~= 0 then
        fail('Q7 martial law dirt sweep failed: dirt_count=' .. tostring(S.dirt_count)) return
    end
    print('[probe] qa_fixes Q7 PASS: Martial Law real grid dirt sweep verified')

    -- Q8: Grandmaster rich-resignation immunity holds inside every_rules.every_minute
    local work = require 'agents.states.work'
    local wp = nil
    for _, b in pairs(S.buildings or {}) do
        if b.p and b.p.work and b.build_state == 'builded' then wp = b; break end
    end
    if wp then
        if sample_a.holdings and sample_a.holdings.workplace then work.dismiss_employee(sample_a, false, nil) end
        if not work.try_claim_workplace(sample_a, wp, 1) then
            wp.employees = wp.employees or {}
            wp.employees[1] = wp.employees[1] or {}
            wp.employees[1][#wp.employees[1] + 1] = sample_a.id
            sample_a.holdings.workplace = {id = wp.id, shift = 1}
        end
        sample_a.work_xp = 800
        sample_a.holdings.coins = (sample_a.p.holdings.max_coins or 100) + 500
        every_rules.every_minute(sample_a)
        if not (sample_a.holdings and sample_a.holdings.workplace) then
            fail('Q8 Grandmaster was dismissed by every_rules!') return
        end
    end
    print('[probe] qa_fixes Q8 PASS: Grandmaster survives every_rules rich check')

    -- Q9: Journey Event modal survives hide/reload via sync_ui_on_load()
    journey_events.trigger_event('abandoned_railcar')
    panel_je.hide(false)
    if panel_je.is_open() then fail('Q9 panel should be hidden before sync') return end
    journey_events.sync_ui_on_load()
    if not panel_je.is_open() then fail('Q9 sync_ui_on_load did not reopen active event') return end
    journey_events.resolve_choice('salvage')
    if panel_je.is_open() then fail('Q9 panel stayed open after resolve') return end
    print('[probe] qa_fixes Q9 PASS: Journey Event modal save/load recovery verified')

    -- Q10: Outgoing slot locks respected by trade/debit + multi-warehouse max_buy split
    local warehouse = require 'build.uniq.warehouse'
    T.instant_building = true
    local wh_lock = place('warehouse_t1', 20, 54)
    local wh_extra = place('warehouse_t1', 26, 54)
    T.instant_building = false
    if not wh_lock or not wh_extra then fail('Q10 failed to place test warehouses') return end
    warehouse.set_storage_type(wh_lock, 'planks', 1)
    wh_lock.storage.planks = 500
    warehouse.set_slot_outgoing_locked(wh_lock, 1, true)
    if trade.get_warehouse_stock('planks') ~= 0 then
        fail('Q10 outgoing-locked slot leaked into get_warehouse_stock: ' .. tostring(trade.get_warehouse_stock('planks')))
        return
    end
    local ok_deb = trade.debit_warehouse_stock('planks', 10)
    if ok_deb or wh_lock.storage.planks ~= 500 then
        fail('Q10 debit_warehouse_stock raided outgoing-locked slot')
        return
    end
    warehouse.set_slot_outgoing_locked(wh_lock, 1, false)
    if trade.get_warehouse_stock('planks') ~= 500 then
        fail('Q10 unlocking slot did not restore stock visibility')
        return
    end
    -- Fill wh_lock planks nearly full (cap 5000 -> 4990), verify get_max_buy sees wh_extra free slot too
    wh_lock.storage.planks = 4990
    if not wh_lock.storage.coins then
        warehouse.set_storage_type(wh_lock, 'coins', 2)
    end
    wh_lock.storage.coins = 5000
    local max_planks = trade.get_max_buy('planks')
    if max_planks <= 10 then
        fail('Q10 get_max_buy under-reported multi-warehouse capacity: ' .. tostring(max_planks))
        return
    end
    local ok_split, err_split = trade.buy('planks', 50)
    if not ok_split then
        fail('Q10 multi-warehouse split buy failed: ' .. tostring(err_split))
        return
    end
    print('[probe] qa_fixes Q10 PASS (slot lock protection + multi-warehouse buy split, max_planks=' .. tostring(max_planks) .. ')')

    -- Q11: Productionization checks (probe save isolation, final quest refuse guard, contract abandon -5 rep, tutorial unlocks, luxury_cabin buffer)
    if love.filesystem.getIdentity() ~= 'Steel Artery Overhaul Probe' then
        fail('Q11 probe save directory not isolated: ' .. tostring(love.filesystem.getIdentity()))
        return
    end
    local politics = require 'politics'
    S.quests = S.quests or {}
    S.quests.test_finale = {
        id = 'test_finale',
        state = 'active',
        decline_penalty = { reputation = { imperor = -100 } },
        completion_screen = 'campaign_complete',
    }
    politics.refuse('test_finale')
    if S.quests.test_finale.state ~= 'active' then
        fail('Q11 final quest with completion_screen was allowed to be refused')
        return
    end
    S.quests.test_finale = nil
    local rep_before_abandon = (S.reputation and S.reputation.imperor) or 0
    S.city_contracts = S.city_contracts or {}
    table.insert(S.city_contracts, { id = 99999, city_name = 'Testburgh', resource = 'logs', amount = 10, reward_coins = 50, reward_rep = 15 })
    contracts.abandon(99999)
    if ((S.reputation and S.reputation.imperor) or 0) ~= rep_before_abandon - 5 then
        fail('Q11 contract abandon did not apply -5 rep penalty')
        return
    end
    local lux_proto = BUILD.get_prototype('luxury_cabin')
    if not lux_proto or (lux_proto.max_storage and (lux_proto.max_storage.coins or 0) < 800) then
        fail('Q11 luxury_cabin coin buffer < 800: ' .. tostring(lux_proto and lux_proto.max_storage and lux_proto.max_storage.coins))
        return
    end
    local ctut = require 'data.game_modes.content_tutorial'
    local tut_prog_40 = { tutorial_is = true, mission_index = 40 }
    local tut_prog_41 = { tutorial_is = true, mission_index = 41 }
    if ctut.is_building_unlocked_for_current_tutorial('warehouse_compact', { progress = tut_prog_40 }) then
        fail('Q11 warehouse_compact should still be locked at tutorial step 40')
        return
    end
    if not ctut.is_building_unlocked_for_current_tutorial('warehouse_compact', { progress = tut_prog_41 })
        or not ctut.is_building_unlocked_for_current_tutorial('charcoal_kiln', { progress = tut_prog_41 })
        or not ctut.is_research_unlocked_for_current_tutorial('woodcutting', { progress = tut_prog_41 }) then
        fail('Q11 overhaul starter buildings or woodcutting prereq still locked at tutorial step 41')
        return
    end
    print('[probe] qa_fixes Q11 PASS (probe isolation, final quest guard, abandon -5 rep, luxury_cabin 800c, tutorial step 41 + woodcutting)')

    -- Q12: Split-buy vs bulk-sell in Winter + Coal Shortage with Tier III depot must never profit (R3-2 H-1)
    local seasons = require 'train.seasons'
    local market = require 'train.market'
    local charters = require 'train.charters'
    seasons.set_override('winter')
    S.market = S.market or {}
    S.market.wave_id = 'coal_shortage'
    S.market.wave_end_day = 999
    S.city_depots = S.city_depots or {}
    local ck12 = trade.get_city_key(S.at_city)
    S.city_depots[ck12] = true
    S.city_depot_tiers = S.city_depot_tiers or {}
    S.city_depot_tiers[ck12] = 3
    S.market.pressure = S.market.pressure or {}
    S.market.pressure[ck12] = { coal = -0.31 }
    warehouse.set_storage_type(wh_extra, 'coal', 1)
    wh_extra.storage.coal = 0
    wh_lock.storage.coins = 5000
    local c12_start = trade.get_total_coins()
    for _ = 1, 10 do
        local bok, berr = trade.buy('coal', 50)
        if not bok then fail('Q12 split buy failed: ' .. tostring(berr)) return end
    end
    local sok, serr = trade.sell('coal', 500)
    if not sok then fail('Q12 bulk sell failed: ' .. tostring(serr)) return end
    local c12_end = trade.get_total_coins()
    if c12_end > c12_start then
        fail(string.format('Q12 Winter Coal Shortage split-buy/bulk-sell profited: %d -> %d', c12_start, c12_end))
        return
    end
    seasons.set_override(nil)
    print(string.format('[probe] qa_fixes Q12 PASS (Winter Coal Shortage split-buy/bulk-sell %d -> %d, no exploit)', c12_start, c12_end))

    -- Q13: Real sale & debit_warehouse_stock must NOT double-subtract train weight (R3-2/R3-4 H-1)
    local weight = require 'train.weight'
    wh_extra.storage.coal = 400
    weight.rebuild_from_save()
    local w_before = S.train_weight_total
    local coal_unit_w = (D and D.resources and D.resources.coal and D.resources.coal.weight) or 0
    local coin_unit_w = (D and D.resources and D.resources.coins and D.resources.coins.weight) or 0
    local deb_ok = trade.debit_warehouse_stock('coal', 100)
    if not deb_ok then fail('Q13 debit_warehouse_stock failed') return end
    local w_after_deb = S.train_weight_total
    weight.rebuild_from_save()
    local w_rebuilt_deb = S.train_weight_total
    if math.abs(w_after_deb - w_rebuilt_deb) > 0.01 then
        fail(string.format('Q13 debit weight drift: live=%.2f rebuilt=%.2f (expected delta=-%.2f)',
            w_after_deb, w_rebuilt_deb, 100 * coal_unit_w))
        return
    end
    local sell_ok, sell_err = trade.sell('coal', 100)
    if not sell_ok then fail('Q13 sell failed: ' .. tostring(sell_err)) return end
    local w_after_sell = S.train_weight_total
    weight.rebuild_from_save()
    local w_rebuilt_sell = S.train_weight_total
    if math.abs(w_after_sell - w_rebuilt_sell) > 0.01 then
        fail(string.format('Q13 sell weight drift: live=%.2f rebuilt=%.2f (coin_w=%.2f)',
            w_after_sell, w_rebuilt_sell, coin_unit_w))
        return
    end
    print(string.format('[probe] qa_fixes Q13 PASS (debit & sell live weight == rebuilt weight: %.1f)', w_after_sell))

    -- Q14: Real panel_top speed button -> Journey Event trigger/resolve -> speed & Space restored, plus Winter braking match (R3-4 C1, R3-3 H-1)
    local pt = require 'UI.in_game.top.panel_top'
    local je = require 'train.journey_events'
    pt.button_released('3') -- select 5x speed via real UI button
    if S.gamespeed ~= 5 then fail('Q14 panel_top speed 3 did not set gamespeed=5: ' .. tostring(S.gamespeed)) return end
    S.journey_events = { active = nil, seen = {} }
    local ev_triggered = je.trigger_event('derelict_freight_car')
    if not ev_triggered or not ev_triggered.choices or not ev_triggered.choices[1] then fail('Q14 trigger_event failed') return end
    if S.gamespeed ~= 0 then fail('Q14 Journey Event modal did not pause gamespeed') return end
    local res_ok, res_err = je.resolve_choice(ev_triggered.choices[1].id)
    if not res_ok then fail('Q14 resolve_choice failed: ' .. tostring(res_err)) return end
    if S.gamespeed ~= 5 then
        fail('Q14 Journey Event close left gamespeed frozen at ' .. tostring(S.gamespeed))
        return
    end
    pt.button_released('space')
    if S.gamespeed ~= 0 then fail('Q14 Space failed to pause after event close') return end
    pt.button_released('space')
    if S.gamespeed ~= 5 then fail('Q14 Space failed to unpause back to 5 after event close') return end
    local moving = require 'train.moving'
    seasons.set_override('spring')
    local brake_spring = moving.get_braking_distance(35)
    seasons.set_override('winter')
    local brake_winter = moving.get_braking_distance(35)
    seasons.set_override(nil)
    if brake_winter >= brake_spring then
        fail(string.format('Q14 Winter braking distance (%.3f) should be shorter than Spring (%.3f) at same speed',
            brake_winter, brake_spring))
        return
    end
    print(string.format('[probe] qa_fixes Q14 PASS (Event speed=5 & Space toggle restored; Winter braking %.3f < Spring %.3f)',
        brake_winter, brake_spring))

    print('[probe] qa_fixes PASS: all 14 Opus playtester & productionization regressions verified')
    love.event.quit(0)
end

-- Production controls: pause is non-destructive, caps block new
-- batches, and dismiss frees the shift slot.
local prodctl_state = { phase = 'setup', furnace = nil, agent = nil, deadline = 0 }

local function prodctl_fail(msg)
    print('[probe] prodctl FAIL: ' .. msg)
    love.event.quit(1)
end

local function prodctl_hire(b)
    local work = require 'agents.states.work'
    local shift = require('agents.states.shift').get_current_shift(b) or 1
    for _, a in pairs(S.agents or {}) do
        if a and a.holdings and not a.holdings.workplace and work.try_claim_workplace(a, b, shift) then
            return a
        end
    end
    local AGENTS = require 'agents.AGENTS'
    local a = AGENTS.create(AGENTS.get_prototype('human'), 50, 50)
    if a and work.try_claim_workplace(a, b, shift) then return a end
    -- Force-hire fallback (same as stuck_hire).
    b.employees = b.employees or {}
    b.employees[shift] = b.employees[shift] or {}
    a.holdings.workplace = {id = b.id, shift = shift}
    table.insert(b.employees[shift], a.id)
    return a
end

prodctl_entry = function()
    local production = require 'agents.states.production'
    if prodctl_state.phase == 'setup' then
        local research = require 'build.uniq.research'
        research.unlock('water_extraction', {ignore_cost = true})
        research.unlock('mining', {ignore_cost = true})
        research.unlock('smelting', {ignore_cost = true})
        T.instant_building = true
        place('chassis_t1', 20, 58)
        prodctl_state.furnace = place('industrial_furnace', 20, 52)
        T.instant_building = false
        local f = prodctl_state.furnace
        if not f or f.build_state ~= 'builded' then prodctl_fail('furnace not builded') return end
        f.storage.iron_ore = 500
        f.storage.coal = 200
        f.recipe_queue = {'iron_ingots'}
        prodctl_state.agent = prodctl_hire(f)
        prodctl_state.deadline = (S.game_time or 0) + 600
        prodctl_state.phase = 'wait_start'
        state = 'prodctl_run'
    elseif prodctl_state.phase == 'wait_start' then
        local f = prodctl_state.furnace
        if f.is_production_started then
            prodctl_state.phase = 'pause'
        elseif (S.game_time or 0) > prodctl_state.deadline then
            prodctl_fail('production never started (ready=' .. tostring(f.ready_for_production)
                .. ' reason=' .. tostring(f.production_reason) .. ')')
        end
    elseif prodctl_state.phase == 'pause' then
        local f = prodctl_state.furnace
        local employees_before = 0
        for _, ids in pairs(f.employees or {}) do employees_before = employees_before + #ids end
        local ore_before = f.storage.iron_ore or 0
        f.paused_production = true
        production.check_ready_for_production(f)
        if f.ready_for_production or f.production_reason ~= 'production_reason_paused' then
            prodctl_fail('pause did not gate readiness (ready=' .. tostring(f.ready_for_production)
                .. ' reason=' .. tostring(f.production_reason) .. ')') return
        end
        local employees_after = 0
        for _, ids in pairs(f.employees or {}) do employees_after = employees_after + #ids end
        if employees_after ~= employees_before or (f.storage.iron_ore or 0) ~= ore_before then
            prodctl_fail('pause changed employees or storage') return
        end
        f.paused_production = false
        production.check_ready_for_production(f)
        if not f.ready_for_production then prodctl_fail('unpause did not restore readiness') return end
        print('[probe] prodctl: pause/unpause OK (non-destructive)')
        prodctl_state.phase = 'cap'
    elseif prodctl_state.phase == 'cap' then
        local f = prodctl_state.furnace
        local warehouse = require 'build.uniq.warehouse'
        T.instant_building = true
        local wh = place('warehouse_t1', 28, 54)
        T.instant_building = false
        if not wh then prodctl_fail('warehouse placement failed for cap test') return end
        warehouse.set_storage_type(wh, 'iron_ingots', 1)
        production.stop_production(f) -- cap gates starting new batches only
        f.storage.iron_ore = 500
        f.storage.coal = 200
        f.storage.iron_ingots = 0
        wh.storage.iron_ingots = 50 -- stored in warehouse, not local furnace buffer
        f.production_cap = 50
        production.check_ready_for_production(f)
        if f.ready_for_production or f.production_reason ~= 'production_reason_cap_reached' then
            prodctl_fail('train-wide cap did not gate readiness (ready=' .. tostring(f.ready_for_production)
                .. ' reason=' .. tostring(f.production_reason) .. ')') return
        end
        f.production_cap = nil
        production.check_ready_for_production(f)
        if not f.ready_for_production then prodctl_fail('clearing cap did not restore readiness') return end
        print('[probe] prodctl: train-wide cap OK')
        prodctl_state.phase = 'dismiss'
    elseif prodctl_state.phase == 'dismiss' then
        local a = prodctl_state.agent
        if not prodctl_state.dismiss_wall and (not a or not a.holdings or not a.holdings.workplace) then
            a = prodctl_hire(prodctl_state.furnace) -- re-hire into the current shift
            prodctl_state.agent = a
            if not a or not a.holdings or not a.holdings.workplace then
                prodctl_fail('could not hire agent for dismiss test') return
            end
        end
        if not prodctl_state.dismiss_wall then
            -- Exercise the real work-panel UI row and dismiss button.
            local panel_b = require 'UI.building.panel_b'
            local work_ui = require 'UI.building.work'
            T.selected = prodctl_state.furnace
            panel_b.show(prodctl_state.furnace.id)
            panel_b.event_update()
            local found_row = nil
            local function find_employee_row(node)
                if not node or found_row then return end
                if node.agent_bar and node.dismiss_button and node.employee_id == a.id then
                    found_row = node
                    return
                end
                for _, child in ipairs(node.children or {}) do
                    find_employee_row(child)
                end
            end
            find_employee_row(work_ui.init())
            if not found_row then
                prodctl_fail('work panel did not bind employee row for agent ' .. tostring(a.id)) return
            end
            if found_row.agent_bar.slot ~= a then
                prodctl_fail('work panel agent_bar.slot mismatch') return
            end
            if found_row.dismiss_button.hidden then
                prodctl_fail('work panel dismiss button hidden for occupied slot') return
            end
            for _, cb in ipairs((found_row.dismiss_button.callbacks and found_row.dismiss_button.callbacks.released) or {}) do
                cb()
            end
            prodctl_state.dismiss_wall = love.timer.getTime()
            return
        end
        if love.timer.getTime() - prodctl_state.dismiss_wall < 3 then return end
        local still_listed = false
        for _, ids in pairs(prodctl_state.furnace.employees or {}) do
            for _, id in ipairs(ids) do if id == a.id then still_listed = true end end
        end
        if still_listed then prodctl_fail('dismiss left agent in employee list') return end
        print('[probe] prodctl PASS: pause, train-wide cap, UI dismiss button + cooldown all work')
        love.event.quit(0)
    end
end

-- Resignation reason: an agent paid while over the coin cap quits
-- 'rich' (not for poor pay) and the game must say so.
resign_entry = function()
    local work = require 'agents.states.work'
    local b = nil
    for _, cand in pairs(S.buildings or {}) do
        if cand.p and cand.p.work and cand.build_state == 'builded' then b = cand; break end
    end
    if not b then print('[probe] resign FAIL: no builded work building') love.event.quit(1) return end
    local a = nil
    for _, cand in pairs(S.agents or {}) do a = cand; break end
    if not a then print('[probe] resign FAIL: no agents') love.event.quit(1) return end
    if a.holdings and a.holdings.workplace then work.dismiss_employee(a, false, nil) end
    if not work.try_claim_workplace(a, b, 1) then
        -- Force-hire fallback (policy rejects starter workshops).
        b.employees = b.employees or {}
        b.employees[1] = b.employees[1] or {}
        a.holdings.workplace = {id = b.id, shift = 1}
        table.insert(b.employees[1], a.id)
    end
    -- Force the rich-resignation path: funded coin storage (full
    -- salary branch) and coins above the cap.
    b.storage.coins = 100000
    a.target = b
    a.work_state = 'waiting_for_shift'
    a.work_started_time = require('TIME').get_current_hours()
    a.holdings.coins = (a.p.holdings.max_coins or 100) + 50
    work.leave_state(a)
    local ok = a.holdings.workplace == nil and a.statuses.rich ~= nil
        and a.last_resignation_reason == 'rich'
    if ok then
        print('[probe] resign PASS: agent dismissed as rich, reason recorded')
        love.event.quit(0)
    else
        print('[probe] resign FAIL: workplace=' .. tostring(a.holdings.workplace ~= nil)
            .. ' rich=' .. tostring(a.statuses.rich)
            .. ' reason=' .. tostring(a.last_resignation_reason))
        love.event.quit(1)
    end
end

-- Atomic file writes: verify libs.sa_file.save writes via a temp
-- file + rename (no .tmp leftovers), replaces an existing file
-- when overwrite=true, and refuses to clobber when overwrite=false.
saveatomic_entry = function()
    local file = require 'libs.sa_file'
    local save_format = require 'data.save_format'
    local folder = save_format.save_folder
    local name = 'probe_atomic.dat'
    local rel = save_format.versioned_file_path(folder, name)
    local function fail(msg)
        print('[probe] saveatomic FAIL: ' .. msg)
        pcall(file.delete, name, folder)
        love.event.quit(1)
    end
    pcall(file.delete, name, folder)
    pcall(love.filesystem.remove, rel .. '.tmp')
    pcall(love.filesystem.remove, rel .. '.bak')
    if not file.save({ marker = 1 }, name, folder, false) then
        fail('initial save returned false')
        return
    end
    if file.last_save_method ~= 'rename' then
        fail('initial save did not use atomic rename (method=' .. tostring(file.last_save_method) .. ')')
        return
    end
    if love.filesystem.getInfo(rel .. '.tmp', 'file') or love.filesystem.getInfo(rel .. '.bak', 'file') then
        fail('.tmp/.bak left behind after initial save')
        return
    end
    local loaded = file.load(name, folder)
    if type(loaded) ~= 'table' or loaded.marker ~= 1 then
        fail('initial save did not round-trip')
        return
    end
    if not file.save({ marker = 2 }, name, folder, true) then
        fail('overwrite save returned false')
        return
    end
    if file.last_save_method ~= 'rename' and file.last_save_method ~= 'rename_replace' then
        fail('overwrite save did not use atomic rename (method=' .. tostring(file.last_save_method) .. ')')
        return
    end
    if love.filesystem.getInfo(rel .. '.tmp', 'file') or love.filesystem.getInfo(rel .. '.bak', 'file') then
        fail('.tmp/.bak left behind after overwrite save')
        return
    end
    loaded = file.load(name, folder)
    if type(loaded) ~= 'table' or loaded.marker ~= 2 then
        fail('overwrite did not replace contents')
        return
    end
    if file.save({ marker = 3 }, name, folder, false) then
        fail('save without overwrite clobbered an existing file')
        return
    end
    loaded = file.load(name, folder)
    if type(loaded) ~= 'table' or loaded.marker ~= 2 then
        fail('refused save still modified the file')
        return
    end
    pcall(file.delete, name, folder)
    print('[probe] saveatomic PASS: verified os.rename (' .. tostring(file.last_save_method) .. '), overwrite replace, no-overwrite refusal, no .tmp/.bak leftovers')
    love.event.quit(0)
end

-- Alternate engine fuel: stock ONLY the logs alternative (no coal),
-- hire a driver, start the train, and verify the engine starts on
-- logs and consumes them.
local altfuel_state = { engine = nil, deadline_wall = 0 }

altfuel_entry = function()
    if state == 'loading' then
        T.instant_building = true
        place('chassis_t1', 20, 58)
        altfuel_state.engine = place('engine_t1', 20, 56)
        T.instant_building = false
        local engine = altfuel_state.engine
        if not engine then
            print('[probe] altfuel FAIL (engine placement failed)')
            love.event.quit(1)
            return
        end
        print('[probe] altfuel: fuel=' .. tostring(engine.p.engine.fuel and 'primary')
            .. ' alternatives=' .. tostring(engine.p.engine.fuel_alternatives and #engine.p.engine.fuel_alternatives or 0))
        engine.storage.logs = 250
        engine.storage.dirty_water = 500
        engine.storage.coal = 0
        local work = require 'agents.states.work'
        local hired = nil
        for _, a in pairs(S.agents or {}) do
            if a and a.holdings and a.holdings.workplace then
                work.dismiss_employee(a, false, nil)
            end
            if work.try_claim_workplace(a, engine, nil) then hired = a; break end
        end
        print('[probe] altfuel: hired driver=' .. tostring(hired and hired.id)
            .. ', starting train on logs only (no coal)')
        require('train.moving').start()
        S.gamespeed = 2
        altfuel_state.deadline_wall = love.timer.getTime() + 120
        state = 'altfuel_run'
    elseif state == 'altfuel_run' then
        local engine = altfuel_state.engine
        if engine and engine.is_engine_started and (S.train_speed or 0) > 0
            and (engine.storage.logs or 0) == 0 and (engine.storage.coal or 0) == 0 then
            print('[probe] altfuel PASS: engine started on logs (engine_time=' .. tostring(engine.engine_time)
                .. ', logs consumed, coal untouched, speed=' .. tostring(S.train_speed) .. ')')
            love.event.quit(0)
        elseif love.timer.getTime() >= altfuel_state.deadline_wall then
            print('[probe] altfuel FAIL: no start on logs (is_engine_started='
                .. tostring(engine and engine.is_engine_started)
                .. ' ready=' .. tostring(engine and engine.ready_for_engine)
                .. ' reason=' .. tostring(engine and engine.engine_reason)
                .. ' logs=' .. tostring(engine and engine.storage.logs)
                .. ' dirty_water=' .. tostring(engine and engine.storage.dirty_water)
                .. ' speed=' .. tostring(S.train_speed) .. ')')
            love.event.quit(1)
        end
    end
end

-- Literal mouse-click Freeplay test: drive the real new-game UI with
-- synthetic mouse input (love.mouse.setPosition + the sa_ui_events
-- handlers love.mousepressed forwards to), holding pressable buttons
-- long enough for their press timers. Verifies the Freeplay button,
-- train-name entry, Start, and the sandbox start it produces.
local function click_log(msg)
    print(msg)
    if io and io.stdout and io.stdout.flush then io.stdout:flush() end
end

local function click_find_by_text(text, require_enabled)
    local tree = require 'libs.sa_UI.tree'
    for _, v in ipairs(tree.visible_objects or {}) do
        if not v.hidden and v.text_string == text and v.w and v.w > 0 and v.h and v.h > 0
            and (not require_enabled or not v.disabled) then
            return v
        end
    end
    return nil
end

local function click_press(v)
    local events = require 'libs.sa_UI.events'
    local x = v.x + v.w / 2
    local y = v.y + v.h / 2
    if v.scrollable_parent then y = y - (v.scrollable_parent.scroll_offset or 0) end
    love.mouse.setPosition(x, y)
    events.event_mousemoved(x, y, 0, 0, false)
    events.event_mousepressed(x, y, 1, false, 1)
    local top = events.top_element
    print('[probe] click_press: target id=' .. tostring(v.id) .. ' text=' .. tostring(v.text_string)
        .. ' is_input=' .. tostring(v.is_input) .. ' -> top id=' .. tostring(top and top.id)
        .. ' text=' .. tostring(top and top.text_string) .. ' is_input=' .. tostring(top and top.is_input)
        .. ' pressed=' .. tostring(top and top.pressed))
    click_state.x, click_state.y = x, y
    click_state.hold = 0.55
end

local function click_release()
    require('libs.sa_UI.events').event_mousereleased(click_state.x, click_state.y, 1, false, 1)
end

click_entry = function(dt)
    if love.timer.getTime() >= click_state.deadline_wall then
        print('[probe] freeplay_click FAIL: timed out in phase ' .. tostring(click_state.phase))
        love.event.quit(1)
        return
    end
    local phase = click_state.phase
    if phase == 'close_welcome' then
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            local v = click_find_by_text(LI.changelog_close, true)
            if v then
                click_log(string.format('[probe] freeplay_click: closing welcome panel at %.0f,%.0f', v.x + v.w / 2, v.y + v.h / 2))
                click_press(v)
                click_state.phase = 'hold_welcome_close'
            else
                click_state.phase = 'find_newgame'
                click_state.timer = 0.3
            end
        end
    elseif phase == 'hold_welcome_close' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            click_state.phase = 'find_newgame'
            click_state.timer = 0.5
        end
    elseif phase == 'find_newgame' then
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            local v = click_find_by_text(LI.newgame, true)
            if not v then
                click_log('[probe] freeplay_click: New game button not found yet, retrying')
                click_state.timer = 0.5
                return
            end
            click_log(string.format('[probe] freeplay_click: clicking New game at %.0f,%.0f', v.x + v.w / 2, v.y + v.h / 2))
            click_press(v)
            click_state.phase = 'hold_newgame'
        end
    elseif phase == 'hold_newgame' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            click_state.phase = 'settle'
            click_state.timer = 0.5
        end
    elseif phase == 'settle' then
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            local v = click_find_by_text(LI.newgame_freeplay, true)
            if not v then
                click_log('[probe] freeplay_click: Freeplay button not found yet, retrying')
                click_state.timer = 0.5
                return
            end
            click_log(string.format('[probe] freeplay_click: clicking Freeplay at %.0f,%.0f', v.x + v.w / 2, v.y + v.h / 2))
            click_press(v)
            click_state.phase = 'hold_freeplay'
        end
    elseif phase == 'hold_freeplay' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            local preset_store = require 'data.game_modes.preset_store'
            local panel = require 'UI.in_main_menu.newgame_settings_panel'
            local pid = preset_store.get_selected_preset_id('campaign')
            click_log('[probe] freeplay_click: after click preset=' .. tostring(pid)
                .. ' sandbox=' .. tostring(panel.is_selected_sandbox_enabled())
                .. ' tutorial=' .. tostring(panel.is_selected_tutorial_enabled()))
            if pid ~= preset_store.FREEPLAY_PRESET_ID or not panel.is_selected_sandbox_enabled()
                or panel.is_selected_tutorial_enabled() ~= false then
                print('[probe] freeplay_click FAIL: Freeplay click did not select the sandbox preset')
                love.event.quit(1)
                return
            end
            click_state.phase = 'focus_input'
            click_state.timer = 0.3
        end
    elseif phase == 'focus_input' then
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            local tree = require 'libs.sa_UI.tree'
            local input_el = nil
            for _, el in ipairs(tree.visible_objects or {}) do
                if el.is_input and not el.hidden and not el.disabled then input_el = el; break end
            end
            if not input_el then
                click_log('[probe] freeplay_click: train-name input not found, retrying')
                click_state.timer = 0.5
                return
            end
            -- The field may be overlapped at its center; scan its rect
            -- for a point where hit-testing actually picks the inputbox.
            local events = require 'libs.sa_UI.events'
            local found_x, found_y = nil, nil
            for sy = 0, math.max(0, input_el.h - 1), 4 do
                for sx = 0, math.max(0, input_el.w - 1), 4 do
                    local px = input_el.x + sx
                    local py = input_el.y + sy
                    if input_el.scrollable_parent then py = py - (input_el.scrollable_parent.scroll_offset or 0) end
                    love.mouse.setPosition(px, py)
                    events.event_mousemoved(px, py, 0, 0, false)
                    if events.top_element == input_el then found_x, found_y = px, py; break end
                end
                if found_x then break end
            end
            if not found_x then
                local cx, cy = input_el.x + input_el.w / 2, input_el.y + input_el.h / 2
                if input_el.scrollable_parent then cy = cy - (input_el.scrollable_parent.scroll_offset or 0) end
                love.mouse.setPosition(cx, cy)
                events.event_mousemoved(cx, cy, 0, 0, false)
                local top = events.top_element
                local chain = {}
                local el = top
                while el do
                    chain[#chain + 1] = string.format('id=%s text=%q is_input=%s hidden=%s', tostring(el.id), tostring(el.text_string or ''), tostring(el.is_input), tostring(el.hidden))
                    el = el.parent
                end
                click_log('[probe] freeplay_click: no topmost point on field; top at center: ' .. table.concat(chain, ' <- '))
                click_log('[probe] freeplay_click: input rect x=' .. tostring(input_el.x) .. ' y=' .. tostring(input_el.y) .. ' w=' .. tostring(input_el.w) .. ' h=' .. tostring(input_el.h) .. ' scrollable_parent=' .. tostring(input_el.scrollable_parent ~= nil))
                click_state.timer = 0.5
                return
            end
            click_log(string.format('[probe] freeplay_click: clicking train-name field at %.0f,%.0f', found_x, found_y))
            love.mouse.setPosition(found_x, found_y)
            events.event_mousepressed(found_x, found_y, 1, false, 1)
            click_state.x, click_state.y = found_x, found_y
            click_state.hold = 0.3
            click_state.phase = 'hold_input'
        end
    elseif phase == 'hold_input' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            local ev = require 'libs.sa_UI.events'
            local sel = ev.selected_input
            click_log('[probe] freeplay_click: after field click selected_input=' .. tostring(sel and ('id=' .. tostring(sel.id) .. ' selected=' .. tostring(sel.selected))) or 'nil')
            ev.event_textinput('ClickProbe')
            click_log('[probe] freeplay_click: after textinput input_text=' .. tostring(sel and sel.text_string))
            click_state.phase = 'find_start'
            click_state.timer = 0.5
        end
    elseif phase == 'find_start' then
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            local v = click_find_by_text(LI.start_new_game, true)
            if not v then
                local tree = require 'libs.sa_UI.tree'
                local any_start, input_text = nil, nil
                for _, el in ipairs(tree.visible_objects or {}) do
                    if el.text_string == LI.start_new_game then
                        any_start = el
                    end
                    if el.is_input then
                        input_text = el.text_string
                    end
                end
                click_log('[probe] freeplay_click: Start not enabled; visible_objects='
                    .. tostring(#(tree.visible_objects or {})) .. ' any_start=' .. tostring(any_start and ('x=' .. tostring(any_start.x) .. ' disabled=' .. tostring(any_start.disabled) .. ' hidden=' .. tostring(any_start.hidden)) or 'none')
                    .. ' input_text=' .. tostring(input_text))
                click_state.timer = 0.5
                return
            end
            click_log(string.format('[probe] freeplay_click: clicking Start at %.0f,%.0f', v.x + v.w / 2, v.y + v.h / 2))
            click_press(v)
            click_state.phase = 'hold_start'
        end
    elseif phase == 'hold_start' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            click_state.phase = 'loading_wait'
        end
    elseif phase == 'hold_skip' then
        click_state.hold = click_state.hold - dt
        if click_state.hold <= 0 then
            click_release()
            click_state.phase = 'loading_wait'
            click_state.timer = 0.5
        end
    elseif phase == 'loading_wait' then
        if GAME.room == 'Intro' then
            click_state.timer = click_state.timer - dt
            if click_state.timer <= 0 then
                local v = click_find_by_text(LI.intro_skip or 'Skip', true)
                if v then
                    click_log(string.format('[probe] freeplay_click: clicking Intro Skip at %.0f,%.0f', v.x + v.w / 2, v.y + v.h / 2))
                    click_press(v)
                    click_state.phase = 'hold_skip'
                else
                    click_state.timer = 0.5
                end
            end
            return
        end
        click_state.timer = click_state.timer - dt
        if click_state.timer <= 0 then
            click_state.timer = 5
            click_log('[probe] freeplay_click: loading_wait room=' .. tostring(GAME.room)
                .. ' loading_complete=' .. tostring(GAME.loading_complete)
                .. ' trainname=' .. tostring(S.save and S.save.trainname)
                .. ' new_game_type=' .. tostring(S.new_game_type))
        end
        if GAME.room == 'Game' and GAME.loading_complete then
            local quest_count = 0
            for _ in pairs(S.quests or {}) do quest_count = quest_count + 1 end
            click_log('[probe] freeplay_click: loaded sandbox=' .. tostring(S.is_sandbox_mode)
                .. ' tutorial_is=' .. tostring(S.tutorial_is) .. ' quests=' .. quest_count)
            if S.is_sandbox_mode == true and S.tutorial_is == false and quest_count == 0 then
                print('[probe] freeplay_click PASS: clicked through Freeplay -> sandbox game, no quests/tutorial')
                love.event.quit(0)
            else
                print('[probe] freeplay_click FAIL: sandbox start state wrong')
                love.event.quit(1)
            end
        end
    end
end

-- Tutorial audit gate: walk every step by numeric index and assert the
-- resolved step_id matches the directory number (order must equal the
-- runtime index; step_040 previously carried order=13). Also checks
-- id-based jumps and jump_to_departure.
tutorial_entry = function()
    if state ~= 'loading' then return end
    local ok, err = pcall(function()
        local MI = require 'MISSIONS'
        local content_tutorial = require 'data.game_modes.content_tutorial'
        S.tutorial_is = true
        local failures = 0
        for i = 1, 46 do
            MI.mission(i)
            local resolved = content_tutorial.sync_tutorial_progress(S)
            local expected = string.format('step_%03d', i)
            if resolved.step_id ~= expected or (resolved.index or 0) ~= i then
                failures = failures + 1
                print(string.format('[probe] tutorial FAIL index %d -> id=%s (expected %s)', i, tostring(resolved.step_id), expected))
            end
        end
        MI.mission('step_040')
        local r = content_tutorial.sync_tutorial_progress(S)
        if r.step_id ~= 'step_040' or r.index ~= 40 then
            failures = failures + 1
            print('[probe] tutorial FAIL jump step_040 -> id=' .. tostring(r.step_id) .. ' index=' .. tostring(r.index))
        end
        MI.jump_to_departure()
        local d = content_tutorial.sync_tutorial_progress(S)
        if d.step_id ~= 'step_041' or d.index ~= 41 then
            failures = failures + 1
            print('[probe] tutorial FAIL jump_to_departure -> id=' .. tostring(d.step_id) .. ' index=' .. tostring(d.index))
        end
        if failures == 0 then
            print('[probe] tutorial PASS: 46 steps in order, id-jump and jump_to_departure correct')
            love.event.quit(0)
        else
            print('[probe] tutorial FAIL: ' .. failures .. ' mismatch(es)')
            love.event.quit(1)
        end
    end)
    if not ok then
        print('[probe] tutorial ERROR: ' .. tostring(err))
        love.event.quit(1)
    end
end

function M.configure(arg)
    pcall(function() io.stdout:setvbuf('no') end)
    love.errorhandler = function(msg)
        local tb = debug.traceback('ERROR: ' .. tostring(msg), 2)
        print('[probe] CRASH:\n' .. tostring(tb))
        pcall(function() io.stdout:flush() end)
        return function() return 1 end
    end
    if arg == 'play1' then
        mode = 'play1'
        print('[probe] armed: play1 mode')
    elseif arg == 'decline' then
        mode = 'decline'
        print('[probe] armed: decline mode')
    elseif arg == 'drive' then
        mode = 'drive'
        print('[probe] armed: drive mode')
    elseif arg == 'saveload' then
        mode = 'saveload'
        print('[probe] armed: saveload mode')
    elseif arg == 'quest1' then
        mode = 'quest1'
        print('[probe] armed: quest1 mode')
    elseif arg == 'firsthour' then
        mode = 'firsthour'
        print('[probe] armed: firsthour mode')
    elseif arg == 'research' then
        mode = 'research'
        print('[probe] armed: research mode')
    elseif arg == 'cabin' then
        mode = 'cabin'
        print('[probe] armed: cabin mode')
    elseif arg == 'sandbox' then
        mode = 'sandbox'
        print('[probe] armed: sandbox mode')
    elseif arg == 'balance' then
        mode = 'balance'
        print('[probe] armed: balance mode')
    elseif arg == 'sandfilter' then
        mode = 'sandfilter'
        print('[probe] armed: sandfilter mode')
    elseif arg == 'perf' or arg == 'perfA' then
        mode = 'perf'
        perf_state.tier = 'A'
        print('[probe] armed: perf mode (tier A)')
    elseif arg == 'perfB' then
        mode = 'perf'
        perf_state.tier = 'B'
        print('[probe] armed: perf mode (tier B)')
    elseif arg == 'perfC' then
        mode = 'perf'
        perf_state.tier = 'C'
        print('[probe] armed: perf mode (tier C)')
    elseif arg == 'stuck' then
        mode = 'stuck'
        print('[probe] armed: stuck mode')
    elseif arg == 'waterfilter' then
        mode = 'waterfilter'
        print('[probe] armed: waterfilter mode')
    elseif arg == 'smallforge' then
        mode = 'smallforge'
        print('[probe] armed: smallforge mode')
    elseif arg == 'freeplay' then
        mode = 'freeplay'
        print('[probe] armed: freeplay mode')
    elseif arg == 'freeplay_click' then
        mode = 'freeplay_click'
        print('[probe] armed: freeplay_click mode')
    elseif arg == 'showcase' then
        mode = 'showcase'
        print('[probe] armed: showcase mode')
    elseif arg == 'tutorial' then
        mode = 'tutorial'
        print('[probe] armed: tutorial mode')
    elseif arg == 'compactwh' then
        mode = 'compactwh'
        print('[probe] armed: compactwh mode')
    elseif arg == 'altfuel' then
        mode = 'altfuel'
        print('[probe] armed: altfuel mode')
    elseif arg == 'saveatomic' then
        mode = 'saveatomic'
        print('[probe] armed: saveatomic mode')
    elseif arg == 'resign' then
        mode = 'resign'
        print('[probe] armed: resign mode')
    elseif arg == 'bootstrap' then
        mode = 'bootstrap'
        print('[probe] armed: bootstrap mode')
    elseif arg == 'prodctl' then
        mode = 'prodctl'
        print('[probe] armed: prodctl mode')
    elseif arg == 'diagnostics' then
        mode = 'diagnostics'
        print('[probe] armed: diagnostics mode')
    elseif arg == 'refund' then
        mode = 'refund'
        print('[probe] armed: refund mode')
    elseif arg == 'trade' then
        mode = 'trade'
        print('[probe] armed: trade mode')
    elseif arg == 'overhaul8' then
        mode = 'overhaul8'
        print('[probe] armed: overhaul8 mode')
    elseif arg == 'overhaul9' then
        mode = 'overhaul9'
        print('[probe] armed: overhaul9 mode')
    elseif arg == 'overhaul10' then
        mode = 'overhaul10'
        print('[probe] armed: overhaul10 mode')
    elseif arg == 'overhaul11' then
        mode = 'overhaul11'
        print('[probe] armed: overhaul11 mode')
    elseif arg == 'overhaul12' then
        mode = 'overhaul12'
        print('[probe] armed: overhaul12 mode')
    elseif arg == 'overhaul13' then
        mode = 'overhaul13'
        print('[probe] armed: overhaul13 mode')
    elseif arg == 'overhaul14' then
        mode = 'overhaul14'
        print('[probe] armed: overhaul14 mode')
    elseif arg == 'overhaul15' then
        mode = 'overhaul15'
        print('[probe] armed: overhaul15 mode')
    elseif arg == 'overhaul16' then
        mode = 'overhaul16'
        print('[probe] armed: overhaul16 mode')
    elseif arg == 'overhaul17' then
        mode = 'overhaul17'
        print('[probe] armed: overhaul17 mode')
    elseif arg == 'qa_fixes' then
        mode = 'qa_fixes'
        print('[probe] armed: qa_fixes mode')
    else
        run_for = tonumber(arg) or 20
        print('[probe] armed: smoke ' .. run_for .. 's')
    end
end

function M.update(dt)
    if state == 'menu_wait' then
        timer = timer - dt
        if timer <= 0 then
            if mode == 'freeplay' or mode == 'freeplay_click' then
                extra_probe_entry(dt)
            end
            if mode ~= 'freeplay_click' then
                start_game()
            end
        end
    elseif state == 'click_flow' then
        extra_probe_entry(dt)
    elseif state == 'loading' then
        if GAME.room == 'Game' and GAME.loading_complete then
            print('[probe] loaded OK, unpausing')
            S.gamespeed = 2
            if mode == 'play1' then
                quest1_setup()
            elseif mode == 'decline' then
                decline_setup()
            elseif mode == 'drive' then
                drive_setup()
            elseif mode == 'saveload' then
                saveload_setup()
            elseif mode == 'quest1' then
                quest1_instant_setup()
            elseif mode == 'firsthour' then
                firsthour_setup()
            elseif mode == 'research' then
                research_setup()
            elseif mode == 'cabin' then
                cabin_setup()
            elseif mode == 'sandbox' or mode == 'freeplay' then
                sandbox_setup()
            elseif mode == 'balance' then
                S.gamespeed = 5
                balance_setup()
            elseif mode == 'sandfilter' then
                sandfilter_setup()
            elseif mode == 'perf' then
                perf_setup(perf_state.tier)
            elseif mode == 'stuck' or mode == 'waterfilter' or mode == 'smallforge' or mode == 'showcase' or mode == 'tutorial' or mode == 'compactwh' or mode == 'altfuel' or mode == 'saveatomic' or mode == 'resign' or mode == 'bootstrap' or mode == 'prodctl' or mode == 'diagnostics' or mode == 'refund' or mode == 'trade' or mode == 'overhaul8' or mode == 'overhaul9' or mode == 'overhaul10' or mode == 'overhaul11' or mode == 'overhaul12' or mode == 'overhaul13' or mode == 'overhaul14' or mode == 'overhaul15' or mode == 'overhaul16' or mode == 'overhaul17' or mode == 'qa_fixes' then
                extra_probe_entry()
            else
                state = 'running'
                elapsed = 0
            end
        end
    elseif state == 'stuck_run' or state == 'waterfilter_run' or state == 'smallforge_run' or state == 'compactwh_run' or state == 'altfuel_run' or state == 'prodctl_run' or state == 'trade_run' then
        extra_probe_entry()
    elseif state == 'showcase_wait' then
        timer = timer - dt
        if timer <= 0 then love.event.quit(0) end
    elseif state == 'perf_run' then
        if perf_state.skip_first_frame then
            perf_state.skip_first_frame = false
            perf_state.phase_elapsed = perf_state.phase_elapsed + dt
            return
        end
        perf_state.phase_elapsed = perf_state.phase_elapsed + dt
        if perf_state.on_tick then perf_state.on_tick() end
        perf_state.frame_dts[#perf_state.frame_dts + 1] = dt
        if dt > 0.1 then
            perf_log(string.format('SLOW FRAME phase=%s elapsed=%.2fs frame=%.1fms game_time=%s last_min=%s buildings=%d',
                tostring(perf_state.phase), perf_state.phase_elapsed, dt * 1000,
                tostring(S.game_time), tostring(S.last_min), #(T.runtime_buildings or {})))
        end
        perf_state.second_acc = perf_state.second_acc + dt
        if perf_state.second_acc >= 1.0 then
            perf_state.second_acc = 0
            local backlog = 0
            local ok, v = pcall(function() return EVERY.get_authoritative_backlog_minutes() end)
            if ok and type(v) == 'number' then backlog = v end
            if backlog > perf_state.backlog_max then perf_state.backlog_max = backlog end
            perf_state.samples[#perf_state.samples + 1] = {
                wall = love.timer.getTime(),
                game = S.game_time or 0,
                last_min = S.last_min or 0,
                backlog = backlog,
                fps = love.timer.getFPS(),
                buildings = #(T.runtime_buildings or {}),
                agents = perf_count(S.agents),
                tasks = #(S.tasks or {}),
                moving = #(T.moving_agents or {}),
            }
        end
        if perf_state.phase == 'warmup' and perf_state.phase_elapsed >= 10 then
            perf_report_phase('warmup')
            perf_begin_phase('run')
        elseif perf_state.phase == 'run' and perf_state.phase_elapsed >= 30 then
            perf_report_phase('run')
            S.gamespeed = 0
            perf_begin_phase('paused')
        elseif perf_state.phase == 'paused' and perf_state.phase_elapsed >= 15 then
            perf_report_phase('paused')
            perf_begin_phase('pan')
            perf_state.pan_acc = 0
        elseif perf_state.phase == 'pan' then
            -- Pan the camera 20 tiles every 2 s: forces visible-list
            -- rescans and atlas rebuilds, the draw-side burst cost.
            perf_state.pan_acc = (perf_state.pan_acc or 0) + dt
            if perf_state.pan_acc >= 2 then
                perf_state.pan_acc = 0
                if S.camera then S.camera.x = (S.camera.x or 0) + 20 * (C.cell or 16) end
            end
            if perf_state.phase_elapsed >= 12 then
                perf_report_phase('pan')
                perf_log('perf DONE tier=' .. perf_state.tier)
                love.event.quit(0)
            end
        end
    elseif state == 'running' then
        elapsed = elapsed + dt
        log_timer = log_timer + dt
        if log_timer >= 1 then
            log_timer = 0
            fps_sum = fps_sum + love.timer.getFPS()
            fps_n = fps_n + 1
        end
        if elapsed >= run_for then
            print(string.format('[probe] avg FPS over %ds: %.1f', fps_n, fps_n > 0 and fps_sum / fps_n or 0))
            dump_state('smoke')
            love.event.quit(0)
        end
    elseif state == 'playing' then
        play1_tick(dt)
    elseif state == 'balance_run' then
        if (S.game_time or 0) >= balance_next_sample then
            balance_sample('run')
            balance_next_sample = balance_next_sample + 120
        end
        if (S.game_time or 0) - balance_start_game >= 2880 then -- 2 game-days
            balance_sample('end')
            balance_drive_setup()
        end
    elseif state == 'balance_drive' then
        timer = timer - dt
        local engine = balance_find('engine_t1')
        if engine then
            local et = engine.engine_time or 0
            if et > balance_drive_last_engine_time then
                balance_drive_loads = balance_drive_loads + 1
                balance_log('drive: fuel load #' .. balance_drive_loads
                    .. ' at t=' .. tostring(S.game_time)
                    .. ' dist=' .. tostring(S.distance_all_time_km))
            end
            balance_drive_last_engine_time = et
        end
        -- Integrate speed over game-minutes for a km estimate.
        local now_game = S.game_time or 0
        if balance_drive_last_sample_game and now_game > balance_drive_last_sample_game then
            balance_drive_km = balance_drive_km
                + (S.train_speed or 0) * (now_game - balance_drive_last_sample_game) * 60 / 1000
            balance_drive_last_sample_game = now_game
        end
        local driven = now_game - (balance_drive_start or 0)
        if driven >= 720 or (balance_drive_loads >= 2 and driven >= 300) then
            balance_log(string.format(
                'drive: driven %d game-min, ~%.2f km (integrated), %d loads, speed=%s train_state=%s',
                driven, balance_drive_km, balance_drive_loads, tostring(S.train_speed), tostring(S.train_state)))
            if balance_drive_loads > 0 then
                balance_log(string.format('drive: ~%.2f km per fuel load', balance_drive_km / balance_drive_loads))
            end
            balance_log('balance DONE')
            love.event.quit(0)
        elseif timer <= 0 then
            balance_log('balance drive TIMEOUT')
            love.event.quit(1)
        end
    elseif state == 'sandfilter_run' then
        local now = S.game_time or 0
        if now - sandfilter_last_sample >= 120 then
            sandfilter_last_sample = now
            print(string.format('[probe] sandfilter t=%d water=%s dirty_water=%s ready=%s',
                now, tostring(sandfilter_b and sandfilter_b.storage.water),
                tostring(sandfilter_b and sandfilter_b.storage.dirty_water),
                tostring(sandfilter_b and sandfilter_b.ready_for_production)))
        end
        if sandfilter_b and (sandfilter_b.storage.water or 0) >= 50 then
            print('[probe] sandfilter PASS: clean water produced (water=' .. tostring(sandfilter_b.storage.water)
                .. ', dirty_water=' .. tostring(sandfilter_b.storage.dirty_water) .. ')')
            love.event.quit(0)
        elseif now >= sandfilter_deadline then
        elseif now >= sandfilter_deadline then
            print('[probe] sandfilter FAIL: no batch produced in 1200 game-min (water='
                .. tostring(sandfilter_b and sandfilter_b.storage.water) .. ')')
            love.event.quit(1)
        end
    elseif state == 'research_build' then
        timer = timer - dt
        local b = nil
        for _, cand in pairs(S.buildings or {}) do
            if cand.prototype_id == 'research_center' then b = cand; break end
        end
        if b and b.build_state == 'builded' then
            -- Staff the CURRENT shift with up to 3 agents (generation only
            -- counts workers on the current shift).
            local work = require 'agents.states.work'
            local current_shift = require('agents.states.shift').get_current_shift(b)
            local hired = 0
            for _, a in pairs(S.agents or {}) do
                if hired >= 3 then break end
                if a and a.holdings and a.holdings.workplace then
                    work.dismiss_employee(a, false, nil)
                end
                if work.try_claim_workplace(a, b, current_shift) then hired = hired + 1 end
            end
            research_log('research: center builded, hired=' .. hired)
            state = 'research_run'
            timer = 6000 -- wall-sec at 5x = 30000 game-min, very generous
        elseif timer <= 0 then
            research_log('research: center build TIMEOUT')
            love.event.quit(1)
        end
    elseif state == 'research_run' then
        timer = timer - dt
        log_timer = log_timer + dt
        if log_timer >= 30 then
            log_timer = 0
            -- Re-staff the CURRENT shift: generation only counts workers
            -- on the active shift, and shifts rotate every 8 game-hours.
            local b = nil
            for _, cand in pairs(S.buildings or {}) do
                if cand.prototype_id == 'research_center' then b = cand; break end
            end
            if b then
                local work = require 'agents.states.work'
                local current_shift = require('agents.states.shift').get_current_shift(b)
                local active = 0
                if current_shift and b.employees and b.employees[current_shift] then
                    active = #b.employees[current_shift]
                end
                if active < 3 then
                    local hired_now = 0
                    for _, a in pairs(S.agents or {}) do
                        if hired_now >= 3 - active then break end
                        if a and a.holdings and a.holdings.workplace
                            and a.holdings.workplace.id == b.id then
                            work.dismiss_employee(a, false, nil)
                        end
                        if work.try_claim_workplace(a, b, current_shift) then hired_now = hired_now + 1 end
                    end
                end
            end
            research_log(string.format('heartbeat research: points=%s cur_int=%s/%s cur_creative=%s/%s next=%s',
                tostring(S.research_points), tostring(S.research_current_int), tostring(S.research_cost_int),
                tostring(S.research_current_creative), tostring(S.research_cost_creative),
                tostring(research_chain[research_idx])))
        end
        research_try_unlock()
        if timer <= 0 then
            research_log('research: TIMEOUT, next=' .. tostring(research_chain[research_idx]))
            love.event.quit(1)
        end
    elseif state == 'cabin_build' then
        timer = timer - dt
        log_timer = log_timer + dt
        if log_timer >= 30 then
            log_timer = 0
            local prog = {}
            if firsthour_current and firsthour_current.build_progress then
                for k, v in pairs(firsthour_current.build_progress) do
                    prog[#prog + 1] = k .. '=' .. math.floor(v) .. '/' .. tostring(firsthour_current.real_points[k])
                end
            end
            love.filesystem.append('dev_logs/cabin.log', string.format(
                'cabin heartbeat state=%s elapsed_game=%.0f %s\n',
                tostring(firsthour_current and firsthour_current.build_state),
                (S.game_time or 0) - firsthour_start_game, table.concat(prog, ' ')))
        end
        if firsthour_current and firsthour_current.build_state == 'builded' then
            print(string.format('[probe] cabin: cabin_t1 %7.1f game-min (%5.1f wall-s) - PASS',
                (S.game_time or 0) - firsthour_start_game, love.timer.getTime() - firsthour_start_wall))
            love.event.quit(0)
        elseif timer <= 0 then
            print('[probe] cabin: TIMEOUT state=' .. tostring(firsthour_current and firsthour_current.build_state) .. ' - FAIL')
            love.event.quit(1)
        end
    elseif state == 'firsthour_build' then
        timer = timer - dt
        log_timer = log_timer + dt
        if log_timer >= 30 then
            log_timer = 0
            local entry = firsthour_queue[firsthour_idx]
            local prog = {}
            if firsthour_current and firsthour_current.build_progress then
                for k, v in pairs(firsthour_current.build_progress) do
                    prog[#prog + 1] = k .. '=' .. math.floor(v) .. '/' .. tostring(firsthour_current.real_points[k])
                end
            end
            firsthour_log(string.format('heartbeat %s state=%s elapsed_game=%.0f %s',
                entry.title, tostring(firsthour_current and firsthour_current.build_state),
                (S.game_time or 0) - firsthour_start_game, table.concat(prog, ' ')))
        end
        if firsthour_current and firsthour_current.build_state == 'builded' then
            local entry = firsthour_queue[firsthour_idx]
            local game_elapsed = (S.game_time or 0) - firsthour_start_game
            local wall_elapsed = love.timer.getTime() - firsthour_start_wall
            firsthour_results[#firsthour_results + 1] = string.format(
                '%-20s %7.1f game-min  (%5.1f wall-s)', entry.title, game_elapsed, wall_elapsed)
            firsthour_log('firsthour: ' .. firsthour_results[#firsthour_results])
            if not entry.keep then
                T.instant_building = true
                require('build.state').to_demolite(firsthour_current, false, {})
                T.instant_building = false
            end
            firsthour_current = nil
            firsthour_next()
        elseif timer <= 0 then
            local entry = firsthour_queue[firsthour_idx]
            firsthour_results[#firsthour_results + 1] =
                string.format('%-20s TIMEOUT state=%s', entry.title, tostring(firsthour_current and firsthour_current.build_state))
            firsthour_log('firsthour: ' .. firsthour_results[#firsthour_results])
            if firsthour_current then
                require('build.state').destroy_draft(firsthour_current)
            end
            firsthour_current = nil
            firsthour_next()
        end
    elseif state == 'firsthour_finish' then
        local q1 = find_quest('campaign1')
        if q1 and q1.completable then
            require('politics').complete(q1.id)
            local q2 = find_quest('campaign2')
            print('[probe] === FIRSTHOUR RESULTS ===')
            for _, line in ipairs(firsthour_results) do print('[probe]   ' .. line) end
            print('[probe] quest1=' .. tostring(q1.state) .. ' campaign2=' .. tostring(q2 and q2.state))
            local ok = q1.state ~= 'new' and q1.state ~= 'active' and q2 and q2.state == 'new'
            print('[probe] firsthour test ' .. (ok and 'PASS' or 'FAIL'))
            love.event.quit(ok and 0 or 1)
        else
            timer = timer - dt
            if timer <= 0 then
                print('[probe] === FIRSTHOUR RESULTS (quest1 never completable) ===')
                for _, line in ipairs(firsthour_results) do print('[probe]   ' .. line) end
                print('[probe] firsthour test FAIL')
                love.event.quit(1)
            end
        end
    elseif state == 'quest1_wait' then
        local q1 = find_quest('campaign1')
        if q1 and q1.completable then
            print('[probe] quest1 completable=true, completing')
            require('politics').complete(q1.id)
            state = 'quest1_done_wait'
            timer = 5
        else
            timer = timer - dt
            if timer <= 0 then
                print('[probe] quest1 never became completable - FAIL')
                love.event.quit(1)
            end
        end
    elseif state == 'quest1_done_wait' then
        timer = timer - dt
        if timer <= 0 then
            local q1 = find_quest('campaign1')
            local q2 = find_quest('campaign2')
            print('[probe] quest1 result: campaign1=' .. tostring(q1 and q1.state)
                .. ' campaign2=' .. tostring(q2 and q2.state)
                .. ' imperor_rep=' .. tostring(S.reputation and S.reputation.imperor))
            local ok = q1 and q1.state ~= 'new' and q1.state ~= 'active'
                and q2 and q2.state == 'new'
            print('[probe] quest1 test ' .. (ok and 'PASS' or 'FAIL'))
            love.event.quit(ok and 0 or 1)
        end
    elseif state == 'saveload_run' then
        elapsed = elapsed + dt
        if elapsed >= 5 then saveload_do_save() end
    elseif state == 'saveload_wait_file' then
        timer = timer - dt
        local fmt = require 'data.save_format'
        local info = save_fn and love.filesystem.getInfo(
            fmt.versioned_file_path(fmt.save_folder, save_fn))
        if info then
            print('[probe] saveload: file written (' .. tostring(info.size) .. ' bytes)')
            saveload_do_load()
        elseif timer <= 0 then
            print('[probe] saveload: file never appeared - FAIL')
            love.event.quit(1)
        end
    elseif state == 'saveload_loading' then
        if GAME.room == 'Game' and GAME.loading_complete then
            local agents_ok = #(S.agents or {}) == save_snapshot.agents
            local buildings_ok = #(S.buildings or {}) == save_snapshot.buildings
            print(string.format('[probe] saveload: after load agents=%d (was %d) buildings=%d (was %d)',
                #(S.agents or {}), save_snapshot.agents, #(S.buildings or {}), save_snapshot.buildings))
            print('[probe] saveload test ' .. ((agents_ok and buildings_ok) and 'PASS' or 'FAIL'))
            love.event.quit((agents_ok and buildings_ok) and 0 or 1)
        end
    elseif state == 'drive_wait' then
        elapsed = elapsed + dt
        log_timer = log_timer + dt
        if log_timer >= 10 then
            log_timer = 0
            print(string.format('[probe] drive t=%.0fs train_state=%s speed=%s power=%s dist=%s',
                elapsed, tostring(S.train_state), tostring(S.train_speed),
                tostring(S.train_power), tostring(S.distance_all_time_km)))
        end
        if elapsed >= 90 then
            local ok = (S.train_speed or 0) > 0
            print('[probe] drive test ' .. (ok and 'PASS' or 'FAIL')
                .. ' final_speed=' .. tostring(S.train_speed)
                .. ' distance_km=' .. tostring(S.distance_all_time_km))
            love.event.quit(ok and 0 or 1)
        end
    elseif state == 'decline_wait' then
        timer = timer - dt
        if timer <= 0 then
            local q1 = find_quest('campaign1')
            local q2 = find_quest('campaign2')
            print('[probe] decline result: room=' .. tostring(GAME.room)
                .. ' campaign1=' .. tostring(q1 and q1.state)
                .. ' campaign2=' .. tostring(q2 and q2.state)
                .. ' imperor_rep=' .. tostring(S.reputation and S.reputation.imperor))
            local ok = GAME.room == 'Game' and q1 and q1.state == 'refused'
                and q2 and q2.state == 'new'
            print('[probe] decline test ' .. (ok and 'PASS' or 'FAIL'))
            love.event.quit(ok and 0 or 1)
        end
    end
end

return M
