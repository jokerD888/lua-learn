-- === Lesson 07：协程 coroutine ===
-- 一句话目标：搞懂"非对称、有栈协程"的 4 个 API，写一个能挂起/唤醒 N 个玩家任务的迷你调度器。

-- ── 概念点 ──
-- 1. Lua 协程是"非对称、有栈"的：只能在 yield 处主动让出，调用方用 resume 接力——不是抢占
-- 2. 4 个 API：coroutine.create / resume / yield / status
--    create 造（dead 状态）→ resume 启动或唤醒（变 running）→ yield 挂起（变 suspended）→ 走完变 dead
-- 3. resume 和 yield 之间能"双向传值"：resume 的额外参数会成为 yield 的返回值；yield 的参数会成为 resume 的返回值
-- 4. 协程不是线程：单线程跑，没有抢占，没有锁；适合 IO 等待、状态机、生成器，不适合 CPU 密集并行

-- ── 代码示例 ──

-- 1) 最小例子：状态机式打印 ---------------------------------------------
local co = coroutine.create(function(name)
    print("step1, hello", name)
    coroutine.yield()                 -- 挂起，回到外面
    print("step2")
    coroutine.yield()
    print("step3, bye")
    return "done"                     -- 走完是 dead
end)

print(coroutine.status(co))           -- suspended（创建后没启动）
print(coroutine.resume(co, "kael"))   -- step1, hello kael    →  true（resume 成功，无 yield 返回值）
print(coroutine.resume(co))           -- step2                →  true
print(coroutine.resume(co))           -- step3, bye           →  true  done
print(coroutine.status(co))           -- dead
print(coroutine.resume(co))           -- false  cannot resume dead coroutine

-- 2) 双向传值：resume↔yield 互喂参数 -----------------------------------
local co2 = coroutine.create(function(a, b)
    print("init:", a, b)              -- 1  2
    local c = coroutine.yield(a + b)  -- yield 的 3 会成为 resume 的返回值；c 等待下一次 resume 喂进来
    print("got:", c)                  -- 100
    return "fin"
end)
print(coroutine.resume(co2, 1, 2))    -- init: 1 2  →  true 3
print(coroutine.resume(co2, 100))     -- got: 100   →  true fin
-- 这条"双向通道"是后面调度器的关键：业务函数 yield "我要等定时器"，调度器 resume 时把"到时了"塞回来。

-- 3) 生成器模式（Pythonic yield 的对应）--------------------------------
local function range(from, to)
    return coroutine.wrap(function()
        for i = from, to do coroutine.yield(i) end
    end)
end
-- coroutine.wrap = create + 自动 resume，返回值就是迭代器；出错会抛异常（resume 是返回 false+err）
for v in range(1, 3) do io.write(v, " ") end   -- 1 2 3
io.write("\n")

-- 4) 生产者-消费者（管道模式）------------------------------------------
local function producer()
    for i = 1, 3 do coroutine.yield("item-" .. i) end
end
local p = coroutine.create(producer)
local function consume()
    while true do
        local ok, v = coroutine.resume(p)
        if not ok or v == nil then break end
        print("consumed:", v)
    end
end
consume()
-- 这就是无锁的协程管道——服务端 RPC 流式响应、聊天频道转发都用这个套路

-- 5) 写一个迷你调度器：N 个任务+定时唤醒 -------------------------------
-- 业务代码长这样：
--   while true do
--       handle_input()
--       sleep(100)        -- ← 这里 yield 给调度器，调度器 100ms 后 resume
--   end
-- 调度器维护两个队列：ready（立刻可跑）和 sleeping（按到期时间排序，时间到丢回 ready）
local sched = { ready = {}, sleeping = {} }

function sched.spawn(fn)
    local co = coroutine.create(fn)
    table.insert(sched.ready, co)
end

-- 业务用的"语义函数"：yield 出一个约定结构，让调度器认得
local function sleep(ms)
    return coroutine.yield({ op = "sleep", ms = ms })
end

-- 简化的"当前时间"：用 os.clock()*1000 作毫秒；真实工程用 ngx.now / gettimeofday
local function now_ms() return os.clock() * 1000 end

function sched.run()
    while #sched.ready > 0 or #sched.sleeping > 0 do
        -- 1) 把到期的 sleeping 搬回 ready
        local t = now_ms()
        for i = #sched.sleeping, 1, -1 do
            if sched.sleeping[i].wake_at <= t then
                table.insert(sched.ready, sched.sleeping[i].co)
                table.remove(sched.sleeping, i)
            end
        end
        -- 2) 跑一遍 ready
        local cur = sched.ready
        sched.ready = {}
        for _, co in ipairs(cur) do
            local ok, req = coroutine.resume(co)
            if not ok then
                print("task crash:", req)            -- 错误信息
            elseif coroutine.status(co) ~= "dead" then
                if type(req) == "table" and req.op == "sleep" then
                    table.insert(sched.sleeping, { co = co, wake_at = t + req.ms })
                else
                    table.insert(sched.ready, co)    -- 其他 yield：直接重排
                end
            end
        end
        -- 3) 没活干就忙等一小会儿（真实工程是 epoll_wait/select）
        if #sched.ready == 0 and #sched.sleeping > 0 then
            -- 简单 spinning；演示足矣
        end
    end
end

-- 起两个"玩家任务"
sched.spawn(function()
    for i = 1, 3 do print("[playerA] tick", i); sleep(20) end
end)
sched.spawn(function()
    for i = 1, 3 do print("[playerB] tick", i); sleep(15) end
end)
sched.run()
-- 输出会交错出现，证明两个任务在"同时"推进，但实际是单线程协作式调度。
-- 这就是 Skynet/OpenResty 调度模型最朴素的核心，第 13 课会接消息队列升级成 actor。

-- 6) coroutine.wrap vs create 怎么选 ------------------------------------
-- create + resume：返回 (ok, ...)，错误吞掉变 false+err，**生产代码首选**（一个协程崩不能拖全服）
-- wrap：返回函数，调用即 resume，错误直接抛——写迭代器/生成器方便，但**不要用在玩家逻辑上**

-- ── 练习/对比 ──
-- 练习 1：写一个 timeout(co, ms) 的概念——如果协程在 ms 内没结束就当作超时（思考题：能纯协程实现吗？）
-- 答：纯单线程协程做不到"强制中断"，只能等它下次 yield 再决定不 resume；要真打断必须靠 debug.sethook 注入

-- 练习 2：把 sched.run 的"忙等"改成正确的"sleep 到下一个最近到期时间"
--        提示：找 sleeping 里 wake_at 最小者，sleep( wake_at - now )，只要标准库够用即可
-- 这一步把 CPU 占用从 100% 降到 ~0%——服务端必做

-- 练习 3（重要对比）：协程 vs 线程
-- - 线程：抢占式，多核并行，需要锁；适合 CPU 密集
-- - 协程：协作式，单核串行，零锁开销；适合 IO 密集、海量连接（每连接一个协程，10万协程 = 几百 MB）
-- 游戏服务端绝大多数业务是 IO 密集 + 状态机，所以协程是天然解。
-- Skynet 的"actor 模型"=每 actor 一个协程 + 消息队列，本质就是放大版的本课调度器。
