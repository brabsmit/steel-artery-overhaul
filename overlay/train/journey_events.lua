-- Rail Journey Events: mid-trip encounters while the train is driving
-- between cities. Triggers every 12-20 km of travel with 2-3 choices
-- that affect resources, coins, citizens, research, or reputation.
local M = {}

local trade = require 'train.trade'
local warehouse = require 'build.uniq.warehouse'

local MIN_INTERVAL_KM = 12
local MAX_INTERVAL_KM = 20

local function ensure_state()
    S.journey_events = S.journey_events or {
        next_trigger_km = MIN_INTERVAL_KM,
        seen = {},
        active = nil,
        completed_count = 0,
    }
    S.journey_events.seen = S.journey_events.seen or {}
    return S.journey_events
end

local function find_drop_tile()
    return require('train.delivery').find_safe_drop_tile()
end

local function grant_resource(resource, amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return 0 end
    local delivery = require 'train.delivery'
    if resource == 'coins' then
        local c, d = delivery.deliver_coins(amount, 'journey_event')
        return c + d
    end
    local s, d = delivery.deliver_goods(resource, amount, 'journey_event')
    return s + d
end

local function spawn_citizens(count)
    local AGENTS = require 'agents.AGENTS'
    local races = {'human', 'elf', 'orc'}
    local tx, ty = find_drop_tile()
    local spawned = 0
    for i = 1, count do
        local race = races[((math.floor(S.game_time or 0) + i) % #races) + 1]
        local proto = AGENTS.get_prototype(race)
        if proto and AGENTS.create(proto, tx, ty) then
            spawned = spawned + 1
        end
    end
    return spawned
end

local function add_reputation(amount)
    S.reputation = S.reputation or {}
    S.reputation.imperor = (S.reputation.imperor or 0) + amount
end

local EVENTS = {
    {
        id = 'abandoned_railcar',
        title = 'Derelict Imperial Freight Car',
        body = 'A rusted freight car sits on a forgotten siding ahead. Its crates are weathered, but metal and coal inside are still usable.',
        choices = {
            {
                id = 'salvage',
                label = 'Salvage supplies (+60 iron parts, +60 plates, +40 coal)',
                apply = function()
                    grant_resource('iron_parts', 60)
                    grant_resource('iron_plates', 60)
                    grant_resource('coal', 40)
                    return 'Salvaged 60 iron parts, 60 iron plates, and 40 coal from the derelict car.'
                end,
            },
            {
                id = 'strip_coins',
                label = 'Recover the paymaster strongbox (+350 coins)',
                apply = function()
                    grant_resource('coins', 350)
                    return 'Recovered 350 coins from the derelict strongbox.'
                end,
            },
            {
                id = 'report',
                label = 'Log the wreck for the Empire (+15 Emperor rep)',
                apply = function()
                    add_reputation(15)
                    return 'Imperial dispatch appreciates the rail report (+15 reputation).'
                end,
            },
        },
    },
    {
        id = 'stranded_travelers',
        title = 'Stranded Rail Refugees',
        body = 'A small group of weary travelers waves lanterns beside the track, hoping for passage aboard your moving city.',
        choices = {
            {
                id = 'welcome',
                label = 'Welcome 2 passengers aboard (+2 citizens, +20 rep)',
                apply = function()
                    local n = spawn_citizens(2)
                    add_reputation(20)
                    return string.format('Welcomed %d new passengers aboard (+20 reputation).', n)
                end,
            },
            {
                id = 'aid',
                label = 'Donate 40 water to their camp (+30 Emperor rep)',
                can_pick = function()
                    return trade.get_warehouse_stock('water') >= 40
                end,
                apply = function()
                    trade.debit_warehouse_stock('water', 40)
                    add_reputation(30)
                    return 'Shared 40 clean water with the travelers (+30 reputation).'
                end,
            },
            {
                id = 'pass',
                label = 'Keep moving',
                apply = function()
                    return 'The train rolls on without stopping.'
                end,
            },
        },
    },
    {
        id = 'wandering_merchant',
        title = 'Railside Caravan',
        body = 'A traveling caravan has flagged down your locomotive with surplus industrial supplies at steep roadside discounts.',
        choices = {
            {
                id = 'buy_parts',
                label = 'Buy 80 iron parts for 320 coins',
                can_pick = function() return trade.get_total_coins() >= 320 end,
                apply = function()
                    trade.debit_coins(320)
                    grant_resource('iron_parts', 80)
                    return 'Purchased 80 iron parts from the caravan for 320 coins.'
                end,
            },
            {
                id = 'buy_coal',
                label = 'Buy 120 coal for 140 coins',
                can_pick = function() return trade.get_total_coins() >= 140 end,
                apply = function()
                    trade.debit_coins(140)
                    grant_resource('coal', 120)
                    return 'Loaded 120 coal from the caravan for 140 coins.'
                end,
            },
            {
                id = 'decline',
                label = 'Wave them off and continue',
                apply = function()
                    return 'Declined the caravan offer and stayed on schedule.'
                end,
            },
        },
    },
    {
        id = 'imperial_inspection',
        title = 'Imperial Track Inspector',
        body = 'An Imperial courier rail-bike pulls alongside demanding a brief cleanliness and readiness inspection.',
        choices = {
            {
                id = 'inspect',
                label = 'Open the train for inspection (clean train: +40 rep & +250 coins)',
                apply = function()
                    if (S.dirt_count or 0) <= 10 then
                        add_reputation(40)
                        grant_resource('coins', 250)
                        return 'The inspector praised your spotless train! (+40 rep, +250 coins).'
                    else
                        add_reputation(-15)
                        return 'The inspector frowned at the clutter aboard (-15 reputation).'
                    end
                end,
            },
            {
                id = 'gratuity',
                label = 'Offer a discreet 150-coin gratuity (+25 rep)',
                can_pick = function() return trade.get_total_coins() >= 150 end,
                apply = function()
                    trade.debit_coins(150)
                    add_reputation(25)
                    return 'The inspector signed off enthusiastically (+25 reputation).'
                end,
            },
            {
                id = 'refuse',
                label = 'Refuse boarding (-20 rep)',
                apply = function()
                    add_reputation(-20)
                    return 'Refused the inspector (-20 reputation).'
                end,
            },
        },
    },
    {
        id = 'coal_seam',
        title = 'Exposed Coal Outcrop',
        body = 'A landslide beside the embankment has exposed a rich vein of coal right next to the rails.',
        choices = {
            {
                id = 'mine',
                label = 'Load coal into the bunkers (+120 coal)',
                apply = function()
                    grant_resource('coal', 120)
                    return 'Crews shoveled 120 coal aboard from the embankment.'
                end,
            },
            {
                id = 'survey',
                label = 'Have scholars survey the strata (+1 research point)',
                apply = function()
                    require('train.delivery').grant_research_points(1)
                    return 'Your scholars gained +1 research point studying the formation.'
                end,
            },
            {
                id = 'continue',
                label = 'Maintain full speed',
                apply = function()
                    return 'Kept full steam ahead.'
                end,
            },
        },
    },
    {
        id = 'traveling_artisans',
        title = 'Guild Artisans Seeking Passage',
        body = 'Skilled clockwork artisans offer their craft in exchange for passage or a modest commission.',
        choices = {
            {
                id = 'hire',
                label = 'Hire an artisan aboard (150 coins -> +1 citizen, +1 research pt)',
                can_pick = function() return trade.get_total_coins() >= 150 end,
                apply = function()
                    trade.debit_coins(150)
                    spawn_citizens(1)
                    require('train.delivery').grant_research_points(1)
                    return 'Hired a guild artisan (+1 citizen, +1 research point).'
                end,
            },
            {
                id = 'commission',
                label = 'Commission precision gears (200 coins -> +40 gears)',
                can_pick = function() return trade.get_total_coins() >= 200 end,
                apply = function()
                    trade.debit_coins(200)
                    grant_resource('gears', 40)
                    return 'Commissioned 40 precision gears for 200 coins.'
                end,
            },
            {
                id = 'decline',
                label = 'Wish them well',
                apply = function()
                    return 'Parted ways amicably.'
                end,
            },
        },
    },
    {
        id = 'track_obstruction',
        title = 'Fallen Timber Across the Rails',
        body = 'Storm-felled trunks lie across the track ahead—an obstacle, or free lumber for the taking.',
        choices = {
            {
                id = 'haul_logs',
                label = 'Cut and haul the timber aboard (+160 logs)',
                apply = function()
                    grant_resource('logs', 160)
                    return 'Cleared the line and hauled 160 logs aboard.'
                end,
            },
            {
                id = 'reinforce',
                label = 'Spend 20 iron parts to clear fast (+20 Emperor rep)',
                can_pick = function() return trade.get_warehouse_stock('iron_parts') >= 20 end,
                apply = function()
                    trade.debit_warehouse_stock('iron_parts', 20)
                    add_reputation(20)
                    return 'Cleared the imperial rail corridor in record time (+20 reputation).'
                end,
            },
            {
                id = 'slow',
                label = 'Push through carefully (no cost)',
                apply = function()
                    return 'Carefully nudged the timber clear and continued on.'
                end,
            },
        },
    },
    {
        id = 'desert_oasis',
        regions = {desert = true, canyon = true},
        title = 'Desert Springs Oasis',
        body = 'A shimmering artesian spring bubbles beside the dry railbed. Your water tenders could top off the tanks before moving on.',
        choices = {
            {
                id = 'pump_water',
                label = 'Pump fresh spring water (+180 clean water)',
                apply = function()
                    grant_resource('water', 180)
                    return 'Filled the tanks with 180 fresh spring water from the oasis.'
                end,
            },
            {
                id = 'gather_fruits',
                label = 'Harvest date palms (+90 fruits, +80 water)',
                apply = function()
                    grant_resource('fruits', 90)
                    grant_resource('water', 80)
                    return 'Harvested 90 fruits and 80 clean water from the oasis.'
                end,
            },
            {
                id = 'keep_moving',
                label = 'Stay on schedule',
                apply = function() return 'Left the oasis behind to stay on time.' end,
            },
        },
    },
    {
        id = 'frozen_switches',
        regions = {ice_desert = true},
        title = 'Ice-Locked Rail Switches',
        body = 'Heavy frost has frozen a junction ahead. Crews can melt it free with steam and coal, or salvage brass relays from the signal box.',
        choices = {
            {
                id = 'thaw',
                label = 'Burn 30 coal to thaw the junction cleanly (+25 Emperor rep)',
                can_pick = function() return trade.get_warehouse_stock('coal') >= 30 end,
                apply = function()
                    trade.debit_warehouse_stock('coal', 30)
                    add_reputation(25)
                    return 'Thawed the imperial junction cleanly (+25 reputation).'
                end,
            },
            {
                id = 'salvage_signal',
                label = 'Salvage copper parts from the abandoned signal box (+50 copper parts)',
                apply = function()
                    grant_resource('copper_parts', 50)
                    return 'Salvaged 50 copper parts from the frozen signal box.'
                end,
            },
            {
                id = 'crawl',
                label = 'Creep over the switch slowly',
                apply = function() return 'Navigated the frozen switch without incident.' end,
            },
        },
    },
    {
        id = 'jungle_botanists',
        regions = {jungle = true, swamp = true},
        title = 'Rare Botanical Expedition',
        body = 'Imperial botanists camped along the canopy line offer exotic herbs and rare timber in exchange for supplies or passage.',
        choices = {
            {
                id = 'trade_supplies',
                label = 'Trade 30 iron parts for 90 herbs & +1 research point',
                can_pick = function() return trade.get_warehouse_stock('iron_parts') >= 30 end,
                apply = function()
                    trade.debit_warehouse_stock('iron_parts', 30)
                    grant_resource('herbs', 90)
                    require('train.delivery').grant_research_points(1)
                    return 'Traded iron parts for 90 herbs and +1 research point.'
                end,
            },
            {
                id = 'take_timber',
                label = 'Accept gift of cleared hardwood (+120 planks)',
                apply = function()
                    grant_resource('planks', 120)
                    return 'Loaded 120 seasoned planks gifted by the expedition.'
                end,
            },
            {
                id = 'wave',
                label = 'Salute and roll on',
                apply = function() return 'Exchanged signals and continued down the line.' end,
            },
        },
    },
    {
        id = 'coastal_cache',
        regions = {coast = true, meadows = true},
        title = 'Smuggler\'s Trackside Cache',
        body = 'Scouts spot waterproofed crates tucked beneath an old coastal trestle—fine fabrics, spirits, and minted coins.',
        choices = {
            {
                id = 'claim_goods',
                label = 'Claim the contraband (+50 fabrics, +40 alcohol)',
                apply = function()
                    grant_resource('fabrics', 50)
                    grant_resource('alcohol', 40)
                    return 'Hauled 50 fabrics and 40 alcohol aboard from the trackside cache.'
                end,
            },
            {
                id = 'turn_in',
                label = 'Report contraband to Imperial authorities (+35 rep, +200 coins)',
                apply = function()
                    add_reputation(35)
                    grant_resource('coins', 200)
                    return 'Turned in the smuggler cache (+35 reputation, +200 coins bounty).'
                end,
            },
            {
                id = 'ignore',
                label = 'Leave it untouched',
                apply = function() return 'Left the suspicious crates alone.' end,
            },
        },
    },
    {
        id = 'bridge_toll',
        title = 'Imperial Bridge Viaduct Toll',
        body = 'A fortified viaduct garrison requests a modest maintenance contribution from passing rail cities.',
        choices = {
            {
                id = 'pay_toll',
                label = 'Contribute 120 coins to bridge upkeep (+30 Emperor rep)',
                can_pick = function() return trade.get_total_coins() >= 120 end,
                apply = function()
                    trade.debit_coins(120)
                    add_reputation(30)
                    return 'Funded the viaduct garrison (+30 Emperor reputation).'
                end,
            },
            {
                id = 'donate_plates',
                label = 'Donate 40 iron plates for repairs (+35 Emperor rep)',
                can_pick = function() return trade.get_warehouse_stock('iron_plates') >= 40 end,
                apply = function()
                    trade.debit_warehouse_stock('iron_plates', 40)
                    add_reputation(35)
                    return 'Supplied 40 iron plates for viaduct repairs (+35 reputation).'
                end,
            },
            {
                id = 'charter',
                label = 'Cite your Imperial Mayor charter (free passage)',
                apply = function() return 'Invoked your Imperial charter and crossed without charge.' end,
            },
        },
    },
    {
        id = 'wandering_grandmaster',
        title = 'Wandering Guild Grandmaster',
        body = 'A celebrated veteran artisan stands beside a lantern post, seeking passage aboard a worthy rail-city. Recruiting them requires a modest stipend, or you can commission a single workshop lecture.',
        choices = {
            {
                id = 'recruit_master',
                label = 'Recruit the Master Artisan (300 coins -> +1 citizen with 400 XP)',
                can_pick = function() return trade.get_total_coins() >= 300 end,
                apply = function()
                    trade.debit_coins(300)
                    local AGENTS = require 'agents.AGENTS'
                    local vet = require 'agents.veterancy'
                    local tx, ty = find_drop_tile()
                    local proto = AGENTS.get_prototype('human')
                    local a = proto and AGENTS.create(proto, tx, ty)
                    if a then vet.award_xp(a, 400) end
                    return 'Welcomed a Master Artisan (400 XP) aboard your train!'
                end,
            },
            {
                id = 'guild_lecture',
                label = 'Host a deck-wide masterclass (+60 XP to every citizen aboard)',
                apply = function()
                    local vet = require 'agents.veterancy'
                    for _, a in pairs(S and S.agents or {}) do
                        if a and a.activity_state ~= 'dead' then vet.award_xp(a, 60) end
                    end
                    return 'The Grandmaster mentored your entire crew (+60 XP to all citizens)!'
                end,
            },
        },
    },
    {
        id = 'syndicate_market_tip',
        title = 'Syndicate Telegraph Intercept',
        body = 'A Merchant Syndicate courier offers coded dispatches predicting a continental shortage of either ironwork or coal — or you can sell the dispatch back to Imperial authorities.',
        choices = {
            {
                id = 'iron_wave',
                label = 'Position for an Ironworks Boom (triggers Ironworks Boom wave + 40 iron parts)',
                apply = function()
                    local mkt = require 'train.market'
                    mkt.set_wave('iron_boom')
                    grant_resource('iron_parts', 40)
                    return 'Acted on the dispatch: Ironworks Boom wave active (+40 iron parts).'
                end,
            },
            {
                id = 'coal_wave',
                label = 'Corner the Coal Shortage (triggers Coal Shortage wave + 80 coal)',
                apply = function()
                    local mkt = require 'train.market'
                    mkt.set_wave('coal_shortage')
                    grant_resource('coal', 80)
                    return 'Acted on the dispatch: Continental Coal Shortage active (+80 coal).'
                end,
            },
            {
                id = 'report_tip',
                label = 'Turn the dispatch over to the Crown (+35 Emperor rep & +200 coins)',
                apply = function()
                    add_reputation(35)
                    grant_resource('coins', 200)
                    return 'Handed over the illicit telegraph (+35 Emperor reputation, +200 coins).'
                end,
            },
        },
    },
    {
        id = 'imperial_tax_auditor',
        title = 'Imperial Exchequer Audit',
        body = 'An Imperial auditor boards with brass scales and ledgers, inspecting your rail-state\'s coin reserves and tax rolls.',
        choices = {
            {
                id = 'open_books',
                label = 'Open the ledgers proudly (+30 Emperor rep & +1 Research Point)',
                apply = function()
                    add_reputation(30)
                    require('train.delivery').grant_research_points(1)
                    return 'Passed the Imperial audit with honors (+30 rep, +1 research point).'
                end,
            },
            {
                id = 'lavish_banquet',
                label = 'Host a Grand Banquet (200 coins -> +60 Emperor rep & +10 crew happiness)',
                can_pick = function() return trade.get_total_coins() >= 200 end,
                apply = function()
                    trade.debit_coins(200)
                    add_reputation(60)
                    local nps = require 'agents.needs_properties_statuses'
                    for _, a in pairs(S and S.agents or {}) do
                        if a and a.activity_state ~= 'dead' then nps.instant_need_change(a, 'happiness', 10) end
                    end
                    return 'The Exchequer Banquet delighted Crown and crew (+60 rep, +10 happiness).'
                end,
            },
        },
    },
    {
        id = 'sunken_archive_vault',
        title = 'Sunken Pre-Collapse Archive Vault',
        body = 'A landslide beside the rail cut has exposed an intact brass archive vault packed with blueprints and precision gears.',
        choices = {
            {
                id = 'claim_blueprints',
                label = 'Recover technical codices (+2 Research Points & +30 gears)',
                apply = function()
                    require('train.delivery').grant_research_points(2)
                    grant_resource('gears', 30)
                    return 'Recovered pre-collapse codices (+2 research points, +30 gears).'
                end,
            },
            {
                id = 'salvage_vault',
                label = 'Strip the brass vault (+450 coins & +60 glass)',
                apply = function()
                    grant_resource('coins', 450)
                    grant_resource('glass', 60)
                    return 'Salvaged the archive vault (+450 coins, +60 glass).'
                end,
            },
        },
    },
    {
        id = 'frost_refugee_convoy',
        regions = {ice_desert = true, taiga = true, tundra = true, mountains = true},
        winter_eligible = true,
        title = 'Stranded Frostline Convoy',
        body = 'A snowbound horse-drawn caravan signals frantically beside the tracks, begging for coal and shelter.',
        choices = {
            {
                id = 'shelter_convoy',
                label = 'Donate 60 coal & welcome 2 survivors aboard (+40 Emperor rep, +2 citizens)',
                can_pick = function() return trade.get_warehouse_stock('coal') >= 60 end,
                apply = function()
                    trade.debit_warehouse_stock('coal', 60)
                    add_reputation(40)
                    spawn_citizens(2)
                    return 'Rescued the stranded convoy (-60 coal, +40 rep, +2 citizens).'
                end,
            },
            {
                id = 'trade_supplies',
                label = 'Share rations & move on (+20 Emperor rep & +120 coins)',
                apply = function()
                    add_reputation(20)
                    grant_resource('coins', 120)
                    return 'Shared provisions with the convoy (+20 rep, +120 coins).'
                end,
            },
        },
    },
    {
        id = 'rail_saboteur_siding',
        title = 'Saboteurs on the Switchyard',
        body = 'Lookouts spot rival rail-baron agents tampering with the junction switch ahead. Your watchmen stand ready.',
        choices = {
            {
                id = 'arrest_saboteurs',
                label = 'Arrest and deliver them to the Crown (+45 Emperor rep & +50 iron plates)',
                apply = function()
                    add_reputation(45)
                    grant_resource('iron_plates', 50)
                    return 'Captured the saboteurs and confiscated their stores (+45 rep, +50 plates).'
                end,
            },
            {
                id = 'hire_turncoats',
                label = 'Recruit their engineer (+1 skilled citizen with 200 XP & +150 coins)',
                apply = function()
                    local AGENTS = require 'agents.AGENTS'
                    local vet = require 'agents.veterancy'
                    local tx, ty = find_drop_tile()
                    local proto = AGENTS.get_prototype('orc')
                    local a = proto and AGENTS.create(proto, tx, ty)
                    if a then vet.award_xp(a, 200) end
                    grant_resource('coins', 150)
                    return 'Turned the rival engineer to your banner (+1 Journeyman, +150 coins).'
                end,
            },
        },
    },
}

local EVENTS_BY_ID = {}
for _, ev in ipairs(EVENTS) do
    EVENTS_BY_ID[ev.id] = ev
end

function M.get_event_by_id(id)
    return EVENTS_BY_ID[id]
end

function M.get_active_event()
    local st = ensure_state()
    if not st.active then return nil end
    return EVENTS_BY_ID[st.active]
end

local function pick_next_event()
    local st = ensure_state()
    local region = S and S.region or nil
    local function is_eligible(ev)
        if ev.winter_eligible then
            local ok_s, seasons = pcall(require, 'train.seasons')
            if ok_s and seasons and seasons.get_current and seasons.get_current().id == 'winter' then
                return true
            end
        end
        return not ev.regions or (region and ev.regions[region] == true)
    end
    local unseen = {}
    for _, ev in ipairs(EVENTS) do
        if is_eligible(ev) and not st.seen[ev.id] then
            unseen[#unseen + 1] = ev
        end
    end
    if #unseen == 0 then
        st.seen = {}
        for _, ev in ipairs(EVENTS) do
            if is_eligible(ev) then
                unseen[#unseen + 1] = ev
            end
        end
    end
    if #unseen == 0 then unseen = EVENTS end
    local idx = ((math.floor((S.game_time or 0) + (S.distance_all_time_km or 0) * 13) % #unseen) + 1)
    return unseen[idx]
end

function M.trigger_event(event_id)
    local st = ensure_state()
    local ev = event_id and EVENTS_BY_ID[event_id] or pick_next_event()
    if not ev then return nil end
    st.active = ev.id
    st.seen[ev.id] = true
    local span = MIN_INTERVAL_KM + (math.floor(S.game_time or 0) % (MAX_INTERVAL_KM - MIN_INTERVAL_KM + 1))
    st.next_trigger_km = (S.distance_all_time_km or 0) + span
    local ok, ui = pcall(require, 'UI.in_game.panel_journey_event')
    if ok and ui and ui.show then
        ui.show(ev)
    end
    return ev
end

function M.sync_ui_on_load()
    local st = ensure_state()
    if not st or not st.active then return end
    local ev = EVENTS_BY_ID[st.active]
    if not ev then
        st.active = nil
        return
    end
    local ok, ui = pcall(require, 'UI.in_game.panel_journey_event')
    if ok and ui and ui.show then
        ui.show(ev)
    end
end

function M.resolve_choice(choice_id)
    local st = ensure_state()
    local ev = st.active and EVENTS_BY_ID[st.active] or nil
    if not ev then
        local ok, ui = pcall(require, 'UI.in_game.panel_journey_event')
        if ok and ui and ui.hide then ui.hide(false) end
        return false, 'no_active_event'
    end
    local picked = nil
    for _, c in ipairs(ev.choices) do
        if c.id == choice_id then
            picked = c
            break
        end
    end
    if not picked then return false, 'invalid_choice' end
    if picked.can_pick and not picked.can_pick() then
        return false, 'choice_unavailable'
    end
    local summary = picked.apply()
    st.active = nil
    st.completed_count = (st.completed_count or 0) + 1
    if NOTIFY and summary then
        NOTIFY.new(summary, 'info')
    end
    local ok_e, empire = pcall(require, 'train.empire')
    if ok_e and empire and empire.log_chronicle and summary then
        empire.log_chronicle(ev.title .. ': ' .. summary)
    end
    local ok, ui = pcall(require, 'UI.in_game.panel_journey_event')
    if ok and ui and ui.hide then
        ui.hide(true)
    end
    return true, summary
end

function M.every_minute()
    if not S or S.tutorial_is == true then return end
    local st = ensure_state()
    if st.disabled == true or st.active ~= nil then return end
    if S.train_state ~= 'drive' or (S.train_speed or 0) <= 0 then return end
    local dist = S.distance_all_time_km or 0
    if dist >= (st.next_trigger_km or MIN_INTERVAL_KM) then
        M.trigger_event()
    end
end

return M
