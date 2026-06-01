-- lessons/12-hotfix/skill_v2.lua —— 新版本技能逻辑
-- 修了"伤害太低"：base_dmg 翻倍，暴击率提升，公式微调

local M = {}

local base_dmg = 25       -- 10 → 25
local crit_rate = 0.25    -- 0.1 → 0.25
local crit_mult = 2.0     -- 1.5 → 2.0

function M.calc(attacker, target)
    local dmg = base_dmg + attacker.level * 3   -- *2 → *3
    if math.random() < crit_rate then
        dmg = dmg * crit_mult
    end
    return math.floor(dmg)
end

function M._dump()
    return { base_dmg = base_dmg, crit_rate = crit_rate, crit_mult = crit_mult }
end

return M
