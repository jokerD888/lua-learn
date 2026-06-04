-- === Lesson 08：模块与 require ===
-- 一句话目标：搞清 require 的查找路径、缓存机制、循环依赖、热更前置——这是第 12 课的物理基础。

-- ── 概念点 ──
-- 1. 一个 Lua 文件 = 一个模块，惯用法是 `local M = {} ... return M`
-- 2. require "a.b" 把 . 当目录分隔符，去 package.path 模板里逐个找文件
-- 3. require 自带缓存：package.loaded[name] 命中就直接返回，**不会重新执行文件**——这是单例的来源，也是热更新的拦路虎
-- 4. 循环依赖在 Lua 是"软错误"：缓存表会暂存半成品，靠延迟使用救回来；硬循环（顶层立即调用对方函数）必崩

-- 让 require 能找到 lessons/08-modules/ 下的文件 ----------------------
-- 默认 package.path 在容器里大概是 "/usr/share/luajit-2.1/?.lua;./?.lua;./?/init.lua"
-- 我们把当前课的子目录加进去（用 ? 占位符，require "modules.player" 会替换成 modules/player）
package.path = "lessons/08-?.lua;lessons/08-modules/?.lua;" .. package.path
-- 注意第二条把 "modules" 前缀吃掉了，所以下面写 require "player" 就能找到 player.lua；
-- 而第一条让 require "modules.player" → lessons/08-modules/player.lua 也能命中。
-- 真实工程：服务端启动脚本里集中设置 package.path/cpath，业务代码无感。

-- 1) 最朴素：require 一个模块 ------------------------------------------
local inv = require "inventory"     -- 命中 lessons/08-modules/inventory.lua
inv.add("potion", 3)
inv.add("sword",  1)
print("size =", inv.size(), "list =", inv.list())   -- 4   potionx3, swordx1

-- 2) 单例性质：再 require 一次拿到的还是同一个 M ------------------------
local inv2 = require "inventory"
print(inv == inv2)                  -- true
inv2.add("potion", 5)
print("inv  size =", inv.size())    -- 9 ← 同一份 items 表
-- 这就是服务端"全局 Manager"的标准实现：写成模块，谁 require 都是同一个。
-- 但是！这意味着改了文件再 require 也不会重新加载，第 12 课要专门处理。

-- 3) 看穿缓存：package.loaded -----------------------------------------
print(type(package.loaded.inventory))   -- table
-- 想强制重新加载，做两步：
--   package.loaded.inventory = nil
--   local inv = require "inventory"
-- 但 *已经持有 inv 引用* 的旧代码还指向旧版本——这就是热更难的根本原因（第 12 课处理）

-- 4) 顶层 vs 内部初始化 ------------------------------------------------
-- 文件被 require 时，从头到尾执行一遍；require 之后再调用 fn 都是重入函数体。
-- 把"昂贵的初始化"放在顶层，可以保证只做一次：
--   local cache = compute_huge_table()   ← 模块只 require 一次，所以只算一次
-- 把"每次调用都该做的事"放在函数里，比如检查在线状态。

-- 5) 循环依赖：event ↔ player ------------------------------------------
local event  = require "event"
local player = require "player"   -- player 顶部又 require "event"

-- 注册一个监听器（验证 event 模块工作正常）
event.on("player_login", function(uid)
    print("[listener] player", uid, "login, online?", player.is_online(uid))
end)

player.login(42)
-- 输出：[listener] player 42 login, online? true
--
-- 为什么没崩？关键在加载顺序：
--   ① require "event"
--      → 执行 event.lua 顶层代码
--      → 遇到 require "player"
--          ② 执行 player.lua 顶层代码
--             → 遇到 require "event"
--             → 查 package.loaded["event"]
--             → event 正在执行中，还没 return！
--             → 此时拿到的 event 是不完整的（可能只有部分函数，或者空表）
--             → 但 player.lua 顶层只是"声明函数"，没有立即调用 event 的任何函数 ✅
--          ② player.lua 执行完毕，return M
--          → package.loaded["player"] = 完整的 player 模块
--      → 回到 event.lua，拿到完整的 player 模块 ✅
--      → event.lua 顶层也只是"声明函数"，没立即调用 player ✅
--   ① event.lua 执行完毕，return M
--      → package.loaded["event"] = 完整的 event 模块
--   ③ 回到 08-module.lua 第47行 require "player"
--      → 命中缓存，直接返回完整的 player ✅
--   两个模块都拿到了对方的完整版本——循环依赖被"救回"了。
--
-- 什么情况下会崩？
--   如果 event.lua **顶层**就调用 player 的函数：
--     local player = require "player"
--     player.login(0)        -- ← 顶层立即调用！此时 player 还没 return，是 nil → 崩
--     local M = {}
--     return M
--   因为 require "player" 时，player 又 require "event"，
--   此时 event 还没 return，package.loaded["event"] 为空，
--   player 顶层拿到的 event 是不完整的。反过来同理。
--
-- 一句话规则：模块顶层只做"声明"，不做"调对方"。
--   安全：function M.foo() player.bar() end   -- 运行时才调
--   危险：local x = player.bar()               -- 顶层立即调

-- 6) require "a.b.c" 的查找模板 ----------------------------------------
print(package.path:gsub(";", "\n"))
-- 输出会列出所有 ? 模板。"a.b.c" 会被替换成 "a/b/c"，再依次套模板找文件。

-- 7) 模块写法两种风格 --------------------------------------------------
-- A. local M = {} ... return M   ← 99% 工程选这个，无副作用、清晰、可静态分析
-- B. module(name, package.seeall)（5.1 旧风格）：直接污染全局表 _G[name]，5.2+ 已废弃，**别用**

-- ── 练习/对比 ──
-- 练习 1：写一个 reload(name) 函数，强制重新执行模块文件，并返回新模块
local function reload(name)
    package.loaded[name] = nil
    return require(name)
end
local inv_v2 = reload("inventory")
print("after reload, size =", inv_v2.size())   -- 0  ← 全新实例，旧持有者不受影响
-- 这是热更最简版本，但对"已持有引用的旧代码"无能为力——第 12 课用 upvalue 替换补完。

-- 练习 2：分析下列代码哪里有循环依赖陷阱
--   -- a.lua
--   local b = require "b"
--   b.do_init()                ← 顶层立即调用 b 的函数
--   local M = {}
--   function M.hello() ... end
--   return M
--
--   -- b.lua
--   local a = require "a"      ← a 还没 return，这里拿到的可能是空 table 或 nil
--   local M = {}
--   function M.do_init() ... end
--   return M
--
-- 答：a.lua 顶层调用 b.do_init() 是危险的，但更危险的是 b.lua 顶层 require "a"——
--     此时 a 才执行到第 2 行，package.loaded.a 还没被赋值，b 拿到 nil。
-- 修复：b.lua 不要顶层 require "a"，把 require 移到用到 a 的函数内部（lazy require）。

-- 练习 3（服务端常考）：单例模块的一个反模式——把"玩家自身状态"放在模块顶层 local
-- 比如 player.lua 顶层 `local hp = 100`，然后 M.take_damage 改 hp。
-- 这会让所有玩家共享同一个 hp（因为模块只加载一次）！
-- 正确做法：模块导出 new() 工厂函数，每个玩家是 new() 出的独立 table。
