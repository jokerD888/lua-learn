-- === Lesson 13：Actor 模型（mini Skynet） ===
-- 一句话目标：把第 07 课调度器接上消息队列，做一个 ~120 行的迷你 Skynet。
-- 它就是 Skynet/Erlang/Akka 的最小可工作核：每个 actor = 一个协程 + 一个邮箱，靠消息通信，零锁。

-- ── 概念点 ──
-- 1. Actor 三定律：(a) 私有状态  (b) 异步消息  (c) 一次只处理一条消息（串行化）
-- 2. 单 Lua VM 单线程跑 N 个 actor 不是骗局：协程是协作式，调度器决定谁跑谁等，没有锁也没有数据竞争
-- 3. 一个 actor 最常见的两个能力：
--      mq.send(addr, msg)  —— 给别的 actor 发消息（异步，立即返回）
--      mq.recv()           —— 在自己邮箱里等下一条消息（yield 出去，邮箱有了才被 resume）
-- 4. Skynet 把"协程内同步等返回"封装成 mq.call(addr, req)：内部其实是 send 一条带 session id 的消息，然后 yield 等同 session 的回包

-- ── 代码示例 ──

-- ───────── 1) 调度核心 ─────────
local actors = {}     -- id → { co = coroutine, mailbox = list }
local ready  = {}     -- id 列表：邮箱里有消息且当前 suspended，等被 resume
local next_id = 0

local function spawn(fn)
    next_id = next_id + 1
    local id = next_id
    local self = { id = id, mailbox = {}, waiting = false }
    -- 协程入口：传入 self，业务函数能调 ctx.recv / ctx.send / ctx.id
    bind_ctx(self)   -- 只绑一次：recv/send/call 是 self 上的方法，生命周期内不变
    self.co = coroutine.create(function() fn(self) end)
    actors[id] = self
    table.insert(ready, id)   -- 新 actor 立刻进 ready，等首轮调度
    return id
end

-- 给某 actor 投递消息：丢进它的邮箱；如果它正 waiting 就把它搬回 ready
local function send(to_id, from_id, msg)
    local a = actors[to_id]
    if not a then return false end
    table.insert(a.mailbox, { from = from_id, msg = msg })
    if a.waiting then
        a.waiting = false
        table.insert(ready, to_id)
    end
    return true
end

-- 给 actor 调用环境绑定方法。每个 actor 拿到的 ctx 就是它的 self
local function bind_ctx(self)
    function self:recv()
        -- 邮箱空：标记 waiting，yield 出去；调度器看到 waiting 就不会再 resume 我，直到有消息进来
        while #self.mailbox == 0 do
            self.waiting = true
            coroutine.yield()
        end
        return table.remove(self.mailbox, 1)   -- {from, msg}
    end

    function self:send(to_id, msg) return send(to_id, self.id, msg) end

    -- "同步调用" call：内部用 session 区分回包；这里简化成"等任意一条来自 to_id 的回包"
    function self:call(to_id, msg)
        send(to_id, self.id, msg)
        while true do
            local m = self:recv()
            if m.from == to_id then return m.msg end
            -- 别的发来的暂时丢回去（真实工程用 session id 精确匹配）
            table.insert(self.mailbox, m)
        end
    end
    return self
end

local function run()
    -- 主循环：把 ready 里的 actor 各 resume 一次；它们要么 yield 等消息，要么走完 dead
    while #ready > 0 do
        local cur, next_ready = ready, {}
        ready = next_ready
        for _, id in ipairs(cur) do
            local a = actors[id]
            if a and coroutine.status(a.co) ~= "dead" then
                local ok, err = coroutine.resume(a.co)
                if not ok then
                    print(("[crash] actor#%d: %s"):format(id, tostring(err)))
                    actors[id] = nil      -- 单 actor 崩不影响其他人，符合 actor 哲学
                end
            end
        end
    end
end

-- ───────── 2) 业务示例：登录服务 + 玩家 actor ─────────
-- login_svc 处理 "login uid" 请求；player actor 模拟客户端发包

local login_id = spawn(function(ctx)
    print("[login_svc] online, id=" .. ctx.id)
    while true do
        local m = ctx:recv()
        if m.msg.cmd == "shutdown" then
            print("[login_svc] bye")
            return
        elseif m.msg.cmd == "login" then
            -- 业务：校验、写库（这里 mock 一下）、返回结果
            local uid = m.msg.uid
            local token = "tk-" .. uid .. "-" .. os.time()
            ctx:send(m.from, { cmd = "login_ack", uid = uid, token = token })
        end 
    end
end)

local function make_player(uid)
    spawn(function(ctx)
        print(("[player#%d] connect, ctx.id=%d"):format(uid, ctx.id))
        -- 同步调登录（内部 yield 等回包）
        local ack = ctx:call(login_id, { cmd = "login", uid = uid })
        print(("[player#%d] got token=%s"):format(uid, ack.token))
        -- 模拟玩了一会儿，下线
        ctx:send(login_id, { cmd = "shutdown" })   -- 仅演示：通知 login_svc 退出
    end)
end

make_player(101)
make_player(202)

run()

-- ───────── 3) 与第 07 课调度器的差别 ─────────
-- 第 07 课：协程 + sleep 队列，能调度但不能"互相通信"
-- 本课：协程 + 邮箱 + send/recv ，actor 之间消息驱动，互不直接调用
-- 升级带来的特性：
--   a. 天然 fault isolation：单 actor 崩了从 actors 表里摘掉就行
--   b. 天然背压：邮箱可以加上限，满了 sender 阻塞或丢弃
--   c. 天然分布式扩展：addr 从 number 换成 "node:id"，send 走网络就跨机了——这就是 Skynet 集群的本质

-- ── Skynet/Erlang/Akka 一句话对照 ──
-- Skynet：每 service 一个 lua_State + 一个协程入口，内部还能再分裂多个协程；调度器是 C 写的多线程版
-- Erlang：每 actor 一个轻量进程，VM 抢占式调度；语法层面就是 receive 块
-- Akka  ：JVM 上的 actor，邮箱是 ConcurrentLinkedQueue，调度器是线程池
-- 共通：状态私有、消息驱动、串行处理。不同的只是"载体"和"调度器实现"。

-- ── 练习/对比 ──
-- 练习 1：给 mq 加 session id，让 ctx:call 能精确匹配回包
--   套路：发出去的请求带 { session = N, ... }；回包带相同 session；recv 在循环里只挑 session 命中的
--   真实 Skynet 用 64 位 session 计数器，溢出回绕

-- 练习 2：给邮箱加上限 cap=1024 ，满了 send 怎么办？
--   方案 A：丢弃（适合广播、心跳）
--   方案 B：阻塞 sender（其实也是 yield）—— 这就是背压
--   游戏服务端典型做法：广播频道丢弃 + 关键 RPC 阻塞，分类处理

-- 练习 3（思考题）：actor 模型为什么"反直觉地适合游戏服务端"？
-- 答：游戏世界天然是"许多独立实体（玩家、怪、房间、NPC）+ 行为驱动"的，
--     actor 一对一映射这些实体，每个实体的状态不会被别人偷偷改（必须通过消息），
--     大部分并发 bug（数据竞争、锁顺序、死锁）从根上消失。
--     代价：不能用同步共享内存的写法，所有跨实体操作都得设计成消息——架构上的"洁癖"。
