-- Citizen Innate Traits & Talents (Phase 16).
-- Every citizen deterministically receives one innate trait persisted on
-- `a.trait_id` (backward-compatible with existing saves), giving individuals
-- distinct strengths across production, research, XP, winter resilience, and morale.
local M = {}

M.TRAITS = {
    {
        id = 'iron_willed',
        name = 'Iron-Willed',
        work_mult = 1.20,
        research_mult = 1.00,
        xp_mult = 1.00,
        morale_hr = 0,
        cold_immune = true,
        desc = '+20% work output, immune to Winter chill',
    },
    {
        id = 'savvy_scholar',
        name = 'Savvy Scholar',
        work_mult = 1.00,
        research_mult = 1.20,
        xp_mult = 1.25,
        morale_hr = 0,
        cold_immune = false,
        desc = '+20% research output, +25% XP gain',
    },
    {
        id = 'thrifty_steward',
        name = 'Thrifty Steward',
        work_mult = 1.10,
        research_mult = 1.05,
        xp_mult = 1.10,
        morale_hr = 0.5,
        cold_immune = false,
        tax_bonus = 0.20,
        desc = '+10% work speed, +20% civic tax yield, +0.5/hr morale',
    },
    {
        id = 'cheerful_spirit',
        name = 'Cheerful Spirit',
        work_mult = 1.05,
        research_mult = 1.05,
        xp_mult = 1.00,
        morale_hr = 1.5,
        cold_immune = false,
        desc = '+1.5/hr passive happiness, +5% work/research',
    },
    {
        id = 'tireless_hauler',
        name = 'Tireless Hauler',
        work_mult = 1.15,
        research_mult = 1.00,
        xp_mult = 1.15,
        morale_hr = 0,
        cold_immune = true,
        desc = '+15% work output, +15% XP gain, cold-hardy',
    },
    {
        id = 'born_artisan',
        name = 'Born Artisan',
        work_mult = 1.15,
        research_mult = 1.10,
        xp_mult = 1.20,
        morale_hr = 0.5,
        cold_immune = false,
        desc = '+15% production, +20% XP gain, +0.5/hr morale',
    },
}

local TRAITS_BY_ID = {}
for _, t in ipairs(M.TRAITS) do
    TRAITS_BY_ID[t.id] = t
end

function M.get_trait(a)
    if not a then return M.TRAITS[1] end
    if a.trait_id and TRAITS_BY_ID[a.trait_id] then
        return TRAITS_BY_ID[a.trait_id]
    end
    local seed = tonumber(a.id) or 1
    local idx = ((seed * 7 + 3) % #M.TRAITS) + 1
    local picked = M.TRAITS[idx]
    a.trait_id = picked.id
    return picked
end

function M.set_trait(a, trait_id)
    if not a or not TRAITS_BY_ID[trait_id] then return false end
    a.trait_id = trait_id
    return true
end

function M.get_work_multiplier(a) return M.get_trait(a).work_mult end
function M.get_research_multiplier(a) return M.get_trait(a).research_mult end
function M.get_xp_multiplier(a) return M.get_trait(a).xp_mult end
function M.is_cold_immune(a) return M.get_trait(a).cold_immune == true end

function M.get_total_tax_bonus_multiplier()
    local total, thrifty = 0, 0
    for _, a in pairs(S and S.agents or {}) do
        if a and a.activity_state ~= 'dead' then
            total = total + 1
            if M.get_trait(a).tax_bonus then
                thrifty = thrifty + 1
            end
        end
    end
    if total == 0 then return 1.0 end
    return 1.0 + (thrifty / total) * 0.20
end

function M.every_hour()
    if not S or not S.agents then return end
    local nps = require 'agents.needs_properties_statuses'
    for _, a in pairs(S.agents) do
        if a and a.activity_state ~= 'dead' and a.activity_state ~= 'dying' then
            local t = M.get_trait(a)
            if t.morale_hr and t.morale_hr > 0 then
                nps.instant_need_change(a, 'happiness', t.morale_hr)
            end
        end
    end
end

return M
