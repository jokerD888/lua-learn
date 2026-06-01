-- === Lesson 01：类型与控制流 ===
-- 一句话目标：把 Lua 的 8 种类型、运算符差异、控制流坑点一次摸清。

-- ── 概念点 ──
-- 1. Lua 只有 8 种类型：nil / boolean / number / string / function / table / userdata / thread
-- 2. 只有 nil 和 false 是假值；0、""、空表都为真（和 C/Python 不一样，必坑一次）
-- 3. 没有 ++ / -- / += ；没有 switch；没有三元 ?: （用 and-or 替代）

-- ── 代码示例 ──

-- 1) 变量与类型 ----------------------------------------------------------
-- 默认全局，加 local 才是局部；游戏服务端代码 99% 都该写 local（避免全局污染、性能更好）
local n   = 42                 -- number：在 LuaJIT 里是 double（64-bit IEEE754）
local s   = "hello"            -- string：不可变，相同字面量内部驻留
local b   = true               -- boolean
local nul = nil                -- nil：表示"无"，把变量赋成 nil 等于删除它
local t   = { 1, 2, 3 }        -- table：唯一复合结构，下一课展开
print(type(n), type(s), type(b), type(nul), type(t))
-- 输出：number  string  boolean  nil  table

-- 2) 真值陷阱 ------------------------------------------------------------
-- 来自 C/Python 最容易翻车的地方：0 和 "" 都是真！
if 0 then print("0 is truthy") end          -- 会打印
if "" then print("empty str is truthy") end -- 会打印
-- 唯二假值：
if not nil and not false then print("only nil/false are falsy") end

-- 3) 没有三元，用 and-or 模拟 -------------------------------------------
-- 模式：cond and a or b   等价于   cond ? a : b
-- 注意陷阱：当 a 本身可能是 false/nil 时会出错（会返回 b），所以游戏逻辑里慎用
local hp     = 100
local status = (hp > 0) and "alive" or "dead"
print(status)  -- alive

-- 4) 数值循环：for 是步长固定的快速通道 ---------------------------------
-- 数值 for：for i = start, stop, step do ... end   stop 是 ≤（包含），不是 Python 的 <
local sum = 0
for i = 1, 10 do sum = sum + i end
print("1+...+10 =", sum)  -- 55

-- 倒序：步长写成负数
for i = 3, 1, -1 do io.write(i, " ") end
io.write("\n")  -- 3 2 1

-- 5) 没有 continue，用 goto 跳到循环末尾 ---------------------------------
-- Lua 5.1/LuaJIT 没有 continue 关键字；标签是 ::xxx::
for i = 1, 5 do
    if i % 2 == 0 then goto skip end
    print("odd:", i)
    ::skip::
end

-- 6) 字符串拼接 ----------------------------------------------------------
-- 用 .. 不是 + ；+ 是数学加法，会触发隐式转换
print("level " .. 99)            -- 自动把 99 转成 "99"
-- 但反过来 "1" + 1 == 2（字符串"看起来像数字"会被转）—— 这是 Lua 的弱类型坑，少依赖

-- 7) 多行字符串与多行注释 -----------------------------------------------
local sql = [[
    SELECT id, name FROM player
    WHERE level >= 30
]]                                -- [[ ... ]] 不转义，方便嵌入 SQL/JSON 模板
--[[ 这是
     多行注释 ]]
print(#sql, "chars")              -- # 取字符串字节长度（不是 unicode 码点）

-- ── 练习/对比 ──
-- 练习：写一个 classify(x) 函数，输入数字返回 "负数"/"零"/"正数"。
--      要求只用 if-elseif-else，不用 and-or。
local function classify(x)
    if x < 0 then return "负数"
    elseif x == 0 then return "零"
    else return "正数" end
end
print(classify(-3), classify(0), classify(7))

-- 对比：试着把 hp = 0 时的 status 用 and-or 写出来，会发现 bug：
--   local s2 = (hp > 0) and "alive" or "dead"   -- hp=0 时返回 "dead"，对的
--   local s2 = (hp > 0) and false or "dead"     -- hp=100 时也返回 "dead"！
-- 这就是 and-or 三元的暗坑：a 不能是假值。游戏服务端建议老老实实写 if。
