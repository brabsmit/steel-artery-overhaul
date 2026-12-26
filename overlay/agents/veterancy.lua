-- Citizen Skill Mastery & Veteran Ranks (Phase 15).
-- Workers earn XP from production ticks, research ticks, and completed
-- extraction runs, advancing from Apprentice -> Journeyman -> Master Artisan
-- -> Grandmaster. Grandmasters work 50% faster, gain hourly pride happiness,
-- and never quit from rich-resignation.
local M = {}

M.RANKS = {
    {rank = 0, id = 'apprentice',  name = 'Apprentice',     min_xp = 0,   work_mult = 1.00, morale_hr = 0,   no_rich_quit = false},
    {rank = 1, id = 'journeyman',  name = 'Journeyman',     min_xp = 100, work_mult = 1.15, morale_hr = 0,   no_rich_quit = false},
    {rank = 2, id = 'master',      name = 'Master Artisan', min_xp = 300, work_mult = 1.30, morale_hr = 1.0, no_rich_quit = false},
    {rank = 3, id = 'grandmaster', name = 'Grandmaster',    min_xp = 700, work_mult = 1.50, morale_hr = 2.0, no_rich_quit = true},
}

function M.get_xp(a)
    if not a then return 0 end
    return tonumber(a.work_xp) or 0
end

function M.get_rank_info(a)
    local xp = M.get_xp(a)
    local best = M.RANKS[1]
    for _, r in ipairs(M.RANKS) do
        if xp >= r.min_xp then
            best = r
        end
    end
    return best
end

function M.get_work_multiplier(a)
    return M.get_rank_info(a).work_mult
end

function M.is_exempt_from_rich_quit(a)
    return M.get_rank_info(a).no_rich_quit == true
end

local train_cache_S, train_cache_min, train_cache_rev, train_cache_val = nil, nil, nil, nil

function M.get_training_multiplier()
    local cur_min = S and S.last_min or -1
    local cur_rev = (T and T.building_structure_revision) or -1
    if train_cache_val and train_cache_S == S and train_cache_min == cur_min and train_cache_rev == cur_rev then
        return train_cache_val
    end
    local mult = 1.0
    for _, b in pairs(S and S.buildings or {}) do
        if b and b.p and b.build_state == 'builded' and not b.freezed then
            local id = b.p.id or b.p.title
            if id == 'grand_observatory' or id == 'hall_of_justice' then
                mult = mult + 0.50
                break
            end
        end
    end
    train_cache_S = S
    train_cache_min = cur_min
    train_cache_rev = cur_rev
    train_cache_val = mult
    return mult
end

function M.award_xp(a, base_xp)
    if not a or a.activity_state == 'dead' then return nil end
    local mult = M.get_training_multiplier()
    local ok_tr, traits = pcall(require, 'agents.traits')
    if ok_tr and traits and traits.get_xp_multiplier then
        mult = mult * traits.get_xp_multiplier(a)
    end
    local ok_d, districts = pcall(require, 'train.districts')
    if ok_d and districts and districts.get_agent_xp_multiplier then
        mult = mult * districts.get_agent_xp_multiplier(a)
    end
    local ok_o, origins = pcall(require, 'train.origins')
    if ok_o and origins and origins.get_xp_multiplier then
        mult = mult * origins.get_xp_multiplier()
    end
    local gain = (tonumber(base_xp) or 0) * mult
    if gain <= 0 then return nil end
    local old_info = M.get_rank_info(a)
    a.work_xp = (tonumber(a.work_xp) or 0) + gain
    local new_info = M.get_rank_info(a)
    a.veteran_rank = new_info.rank
    if new_info.rank > old_info.rank then
        local ok_n, gnames = pcall(require, 'locale.generated_names')
        local cname = (ok_n and gnames and gnames.get_agent_full_name)
            and gnames.get_agent_full_name(a) or ('Citizen #' .. tostring(a.id or '?'))
        local msg = string.format('%s attained %s rank (+%.0f%% work output)!',
            cname, new_info.name, (new_info.work_mult - 1) * 100)
        if new_info.rank >= 2 and NOTIFY then
            NOTIFY.new(msg, 'info')
        end
        if new_info.rank >= 3 then
            local ok_e, empire = pcall(require, 'train.empire')
            if ok_e and empire and empire.log_chronicle then
                empire.log_chronicle(msg)
            end
        end
        return new_info
    end
    return nil
end

function M.get_veteran_counts()
    local counts = {apprentice = 0, journeyman = 0, master = 0, grandmaster = 0}
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then
            local info = M.get_rank_info(a)
            counts[info.id] = (counts[info.id] or 0) + 1
        end
    end
    return counts
end

function M.every_hour()
    if not S or not S.agents then return end
    local nps = require 'agents.needs_properties_statuses'
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' then
            local info = M.get_rank_info(a)
            if info.morale_hr and info.morale_hr > 0 then
                nps.instant_need_change(a, 'happiness', info.morale_hr)
            end
        end
    end
end

return M
