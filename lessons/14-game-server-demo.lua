-- === Lesson 14：实战 —— 登录 + 房间匹配（迷你游戏服务端） ===
-- 一句话目标：把前 13 课全部串起来，跑通一个真实可工作的最小 game server。
--
-- 涉及前作：
--   - 02 table         所有数据结构
--   - 03 函数/多返回    业务函数签名
--   - 04 字符串         token 格式
--   - 05 metatable     Room 对象
--   - 06 闭包          gen_token 闭包
--   - 07 协程          每 actor 一个协程
--   - 08 模块          每个 service 一个文件
--   - 09 pcall/xpcall  每外部调用包一层
--   - 13 actor 模型    mq.lua 内核 + session id call
--
-- 架构图：
--
--   player#101 ─┐                  ┌── login_svc (uid 校验、签 token)
--               ├── 邮箱投递 ─→ mq ─┤
--   player#202 ─┘                  └── match_svc (凑人、开房间)
--
--   所有"通信"都是消息；进程内单线程；扩展到多机只要把 send 改成走网络。

package.path = "lessons/14-server/?.lua;" .. package.path

local mq    = require "mq"
local login = require "login"
local match = require "match"
local pmod  = require "player"

-- 1) 起两个核心服务 -----------------------------------------------------
local login_id = mq.spawn(function(ctx) login.run(ctx) end, "login_svc")
local match_id = mq.spawn(function(ctx) match.run(ctx) end, "match_svc")

local deps = { login = login_id, match = match_id }

-- 2) 起几个玩家 actor ---------------------------------------------------
-- 第 13 课的 spawn 是 fn(ctx)；这里我们要给玩家 actor 注入 uid/passwd，
-- 用闭包把它们封进去——比改 mq 接口干净
local function spawn_player(uid, passwd)
    return mq.spawn(function(ctx)
        ctx.self = { uid = uid, passwd = passwd }   -- 把额外字段挂在 ctx 上
        pmod.run(ctx, deps)
    end, "player#" .. uid)
end

spawn_player(101, "alpha")          -- 正确账号
spawn_player(202, "bravo")          -- 正确账号 → 与 101 凑成一桌
spawn_player(303, "WRONG")          -- 错密码，登录失败

-- 3) 跑调度器 ----------------------------------------------------------
mq.run()

-- 4) GM 查询：模拟运营后台从外部投递 stats 命令到 login_svc -------------
-- mq.run 已经退出（所有 actor 都死了或 yield 没人唤醒），
-- 我们再起一个 GM actor 演示 ：
local gm_id = mq.spawn(function(ctx)
    local r = ctx:call(deps.login, { cmd = "stats" })
    print(("[gm] online users = %d"):format(r.online))
    local r2 = ctx:call(deps.match, { cmd = "stats" })
    print(("[gm] match queue = %d"):format(r2.queue_len))
end, "gm")
mq.run()

-- ── 这次实战体现的"工程纪律" ──
-- a. 依赖注入：service 之间不写死 id，通过 deps 表传入；方便测试和重构
-- b. 单 actor 单职责：login 只管登录、match 只管匹配、player 只管"客户端流程"
-- c. 同步流程协程化：登录、登出用 ctx:call 写成顺序代码，没有 callback hell
-- d. 异步事件 recv：等开局通知是异步的，用 recv 循环匹配 cmd
-- e. 错误隔离：玩家 actor 内部用 xpcall 包关键调用，崩溃不拖全服

-- ── 为什么这就是"工业服务端的最小核" ──
-- 把以下三件事一加就接近 Skynet：
--   1. mq 内核换成 C 多线程版（一个线程跑多 actor，调度器用 Linux epoll 唤醒）
--   2. 加网络层：每个 TCP 连接对应一个 player actor，包到了就 mq.post 投邮箱
--   3. 加 cluster：actor 地址从 number 变成 "node@id"，跨节点 send 走网络
-- 业务代码（login/match/player）几乎不用改——这就是 actor 模型给游戏服务端的红利。

-- ── 课程到此结束 / 后续路径 ──
-- 你现在掌握了 Lua 服务端的"四件套"：
--   语言 (1-9) + 嵌入&性能 (10-11) + 工程能力 (12) + 架构 (13-14)
--
-- 下一步建议（按学习收益排序）：
--   1. 读 Skynet 源码 service-src/skynet_main.c + lua-src/skynet.lua（~3000 行）
--   2. 读 OpenResty 的 lua-resty-lock / lua-resty-redis 看"协程式 RPC"如何写
--   3. 给本课的 mq 加 epoll/kqueue 网络层，接 telnet 客户端，做成"真服务端"
--   4. 用 LuaJIT FFI 把第 11 课的性能技巧应用到热路径（包解析、数据序列化）
