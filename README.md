# Lua 从 0 学（游戏服务端方向）

锚点：**LuaJIT 2.1**（Lua 5.1 ABI），工业界游戏服务端的事实标准。

每课三件事：**概念精炼 → 可运行示例 → 一个练习/对比**。

## 环境准备（在你自己的 PC 上）

只需 Docker，不污染本机：

```bash
# 1. 第一次构建（约 1 分钟）
make build

# 2. 跑第 01 课
make lesson-01

# 3. 想进容器手动玩
make shell        # 然后在容器内：luajit lessons/01-types-and-control.lua
```

不装 GNU Make 也可以，等价命令：

```bash
docker compose build
docker compose run --rm lua luajit lessons/01-types-and-control.lua
```

## 学习路线

### 基础篇 —— 语法与核心数据结构

| 课 | 主题 | 一句话 | 文件 |
|----|------|--------|------|
| 01 | 类型与控制流 | nil/bool/number/string，没有 `++`，没有 switch | `lessons/01-types-and-control.lua` |
| 02 | table | 唯一复合结构：数组、字典、对象、模块都是它 | `lessons/02-table.lua` |
| 03 | 函数 | 多返回值是常态，可变参数 `...` 是栈对象 | `lessons/03-functions.lua` |
| 04 | 字符串与模式匹配 | Lua pattern ≠ regex，更轻、更快 | `lessons/04-string-pattern.lua` |

### 进阶篇 —— Lua 真正强大的部分

| 课 | 主题 | 一句话 | 文件 |
|----|------|--------|------|
| 05 | metatable 与 OO | `__index` 链 = 继承的全部机密 | `lessons/05-metatable-oo.lua` |
| 06 | 闭包与 upvalue | 闭包不是糖，是状态机的最简形式 | `lessons/06-closure.lua` |
| 07 | 协程 coroutine | 单线程跑 N 个玩家逻辑的灵魂 | `lessons/07-coroutine.lua` |
| 08 | 模块与 require | `package.path` + 缓存，是热更新的前置 | `lessons/08-module.lua` |
| 09 | 错误处理 pcall/xpcall | 一个玩家崩了不能拖垮全服 | `lessons/09-pcall.lua` |

### 高级篇 / 服务端实战

| 课 | 主题 | 一句话 | 文件 |
|----|------|--------|------|
| 10 | Lua/C 嵌入原理 | 栈式 API + 轻量 VM = 引擎都选它的原因 | `lessons/10-c-embedding.lua` |
| 11 | LuaJIT FFI 与性能 | `ffi.cdef` 直吃 C 头文件，零开销 | `lessons/11-luajit-ffi.lua` |
| 12 | 热更新 hotfix | upvalue 替换 + 清 require 缓存 | `lessons/12-hotfix.lua` |
| 13 | Actor 模型（mini Skynet） | 协程 + 消息队列，写一个迷你调度器 | `lessons/13-actor-mini-skynet.lua` |
| 14 | 实战：登录 + 房间匹配 | 把前 13 课粘成一个最小游戏服务端 | `lessons/14-game-server-demo.lua` |

## 进度追踪

- [x] 01 类型与控制流
- [x] 02 table
- [x] 03 函数
- [x] 04 字符串与模式匹配
- [x] 05 metatable 与 OO
- [x] 06 闭包与 upvalue
- [x] 07 协程
- [x] 08 模块
- [x] 09 pcall
- [x] 10 Lua/C 嵌入
- [x] 11 LuaJIT FFI
- [x] 12 热更新
- [x] 13 Actor 模型
- [x] 14 实战

> 所有课已完结。实战课跑通后，建议下一步：读 Skynet 源码 → 读 OpenResty `lua-resty-*` → 给 mq 加 epoll 网络层 → 用 FFI 优化热路径。
