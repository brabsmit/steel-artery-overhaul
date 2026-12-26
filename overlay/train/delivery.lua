-- Shared, weight-accurate, walkable-safe delivery helper for all Phase 8-17
-- overhaul systems (Origins, Favors, Protocols, Empire Tribute/Expeditions,
-- Journey Events, Titles, Wonder Crises, and Express Fares).
local M = {}

local warehouse = require 'build.uniq.warehouse'
local weight = require 'train.weight'

-- Find a guaranteed-walkable tile on the train deck (Gate first, then chassis deck).
function M.find_safe_drop_tile()
    local components = require 'build.building_components'
    local ok_p, sa_path = pcall(require, 'grid.path')
    for _, b in pairs(S and S.buildings or {}) do
        if b.build_state == 'builded' and not b.freezed and components.is_gate(b) then
            if ok_p and sa_path and sa_path.find_closest_walkable then
                local tile = sa_path.find_closest_walkable(b)
                if tile and tile[1] and tile[2] then
                    return tile[1], tile[2]
                end
            end
            return math.floor(b.tile_x + (b.p.w or 1) / 2), math.floor(b.tile_y + (b.p.h or 1) - 1)
        end
    end
    local walkable = require 'grid.walkable'
    for _, b in pairs(S and S.buildings or {}) do
        if b.build_state == 'builded' and b.p and b.p.type == 'chassis' then
            local y = (b.tile_y or 58) - 1
            for x = b.tile_x, b.tile_x + (b.p.w or 10) - 1 do
                if walkable.get_cell(x, y) ~= 0 then
                    return x, y
                end
            end
        end
    end
    if ok_p and sa_path and sa_path.find_closest_walkable then
        local tile = sa_path.find_closest_walkable({tile_x = 50, tile_y = 57})
        if tile and tile[1] and tile[2] then return tile[1], tile[2] end
    end
    return 50, 57
end

-- Deliver `amount` of `resource` into matching non-frozen warehouses first,
-- dropping any overflow cleanly onto a walkable deck tile via IT.add().
-- Updates train weight and resource statistics on every unit delivered.
function M.deliver_goods(resource, amount, reason)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 or not resource then return 0, 0 end

    local remaining = amount
    local stored_count = 0
    local dirty_ok, dirty = pcall(require, 'build.task_generation_dirty')

    local whs = {}
    for _, b in pairs(S and S.buildings or {}) do
        if b.build_state == 'builded' and not b.freezed
            and warehouse.is_warehouse(b) and warehouse.has_storage_type(b, resource)
        then
            whs[#whs + 1] = b
        end
    end
    table.sort(whs, function(a, b) return (a.id or 0) < (b.id or 0) end)

    for _, b in ipairs(whs) do
        if remaining <= 0 then break end
        local cap = warehouse.get_resource_slot_count(b, resource) * ((b.p and b.p.max_storage_resourses) or 0)
        local stored = (b.storage and b.storage[resource]) or 0
        local room = math.max(0, cap - stored)
        if room > 0 then
            local add = math.min(room, remaining)
            b.storage[resource] = stored + add
            remaining = remaining - add
            stored_count = stored_count + add
            weight.change(resource, add, 'add', 'resources')
            if S_stats and S_stats.add_resource then S_stats.add_resource(resource, add, 'generated') end
            if dirty_ok and dirty and dirty.touch_storage then
                dirty.touch_storage(b, reason or 'delivery')
            end
        end
    end

    local dropped_count = 0
    if remaining > 0 then
        local items = IT or require('grid.items')
        if items and items.add then
            local tx, ty = M.find_safe_drop_tile()
            items.add(tx, ty, resource, remaining)
            weight.change(resource, remaining, 'add', 'resources')
            if S_stats and S_stats.add_resource then S_stats.add_resource(resource, remaining, 'generated') end
            dropped_count = remaining
        end
    end

    return stored_count, dropped_count
end

-- Credit as many coins as fit into coin warehouses, and drop any overflow
-- onto a walkable deck tile via IT.add() so rewards never silently vanish.
function M.deliver_coins(amount, reason)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return 0, 0 end
    local trade = require 'train.trade'
    local credited = trade.credit_coins_partial(amount)
    if credited > 0 and S_stats and S_stats.add_resource then
        S_stats.add_resource('coins', credited, 'generated')
    end
    local overflow = amount - credited
    local dropped = 0
    if overflow > 0 then
        local items = IT or require('grid.items')
        if items and items.add then
            local tx, ty = M.find_safe_drop_tile()
            items.add(tx, ty, 'coins', overflow)
            weight.change('coins', overflow, 'add', 'resources')
            if S_stats and S_stats.add_resource then S_stats.add_resource('coins', overflow, 'generated') end
            dropped = overflow
        end
    end
    return credited, dropped
end

-- Grant research points and keep the bottom-left research counter UI badge synced.
function M.grant_research_points(amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 or not S then return 0 end
    S.research_points = (S.research_points or 0) + amount
    pcall(function()
        local pm = require 'UI.in_game.left_bot.panel_modes'
        if pm and pm.refresh_research_counter then pm.refresh_research_counter() end
    end)
    return amount
end

return M
