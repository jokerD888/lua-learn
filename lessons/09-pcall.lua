-- === Lesson 09：错误处理 pcall / xpcall ===
-- 一句话目标：服务端"崩一个玩家不能拖全服"的根基。pcall 抓异常、xpcall 抓异常+栈、error 抛、assert 守。

-- ── 概念点 ──
-- 1. error("msg") 抛错；error 会被层层 unwind，直到被 pcall/xpcall 抓住，否则到顶层进程崩
-- 2. pcall(fn, ...) 返回 (true, ret...) 或 (false, errmsg)；errmsg 默认带"file:line: msg"前缀
-- 3. xpcall(fn, handler, ...) 多一个 handler：在错误现场就被调用（栈还在），常用于打印 traceback
-- 4. assert(v, msg) 等价于 `if not v then error(msg) end`，是参数校验的轻量写法

-- ── 代码示例 ──

-- 1) 最小例子 -----------------------------------------------------------
local function may_die(x)
    if x < 0 then error("negative!") end
    return x * 2
end

print(pcall(may_die, 3))    -- true   6
print(pcall(may_die, -1))   -- false  ...09-pcall.lua:NN: negative!

-- 2) error 的第二个参数：level，控制错误信息里的"位置归属" --------------
-- level=1（默认）：错误指向 error() 调用处
-- level=2：错误指向"调用 may_die 的那一行"——库代码 99% 用这个，让用户看到自己的错误位置
local function check_uid(uid)
    if type(uid) ~= "number" then
        error("uid must be number, got " .. type(uid), 2)   -- 2 = 指向调用方
    end
    return uid
end
print(pcall(check_uid, "42"))   -- false 行号会指向 pcall 这一行，而不是 check_uid 内部

-- 3) xpcall + traceback：服务端日志的标配 -------------------------------
-- 5.1 的 xpcall 不能直接传额外参数（5.2+ 才支持），所以 LuaJIT 兼容写法是包一层闭包
local function handler(err)
    -- debug.traceback 在错误现场抓栈；err 是原始错误信息
    return debug.traceback("crash: " .. tostring(err), 2)
end

local function deep()
    local function inner()
        error({ code = 500, msg = "boom" })   -- error 可以抛任意值，不止字符串
    end
    inner()
end

local ok, err = xpcall(deep, handler)
print("xpcall ok =", ok)
print(err)
-- 输出会包含完整调用栈：crash: table: 0x... → deep → inner → error
-- 服务端把这个 err 直接 print/写日志，事后就能定位崩溃点。
-- 注意：error 抛的是 table 时，handler 收到的就是那个 table，自己 tostring 才能看见

-- 4) 包装 RPC 入口：每个玩家请求都走 xpcall 隔离 ------------------------
local function rpc_dispatch(uid, cmd, args)
    -- 真实业务函数，可能抛异常
    if cmd == "buy" and args.gold > 99999 then error("too much gold") end
    if cmd == "crash" then error("oops") end
    return "ok:" .. cmd
end

local function safe_dispatch(uid, cmd, args)
    local ok, ret = xpcall(function() return rpc_dispatch(uid, cmd, args) end, handler)
    if ok then
        return ret
    else
        -- 单个玩家崩了：写日志、回包失败码、不影响其他玩家
        print(string.format("[ERR] uid=%d cmd=%s\n%s", uid, cmd, ret))
        return "internal_error"
    end
end

print(safe_dispatch(1, "buy",   { gold = 100 }))     -- ok:buy
print(safe_dispatch(2, "crash", {}))                 -- 打日志后返回 internal_error
print(safe_dispatch(3, "login", {}))                 -- ok:login
-- 其他玩家不受影响——这就是工业服务端的"每请求 pcall"标准结构

-- 5) assert：参数守门员 -------------------------------------------------
local function transfer(from, to, amount)
    assert(type(from) == "number", "from must be number")
    assert(type(to)   == "number", "to must be number")
    assert(amount > 0,             "amount must > 0")
    -- ... 真实转账逻辑
    return true
end
print(pcall(transfer, 1, 2, 100))     -- true true
print(pcall(transfer, 1, 2, -5))      -- false ...amount must > 0

-- 6) finally 模式：用 pcall + 包装 -------------------------------------
-- Lua 没有 try/finally，常见做法：把"清理"放在 pcall 之后无条件执行
local function with_lock(key, fn)
    -- acquire(key) ...
    local ok, ret = pcall(fn)
    -- release(key) 无论成功失败都要做
    if not ok then
        return false, ret
    end
    return true, ret
end
print(with_lock("k1", function() return 42 end))         -- true 42
print(with_lock("k1", function() error("bad") end))      -- false  ...bad

-- 7) 协程里的错误：和 pcall 配合 ----------------------------------------
-- coroutine.resume 自带 pcall 行为：协程内 error 会被 resume 截获返回 false+err
local co = coroutine.create(function() error("in coro") end)
print(coroutine.resume(co))   -- false  ...in coro
-- 但 coroutine.wrap 不会：错误直接从 wrap() 的调用处抛出
-- 服务端规则：玩家任务用 create+resume；纯生成器/迭代器才用 wrap

-- ── 练习/对比 ──
-- 练习 1：写 try(fn, catch)，模仿 try-catch
local function try(fn, catch)
    local ok, ret = xpcall(fn, handler)
    if ok then return ret end
    return catch(ret)
end
local v = try(
    function() error("nope") end,
    function(err) print("caught:", err:match("([^\n]+)")); return "default" end
)
print(v)   -- caught: crash: ...:NN: nope
           -- default

-- 练习 2（重要）：error 抛 table 的好处
-- 服务端常用 `error({ code = ERR_CODE, msg = "..." })`，
-- 让上层在 ok==false 后能区分错误码而不是去 grep 字符串。
local ERR = { OUT_OF_GOLD = 1001, BAD_TARGET = 1002 }
local function pay(g)
    if g > 100 then error({ code = ERR.OUT_OF_GOLD, msg = "no money" }) end
end
local ok, err = pcall(pay, 200)
if not ok then
    -- 注意：err 现在可能是 table，也可能是 xpcall handler 加工后的字符串
    -- pcall 不走 handler，原样保留 table；xpcall 走 handler，可能被转字符串
    print(type(err), err.code, err.msg)   -- table  1001  no money
end

-- 练习 3（避坑）：pcall 不能阻止"内存耗尽 / 协程栈溢出"等致命错误吗？
-- 答：栈溢出会被 pcall 抓住返回 false+err；但内存耗尽（OOM）在 LuaJIT 里通常是进程级 abort，
--     pcall 救不了。服务端要靠操作系统层面的内存配额 + 监控。
