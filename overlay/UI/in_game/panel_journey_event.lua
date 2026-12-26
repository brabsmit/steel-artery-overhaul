-- Modal card UI for Rail Journey Events.
-- Auto-pauses game speed while open and restores the previous speed
-- after the player selects a choice.
local M = {}

local journey_events = require 'train.journey_events'

local saved_speed = nil
local speed_when_shown = nil
local panel_w = math.floor(C.wraplimit_long * 1.1)

local c_panel = SA_UI.panel('center', 'mid', 52)
c_panel:set_behaviour('v', nil, C.panel_gap)
c_panel:set_size(panel_w, nil, panel_w, nil)

    local t_kicker = SA_UI.text_small()
    t_kicker:set_text(LI.journey_event_kicker)
    t_kicker:set_text_color(C.game_colors.warning)

    local t_title = SA_UI.h2()
    local t_body = SA_UI.text_long()

    local c_choices = SA_UI.zero()
    c_choices:set_behaviour('v', nil, C.element_gap)

c_panel:add_children(t_kicker, t_title, t_body, c_choices)
c_panel:hide(true)

function M.is_open()
    return not c_panel.hidden
end

function M.show(ev)
    if not ev then return end
    if saved_speed == nil and S and S.gamespeed and S.gamespeed > 0 then
        saved_speed = S.gamespeed
        local ok_pt, pt = pcall(require, 'UI.in_game.top.panel_top')
        if ok_pt and pt and pt.pause then
            pt.pause()
        end
        S.gamespeed = 0
        speed_when_shown = 0
    end
    t_title:set_text(ev.title or '')
    t_body:set_text(ev.body or '', nil, nil, nil, nil, panel_w - C.panel_padding * 2)
    c_choices:destroy_children()
    for _, choice in ipairs(ev.choices or {}) do
        local btn = SA_UI.small_button()
        btn:set_size(panel_w - C.panel_padding * 2, nil, panel_w - C.panel_padding * 2, nil)
        btn:set_text(choice.label or choice.id, nil, 'left')
        local allowed = (not choice.can_pick) or choice.can_pick()
        btn:disable(not allowed)
        local cid = choice.id
        btn:add_event('released', function()
            journey_events.resolve_choice(cid)
        end)
        c_choices:add_children(btn)
    end
    c_panel:hide(false)
    c_panel:update()
end

function M.hide(restore_speed)
    c_panel:hide(true)
    if restore_speed and saved_speed ~= nil and S and S.gamespeed == speed_when_shown then
        -- Sync speed button selection via panel_top using C.gamespeed so Space/Pause stays in sync.
        local ok_pt, pt = pcall(require, 'UI.in_game.top.panel_top')
        local key = nil
        if C and type(C.gamespeed) == 'table' then
            for i = 2, #C.gamespeed do
                if C.gamespeed[i] == saved_speed then
                    key = tostring(i - 1)
                    break
                end
            end
        end
        if ok_pt and pt and pt.button_released and key then
            pt.button_released(key)
        end
        if S.gamespeed ~= saved_speed then
            S.gamespeed = saved_speed
        end
    end
    saved_speed = nil
    speed_when_shown = nil
end

function M.refresh_locale()
    t_kicker:set_text(LI.journey_event_kicker)
end

return M
