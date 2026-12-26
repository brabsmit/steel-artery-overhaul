-- Train Directory (hotkey F2 / Ctrl+F, or top-bar button):
-- Filterable list of Blocked buildings, All buildings, and Citizens
-- (Issues / All). Clicking any entry snaps the camera to it and
-- selects it.
local M = {}

local display_name = require 'UI.building.display_name'
local generated_names = require 'locale.generated_names'
local runway = require 'stats.runway'
local contracts = require 'train.contracts'
local trade = require 'train.trade'
local governance = require 'train.governance'
local empire = require 'train.empire'
local wonder = require 'train.wonder'
local reputation = require 'train.reputation'
local seasons = require 'train.seasons'
local market = require 'train.market'
local factions = require 'train.factions'
local veterancy = require 'agents.veterancy'
local districts = require 'train.districts'
local charters = require 'train.charters'
local protocols = require 'train.protocols'
local origins = require 'train.origins'
local traits = require 'agents.traits'
local resource_text = require 'UI.resource.content_text'

local current_tab = 'blocked' -- 'blocked' | 'buildings' | 'citizens' | 'logistics' | 'governance' | 'empire' | 'endgame'
local citizen_issues_only = true

local panel_w = math.floor(C.wraplimit_long * 1.15)
local list_h = math.floor(C.wraplimit_long * 1.05)

local c_panel = SA_UI.panel('center', 'mid', 48)
c_panel:set_behaviour('v', nil, C.panel_gap)
c_panel:set_size(panel_w, nil, panel_w, nil)

    local c_header = SA_UI.zero()
    c_header:set_behaviour('h', nil, C.element_gap)

        local t_title = SA_UI.h2()
        t_title:set_text(LI.directory_title)

        local b_close = SA_UI.small_button()
        b_close:set_text('x')
        b_close:add_event('released', function() M.hide() end)

    c_header:add_children(t_title, b_close)

    local c_tabs = SA_UI.zero()
    c_tabs:set_behaviour('h', nil, C.element_gap)

        local b_tab_blocked = SA_UI.small_button()
        b_tab_blocked:set_selectable(true)
        local b_tab_buildings = SA_UI.small_button()
        b_tab_buildings:set_selectable(true)
        local b_tab_citizens = SA_UI.small_button()
        b_tab_citizens:set_selectable(true)
        local b_tab_logistics = SA_UI.small_button()
        b_tab_logistics:set_selectable(true)
        local b_tab_governance = SA_UI.small_button()
        b_tab_governance:set_selectable(true)
        local b_tab_empire = SA_UI.small_button()
        b_tab_empire:set_selectable(true)
        local b_tab_endgame = SA_UI.small_button()
        b_tab_endgame:set_selectable(true)
        local b_citizen_filter = SA_UI.small_button()
        b_citizen_filter:set_selectable(true)
        b_citizen_filter:hide(true)

    c_tabs:add_children(b_tab_blocked, b_tab_buildings, b_tab_citizens, b_tab_logistics, b_tab_governance, b_tab_empire, b_tab_endgame, b_citizen_filter)

    local c_list = SA_UI.zero()
    c_list:set_behaviour('v', nil, C.element_gap)
    c_list:set_size(panel_w - C.panel_padding * 2, nil, panel_w - C.panel_padding * 2, nil)
    c_list:set_scrolling(list_h)

c_panel:add_children(c_header, c_tabs, c_list)
c_panel:hide(true)

local function get_building_block_reason(b)
    if not b or not b.p or b.build_state ~= 'builded' then return nil end
    if b.freezed then return 'directory_reason_frozen' end
    if b.p.production and b.ready_for_production == false and b.production_reason then
        return b.production_reason
    end
    if b.p.service and b.ready_for_service == false and b.service_reason then
        return b.service_reason
    end
    if b.p.extraction and b.ready_for_extraction == false and b.extraction_reason then
        return b.extraction_reason
    end
    if b.p.engine and b.ready_for_engine == false and b.engine_reason then
        return b.engine_reason
    end
    return nil
end

function M.get_blocked_buildings()
    local result = {}
    for _, b in pairs(S and S.buildings or {}) do
        local reason = get_building_block_reason(b)
        if reason then
            result[#result + 1] = {building = b, reason = reason}
        end
    end
    table.sort(result, function(a, c)
        return (a.building.id or 0) < (c.building.id or 0)
    end)
    return result
end

function M.get_all_buildings()
    local result = {}
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded'
            and b.p.type ~= 'chassis' and b.p.type ~= 'foundation'
            and b.p.title ~= 'wall' and b.p.title ~= 'frame'
            and b.p.title ~= 'ladder' and b.p.title ~= 'window'
            and b.p.title ~= 'door_t1'
        then
            result[#result + 1] = b
        end
    end
    table.sort(result, function(a, c)
        local na = display_name.get(a) or ''
        local nc = display_name.get(c) or ''
        if na ~= nc then return na < nc end
        return (a.id or 0) < (c.id or 0)
    end)
    return result
end

local function get_citizen_issue(a)
    if not a or a.activity_state == 'dead' or a.activity_state == 'dying' then return nil end
    if a.statuses and a.statuses.rich then return LI.reason_rich or 'rich' end
    if a.statuses and a.statuses.fatigue then return LI.reason_fatigue or 'fatigue' end
    if not (a.holdings and a.holdings.workplace) then return LI.directory_unemployed end
    for need_name, need in pairs(a.needs or {}) do
        if type(need) == 'table' and tonumber(need.value) and need.value < 20 then
            return string.format(LI.directory_low_need, tostring(need_name))
        end
    end
    return nil
end

function M.get_citizens(issues_only)
    local result = {}
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then
            local issue = get_citizen_issue(a)
            if not issues_only or issue ~= nil then
                result[#result + 1] = {agent = a, issue = issue}
            end
        end
    end
    table.sort(result, function(a, c)
        return (a.agent.id or 0) < (c.agent.id or 0)
    end)
    return result
end

local function jump_to(obj)
    if not obj or not HST.is_exist(obj) then return end
    M.hide()
    HST.select_object(obj)
    CAMERA.show(obj)
end

local function add_entry_button(label, target_obj, color)
    local btn = SA_UI.small_button()
    btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
    btn:set_text(label, nil, 'left')
    if color then
        btn:set_text_color(color)
    end
    btn:add_event('released', function()
        jump_to(target_obj)
    end)
    c_list:add_children(btn)
end

function M.refresh()
    local blocked = M.get_blocked_buildings()
    local buildings = M.get_all_buildings()
    local citizens_all = M.get_citizens(false)
    local citizens_issues = M.get_citizens(true)

    b_tab_blocked:set_text(string.format(LI.directory_tab_blocked, #blocked))
    b_tab_buildings:set_text(string.format(LI.directory_tab_buildings, #buildings))
    b_tab_citizens:set_text(string.format(LI.directory_tab_citizens, #citizens_all))
    b_tab_logistics:set_text(LI.directory_tab_logistics)
    b_tab_governance:set_text(LI.directory_tab_governance)
    b_tab_empire:set_text(LI.directory_tab_empire)
    b_tab_endgame:set_text(LI.directory_tab_endgame)
    b_tab_blocked:select(current_tab == 'blocked')
    b_tab_buildings:select(current_tab == 'buildings')
    b_tab_citizens:select(current_tab == 'citizens')
    b_tab_logistics:select(current_tab == 'logistics')
    b_tab_governance:select(current_tab == 'governance')
    b_tab_empire:select(current_tab == 'empire')
    b_tab_endgame:select(current_tab == 'endgame')

    b_citizen_filter:hide(current_tab ~= 'citizens')
    b_citizen_filter:set_text(citizen_issues_only
        and string.format(LI.directory_citizens_issues, #citizens_issues)
        or LI.directory_citizens_all)
    b_citizen_filter:select(citizen_issues_only)

    c_list:destroy_children()
    c_list.scroll_offset = 0

    if current_tab == 'blocked' then
        if #blocked == 0 then
            local t = SA_UI.text_long()
            t:set_text(LI.directory_none_blocked)
            c_list:add_children(t)
        else
            for _, entry in ipairs(blocked) do
                local b = entry.building
                local reason_text = LI[entry.reason] or entry.reason
                local label = string.format('%s (#%d) — %s', display_name.get(b), b.id, reason_text)
                add_entry_button(label, b, {love.math.colorFromBytes(240, 140, 130)})
            end
        end
    elseif current_tab == 'buildings' then
        if #buildings == 0 then
            local t = SA_UI.text_long()
            t:set_text(LI.directory_none_buildings)
            c_list:add_children(t)
        else
            for _, b in ipairs(buildings) do
                local staff = 0
                for _, ids in pairs(b.employees or {}) do staff = staff + #ids end
                local reason = get_building_block_reason(b)
                local suffix = reason and (' [' .. (LI[reason] or reason) .. ']') or ''
                local staff_txt = b.p.work and string.format(' (%d staff)', staff) or ''
                local label = string.format('%s #%d%s%s', display_name.get(b), b.id, staff_txt, suffix)
                add_entry_button(label, b, reason and {love.math.colorFromBytes(240, 180, 110)} or nil)
            end
        end
    elseif current_tab == 'citizens' then
        local vcounts = veterancy.get_veteran_counts()
        local t_vhdr = SA_UI.text_long()
        t_vhdr:set_text(string.format(LI.directory_veteran_summary,
            vcounts.grandmaster, vcounts.master, vcounts.journeyman, vcounts.apprentice))
        t_vhdr:set_text_color(C.UI_colors.increase)
        c_list:add_children(t_vhdr)

        local rows = citizen_issues_only and citizens_issues or citizens_all
        if #rows == 0 then
            local t = SA_UI.text_long()
            t:set_text(LI.directory_none_citizens)
            c_list:add_children(t)
        else
            for _, entry in ipairs(rows) do
                local a = entry.agent
                local wp = a.holdings and a.holdings.workplace and S.buildings and S.buildings[a.holdings.workplace.id]
                local job = wp and display_name.get(wp) or LI.directory_unemployed
                local vinfo = veterancy.get_rank_info(a)
                local tinfo = traits.get_trait(a)
                local rank_tag = string.format('[%s %dXP] <%s>', vinfo.name, math.floor(veterancy.get_xp(a)), tinfo.name)
                local tag = entry.issue and (' — ' .. entry.issue) or ''
                local label = string.format('%s %s (%s) | %s%s',
                    generated_names.get_agent_full_name(a), rank_tag, tostring(a.race or (a.p and a.p.race) or ''), job, tag)
                local col = entry.issue and {love.math.colorFromBytes(240, 180, 110)}
                    or (vinfo.rank >= 2 and C.UI_colors.increase or nil)
                add_entry_button(label, a, col)
            end
        end
    elseif current_tab == 'logistics' then
        -- Continental Climate Season & Live Market Wave
        local cur_season = seasons.get_current()
        local t_shdr = SA_UI.h3()
        t_shdr:set_text(LI.directory_world_title)
        c_list:add_children(t_shdr)
        local t_sline = SA_UI.text_long()
        local warm_note = cur_season.id == 'winter'
            and (seasons.is_train_warmed() and ' [TRAIN WARMED]' or ' [COLD UNMITIGATED]') or ''
        t_sline:set_text(string.format('Season: %s (Day %d/%d)%s — %s',
            cur_season.name, seasons.get_day_in_season(), seasons.DAYS_PER_SEASON, warm_note, cur_season.summary))
        if cur_season.id == 'winter' and not seasons.is_train_warmed() then
            t_sline:set_text_color({love.math.colorFromBytes(240, 140, 130)})
        else
            t_sline:set_text_color(C.game_colors.warning)
        end
        c_list:add_children(t_sline)

        local cur_wave = market.get_wave()
        local t_wline = SA_UI.text_long()
        t_wline:set_text(string.format('Market Wave: %s — %s', cur_wave.name, cur_wave.desc))
        c_list:add_children(t_wline)

        -- Carriage Specializations (Spatial Districts)
        local cars = districts.compute()
        local t_dhdr = SA_UI.h3()
        t_dhdr:set_text(string.format(LI.directory_districts_title, #cars))
        c_list:add_children(t_dhdr)
        for _, car in ipairs(cars) do
            local t_car = SA_UI.text_long()
            if car.spec then
                t_car:set_text(string.format('Car #%d: %s — %s', car.index, car.spec.name, car.spec.boon))
                t_car:set_text_color(C.UI_colors.increase)
            else
                t_car:set_text(string.format('Car #%d: Mixed Carriage (%d zoned buildings; 3+ matching to specialize)',
                    car.index, car.total_buildings))
            end
            c_list:add_children(t_car)
        end

        local snap = runway.compute_snapshot()
        local t_run_hdr = SA_UI.h3()
        t_run_hdr:set_text(LI.directory_runway_title)
        c_list:add_children(t_run_hdr)

        local function add_line(text, color)
            local t = SA_UI.text_long()
            t:set_text(text)
            if color then t:set_text_color(color) end
            c_list:add_children(t)
        end

        local warn_col = {love.math.colorFromBytes(240, 140, 130)}
        local ok_col = C.UI_colors.increase
        add_line(string.format(LI.directory_runway_water, snap.water, snap.water_days),
            snap.water_days < 1.5 and warn_col or ok_col)
        add_line(string.format(LI.directory_runway_food, snap.food, snap.food_days),
            snap.food_days < 1.5 and warn_col or ok_col)
        add_line(string.format(LI.directory_runway_fuel, snap.fuel_cycles, snap.coal, snap.logs, snap.dirty_water),
            (snap.engine_count > 0 and snap.fuel_cycles < 2) and warn_col or ok_col)
        add_line(string.format(LI.directory_runway_coins, snap.coins, snap.population))

        local active = contracts.get_active()
        local t_chdr = SA_UI.h3()
        t_chdr:set_text(string.format(LI.contracts_active_title, #active, 3))
        c_list:add_children(t_chdr)
        if #active == 0 then
            add_line(LI.contracts_none)
        else
            for _, c in ipairs(active) do
                local stock = trade.get_warehouse_stock(c.resource)
                add_line(string.format(LI.contract_active_line,
                    c.amount, resource_text.get_name(c.resource), c.city_name,
                    stock, c.amount, c.reward_coins, c.reward_rep),
                    stock >= c.amount and ok_col or nil)
            end
        end
    elseif current_tab == 'governance' then
        governance.check_titles()
        local ok_col = C.UI_colors.increase
        local warn_col = C.game_colors.warning
        local bad_col = {love.math.colorFromBytes(240, 140, 130)}

        -- -1. Founding Charter / Rail Baron Origin
        local t_orig = SA_UI.h3()
        t_orig:set_text(LI.gov_origin_title)
        c_list:add_children(t_orig)
        local chosen_origin = origins.get_selected()
        if chosen_origin then
            local t_oc = SA_UI.text_long()
            t_oc:set_text(string.format('[CHARTER SIGNED] %s — %s', chosen_origin.name, chosen_origin.summary))
            t_oc:set_text_color(warn_col)
            c_list:add_children(t_oc)
        elseif origins.can_choose() then
            for _, o in ipairs(origins.ORIGINS) do
                local b_o = SA_UI.small_button()
                b_o:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
                b_o:set_text(string.format('Sign %s — %s', o.name, o.summary), nil, 'left')
                local oid = o.id
                b_o:add_event('released', function()
                    local ok, err = origins.select_origin(oid)
                    if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                    M.refresh()
                end)
                c_list:add_children(b_o)
            end
        else
            local t_on = SA_UI.text_long()
            t_on:set_text(LI.gov_origin_closed)
            c_list:add_children(t_on)
        end

        -- 0. Imperial Standing & Spendable Favors
        local t_stand = SA_UI.h3()
        t_stand:set_text(LI.gov_standing_title)
        c_list:add_children(t_stand)
        local rep = reputation.get_reputation()
        local tier = reputation.get_tier(rep)
        local next_tier = reputation.get_next_tier(rep)
        local next_txt = next_tier
            and string.format(' | Next: %s at %d rep', next_tier.name, next_tier.min_rep)
            or ' | Highest Imperial Rank'
        local t_tier = SA_UI.text_long()
        t_tier:set_text(string.format('%s (%d Emperor rep)%s\n%s',
            tier.name, rep, next_txt, tier.summary))
        if tier.id == 'outlaw' then
            t_tier:set_text_color(bad_col)
        elseif tier.id == 'viceroy' then
            t_tier:set_text_color(warn_col)
        elseif tier.id ~= 'neutral' then
            t_tier:set_text_color(ok_col)
        end
        c_list:add_children(t_tier)

        local t_fav = SA_UI.h3()
        t_fav:set_text(LI.gov_favors_title)
        c_list:add_children(t_fav)
        for _, fav in ipairs(reputation.FAVORS) do
            local cd = fav.id ~= 'imperial_pardon' and reputation.get_favor_cooldown_hours(fav.id) or 0
            local btn = SA_UI.small_button()
            btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            local cd_tag = cd > 0 and string.format('[COOLDOWN %dh] ', cd) or ''
            local extra_hint = ''
            if fav.id == 'imperial_pardon' and not fav.can_use() and rep < 0 then
                local wh_coins = trade.get_total_coins()
                if wh_coins < 500 then
                    extra_hint = string.format(' (Warehouse coins: %d/500)', wh_coins)
                end
            end
            btn:set_text(string.format('%s%s — %s%s', cd_tag, fav.name, fav.desc, extra_hint), nil, 'left')
            btn:disable(cd > 0 or not fav.can_use())
            local fid = fav.id
            btn:add_event('released', function()
                local ok, err = reputation.use_favor(fid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(btn)
        end

        -- 0.5. Political Factions & Civic Approval
        local t_fac = SA_UI.h3()
        t_fac:set_text(LI.gov_factions_title)
        c_list:add_children(t_fac)
        local all_fac = factions.compute_all()
        for _, fid in ipairs({'industrialists', 'merchants', 'commons'}) do
            local f = all_fac[fid]
            local status_txt = f.status == 'loyal' and ('LOYAL: ' .. f.boon)
                or (f.status == 'discontent' and ('DISCONTENT: ' .. f.penalty) or 'Neutral (70%+ for Boon)')
            local t_f = SA_UI.text_long()
            t_f:set_text(string.format('%s: %d%% [%s]', f.name, f.approval, status_txt))
            if f.status == 'loyal' then
                t_f:set_text_color(ok_col)
            elseif f.status == 'discontent' then
                t_f:set_text_color(bad_col)
            end
            c_list:add_children(t_f)

            local b_app = SA_UI.small_button()
            b_app:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            local app_tag = f.on_cooldown and '[ACTIVE] ' or ''
            b_app:set_text(string.format('%s%s — %s', app_tag, f.action_name, f.action_desc), nil, 'left')
            b_app:disable(f.on_cooldown or trade.get_total_coins() < f.action_cost)
            local target_fid = fid
            b_app:add_event('released', function()
                local ok, err = factions.appease(target_fid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(b_app)
        end

        -- 1. Multi-Species Civic Harmony
        local t_harm = SA_UI.h3()
        t_harm:set_text(LI.gov_harmony_title)
        c_list:add_children(t_harm)
        local harmony = governance.compute_harmony()
        for _, race in ipairs({'human', 'elf', 'orc'}) do
            local h = harmony[race]
            local t = SA_UI.text_long()
            local status = h.thriving and LI.gov_thriving or LI.gov_developing
            t:set_text(string.format('%s: %d%% [%s] — %s', h.label, h.score, status, h.boon))
            t:set_text_color(h.thriving and ok_col or C.UI_colors.text)
            c_list:add_children(t)
        end

        -- 2. Imperial Rail Edicts (up to 2 active, or 3 at Grand Viceroy)
        local t_ed = SA_UI.h3()
        t_ed:set_text(string.format(LI.gov_edicts_title, governance.get_active_edict_count(), governance.get_max_active_edicts()))
        c_list:add_children(t_ed)
        for _, e in ipairs(governance.EDICTS) do
            local active = governance.is_edict_active(e.id)
            local btn = SA_UI.small_button()
            btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            btn:set_selectable(true)
            btn:select(active)
            btn:set_text(string.format('%s %s — %s', active and '[ACTIVE]' or '[OFF]', e.name, e.desc), nil, 'left')
            if active then btn:set_text_color(ok_col) end
            local eid = e.id
            btn:add_event('released', function()
                local ok, res = governance.toggle_edict(eid)
                if not ok then NOTIFY.new(LI[res] or tostring(res), 'error') end
                M.refresh()
            end)
            c_list:add_children(btn)
        end

        -- 2.5. Emergency Protocols (Timed 24h Crisis Measures)
        local t_prot = SA_UI.h3()
        t_prot:set_text(LI.gov_protocols_title)
        c_list:add_children(t_prot)
        for _, pr in ipairs(protocols.PROTOCOLS) do
            local active = protocols.is_active(pr.id)
            local cd = protocols.get_cooldown_hours(pr.id)
            local rem = protocols.get_remaining_hours(pr.id)
            local tag = active and string.format('[ACTIVE %dh]', rem)
                or (cd > 0 and string.format('[COOLDOWN %dh]', cd) or '[READY]')
            local btn = SA_UI.small_button()
            btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            btn:set_text(string.format('%s %s — %s', tag, pr.name, pr.desc), nil, 'left')
            btn:disable(active or cd > 0)
            if active then btn:set_text_color(warn_col) end
            local pid = pr.id
            btn:add_event('released', function()
                local ok, err = protocols.activate(pid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(btn)
        end

        -- 3. Mayor's Titles & Milestones
        local t_tit = SA_UI.h3()
        t_tit:set_text(string.format(LI.gov_titles_title, governance.get_unlocked_title_count(), #governance.TITLES))
        c_list:add_children(t_tit)
        for _, title in ipairs(governance.TITLES) do
            local earned = governance.is_title_unlocked(title.id)
            local t = SA_UI.text_long()
            t:set_text(string.format('%s %s — %s (%s)',
                earned and '[EARNED]' or '[LOCKED]', title.name, title.goal, title.reward_text))
            t:set_text_color(earned and warn_col or C.UI_colors.text)
            c_list:add_children(t)
        end
    elseif current_tab == 'empire' then
        local ok_col = C.UI_colors.increase
        local warn_col = C.game_colors.warning

        -- 1. Civic Taxation & Depot Tribute
        local t_tax = SA_UI.h3()
        t_tax:set_text(LI.empire_tax_title)
        c_list:add_children(t_tax)

        local trib_coins, trib_coal, stipend, trib_parts, trib_gears, trib_rep = empire.estimate_daily_tribute()
        local extra_txt = ''
        if (trib_parts or 0) > 0 then extra_txt = extra_txt .. string.format(', +%d parts', trib_parts) end
        if (trib_gears or 0) > 0 then extra_txt = extra_txt .. string.format(', +%d gears', trib_gears) end
        if (trib_rep or 0) > 0 then extra_txt = extra_txt .. string.format(', +%d rep', trib_rep) end
        if (stipend or 0) > 0 then extra_txt = extra_txt .. string.format(' | Stipend: +%dc/day', stipend) end
        local t_rev = SA_UI.text_long()
        t_rev:set_text(string.format(LI.empire_revenue_summary,
            empire.estimate_daily_tax(), empire.get_tax_multiplier() * 100,
            empire.count_depots(), trib_coins, trib_coal) .. extra_txt)
        t_rev:set_text_color(ok_col)
        c_list:add_children(t_rev)

        -- Imperial Passenger Express Charter toggle
        local _, _, _, _, _, dcount, tier_sum = charters.get_network_daily_totals()
        local exp_on = charters.is_express_enabled()
        local b_exp = SA_UI.small_button()
        b_exp:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
        b_exp:set_selectable(true)
        b_exp:select(exp_on)
        b_exp:set_text(string.format(LI.empire_express_btn,
            exp_on and 'ACTIVE' or 'OFF', 45 * tier_sum, dcount), nil, 'left')
        if exp_on then b_exp:set_text_color(ok_col) end
        b_exp:add_event('released', function()
            local ok, res = charters.toggle_express()
            if not ok then NOTIFY.new(LI[res] or tostring(res), 'error') end
            M.refresh()
        end)
        c_list:add_children(b_exp)

        local cur_tier = empire.get_tax_tier()
        local c_tax_row = SA_UI.zero()
        c_tax_row:set_behaviour('h', nil, C.element_gap)
        for _, tier in ipairs(empire.TAX_TIERS) do
            local b_tier = SA_UI.small_button()
            b_tier:set_selectable(true)
            b_tier:select(cur_tier.id == tier.id)
            b_tier:set_text(tier.label)
            local tid = tier.id
            b_tier:add_event('released', function()
                local ok, err = empire.set_tax_tier(tid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_tax_row:add_children(b_tier)
        end
        c_list:add_children(c_tax_row)

        -- 2. Off-Map Rail Scouting Expeditions
        local active_exp = empire.get_active_expeditions()
        local t_exp = SA_UI.h3()
        t_exp:set_text(string.format(LI.empire_expeditions_title, #active_exp, empire.MAX_ACTIVE_EXPEDITIONS))
        c_list:add_children(t_exp)

        for _, exp in ipairs(active_exp) do
            local hrs = math.max(0, math.ceil(((exp.return_at or 0) - (S.game_time or 0)) / 60))
            local t_a = SA_UI.text_long()
            t_a:set_text(string.format('[IN FIELD] %s — returns in ~%dh', exp.name, hrs))
            t_a:set_text_color(warn_col)
            c_list:add_children(t_a)
        end
        for _, def in ipairs(empire.EXPEDITIONS) do
            local eff_cost = empire.get_expedition_cost(def)
            local btn = SA_UI.small_button()
            btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            btn:set_text(string.format('Dispatch %s [%dc] (%s)', def.name, eff_cost, def.desc), nil, 'left')
            btn:disable(#active_exp >= empire.MAX_ACTIVE_EXPEDITIONS)
            local eid = def.id
            btn:add_event('released', function()
                local ok, err = empire.launch_expedition(eid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(btn)
        end

        -- 3. Imperial Chronicle
        local t_chr = SA_UI.h3()
        t_chr:set_text(LI.empire_chronicle_title)
        c_list:add_children(t_chr)
        local entries = empire.get_chronicle()
        if #entries == 0 then
            local t_empty = SA_UI.text_long()
            t_empty:set_text(LI.empire_chronicle_empty)
            c_list:add_children(t_empty)
        else
            for i = 1, math.min(12, #entries) do
                local t_e = SA_UI.text_long()
                t_e:set_text(string.format('%s — %s', entries[i].time, entries[i].text))
                c_list:add_children(t_e)
            end
        end
    elseif current_tab == 'endgame' then
        local ok_col = C.UI_colors.increase
        local warn_col = C.game_colors.warning

        -- 1. Endgame Tech Powerups
        local t_pwr = SA_UI.h3()
        t_pwr:set_text(LI.endgame_power_title)
        c_list:add_children(t_pwr)
        local t_stat = SA_UI.text_long()
        t_stat:set_text(string.format(LI.endgame_power_status,
            wonder.is_electrified() and 'ONLINE (+30% prod/res, +15% power)' or 'OFFLINE (build Dynamo)',
            wonder.has_automatons() and 'ACTIVE (+25% prod)' or 'INACTIVE (build Automaton Foundry)',
            wonder.is_golden_age() and ('GOLDEN AGE — Prestige Rank ' .. tostring(wonder.get_prestige_rank())) or 'Not yet ascended'))
        t_stat:set_text_color(wonder.is_golden_age() and warn_col or ok_col)
        c_list:add_children(t_stat)

        -- 2. The Imperial Sovereign Wonder (5 stages + Infinite Prestige)
        local stage = wonder.get_wonder_stage()
        local t_whdr = SA_UI.h3()
        t_whdr:set_text(string.format(LI.endgame_wonder_title, stage, #wonder.WONDER_STAGES))
        c_list:add_children(t_whdr)

        local next_def = wonder.get_next_wonder_stage()
        if next_def then
            local parts = {}
            if next_def.research_required then
                local ok_rt, rtext = pcall(require, 'UI.research.content_text')
                local rname = (ok_rt and rtext and rtext.get_name and rtext.get_name(next_def.research_required)) or next_def.research_required
                local ok_r, rmod = pcall(require, 'build.uniq.research')
                local unlocked = ok_r and rmod and rmod.is_unlocked and rmod.is_unlocked(next_def.research_required)
                parts[#parts + 1] = string.format('Research: %s%s', tostring(rname), unlocked and ' [OK]' or ' [REQUIRED]')
            end
            if next_def.coins then parts[#parts + 1] = tostring(next_def.coins) .. ' coins' end
            if next_def.depots_required then parts[#parts + 1] = tostring(next_def.depots_required) .. ' Rail Depots' end
            for res, amt in pairs(next_def.resources or {}) do
                parts[#parts + 1] = string.format('%d %s (%d)', amt, resource_text.get_name(res), trade.get_warehouse_stock(res))
            end
            local t_next = SA_UI.text_long()
            t_next:set_text(string.format('%s\nCost: %s\nReward: %s',
                next_def.name, table.concat(parts, ', '), next_def.reward_text))
            c_list:add_children(t_next)

            local can_adv = wonder.can_advance_wonder()
            local b_adv = SA_UI.small_button()
            b_adv:set_text(LI.endgame_wonder_build)
            b_adv:disable(not can_adv)
            b_adv:add_event('released', function()
                local ok, err = wonder.advance_wonder()
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(b_adv)
        else
            local cost = wonder.get_next_prestige_cost()
            local t_ga = SA_UI.text_long()
            t_ga:set_text(string.format(LI.endgame_prestige_line,
                wonder.get_prestige_rank() + 1, cost.coins, cost.iron_parts, cost.gears))
            t_ga:set_text_color(warn_col)
            c_list:add_children(t_ga)

            local can_pre = trade.get_total_coins() >= cost.coins
                and trade.get_warehouse_stock('iron_parts') >= cost.iron_parts
                and trade.get_warehouse_stock('gears') >= cost.gears
            local b_pre = SA_UI.small_button()
            b_pre:set_text(string.format(LI.endgame_prestige_btn, wonder.get_prestige_rank() + 1))
            b_pre:disable(not can_pre)
            b_pre:add_event('released', function()
                local ok, err = wonder.advance_prestige()
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(b_pre)
        end

        -- 3. Continental Crises
        local t_cr = SA_UI.h3()
        t_cr:set_text(LI.endgame_crises_title)
        c_list:add_children(t_cr)
        local active_cr = wonder.get_active_crisis and wonder.get_active_crisis() or nil
        if active_cr then
            local t_acr = SA_UI.text_long()
            t_acr:set_text(string.format('[URGENT — %d DAYS LEFT] %s is pressuring the continent! Resolve now for +25%% Hero Bonus.',
                wonder.get_active_crisis_days_left(), active_cr.name))
            t_acr:set_text_color(bad_col)
            c_list:add_children(t_acr)
        end
        for _, cr in ipairs(wonder.CRISES) do
            local done = wonder.is_crisis_completed(cr.id)
            local is_urgent = active_cr and active_cr.id == cr.id
            local tag = done and '[RESOLVED]' or (is_urgent and string.format('[URGENT %dd +25%%]', wonder.get_active_crisis_days_left()) or '[OPEN]')
            local btn = SA_UI.small_button()
            btn:set_size(panel_w - C.panel_padding * 2 - 12, nil, panel_w - C.panel_padding * 2 - 12, nil)
            btn:set_text(string.format('%s %s — %s (+%dc, +%d rep)',
                tag, cr.name, cr.desc, cr.reward_coins or 0, cr.reward_rep or 0), nil, 'left')
            btn:disable(done or not wonder.can_resolve_crisis(cr.id))
            if done then btn:set_text_color(ok_col) elseif is_urgent then btn:set_text_color(warn_col) end
            local cid = cr.id
            btn:add_event('released', function()
                local ok, err = wonder.resolve_crisis(cid)
                if not ok then NOTIFY.new(LI[err] or tostring(err), 'error') end
                M.refresh()
            end)
            c_list:add_children(btn)
        end
    end
    c_panel:update()
end

b_tab_blocked:add_event('released', function() current_tab = 'blocked'; M.refresh() end)
b_tab_buildings:add_event('released', function() current_tab = 'buildings'; M.refresh() end)
b_tab_citizens:add_event('released', function() current_tab = 'citizens'; M.refresh() end)
b_tab_logistics:add_event('released', function() current_tab = 'logistics'; M.refresh() end)
b_tab_governance:add_event('released', function() current_tab = 'governance'; M.refresh() end)
b_tab_empire:add_event('released', function() current_tab = 'empire'; M.refresh() end)
b_tab_endgame:add_event('released', function() current_tab = 'endgame'; M.refresh() end)
b_citizen_filter:add_event('released', function() citizen_issues_only = not citizen_issues_only; M.refresh() end)

function M.is_open()
    return not c_panel.hidden
end

function M.show(tab)
    if tab then current_tab = tab end
    -- Clamp scrollable list height dynamically to the current viewport so the
    -- header & Close button never clip off-screen at smaller windowed resolutions or high UI scale.
    if love and love.graphics and love.graphics.getHeight then
        local scale = (C and tonumber(C.runtime_UIscale)) or (SETTINGS and tonumber(SETTINGS.UIscale)) or 1
        if scale <= 0 then scale = 1 end
        local chrome_h = math.floor(180 * scale)
        local avail_h = math.floor(love.graphics.getHeight() - chrome_h)
        local min_h = math.min(list_h, math.max(120, math.floor(140 * scale)))
        local clamped_h = math.max(min_h, math.min(list_h, avail_h))
        c_list:set_scrolling(clamped_h)
    end
    c_panel:hide(false)
    M.refresh()
end

function M.hide()
    c_panel:hide(true)
end

function M.toggle()
    if M.is_open() then
        M.hide()
    else
        M.show()
    end
end

function M.refresh_locale()
    t_title:set_text(LI.directory_title)
    if M.is_open() then M.refresh() end
end

return M
