-- Building settings clipboard (Copy / Paste) and prev/next building
-- cycling for buildings of the same prototype.
local M = {}

local warehouse = require 'build.uniq.warehouse'
local work_policy = require 'build.work_policy'
local price_policy = require 'build.price_policy'
local prototype_storage = require 'build.prototype_storage'

local clipboard = nil

local function get_building_key(b)
    if not b or not b.p then return nil end
    return b.p.id or b.p.title
end

function M.clear()
    clipboard = nil
end

function M.get_clipboard()
    return clipboard
end

function M.has_clipboard_for(b)
    if not clipboard or not b or b.build_state ~= 'builded' then
        return false
    end
    return clipboard.key ~= nil and clipboard.key == get_building_key(b)
end

function M.copy(b)
    if not b or not b.p or b.build_state ~= 'builded' then
        return false, 'clipboard_invalid'
    end
    local key = get_building_key(b)
    local snap = {
        key = key,
        title = b.p.title,
    }

    if b.p.production then
        local queue = {}
        for i, recipe_key in ipairs(b.recipe_queue or {}) do
            queue[i] = recipe_key
        end
        snap.recipe_queue = queue
        snap.production_cap = b.production_cap
        snap.paused_production = b.paused_production == true
    end

    if b.p.extraction then
        local mods = {}
        for res, enabled in pairs(b.extract_mods or {}) do
            mods[res] = enabled == true
        end
        snap.extract_mods = mods
    end

    if b.p.work then
        if price_policy.is_unlocked() then
            snap.salary_override = price_policy.get_building_salary_override(b)
            snap.has_salary_policy = true
        end
        if work_policy.is_unlocked() then
            snap.shifts = {}
            for i = 1, #(b.p.work.shifts or {}) do
                snap.shifts[i] = work_policy.is_building_shift_enabled(b, i)
            end
            snap.races = {}
            for _, race_id in ipairs(work_policy.get_race_ids() or {}) do
                snap.races[race_id] = work_policy.is_building_race_allowed(b, race_id)
            end
        end
    end

    if warehouse.is_warehouse(b) then
        local slots = warehouse.get_storage_slots(b)
        local max_slots = warehouse.get_slot_count(b)
        snap.warehouse_slots = {}
        for i = 1, max_slots do
            snap.warehouse_slots[i] = slots and slots[i] or false
        end
    end

    clipboard = snap
    return true
end

function M.paste(b)
    if not clipboard then
        return false, 'clipboard_empty'
    end
    if not b or not b.p or b.build_state ~= 'builded' then
        return false, 'clipboard_invalid'
    end
    if clipboard.key ~= get_building_key(b) then
        return false, 'clipboard_mismatch'
    end

    if b.p.production and clipboard.recipe_queue then
        b.recipe_queue = {}
        for i, recipe_key in ipairs(clipboard.recipe_queue) do
            b.recipe_queue[i] = recipe_key
        end
        b.production_cap = clipboard.production_cap
        b.paused_production = clipboard.paused_production == true
        prototype_storage.refresh(b)
        require('agents.states.production').check_ready_for_production(b)
    end

    if b.p.extraction and clipboard.extract_mods then
        b.extract_mods = b.extract_mods or {}
        for res, enabled in pairs(clipboard.extract_mods) do
            b.extract_mods[res] = enabled == true
        end
        prototype_storage.refresh(b)
        require('agents.states.extraction').check_ready_for_extraction(b)
    end

    if b.p.work then
        if clipboard.has_salary_policy and price_policy.is_unlocked() then
            if clipboard.salary_override ~= nil then
                price_policy.set_building_salary(b, clipboard.salary_override)
            else
                price_policy.reset_building_salary(b)
            end
        end
        if clipboard.shifts and work_policy.is_unlocked() then
            for i, enabled in pairs(clipboard.shifts) do
                work_policy.set_building_shift_enabled(b, i, enabled == true)
            end
        end
        if clipboard.races and work_policy.is_unlocked() then
            for race_id, allowed in pairs(clipboard.races) do
                work_policy.set_building_race_allowed(b, race_id, allowed == true)
            end
        end
    end

    if warehouse.is_warehouse(b) and clipboard.warehouse_slots then
        local max_slots = warehouse.get_slot_count(b)
        for i = 1, max_slots do
            local res = clipboard.warehouse_slots[i]
            if res and res ~= false then
                warehouse.set_storage_type(b, res, i)
            end
        end
    end

    return true
end

-- List all builded buildings matching `b`'s prototype, sorted left-to-right.
function M.list_same_type(b)
    local key = get_building_key(b)
    if not key then return {} end
    local list = {}
    for _, cand in pairs(S and S.buildings or {}) do
        if cand and cand.build_state == 'builded' and get_building_key(cand) == key then
            list[#list + 1] = cand
        end
    end
    table.sort(list, function(a, c)
        if (a.tile_x or 0) ~= (c.tile_x or 0) then
            return (a.tile_x or 0) < (c.tile_x or 0)
        end
        if (a.tile_y or 0) ~= (c.tile_y or 0) then
            return (a.tile_y or 0) < (c.tile_y or 0)
        end
        return (a.id or 0) < (c.id or 0)
    end)
    return list
end

-- Cycle to the previous (-1) or next (+1) building of the same type.
function M.cycle_same_type(b, delta)
    local list = M.list_same_type(b)
    if #list <= 1 then return nil end
    local cur = 1
    for i, cand in ipairs(list) do
        if cand.id == b.id then
            cur = i
            break
        end
    end
    local next_idx = ((cur - 1 + (delta or 1)) % #list) + 1
    local target = list[next_idx]
    if target then
        HST.select_object(target)
        CAMERA.show(target)
    end
    return target
end

-- Copy `b`'s settings and paste them onto every other builded building
-- of the same prototype. Returns the number of other buildings updated.
function M.apply_to_all(b)
    if not M.copy(b) then return 0 end
    local count = 0
    for _, cand in ipairs(M.list_same_type(b)) do
        if cand.id ~= b.id then
            if M.paste(cand) then
                count = count + 1
            end
        end
    end
    return count
end

-- Assign empty slots on warehouse `b` to resources currently needed on
-- the train that do not yet have a warehouse slot anywhere.
function M.smart_assign_warehouse(b)
    if not b or b.build_state ~= 'builded' or not warehouse.is_warehouse(b) then
        return {}
    end
    local max_slots = warehouse.get_slot_count(b)
    local slots = warehouse.get_storage_slots(b) or {}
    local free_indices = {}
    for i = 1, max_slots do
        if not slots[i] then
            free_indices[#free_indices + 1] = i
        end
    end
    if #free_indices == 0 then return {} end

    -- Track resources already assigned to any warehouse slot on the train.
    local covered = {}
    for _, other in pairs(S and S.buildings or {}) do
        if other and other.build_state == 'builded' and warehouse.is_warehouse(other) then
            local oslots = warehouse.get_storage_slots(other) or {}
            for i = 1, warehouse.get_slot_count(other) do
                if oslots[i] then covered[oslots[i]] = true end
            end
        end
    end

    -- Collect priority demand from operational buildings on the train.
    local needed = {}
    local function add_need(res, score)
        if not res or covered[res] then return end
        needed[res] = (needed[res] or 0) + score
    end
    add_need('coins', 100)
    add_need('water', 60)
    add_need('coal', 55)
    add_need('dirty_water', 50)

    local engine_fuel = require 'build.engine_fuel'
    for _, cand in pairs(S and S.buildings or {}) do
        if cand and cand.p and cand.build_state == 'builded' then
            if cand.p.engine then
                for res in pairs(engine_fuel.get_delivery_fuel(cand)) do
                    add_need(res, 45)
                end
            end
            if cand.p.production then
                for _, recipe in ipairs(cand.p.production) do
                    for res in pairs(recipe.costs or {}) do add_need(res, 25) end
                    for res in pairs(recipe.products or {}) do add_need(res, 20) end
                end
            end
            if cand.p.extraction then
                for _, res in ipairs(cand.p.extraction) do add_need(res, 22) end
            end
            if cand.p.service then
                local services = cand.p.service[1] and cand.p.service or {cand.p.service}
                for _, srv in ipairs(services) do
                    for res in pairs(srv.costs or {}) do add_need(res, 18) end
                end
            end
        end
    end

    local ranked = {}
    for res, score in pairs(needed) do
        ranked[#ranked + 1] = {resource = res, score = score}
    end
    table.sort(ranked, function(a, c)
        if a.score ~= c.score then return a.score > c.score end
        return a.resource < c.resource
    end)

    local assigned = {}
    for idx, slot_index in ipairs(free_indices) do
        local pick = ranked[idx]
        if not pick then break end
        if warehouse.set_storage_type(b, pick.resource, slot_index) then
            assigned[#assigned + 1] = pick.resource
        end
    end
    return assigned
end

return M
