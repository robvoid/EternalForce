# WeiDU / EEex 踩坑清单（2026-11-30 光剑同步改造中踩到的）

> 只记「症状 → 真因 → 正确写法」，都来自实际安装/实测日志。改脚本前先扫一遍。

## 一、WeiDU 安装期（TP2 / TPH / TPA）

| 症状 | 真因 | 正确写法 |
|---|---|---|
| 所有分支都生效、结果总等于最后一个分支 | `ACTION_IF ~%var%~ STR_EQ ~值~` 不参与实际比较，条件恒真 | 不要用字符串比较分支。需要"按名字取值"时改成 `ACTION_FOR_EACH var IN 字面清单` + 计数器 |
| `PARSE ERROR ... Near Text: "%xxx%"` | `~…~` 字符串里出现了**双引号** | 字符串内只用单引号或不用引号；要写 Lua 表就换别的方案，不要拼串 |
| `PARSE ERROR ... Near Text: END`（行号处看着没问题） | 增删 `ACTION_IF … BEGIN … END` 块后多了一个孤立 `END` | 删块时成对删 `BEGIN`/`END`，改完数一遍 `BEGIN` 与 `END` 出现次数 |
| `PARSE ERROR ... Near Text: -` | LPF/函数参数里写了裸负数（如 `multi_probability1=-5`） | 用 `~-5~`，或改用 `PATCH_IF` + `WRITE_BYTE` 直写 |
| 改完只有部分产物更新、像是"没生效" | 装的是游戏目录里那份 `c4EternalForce/` 副本，不是工作区 | 先同步 `…/c4EternalForce/` 再重装；用 `weidu.log` 与产物时间戳核对 |
| 找不到安装期 `PRINT` 的内容 | 几百个 kit 循环各打一行，散落在 5000+ 行日志里 | `grep` 关键字（如 `[c4efId]`），别指望末尾附近 |

安装失败的第一动作：读游戏目录的 `SETUP-<MOD>.DEBUG`，按 `PARSE ERROR at line N` + `Near Text` 定位，只改那一处。

## 二、IE / EEex 运行时

| 症状 | 真因 | 正确写法 |
|---|---|---|
| 状态变量总被改回旧值；巡检/联动逻辑每秒重复触发 | `opcode 187`（存 local）写成 `timing=1`（永久效果）会被引擎**每 tick 重放** | 一次性标记用 `timing=0`，或用 `SetGlobal("x","Locals",n)` / `EEex_Sprite_SetLocalInt`；换机制时**顺手改变量名**，让旧存档里的残留效果失效 |
| 用一次性 187 清状态清不掉，下一 tick 又变回去 | `opcode 177` 本身就按 duration 留在身上，**每 tick 重新解码一次 EFF**；永久 177 里的 187 等于每 tick 写一次 | 清状态要在后面**追加一条 `timing=9` 的 177**，让它在效果表里排最后、每 tick 最后写；只写一次（tm=0）的时间点再对也会被旧 177 覆盖 |
| 每启用一次技能，存档和效果表都变长 | 永久 177 会一直留在生物身上，每 tick 解码，越叠越多 | 追加新 177 之前先 `321` 清旧：`opcode=321 timing=0 duration=0 parameter2=0 insert_point=0`，`resource` 填**旧 177 的 resref**；321 只看直接挂在生物身上的效果（177 包进去的 EFF 不用管） |
| 日志显示"发了物品"，物品栏里却没有 | `opcode 122` 自带一条按 `duration` 计时的 `123` 移除效果；`ApplyEffect` 默认 `durationType=0/duration=0` → 生成即删 | `EEex_GameObject_ApplyEffect(sp, {effectID=122, targetType=1, res=…, durationType=1, effectAmount=1})` |
| 转职后依赖 CLAB 写的状态没变 | `AddKit()` 只改 kit 字段，**不补发新宗派 CLAB** | 转职响应里紧跟一次该宗派的标识法术，并用 `SetGlobal` 直接写状态兜底 |
| 402 回调毫无反应（连日志都没有） | 402 用 resource 当 Lua **全局函数名**，找不到就静默返回；且名字必须 ≤8 字符、全大写 | 先确认 `M_*.lua` 真的加载、函数名对得上；埋 `print` 面包屑（走 EEex 控制台） |
| 调试日志被刷屏 | `EEex_Sprite_AddLoadedListener` 对场上**每个生物**（含 NPC）各回调一次 | 逐 sprite 处理器对不符合条件的对象**静默返回**，只在真正命中分支打日志 |
| `M_*.lua` 一加载游戏就崩（`0xC0000005`） | `M_*.lua` 在 UI 初始化阶段加载，此时引擎函数不可用 | 顶层只放纯 Lua；引擎调用放到运行期回调里 |
| 时长类效果随玩家改刷新率整体漂移（60 fps 下只有一半、30 fps 下多 11%），且没有任何报错 | `Infinity_GetGameTicks()` 的 ticks/**游戏**秒 **= 30 × Maximum Frame Rate**（`2 × TIMER_UPDATES_PER_SECOND × m_gameTime`，`m_gameTime` 每秒涨 帧率/2），不是固定毫秒：30 fps = 900、60 fps = 1800。写死 `1000` 只在 30 fps 勉强近似 | 不要写死常量：启动时读 `Maximum Frame Rate` 定 `TICKS_PER_SEC = 30 × fps`，所有时长阈值从这一个常量派生；换 30↔60 fps 后重测时长。**别用 `Infinity_GetClockTicks()`（SDL 真实毫秒）反推**——游戏时钟在 60 fps 下比真实时间快一倍，真实 ticks/s ≈ 帧率²（30 → 900、60 → 3600），反推正好得两倍（gsCombatStats 0.26.0 踩过，0.90.4 删除）。详见 `eeex-refactor-plan.md` §9 的 2026-12-10 条目 |

## 三、设计习惯（比上面几条更省时间）

1. **一个映射只定义一处**：如「宗派序号 ↔ 宗派名」这种双侧数据，要么两侧写**同一份字面清单**（并在安装期 `PRINT` 出来核对），要么安装期生成，绝不各写一份平行数组。
2. **改完立刻用安装产物验证**，不要用日志推测：
   ```bat
   dir /b "…\override\c4efId*.spl"
   findstr /i c4efId "…\override\c4JediB.2da"
   ```
3. **症状与假设冲突时查产物**：说过"是场上 NPC 刷的""是你没装对"两次都错了，实际是安装期判定写错。用户否定某个归因就直接排除它。
4. **Lua 改动先桩测再进游戏**：`tools/test_c4ef.lua` 用桩函数覆盖分支，Lua 5.2.4 与 LuaJIT 两边输出要逐字节一致（`fc` 对比）。