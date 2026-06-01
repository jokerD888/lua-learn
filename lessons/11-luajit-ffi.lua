-- === Lesson 11：LuaJIT FFI 与性能 ===
-- 一句话目标：搞懂 ffi.cdef + ffi.C 为什么能"零开销"调 C 函数，以及它如何让 Lua 跑出 C 速度。

-- ── 概念点 ──
-- 1. FFI = Foreign Function Interface ：直接告诉 LuaJIT "C 长这样"，调用就走 C ABI，不再过 lua_State 栈
-- 2. 三步走：ffi.cdef "C 头文件文本" → ffi.C.fn(...) 直接调 → cdata 是 LuaJIT 给 C 内存起的"对象代理"
-- 3. cdata 不是 Lua table，没有 metatable 链查找开销；JIT 编译后调用与原生 C 几乎等价
-- 4. FFI 是 LuaJIT 独有功能（标准 Lua 5.x 没有）；这是工业服务端押注 LuaJIT 的关键之一

-- ── 代码示例 ──

local ffi = require "ffi"

-- 1) 调 libc：基础三连 -------------------------------------------------
ffi.cdef[[
    int    printf(const char *fmt, ...);
    size_t strlen(const char *s);
    void * memset(void *s, int c, size_t n);
]]
ffi.C.printf("hello from libc, pid is irrelevant\n")
print("strlen:", ffi.C.strlen("kael"))   -- 4 ， 注意 strlen 返 size_t，被自动转 Lua number

-- 2) 基本类型与 cdata --------------------------------------------------
local int_box = ffi.new("int[1]", 42)    -- 类似 C 的 "int x[1] = {42};"
print(int_box[0], type(int_box))         -- 42  cdata
int_box[0] = 100
print(int_box[0])                        -- 100
-- cdata 与 number 互转：取标量就 tonumber(cdata) 或直接参与算术
print(tonumber(int_box[0]) + 1)          -- 101

-- 3) 结构体：定义 + 实例化 ---------------------------------------------
ffi.cdef[[
    typedef struct { double x; double y; } Vec2;
]]
local v = ffi.new("Vec2", 1.5, 2.5)      -- 等价 C 的 Vec2 v = {1.5, 2.5};
print(v.x, v.y)                          -- 1.5  2.5
v.x = v.x + 10
print(v.x)                               -- 11.5

-- 数组：1000 个 Vec2 紧密排布在一块连续内存里，没有 GC、没有指针追踪，缓存命中率极高
local pool = ffi.new("Vec2[1000]")
for i = 0, 999 do pool[i].x = i; pool[i].y = i * 2 end
print(pool[42].x, pool[42].y)            -- 42  84
-- 关键对比：用 Lua table 存 1000 个 {x=, y=}，每个对象一个 GC 节点 + hash 查找；
--          用 FFI 数组就是 16000 字节连续内存，遍历速度逼近 C。

-- 4) 给 cdata 类型挂"方法"（OOP-like）---------------------------------
local Vec2_mt = {
    __add = function(a, b) return ffi.new("Vec2", a.x + b.x, a.y + b.y) end,
    __tostring = function(s) return string.format("Vec2(%g, %g)", s.x, s.y) end,
    __index = {
        len = function(s) return math.sqrt(s.x * s.x + s.y * s.y) end,
    },
}
ffi.metatype("Vec2", Vec2_mt)            -- 给 Vec2 这个 C 类型绑定元表，所有该类型实例共享
local a = ffi.new("Vec2", 3, 4)
local b = ffi.new("Vec2", 1, 1)
print(a + b)                             -- Vec2(4, 5)
print(a:len())                           -- 5
-- ffi.metatype 是 FFI 的 OO：用法和第 05 课一样，但底层是 C 内存，不是 table

-- 5) 性能对照（小心：JIT 在容器里第一次跑要 warm up）-------------------
local N = 1e6
local function bench(name, fn)
    local t1 = os.clock()
    fn()
    print(string.format("%-22s %.3fs", name, os.clock() - t1))
end

-- (a) 纯 Lua table
bench("lua table:", function()
    local t = {}
    for i = 1, N do t[i] = { x = i, y = i } end
    local s = 0
    for i = 1, N do s = s + t[i].x + t[i].y end
end)

-- (b) FFI struct array
bench("ffi  struct[]:", function()
    local arr = ffi.new("Vec2[?]", N)    -- ? 表示运行时大小
    for i = 0, N - 1 do arr[i].x = i; arr[i].y = i end
    local s = 0
    for i = 0, N - 1 do s = s + arr[i].x + arr[i].y end
end)
-- 在 LuaJIT 上典型结果：FFI 数组比 Lua table 快 5–20 倍，且内存占用 1/3 以下。
-- 这就是 OpenResty / Skynet / Tarantool 把热路径 FFI 化的原因。

-- 6) 调系统库（举例：clock_gettime）------------------------------------
ffi.cdef[[
    typedef long time_t;
    typedef struct { time_t tv_sec; long tv_nsec; } timespec_t;
    int clock_gettime(int clk_id, timespec_t *ts);
]]
local CLOCK_MONOTONIC = 1
local ts = ffi.new("timespec_t")
ffi.C.clock_gettime(CLOCK_MONOTONIC, ts)
print("monotonic ns:", tonumber(ts.tv_sec) * 1e9 + tonumber(ts.tv_nsec))
-- 这就是为什么 OpenResty 不用 os.time（秒精度），用 ngx.now 或 FFI 直读 clock_gettime（纳秒精度）

-- 7) 几个必须知道的坑 ---------------------------------------------------
-- a. cdata 不会自动 nil 检查：访问空指针字段是 segfault，不是 Lua 异常
-- b. ffi.string(ptr, len) 把 char* 拷成 Lua string；千万别直接 print(char_ptr) ，是 cdata 不是字符串
-- c. ffi.cast 强转类型；用错就是 UB
-- d. JIT 启动有 trace 编译开销；微基准前先空跑一两次预热
-- e. cdef 同一个类型只能定义一次（重复 cdef 会报"already defined"）

-- ── 练习/对比 ──
-- 练习 1：把第 05 课的 Vec metatable 类与本课 Vec2 ffi.metatype 类放一起跑 1e7 次 + 操作，
--        观察哪个更快；预期 ffi.metatype 快 10× 以上（因为 cdata 字段访问是直接偏移）

-- 练习 2：用 FFI 调 libc 的 atoi 解析字符串数字
ffi.cdef[[ int atoi(const char *s); ]]
print(ffi.C.atoi("12345"))   -- 12345
-- 真实工程里你不会用 atoi（它没有错误信号），但这练习让你熟悉"声明 + 调用"两步走

-- 练习 3（思考 + 行业现状）：
-- LuaJIT 已经停在 2.1 beta 多年没出正式版，核心维护者 Mike Pall 半退休。
-- 这是工业服务端选 Lua 的最大隐忧——但即便如此，Skynet/OpenResty/Tarantool/魔兽脚本 仍是 LuaJIT。
-- 因为：(1) 它已经够稳；(2) 没有竞品（标准 Lua 慢 10×，Luau 是 Roblox 闭源分支，wren/teal 生态太小）。
-- 服务端工程师要知道这件事，知道哪天可能要切 Luau / 自维护 LuaJIT 分支。
