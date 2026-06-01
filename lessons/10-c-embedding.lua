-- === Lesson 10：Lua/C 嵌入原理 ===
-- 一句话目标：吃透 Lua 的"栈式 C API"——为什么游戏引擎都选 Lua 嵌入，原因就在这一课。
--
-- 本课配一个真的 C 模块 mathx.c，由 Makefile 在容器里编译成 mathx.so，再被这里 require。

-- ── 概念点 ──
-- 1. Lua 的 C API 围绕一个对象：lua_State *L —— 它包含一条"栈"，所有跨语言数据交换都过这条栈
-- 2. C 函数必须签名 `int (*fn)(lua_State *L)`，参数从栈 1 开始数，返回值是"压了几个到栈上"
-- 3. 模块入口约定：require "foo" → 找 .so → 调 `luaopen_foo(L)`
-- 4. 这套设计的精髓：C 完全不需要懂 Lua 的对象模型，只 push/pop 标量；Lua VM 实现可以随便变（这就是 LuaJIT 能 ABI 兼容 5.1 的原因）

-- ── 代码示例 ──

-- 0) 让 require 能找到 lessons/10-cmod 下的 .so 文件 -------------------
-- package.cpath 是 C 模块查找路径，模板里 ? 替换成模块名
package.cpath = "lessons/10-cmod/?.so;" .. package.cpath

-- 1) 加载 C 模块 -------------------------------------------------------
local mathx = require "mathx"

-- 2) 调 C 函数：和 Lua 函数完全无差别 ----------------------------------
print(mathx.add(3, 4))          -- 7
print(mathx.divmod(17, 5))      -- 3  2     ← 多返回值
print(mathx.sum_table({ 1, 2, 3, 4, 5 }))   -- 15

-- 3) 错误传播：C 抛 luaL_error 会被 Lua 的 pcall 抓住 -------------------
local ok, err = pcall(mathx.divmod, 10, 0)
print(ok, err)   -- false  ...divide by zero
-- 关键：C 代码不能用 abort/exit，必须 luaL_error；这就是"嵌入安全"——脚本 bug 不能拖死宿主

-- 4) 看穿"栈"：理解 mathx.add 在 C 里发生了什么 ------------------------
-- 当 Lua 写 `mathx.add(3, 4)`：
--   1) Lua VM 把 3 压到 L 栈位置 1，4 压到位置 2
--   2) 调用 l_add(L)
--   3) C 用 luaL_checknumber(L, 1) 读出 3，luaL_checknumber(L, 2) 读出 4
--   4) C 用 lua_pushnumber(L, 7) 压结果，return 1 告诉 VM "返一个值"
--   5) Lua VM 从栈顶取走 7 当作 mathx.add 的返回值
-- 整个交互只有"压/弹/读栈位"，C 不直接构造 lua_Number 之外的对象，零耦合

-- 5) 几个常用 API 的速记表（和 mathx.c 对照看） ------------------------
-- 校验/读：
--   luaL_checknumber(L, idx)    必为 number，否则抛错
--   luaL_checkstring(L, idx)    必为 string
--   luaL_checktype(L, idx, T)   通用类型校验，T = LUA_TTABLE / LUA_TFUNCTION ...
--   lua_tonumber/lua_tostring   不抛错，不是该类型返 0/NULL
-- 压栈：
--   lua_pushnumber/lua_pushinteger/lua_pushstring/lua_pushboolean/lua_pushnil
--   lua_pushcfunction(L, fn)    压一个 C 函数到 Lua
-- 表操作：
--   lua_objlen(L, idx)          5.1 的 # 长度（5.2+ 是 lua_rawlen）
--   lua_rawgeti(L, idx, i)      读 t[i] 不走 metatable，更快
--   lua_rawseti(L, idx, i)      写 t[i] 不走 metatable
--   lua_gettable / lua_settable 走 metatable（__index / __newindex）
-- 栈管理：
--   lua_gettop(L)               栈顶下标 = 当前栈大小
--   lua_pop(L, n)               弹 n 个

-- 6) 与"嵌入到游戏引擎"的关系 -------------------------------------------
-- 游戏引擎（Cocos / Unity 早期 / 端游服务端）的典型做法：
--   1) 引擎主循环里持有一个 lua_State *L
--   2) 每帧把 C++ 端的"输入事件"压栈，调 Lua 注册的 update 函数
--   3) Lua 端写业务逻辑，要调引擎能力时，调引擎注册的 C 函数（如 spawn / move / play_sfx）
-- Lua 之所以被选中，关键就这三点：
--   a) 解释器只有 ~200KB，C 实现，跨平台；
--   b) 栈式 API 简单到极致，绑定层好维护；
--   c) 协程让"AI tick / 任务流程 / 剧情对话"全是顺序代码，没有回调地狱。

-- 7) 这套 API 的代价 ----------------------------------------------------
-- 缺点：每次跨语言调用都要走 push/check/pop，单次 ~50ns 起步；密集数值循环（粒子系统、ECS）开销很大。
-- 解决方案就是下一课：LuaJIT FFI——绕开栈，直接吃 C 函数指针，零开销。

-- ── 练习/对比 ──
-- 练习 1：编译并运行
-- 在容器内执行（已经被 Makefile 包好）：
--   gcc -O2 -fPIC -shared -I/usr/include/luajit-2.1 \
--       lessons/10-cmod/mathx.c -o lessons/10-cmod/mathx.so
-- 然后 luajit lessons/10-c-embedding.lua
-- 头文件路径在 alpine 镜像里是 /usr/include/luajit-2.1/，Makefile 已写好。

-- 练习 2：给 mathx.c 加一个 `version()` 函数返回字符串 "mathx-0.1"
-- 改动只需 3 行：l_version 实现、注册到 luaL_Reg 数组、Lua 端调用 print(mathx.version())
-- 这是新增 C 函数最小动作，把握节奏后再去加复杂的（带 table、带回调）

-- 练习 3（思考）：为什么 C 函数返回值用 "压几个到栈 + return 个数" 而不是 "返个 lua_Value"？
-- 答：因为 Lua 的"多返回值"是一等公民——返回个数不固定，用栈最自然；
--     如果用单值返回，C API 就要再发明一个"value list"类型，复杂度爆炸。
--     这就是"用最少抽象支持最大灵活"的工程美。
