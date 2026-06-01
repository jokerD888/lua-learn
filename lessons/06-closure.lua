-- === Lesson 06：闭包与 upvalue ===
-- 一句话目标：闭包不是糖——它是状态机的最简形式，也是第 12 课热更新替换函数行为的物理基础。

-- ── 概念点 ──
-- 1. upvalue = 函数引用的"外层局部变量"。一旦被内层函数捕获，它就和函数绑定，独立于外层作用域生死
-- 2. 闭包 = 函数 + 它捕获的所有 upvalue 的快照引用。每次执行外层函数生成新的 upvalue 实例
-- 3. upvalue 是按引用捕获，不是按值——多个闭包共享同一个 upvalue，是"协作状态"的根基

-- ── 代码示例 ──

-- 1) 最小闭包：计数器 ---------------------------------------------------
local function make_counter()
    local n = 0          -- n 是 upvalue（被下面的匿名函数捕获）
    return function()
        n = n + 1        -- 每次调用都改这个 n
        return n
    end
end

local c1 = make_counter()
local c2 = make_counter()
print(c1(), c1(), c1())   -- 1 2 3
print(c2(), c2())         -- 1 2   ← c2 有自己独立的 n，与 c1 互不干扰
-- 关键：每次调用 make_counter 都会"新建"一个 n，闭包持有的是这次调用的 n

-- 2) 多闭包共享同一个 upvalue（协作状态）-------------------------------
local function make_account(balance)
    -- balance 被 deposit 和 withdraw 同时捕获，是同一个变量
    local function deposit(x)  balance = balance + x; return balance end
    local function withdraw(x) balance = balance - x; return balance end
    local function get()       return balance end
    return deposit, withdraw, get
end

local d, w, g = make_account(100)
print(g())    -- 100
print(d(50))  -- 150
print(w(30))  -- 120
print(g())    -- 120
-- 这就是用闭包实现的"对象"：私有状态 + 一组方法。比 OO 更轻，但没有继承和元方法。

-- 3) 闭包是函数+状态：可以替代 class 做策略对象 -------------------------
-- 服务端常见用法：技能效果、定时器回调、buff 处理
local function make_dot(damage_per_tick, ticks)
    local left = ticks
    return function(target)
        if left <= 0 then return false end
        target.hp = target.hp - damage_per_tick
        left = left - 1
        return true   -- 还活着，下一 tick 继续
    end
end

local poison = make_dot(5, 3)   -- 3 跳，每跳 5 伤害
local enemy = { hp = 100 }
while poison(enemy) do end
print("after poison hp =", enemy.hp)   -- 85

-- 4) 经典坑：循环中创建闭包 --------------------------------------------
-- Lua 的 for i=1,n do ... end ：每次迭代 i 都是"新变量"——所以闭包捕获的是各自独立的 i
local fns = {}
for i = 1, 3 do fns[#fns+1] = function() return i end end
print(fns[1](), fns[2](), fns[3]())   -- 1 2 3   ← 每个闭包独立
-- 对比 JavaScript var 的同名陷阱：那边会全是 3。Lua 不踩这个坑，因为 for 循环变量是 local。
-- 但用 while 自己控制时要小心：
local g_fns = {}
local i = 1
while i <= 3 do
    local snapshot = i             -- 必须 local 一份；如果直接捕获 i，三个闭包共享同一个 upvalue
    g_fns[#g_fns+1] = function() return snapshot end
    i = i + 1
end
print(g_fns[1](), g_fns[2](), g_fns[3]())   -- 1 2 3

-- 5) 看清 upvalue：debug.getupvalue --------------------------------------
local function make_named()
    local name = "kael"
    local lv   = 60
    return function() return name, lv end
end
local f = make_named()
-- debug.getupvalue(f, idx) 返回 (name, value)；idx 从 1 开始
print(debug.getupvalue(f, 1))   -- name  kael
print(debug.getupvalue(f, 2))   -- lv    60
-- debug.setupvalue(f, idx, newval) 可以"外科手术"改 upvalue —— 第 12 课热更新就靠它

-- 6) upvalue 的生命周期：和函数一样长 -----------------------------------
-- 函数活着，upvalue 就活着；函数被 GC 了，upvalue 才能被 GC。
-- 服务端常见内存泄漏：把闭包注册成事件回调，闭包捕获了大对象（玩家/房间），
-- 即便玩家下线，只要回调没解绑，整个玩家结构都泄漏。
local function bad()
    local huge = {}
    for i = 1, 1000 do huge[i] = i end
    return function() return #huge end   -- 闭包持有 huge，外面 set 一次就泄漏
end
local leak = bad()
print(leak())   -- 1000
leak = nil       -- 必须显式置 nil，huge 才会被 GC

-- 7) 与 metatable OO 的对比 ---------------------------------------------
-- 闭包对象：状态私有，零 lookup 开销，但每实例的方法都是新闭包，内存占用大
-- metatable 对象：方法共享在类上，省内存，状态走字段访问，多一次 __index 查找
-- 经验：技能/Buff/定时器这种"短命策略"用闭包；玩家/房间/物品这种"长命对象"用 metatable

-- ── 练习/对比 ──
-- 练习 1：写 once(fn) 返回一个新函数，第一次调用时执行 fn 并缓存返回值，之后直接返回缓存
local function once(fn)
    local done, value = false, nil
    return function(...)
        if not done then value = fn(...); done = true end
        return value
    end
end
local init = once(function() print("init!"); return 42 end)
print(init(), init(), init())   -- init! 42  42  42（init! 只打一次）

-- 练习 2：写 throttle(fn, ms) ：ms 内多次调用只执行一次（用 os.clock 估时）
local function throttle(fn, ms)
    local last = -math.huge
    return function(...)
        local now = os.clock() * 1000
        if now - last >= ms then
            last = now
            return fn(...)
        end
    end
end
-- 服务端用法：玩家每 100ms 才允许触发一次某操作（防刷）

-- 练习 3（验收题）：用 debug.setupvalue 在不重启服务的前提下，
-- 把上面 make_dot 创建的 poison 闭包的"每跳伤害"从 5 改成 50。
local d2 = make_dot(5, 10)
local mob = { hp = 1000 }
d2(mob); print("tick1:", mob.hp)   -- 995
-- 找到名为 damage_per_tick 的 upvalue 索引
for i = 1, math.huge do
    local k = debug.getupvalue(d2, i)
    if not k then break end
    if k == "damage_per_tick" then debug.setupvalue(d2, i, 50); break end
end
d2(mob); print("tick2 after hotfix:", mob.hp)   -- 945（50 伤害生效）
-- 这就是热更新最朴素的形态——第 12 课会做完整方案：换 require 缓存 + 重新绑 upvalue。
