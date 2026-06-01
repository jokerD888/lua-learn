-- === Lesson 02：table ===
-- 一句话目标：吃透 Lua 唯一的复合结构 —— 数组/字典/对象/模块全是它，理解"序列"和"洞"。

-- ── 概念点 ──
-- 1. table 是哈希+数组混合体：1..n 连续整数键走 array part，其他走 hash part
-- 2. "序列 sequence" = 键正好是 1..n 没断 ；# 长度运算符只对序列有定义
-- 3. ipairs 严格按 1,2,3... 遇 nil 即停；pairs 遍历全部键，顺序不保证

-- ── 代码示例 ──

-- 1) 三种字面量写法 ------------------------------------------------------
local arr  = { "a", "b", "c" }                         -- 数组：键自动是 1,2,3
local dict = { name = "kael", level = 60 }             -- 字典：键是字符串
local mix  = { 10, 20, name = "kael", [99] = "boss" }  -- 混合：随便混
print(arr[1], dict.name, mix[99])  -- a  kael  boss
-- 关键：Lua 数组下标从 1 开始（不是 0）。游戏服务端通信和 C 交互时记得 +1/-1。

-- 2) 增删改查 ------------------------------------------------------------
local t = { 10, 20, 30 }
t[4]   = 40           -- 追加（必须用连续下标，否则破坏序列）
t[2]   = nil          -- 把 20 删掉 —— 注意：这就在中间挖了个"洞"
table.insert(t, 99)   -- 在末尾插（标准库，安全）
table.remove(t, 1)    -- 删除下标 1，后面元素左移
print(#t)             -- 长度结果不确定（有洞），下面专门讲

-- 3) 序列 vs 非序列：# 的诡异 -------------------------------------------
local good = { 1, 2, 3, 4 }            -- 序列：# == 4
local hole = { 1, 2, nil, 4 }          -- 有洞：# 可能是 2 也可能是 4！
print("good #=", #good, "  hole #=", #hole)
-- LuaJIT/Lua 5.1 的 # 是二分查找"边界"，洞会让结果未定义。
-- 服务端规则：永远不要 t[i] = nil，要删用 table.remove(t, i) 或维护逻辑长度字段。

-- 4) ipairs vs pairs ----------------------------------------------------
local players = { "alice", "bob", nil, "dave", boss = "kael" }
io.write("ipairs: ")
for i, v in ipairs(players) do io.write(i, "=", v, " ") end  -- 到 nil 就停：1=alice 2=bob
io.write("\npairs:  ")
for k, v in pairs(players) do io.write(k, "=", v, " ") end   -- 全遍历，顺序不保证
io.write("\n")
-- 经验：玩家列表用纯数组+ipairs；带名字的配置用 dict+pairs；不要混。

-- 5) 表当对象用（OO 的雏形，第 05 课展开）-------------------------------
local player = { hp = 100, mp = 50 }
function player:take_damage(dmg)   -- 冒号 : 自动注入 self
    self.hp = self.hp - dmg
    return self.hp
end
print("hp after hit:", player:take_damage(30))   -- 70

-- 6) 表当模块用（第 08 课展开）------------------------------------------
-- 整个文件 return 一个 table 就是模块；游戏服务端代码 99% 长这样：
--   local M = {}
--   function M.login(uid) ... end
--   return M

-- 7) 性能要点：预分配 -----------------------------------------------------
-- LuaJIT 提供 table.new(narr, nrec)，预分配数组+哈希容量，热路径必备。
-- 5.1 没有，需要 require "table.new"（LuaJIT 自带 C 模块）。这里只演示常规写法：
local big = {}
for i = 1, 10000 do big[i] = i end   -- 没预分配，会多次 rehash
print("big len:", #big)

-- ── 练习/对比 ──
-- 练习 1：写一个 count(t) 函数，返回 t 中所有非 nil 值的数量（包括字符串键）。
--        要求用 pairs，不能用 #。
local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end
print(count{ 1, 2, 3, name = "kael", [10] = "x" })   -- 5

-- 练习 2（重要）：理解为什么这段代码是 bug
local team = { "alice", "bob", "carol" }
-- 错误写法：边遍历边删
-- for i, v in ipairs(team) do
--     if v == "bob" then team[i] = nil end
-- end
-- 正确写法：从后往前删，或收集后批量 table.remove
for i = #team, 1, -1 do
    if team[i] == "bob" then table.remove(team, i) end
end
print(table.concat(team, ","))  -- alice,carol

-- 对比 ipairs 终止条件：
local broken = { "a", "b", "c" }
broken[2] = nil
for i, v in ipairs(broken) do print("ipairs see:", i, v) end  -- 只看到 i=1 a，立刻停
-- 这条对比是服务端"批量推送消息丢失"类 bug 的元凶之一，必须记住。
