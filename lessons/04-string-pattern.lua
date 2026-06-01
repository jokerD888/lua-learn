-- === Lesson 04：字符串与模式匹配 ===
-- 一句话目标：吃透 Lua pattern（不是 regex！），用它解析日志、路由命令、清洗协议字段。

-- ── 概念点 ──
-- 1. Lua pattern 是精简版 regex：少 5 倍语法，快 5 倍速度，纯 C 实现，不回溯
-- 2. 关键字符集：%a 字母 %d 数字 %s 空白 %w 字母数字 %p 标点 %l 小写 %u 大写
--                . 任意单字符  *零或多 +一或多 -零或多最短  ? 零或一
--                ^ 行首  $ 行尾  ( ) 捕获  %1 反向引用  %% 转义 %
-- 3. 服务端只需要 5 个 API：find / match / gmatch / gsub / format

-- ── 代码示例 ──

local s = "PlayerLogin uid=42 name=kael lv=60"

-- 1) string.format —— 服务端 99% 的拼接都用它（比 .. 安全且快）---------
local line = string.format("[%s] uid=%d hp=%.2f", "INFO", 42, 99.5)
print(line)   -- [INFO] uid=42 hp=99.50
-- 占位符：%d 整数  %f 浮点（%.2f 两位小数）  %s 字符串  %x 十六进制  %q 加引号转义

-- 2) string.find —— 返回 (起, 止, 捕获...)，找不到返回 nil ---------------
local i, j = string.find(s, "uid=")
print(i, j)   -- 13 16
-- 第 4 个参数 plain=true 关闭 pattern，纯字面量查找（速度更快、不怕特殊字符）
print(string.find("a.b.c", ".", 1, true))   -- 2 2  （只找点号本身）

-- 3) string.match —— 只要捕获组，最常用 --------------------------------
local uid = string.match(s, "uid=(%d+)")        -- 捕获到 "42" 字符串
local lv  = tonumber(string.match(s, "lv=(%d+)"))  -- 服务端记得 tonumber
print(uid, lv, type(uid), type(lv))   -- 42  60  string  number

-- 多个捕获一次取（多返回值与第 03 课呼应）
local k, n = string.match("name=kael", "(%w+)=(%w+)")
print(k, n)   -- name kael

-- 4) string.gmatch —— 遍历所有匹配，迭代器形式 -------------------------
-- 用法：解析 "k=v k=v k=v" 这类 KV 串
local kv = {}
for k, v in string.gmatch(s, "(%w+)=(%w+)") do
    kv[k] = v
end
for k, v in pairs(kv) do print("kv:", k, v) end
-- 输出包含 uid=42  name=kael  lv=60

-- 5) string.gsub —— 替换 + 返回替换次数 --------------------------------
local masked, n_sub = string.gsub(s, "uid=(%d+)", "uid=***")
print(masked, n_sub)   -- PlayerLogin uid=*** name=kael lv=60   1

-- gsub 第二个参数可以是函数：把每次匹配的捕获丢进函数，用返回值替换
local up = string.gsub("hello world", "(%w+)", function(w)
    return w:sub(1, 1):upper() .. w:sub(2)
end)
print(up)   -- Hello World
-- 服务端用法：批量脱敏、模板渲染、url 参数重写

-- 6) 字符类与量词组合 ---------------------------------------------------
-- 提取一段日志里的时间戳和等级
local log = "[2026-06-01 10:30:00] [WARN] player 42 dead"
local ts, lvl, msg = string.match(log, "%[([%d%-: ]+)%] %[(%u+)%] (.*)")
print(ts, lvl, msg)
-- ┗━ %[ 转义方括号  [%d%-: ] 字符集（数字/横杠/冒号/空格）  %u+ 大写串  (.*) 贪婪到行尾

-- 7) 锚 ^ 与 $ ----------------------------------------------------------
print(string.match("hello", "^h%w+$"))   -- hello（必须整串匹配）
print(string.match("xhello", "^h%w+$"))  -- nil

-- 8) 冒号语法糖 ---------------------------------------------------------
-- 任何字符串都能用 : 调 string 库方法（5.1 起就支持）
print(("hello world"):upper())         -- HELLO WORLD
print(("  trim me  "):match("^%s*(.-)%s*$"))   -- "trim me"，%s*(.-)%s*$ 是 Lua 版 trim
-- (.-) 中的 - 是非贪婪零或多，配合 ^...$ 实现去首尾空白

-- 9) Lua pattern 不是 regex，缺这些 ------------------------------------
-- 没有 |（或） ：用多次 match 或表查找
-- 没有 {n,m} 量词 ：写 %d%d%d%d 这种重复
-- 没有非捕获分组 ：所有 () 都是捕获
-- 没有前瞻/后顾  ：复杂的换 lpeg 库（Lua 生态的"真 regex"，第 11 课提）

-- ── 练习/对比 ──
-- 练习 1：写 parse_addr(s) 把 "127.0.0.1:8080" 拆成 ip 和 port（数字）
local function parse_addr(s)
    local ip, port = s:match("^([%d%.]+):(%d+)$")
    return ip, tonumber(port)
end
print(parse_addr("127.0.0.1:8080"))   -- 127.0.0.1  8080
print(parse_addr("bad input"))        -- nil

-- 练习 2：写 cmd_router(line) 把 "/give uid 42 gold 100" 解析成 cmd + 参数表
local function cmd_router(line)
    local cmd = line:match("^/(%w+)")
    local args = {}
    for word in line:gmatch("%S+") do args[#args + 1] = word end
    table.remove(args, 1)   -- 把命令本身从参数里去掉
    return cmd, args
end
local cmd, args = cmd_router("/give uid 42 gold 100")
print(cmd, table.concat(args, ","))   -- give  uid,42,gold,100
-- 服务端 GM 命令路由的最简实现，第 14 课实战会用到。

-- 对比 regex：同样的 "uid=(\d+)" 在 PCRE 里 100ns，Lua pattern 30ns，
-- 因为 Lua pattern 没有 NFA→DFA 编译，直接 C 字节码扫一遍，零 allocation。
