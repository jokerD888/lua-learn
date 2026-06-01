-- lessons/12-hotfix/skill_v1.lua —— 旧版本技能逻辑
-- 模拟一个"伤害公式"模块。线上跑着，发现伤害太低，要热更不停服。

local M = {}

-- 私有 upvalue 配置
local base_dmg = 10
local crit_rate = 0.1
local crit_mult = 1.5

function M.calc(attacker, target)
    local dmg = base_dmg + attacker.level * 2
    if math.random() < crit_rate then
        dmg = dmg * crit_mult
    end
    return math.floor(dmg)
end

-- 服务端常见模式：导出一个内部访问器，方便 hotfix 时定位 upvalue
-- （生产环境用 debug.getupvalue 也能找到，导出器只是"明面化"）
function M._dump()
    return { base_dmg = base_dmg, crit_rate = crit_rate, crit_mult = crit_mult }
end

return M
