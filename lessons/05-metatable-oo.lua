-- === Lesson 05：metatable 与 OO ===
-- 一句话目标：吃透 __index 链——它就是 Lua 的"继承"，也是 ECS、protobuf 默认值的底层机密。

-- ── 概念点 ──
-- 1. metatable 不是 table 本身，是挂在 table 上的"行为表"，定义"读不到/写不进/做加法"时怎么办
-- 2. __index 是查询兜底：t[k] 在 t 里没有时，会去 __index（可以是 table 或 function）找
-- 3. setmetatable(t, mt) 设置；rawget/rawset 绕开 metatable，性能或避免递归时用
-- 4. 元方法常用：__index __newindex __add __eq __lt __tostring __call __gc

-- ── 代码示例 ──

-- 1) 最小例子：__index 兜底 ---------------------------------------------
local default = { hp = 100, mp = 50 }
local p = {}
setmetatable(p, { __index = default })
print(p.hp, p.mp)         -- 100  50  ← p 自己没有，去 default 找
p.hp = 1                  -- 写入是直接落在 p 上的（除非用 __newindex 拦截）
print(p.hp, default.hp)   -- 1    100  ← default 没被改

-- 2) class 模式：服务端最常见的 OO 写法 ---------------------------------
-- 套路：类本身是个 table，把自己设成实例的 __index ，方法挂在类上
local Player = {}
Player.__index = Player    -- 关键：类指自己，让实例查不到方法时去类里找

function Player.new(uid, name)
    local self = setmetatable({}, Player)
    self.uid, self.name, self.hp = uid, name, 100
    return self
end

function Player:take_damage(d)   -- 冒号注入 self
    self.hp = self.hp - d
    if self.hp <= 0 then self:on_dead() end
end

function Player:on_dead()
    print(self.name .. " 阵亡")
end

local p1 = Player.new(42, "kael")
p1:take_damage(150)   -- kael 阵亡
-- 这就是工业界游戏服务端 90% 的"类"实现，没有 class 关键字，全靠 metatable

-- 3) 继承：__index 链可以接龙 -------------------------------------------
local Mage = setmetatable({}, { __index = Player })   -- Mage 继承 Player
Mage.__index = Mage

function Mage.new(uid, name)
    local self = Player.new(uid, name)   -- 复用父类构造
    self.mp = 200
    return setmetatable(self, Mage)
end

function Mage:cast(spell)
    print(self.name .. " 施放 " .. spell .. "，剩余 mp=" .. (self.mp - 10))
    self.mp = self.mp - 10
end

local m = Mage.new(7, "jaina")
m:cast("Fireball")        -- jaina 施放 Fireball，剩余 mp=190
m:take_damage(50)         -- 父类方法照样能调
print(m.hp)               -- 50
-- 查找顺序：m → Mage → Player ；任何一层有就停。这就是"原型链"

-- 4) __newindex：拦截写入（常用于只读表 / 字段守卫）---------------------
local Config = setmetatable({}, {
    __newindex = function(t, k, v)
        error("Config 是只读的，禁止写入 " .. tostring(k), 2)
    end
})
-- 用 rawset 初始化（绕开拦截）
rawset(Config, "MAX_PLAYER", 1000)
print(Config.MAX_PLAYER)
local ok, err = pcall(function() Config.HACK = 1 end)
print(ok, err)            -- false  ...Config 是只读的...

-- 5) __index 是 function：动态生成 -------------------------------------
-- 用法：协议字段默认值、惰性初始化、ECS 组件按需创建
local lazy = setmetatable({}, {
    __index = function(t, k)
        print("first access:", k)
        local v = "lazy-" .. k
        rawset(t, k, v)   -- 缓存到 t 自己，下次直接命中（避免每次回调）
        return v
    end
})
print(lazy.hp)   -- first access: hp   /   lazy-hp
print(lazy.hp)   -- lazy-hp（不再触发 __index）

-- 6) __tostring / __eq / __add：让你的类"像内置类型" -------------------
local Vec = {}
Vec.__index = Vec
Vec.__tostring = function(v) return string.format("(%g, %g)", v.x, v.y) end
Vec.__add      = function(a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y }, Vec) end
Vec.__eq       = function(a, b) return a.x == b.x and a.y == b.y end

function Vec.new(x, y) return setmetatable({ x = x, y = y }, Vec) end
local v1, v2 = Vec.new(1, 2), Vec.new(3, 4)
print(v1 + v2)              -- (4, 6)
print(v1 == Vec.new(1, 2))  -- true

-- 7) 性能/避坑要点 ------------------------------------------------------
-- - rawget/rawset/rawequal/rawlen ：绕开 metatable，写元方法内部时用，避免递归
-- - getmetatable(t) 拿到的是 table 引用本身；__metatable 字段可以伪装/锁定
-- - LuaJIT 对"稳定 metatable + 单调字段"有强 JIT 优化；频繁改 metatable 会让代码退化到解释执行

-- ── 练习/对比 ──
-- 练习 1：把 Player 改造成支持 __tostring 打印 "[Player uid=42 name=kael hp=1]"
function Player.__tostring(p)
    return string.format("[Player uid=%d name=%s hp=%d]", p.uid, p.name, p.hp)
end
print(p1)   -- [Player uid=42 name=kael hp=-50]

-- 练习 2（OO 三连）：在 Mage 实例上调用 take_damage，画出查找路径
-- 答案：m → (m 自己没有 take_damage) → Mage（也没有）→ Player（命中）→ 调用
-- 这就是"原型链"，Java 的 super、JS 的 prototype、Python 的 MRO 本质都是它，
-- Lua 把这层抽象暴露在你眼前——所以 Lua "没有 OO 语法"，但能实现任何一种 OO 形态。

-- 练习 3：实现一个 readonly(t) 函数，把 t 包成只读视图
local function readonly(t)
    return setmetatable({}, {
        __index = t,
        __newindex = function() error("readonly", 2) end,
        __metatable = false,    -- 锁住 metatable，不让外部 setmetatable 解锁
    })
end
local cfg = readonly{ MAX = 100 }
print(cfg.MAX)             -- 100
print(pcall(function() cfg.MAX = 1 end))   -- false ...readonly...

-- ── 最终总结（一张图）──
--
--                元方法
--        ┌───────────────────┐
--        │ __index           │ ← 读不到怎么办
--        │ __newindex        │ ← 写入怎么办
--        │ __add             │ ← +
--        │ __eq              │ ← ==
--        │ __tostring        │ ← print
--        └─────────┬─────────┘
--                  │
--             metatable
--                  │
--                  ▼
--            ┌─────────┐
--            │ Player  │   ← 类（其实也是table）
--            └────┬────┘
--                 │ __index
--                 ▼
--            ┌─────────┐
--            │   p     │   ← 实例（table）
--            └─────────┘
--
-- 所以 Lua 的核心思想其实非常统一：
--   table 负责存数据
--   metatable 负责定义规则
--   __index 负责找不到时怎么办
--   __newindex 负责写入时怎么办
--   其它 __xxx 负责重载语言行为
--
-- 你可以把 Lua 的元表系统理解成：
-- "给普通 table 装一个行为插件（metatable），让它拥有类、继承、属性、运算符重载、只读保护、懒加载等高级能力。"
