-- === Lesson 03：函数 ===
-- 一句话目标：吃透 Lua 函数的"多返回值"和"...可变参数"——这俩是服务端 RPC/事件系统的地基。

-- ── 概念点 ──
-- 1. 函数是一等公民：变量能装的，函数都能装（赋值、传参、返回、放进 table）
-- 2. 多返回值是常态，不是特例。但调用位置不同，会被"截断到 1 个"——必须记住规则
-- 3. ... 不是数组，是栈上对象；要当数组用必须 {...} 或 table.pack

-- ── 代码示例 ──

-- 1) 三种等价定义 -------------------------------------------------------
local function f1(x) return x * 2 end           -- 推荐写法
local f2 = function(x) return x * 2 end         -- 匿名赋给变量，等价
local M = {}
function M.f3(x) return x * 2 end               -- 表里函数：模块惯用法
print(f1(3), f2(3), M.f3(3))  -- 6 6 6

-- 2) 多返回值 -----------------------------------------------------------
-- LuaJIT 走 Lua 5.1 ABI，没有 5.3 的 // 整除运算符，统一用 math.floor(a/b)
local function divmod(a, b)
    return math.floor(a / b), a % b
end

local q, r = divmod(17, 5)
print(q, r)   -- 3  2

-- 3) 多返回值的"截断"陷阱（必坑一次）-----------------------------------
-- 规则：函数调用是"多值"的，但只有出现在表达式末尾才保留全部，否则截断到 1 个。
local function ret3() return 1, 2, 3 end

print(ret3())             -- 1 2 3   （末尾，全保留）
print(ret3(), "x")        -- 1 x     （非末尾，截断到 1）
local a1, a2 = ret3(), 9  -- a1=1, a2=9（同上，非末尾位被截）
print(a1, a2)
local b1, b2, b3 = ret3() -- 1, 2, 3（末尾位置，全保留）
print(b1, b2, b3)

local arr1 = { ret3() }            -- {1,2,3}
local arr2 = { ret3(), 99 }        -- {1, 99}  ←！中间位置被截
print("#arr1=", #arr1, "  #arr2=", #arr2, " arr2[1]=", arr2[1])
-- 服务端血泪史：err, ret = pcall(rpc, ...) 之后又把 ret 塞进 {ret, ts}，结果丢字段。

-- 4) 可变参数 ... -------------------------------------------------------
local function sum(...)
    -- ... 是栈对象，不是 table；select("#", ...) 取个数，包含 nil
    local n = select("#", ...)
    local total = 0
    for i = 1, n do total = total + select(i, ...) end
    return total
end
print(sum(1, 2, 3, 4))   -- 10

-- 把 ... 装进 table 的两种写法：
local function pack_v1(...) return { ... } end                  -- 简单，但遇 nil 会丢长度
local function pack_v2(...) return { n = select("#", ...), ... } end  -- 5.1 经典写法
print(pack_v2(1, nil, 3).n)   -- 3（保留真实参数个数，nil 也算）

-- 5) 函数作参数（高阶函数）---------------------------------------------
local function map(t, fn)
    local out = {}
    for i, v in ipairs(t) do out[i] = fn(v) end
    return out
end
local doubled = map({ 1, 2, 3 }, function(x) return x * 2 end)
print(doubled[1], doubled[2], doubled[3])   -- 2 4 6

-- 6) 冒号 vs 点：self 的来源 -------------------------------------------
local p = { hp = 100 }
function p:hit(d) self.hp = self.hp - d end   -- 等价 function p.hit(self, d) ...
function p.dump(self) print("hp=", self.hp) end
p:hit(30)        -- 等价 p.hit(p, 30)
p:dump()         -- 等价 p.dump(p)，hp= 70
-- 服务端规则：实例方法用 :，工具/静态函数用 .

-- 7) 尾调用优化（TCO）---------------------------------------------------
-- Lua 保证"return f(...)"是真尾调用，不增加栈帧——可以无限递归不爆栈。
local function loop(n)
    if n == 0 then return "done" end
    return loop(n - 1)        -- 真尾调，n=1e7 也不爆
end
print(loop(1000000))           -- done
-- 反例（不是尾调，会爆栈）：
--   return 1 + loop(n-1)      -- 还要做加法，必须留栈帧

-- ── 练习/对比 ──
-- 练习 1：写 try_call(fn, ...) 把 ... 透传给 fn，返回 (ok, ret1, ret2, ...)
--        要求支持任意个返回值（提示：用 select 和 ...）
local function try_call(fn, ...)
    -- 5.1 没有 table.pack/unpack 全套；用 pcall 直接转发即可，pcall 本身就是这个签名
    return pcall(fn, ...)
end
print(try_call(divmod, 10, 3))   -- true 3 1
print(try_call(error, "boom"))     -- false  input:...boom

-- 练习 2（重要对比）：理解下面三句的输出差异
local function tri() return "x", "y", "z" end
print({ tri() }[3], { tri(), 1 }[3], { 1, tri() }[3])
-- 答案：z       nil       y
--       └ 末尾全保留   └ 中间被截到1   └ 末尾全保留（1占[1],x占[2],y占[3]）
-- 这是服务端日志拼接、协议打包最常见的隐性 bug 来源。
