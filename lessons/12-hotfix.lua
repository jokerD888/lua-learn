-- === Lesson 12：热更新 hotfix ===
-- 一句话目标：把第 06 课 debug.setupvalue + 第 08 课 package.loaded 缝成完整方案，做到"不停服改逻辑"。

-- ── 概念点 ──
-- 1. 热更的本质：让"已经在跑的代码引用"指向新版函数/数据，而又不打断当前执行
-- 2. 三种典型方案，按破坏性递增：
--    a. 改 upvalue（最小创伤，只换数值/小函数）
--    b. 整模块替换（清 package.loaded + 重 require + 把已派发的旧函数引用替换掉）
--    c. 整服重启（破坏性最大，但状态最一致）
-- 3. 工业服规则："数据/数值/小函数体" 走 a/b；"协议格式/状态机重构" 走 c
-- 4. 永远不能热更的东西：协程内部正在执行的代码、metatable 已绑定的实例、cdata 的内存布局

package.path = "lessons/12-hotfix/?.lua;" .. package.path

-- 让 random 可重现，方便观察伤害变化
math.randomseed(0)

local skill = require "skill_v1"

local hero = { level = 5 }
print("=== 旧版 ===")
for i = 1, 3 do print("dmg:", skill.calc(hero, nil)) end
print("config:", (function(t)
    return string.format("base=%d crit=%.2f mult=%.1f", t.base_dmg, t.crit_rate, t.crit_mult)
end)(skill._dump()))

-- ───────────────────────────────────────────────────────────────────────
-- 方案 A：只改 upvalue（不动函数体，最安全）
-- ───────────────────────────────────────────────────────────────────────
-- 适用：策划要求"暴击率 0.1 → 0.25" 这种纯数值热更
local function patch_upvalues(fn, kvs)
    -- 遍历 fn 的所有 upvalue，名字命中就替换
    for i = 1, math.huge do
        local k = debug.getupvalue(fn, i)
        if not k then break end
        if kvs[k] ~= nil then
            debug.setupvalue(fn, i, kvs[k])
            print(("[hotfix-A] %s = %s"):format(k, tostring(kvs[k])))
        end
    end
end

print("\n=== 方案A：只改 upvalue ===")
patch_upvalues(skill.calc, { base_dmg = 25, crit_rate = 0.25, crit_mult = 2.0 })
math.randomseed(0)
for i = 1, 3 do print("dmg:", skill.calc(hero, nil)) end
-- 注意 calc 函数体里 attacker.level * 2 没改 —— 方案 A 不能动逻辑，只能动数据。

-- ───────────────────────────────────────────────────────────────────────
-- 方案 B：整模块替换 + 引用同步
-- ───────────────────────────────────────────────────────────────────────
-- 适用：函数体也要改（公式从 *2 变 *3），数值也要改
-- 难点：调用方代码可能早就把 skill.calc 缓存到自己的 local 里了，单纯重 require 救不了它们

-- 假设服务端某个"战斗管理器"在加载时缓存了一份函数引用
local battle_mgr = {
    calc = skill.calc,   -- ← 这就是"已派发的旧引用"，热更必须把它一起换掉
    name = "battle_mgr",
}
math.randomseed(0)
print("\n[before B] battle_mgr 用旧 calc:", battle_mgr.calc(hero))

local function reload_module(name, new_name)
    -- new_name = nil 时表示原地重载（生产环境多用这种）
    -- 这里用 v2 文件模拟"覆盖原文件"的效果，避免改文件名导致 require 不一致
    local old_mod = package.loaded[name]
    package.loaded[new_name or name] = nil
    local fresh = require(new_name or name)
    -- 把 old_mod 表里的所有 key 用 fresh 的覆盖；保留 old_mod 表本身的引用
    -- 这样所有 `local skill = require "..."` 持有 old_mod 引用的代码自动看到新版本
    if type(old_mod) == "table" and type(fresh) == "table" then
        for k in pairs(old_mod) do old_mod[k] = nil end
        for k, v in pairs(fresh) do old_mod[k] = v end
    end
    return old_mod   -- 返回的还是原 table，引用稳定
end

reload_module("skill_v1", "skill_v2")     -- 原地热更，把 v2 的内容贴到 v1 模块对象上
math.randomseed(0)
print("[after  B] skill.calc:        ", skill.calc(hero))         -- 看到新公式生效
print("[after  B] battle_mgr.calc:   ", battle_mgr.calc(hero))    -- 这里！还是旧函数

-- 看到坑了：battle_mgr.calc 持有的是老函数对象本身，不是 skill 表里的 key。
-- 解决：扫描所有"已派发的旧引用持有者"，把里面的旧函数也换掉。
-- 工业做法：约定所有持有者都 require 同一个 manager 表，调用时走 mgr.skill.calc(...) 不缓存到 local。

-- 修复演示：手工把 battle_mgr.calc 也指过去
battle_mgr.calc = skill.calc
math.randomseed(0)
print("[fix    B] battle_mgr.calc:   ", battle_mgr.calc(hero))   -- 现在一致了

-- ───────────────────────────────────────────────────────────────────────
-- 工业级 hotfix 工作流（伪代码）
-- ───────────────────────────────────────────────────────────────────────
-- 1. 策划/程序提交 patch.lua（只包含要改的函数/常量），通过 GM 后台推到所有进程
-- 2. 每个进程在"安全点"（比如帧间）执行：
--      local patch = loadfile(patch_path)()
--      for mod_name, replacements in pairs(patch) do
--          local mod = package.loaded[mod_name]
--          for k, v in pairs(replacements) do mod[k] = v end
--      end
-- 3. 校验：跑一组冒烟用例（几个 calc 调用），通过则 ack；失败则回滚（保留旧 mod 备份）
-- 4. 玩家无感知，新请求立刻命中新版

-- ── 不能热更的边界 ──
-- a. 协程栈中"凝固"的旧版闭包：协程已 yield 在旧函数中段，resume 回来还是旧逻辑——只能等它走完
-- b. 已绑定 metatable 的对象：metatable 里方法可以换（因为是 table），但 metatable 本身换了不会回溯实例
-- c. ffi.cdef 定义的类型：cdef 不能重定义；改了 struct 布局必须重启
-- d. 任何"持久化数据格式"变更：DB 字段类型变了，没有预迁移就热更逻辑 = 数据损坏

-- ── 练习/对比 ──
-- 练习 1（必做）：阅读 skill_v1.lua → skill_v2.lua 的 diff，回答：
--   方案 A 能完全等价于方案 B 吗？
-- 答：不能。A 只能改 upvalue（数值），改不了函数体里的 `attacker.level * 2 → * 3`，
--     必须方案 B 整体替换。规则：能用 A 优先 A（变动小、风险低）。

-- 练习 2：写 freeze(mod) 把模块表锁定为只读
local function freeze(mod)
    local proxy = {}
    return setmetatable(proxy, {
        __index = mod,
        __newindex = function() error("frozen module", 2) end,
        __metatable = false,
    })
end
-- 实战意义：被外部 require 出去的模块对象用 freeze 包一层，
-- 防止业务代码不小心写 mod.X = ... 把热更基线污染掉。

-- 练习 3（思考）：为什么 Skynet 把 "进程" 拆成上千个小 service，每个 service 是独立 lua_State？
-- 答：粒度小 = 重启代价小。某 service bug 了直接 kill+respawn，比"全服热更"安全得多。
--     这是"用架构代替热更"的思路，第 13 课会写它的 mini 版。
