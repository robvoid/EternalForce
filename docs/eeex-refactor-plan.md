# 永恒原力 EEex 化改造方案

> 目标：把"靠全局/观察者脚本轮询"的机制搬进 Lua，让 BCS 侧只剩薄入口。
> 本文是方案 + 进度台帐；分组的逐块审计见同目录 `observer-bird-audit.md`，踩坑细节见 `weidu-eeex-pitfalls.md`。
> 基线：**v5.0**（提交 `6075a08`，EEex 硬依赖）。旧基线 v4.5 的数字保留在 §9 变更记录里做对照。

## 1 为什么改

`lib/script.tpa` 把 `observer.baf` 拼好后 `EXTEND_BOTTOM` 进 `c4efOBV1..6` 六份脚本（六份内容完全一样）。每份原本装 ~316 个 IF 块，主要开销来自"每 tick 把所有条件重算一遍"，其中大量是幂等校正（"如果少发了就补发"）和状态机推进（"等级/侵蚀/声望到线了就转职"）。

改成 EEex 后，判定集中在一处 Lua，BCS 只保留触发入口，条件重算从"每块一组触发器"变成"一次函数调用"。

## 2 已定的约束（用户拍板）

1. **关键形态/等级由 CLAB 写 local**，Lua 读 local 决定行为；混合形态（部分脚本、部分 Lua）可接受。
2. **1 秒一次的轻量去重可接受**（用于幂等校正，不做重逻辑）。
3. Lua 必须同时跑 **Lua 5.2.4 与 LuaJIT 2.1**，两边输出逐字节一致（`tools/test_c4ef.lua` 127 条断言）。
4. **v5.0 起硬依赖 EEex**：`c4EternalForce.tp2` 有 `REQUIRE_PREDICATE FILE_EXISTS_IN_GAME ~M___EEex.lua~ @-20000`，
   `lib/_always.tph` 的 `c4ef_eeex` 由该判定给出。`c4ef_lua_sabre=0` 的回落分支已不可达（剑式菜单与 HLA 对账的脚本块已删），
   要回落只能用 4.5 版。

## 3 现有架构

| 文件 | 作用 |
|---|---|
| `lib/script.tpa` | 拼装观察者脚本；EEex 分支装 `lua/M_C4EF.lua` + 生成 `lua/C4EFStr.lua`（提示文本 strref 表） |
| `lib/sabre_checks.tph` | 生成宗派标识法术 `c4efId1..6`（各挂 402 `C4EFSYNC` + `C4EFJJ`）与巡检入口 `c4efSabF` |
| `lua/M_C4EF.lua` | 光剑同步（`C4EF_SyncSprite`）、剑式菜单对账（`C4EF_SyncStyleMenu`）、HLA 对账（`C4EF_SyncHLA`） |
| `baf/sabre_fixup.baf` | 单份全局脚本：每槽 1 秒一次，只负责叫 Lua 看一眼（3 块） |
| `lib/sabre_checks.tph` / `lib/skills_HLA.tph` | 9 个 HLA 的 `AP_C4EF*W` 拾取包装（177 登记 + 171 发放） |
| `baf/*.baf` | 其余观察者逻辑源文件 |
| `baf/kit_upgrade.baf`、`baf/alignment_change.baf` | 转职/堕落/救赎状态机（10 处 `AddKit`） |

## 4 进度台帐（按机制）

块数按源文件顶格 `IF` 计数 + `script.tpa` 里的循环次数得出，与 `c4efOBV1.bcs` 反编译段数一致（2026-12-09 为 **41 段/只**，6 只合计 246）。

| 机制 | 源文件 | 每份块数 | 状态 | 迁移方式 |
|---|---|---|---|---|
| 光剑给/收 | `sabre_check.baf`（160）→ `sabre_fixup.baf`（3） | **3**（原 160） | ✅ 已完成 | 402 + `AddLoadedListener` + 1 秒巡检入口 |
| 剑式菜单发放 | `styles_switch_skill.baf` 前 8 块 | **0**（原 8） | ✅ 已完成 | CLAB `ABILITY7`（3/6/9/12/15 级列）+ `c4efId*` 的 402 `C4EFJJ` |
| HLA 学习补发 | `skills_HLA_1/2.baf` | **0**（原 19） | ✅ 已完成 | `AP_C4EF*W` 拾取包装 + `C4EF_SyncHLA`（读档/换宗派） |
| 七型持续与还原 | `styles_form7_last/end/fallback.baf`（已删） | **0**（原 60） | ✅ 已完成 | Lua 单写者：入口 `402 → C4EFJS0`、堕落 `402 → C4EFJS1`、读档 + 每秒 `c4efSabF` 巡检 `C4EF_SyncForm7`；`Form7Start` 用 `Infinity_GetGameTicks`（运行时按 `Maximum Frame Rate` 取 30 × fps，见 §9 的 12-10 / 12-11 条目），时长 12–60 s + 120 s 硬上限 |
| 侵蚀状态↔图标 | `erosion_icon_1/2.baf` | **0**（原 31） | ✅ 已完成 | 技能挂 `402 → C4EFER*`（每次施法 ±n 一次），Lua 写 local + 施放 `c4efEI%d`；读档清旧递增泵并 clamp |
| 转职推进 + 堕落/救赎 | `kit_upgrade.baf` + `alignment_change.baf` | 14 | 未搬 | 状态机（无升级/声望事件 → 需调度器） |
| 双剑 C/D 冲突提示 | `sabre_check_both.baf` | 8 | 未搬 | 并进 `C4EF_SABRES` 同源校正 |
| 护甲补发 | `armor_check.baf` | 5 | 未搬 | 幂等校正（无装备事件 → 需调度器） |
| 剑式 4/5/西斯2 开关 | `styles_abilities.baf` | 5 | 未搬 | `See()` 求值 + 调度器 |
| 西斯帽子补发 | `styles_switch_skill.baf` 末 2 块 | 2 | 未搬 | 幂等校正 |
| 观察者自身维护 | `_Exists_Timer` | 2 | 随鸟一起删 | — |
| 专攻选择弹窗 | `choose_prof.baf` | 1 | 未搬（有意保留） | 弹窗失败后每 6 秒重试，是自愈兜底 |
| 遇敌计时 | `see_enemy.baf` | 1 | 保留 | 单块廉价 |
| **合计** | | **41 / 份 × 6 份 = 246 块实例** | 已搬 275（原 316 的 87%） | |

## 5 三种迁移模式

| 模式 | 用途 | 现状 |
|---|---|---|
| **A. 事件驱动**：`opcode 402` 回调 | 状态刚变化（转职、学技能、换专攻、换剑式菜单、侵蚀度增减）时立刻同步 | 已用于光剑、剑式菜单、HLA、侵蚀度；`c4efId1..6`、`c4efPF[1-3]0`、`c4ef50[4-6]`、`c4efSabF`、`erosion_value` 里的 27 个技能都挂了 402 |
| **B. 加载时一次**：`EEex_Sprite_AddLoadedListener` | 换图/读档补正；对场上每个生物都会回调，不匹配必须静默返回 | 已用于光剑 → 剑式菜单 → HLA → 侵蚀度（清旧递增泵 + 图标重建） |
| **C. 周期决策** | 没有事件可挂的"状态机推进/装备/战斗" | **未定**：EEex 缺装备变化、角色升级、战斗开始结束三类事件；候选 `EEex_Opcode_AddListsResolvedListener`（频率与暂停行为未实测）或 `.menu` 每帧 tick |

## 6 分阶段计划

| 阶段 | 内容 | 块数变化 | 状态 |
|---|---|---|---|
| 1 | 光剑给/收 → Lua | −157（160→3） | ✅ |
| 2 | `sabre_check_both` + `armor_check` + 帽子：并入 `M_C4EF.lua` | −15 | 待做（需调度器或事件） |
| 3 | `skills_HLA` → AP_ 包装 + 读档/换宗派对账 | −19 | ✅ |
| 4 | `styles` 前半（菜单发放）→ CLAB + 402 | −8 | ✅ |
| 5 | 七型：入场去重 60→9 | −45 | ✅ |
| 6a | 侵蚀图标 → 402 记账（Lua 单写者）+ 删 31 块轮询 | −31（31→0） | ✅ |
| 6b | `styles_abilities` + `kit_upgrade` + `alignment_change` | −19 | 待做（前提：先选定调度器） |
| 6c | 七型状态机整体搬 Lua（9 启动 + 6 还原 + 1 兜底） | −16（57→41） | ✅ |
| 7 | 收尾：删 `create_observer`、`baldur.*.bcs` 生成块、`c4efOBV*`、`C4EF_DEBUG=false` | −剩余 | 待做 |

## 7 每阶段的完成判据

1. 从 `script.tpa` 的拼装清单里删掉对应源文件，观察者块数确实下降（安装后反编译 `c4efOBV1.bcs` 数段）。
2. 安装产物核对：`override` 里新 resref 齐全，DEBUG 无 `ERROR`/`Stopping`，`ni validate` 全 ok。
3. `tools/test_c4ef.lua` 桩测扩展通过，Lua 5.2.4 与 LuaJIT 输出一致。
4. 游戏内实测对应行为（发剑/转职/学技能/侵蚀图标/七型）。

## 8 待确认 / 未决

- **调度器选型**：候选收窄为 `EEex_Opcode_AddListsResolvedListener` 与 `EEex_AIBase_AddScriptingObjectUpdatedListener`，
  两者的触发频率（含暂停时是否停）都未实测；不实测就没法动剩余 41 段（侵蚀与七型已搬走）。
  `.menu` tick 已排除——它是 UI 渲染路径驱动的，只在菜单在栈上且活动界面匹配时求值，不能当后台调度器（见 `observer-bird-audit.md` §10.1）。
- **侵蚀度已改成 Lua 单写者**：技能只挂一条 `402`（`timing=0`），值每次施法只变一次；老档里的永久 `177 → 309` 递增泵在读档时用 `321` 按 res 清掉，>29 的值 clamp 到 29。剩余风险只有「新技能忘了登记进 `erosion_value`」和「402 回调本身不可用」，两者都能在安装产物里查（`ni info` 看 402 的 resource）。
- **内容侧残留（用户暂缓）**：`58→112` 带物品移除的解除、`319` 宗派物品可用性限制、七型禁切换。
- **存档兼容**：换机制时顺手改变量名（`c4EF_CurKit`→`c4EF_CurrentKit` 就是这么做的），让旧存档里的持久效果失效。

## 9 变更记录

- 2026-11-30 建文档。阶段 1（光剑）完成并推送；其余按 §6 顺序推进。
- 2026-12-01 七型入场块去重（54→9）：等级循环从剑式循环里拆出来。块数 154 → 114。
- 2026-12-08 **v5.0**，EEex 硬依赖：
  - 剑式菜单发放 8 块 → CLAB `ABILITY7` + `c4efId*` 的 402 `C4EFJJ`（新增 `C4EF_SyncStyleMenu`）。
  - HLA 19 块 → `AP_C4EF*W` 拾取包装（修爆发升级后 604/605 被 `AddKit` 抹掉）+ `C4EF_SyncHLA`（读档/换宗派）。
  - 光剑同步重写：`KitOf` 改用 `EEex_Trigger_EvalConditionalStringAsAIBase` 探 kit（老档 `c4EF_CurrentKit` 缺失不再误判）；
    巡检计时器改 per-slot `c4EF_SabChk%PN%`，`ReallyForceSpellRES`→`ApplySpellRES`；提示文本改 `C4EFStr.lua`。
  - 观察者块数 114 → 87（HLA 19 + 剑式学习 8 迁走）。
- 2026-12-08 七型收尾（本文件更新时同批）：
  - 永久 177 去累积：进入七型 / 七型标记 / 还原 / 切换子法术 / 西斯堕落五处，追加新 177 前先 `321`（`parameter2=0` 任意 timing、
    `insert_point=0` 排第一）清掉同 resref 的旧 177；旧档残留会在下一次对应法术执行时被清掉。
  - 新增兜底块 `baf/styles_form7_fallback.baf`：戴着七型帽、计时器已过期、但 `c4EF_Jedi_Style ∉ 1..6` 时退回一型
    （六条还原块按上一个剑式匹配，变量是 0 时一条都命中不了 → 七型永久）。块数 87 → 88。
- 2026-12-09 侵蚀度 → Lua（块数 88 → 57）：
  - 根因：技能挂的是永久 `177 → 309 Increment`，op177 每 tick 重解码 EFF → 侵蚀值一路冲过 29；
    图标块只认精确 1..29（且 `erosion_icon_1` 第 2 块把「=0」写成了 `<0`），所以头像上永远看不到图标。
  - 改法：`erosion_value` 的 27 个技能各挂一条 `402 → C4EFER1..5 / C4EFERM`（`timing=0`，只触发一次），
    Lua `ErosionAdd` 写 `c4EF_Erosion_Stat`（0..30）并施放 `c4efEI%d` 换图标；七型入场 `+5` 同样改 402。
  - `c4efES0` 保留为「归零」法术，内容换成 `402 → C4EFER0`，`alignment_change.baf` 的 6 处调用点不用改。
  - 读档 `C4EF_SyncErosion`：用 `321` 清掉老档身上遗留的 7 个递增泵 EFF，>29 的值 clamp 到 29；
    西斯侧不记这个数（与旧脚本「见到非 0 就归零」一致）。
  - 删除 `baf/erosion_icon_1/2.baf` 与 `script.tpa` 里的 29×追加；`c4efES1..5 / ES-1` 的 EFF 不再生成。
  - `tools/test_c4ef.lua` 扩到 96 条断言（两运行时 0 failure）。尚未进游戏实测。
- 2026-12-09 剑式/光剑机制核对（**未改代码**）：见 `docs/saber-style-mechanics.md`。
  - 七型剑式是头盔槽的 `c4efJj1..7.itm`，与武器无关；光剑专属只有持剑专攻（prof 1/2/3）与 HLA 精通（11/12/13）。
  - 「普通剑视为光剑」的推荐路径已写出（`c4efFW*` + 402），唯一硬前提是 `248/272` 在 creature 上可用，**尚未实测**。
  - 顺带记录：`c4efJW/SW4*`（JediB/SithA 精通系列）仍挂基础 PF，真正精通 PF 在 `W3*`。
- 2026-12-09 七型状态机 → Lua（块数 57 → 41）：
  - 根因（秒没）：`c4EF_Jedi_Style_Form7` 的「复位成 0」是永久 `177→187`，要等 effect tick 才写；
    而帽子（`143`）与 `Jedi_Style` 是立刻生效的。旧档留下的 `Form7=1` 或脏标记在点七型的那一瞬还没归零，
    还原块就先命中 → 看起来「点完立刻退回原剑式」。手动切走也被七型帽的 `206` 挡住，所以触发源基本是旧档/跨版本。
  - 改法：删 9 个启动块 + 6 个还原块 + 1 个兜底，状态改由 Lua 单写者维护：
    入口 `c4efJj7-` 挂 `402 → C4EFJS0`（清旧 `177` 写入者、`Form7=1`、`Form7Start=Infinity_GetGameTicks()`），
    读档 `C4EF_SyncForm7(sp, true)`（清旧写入者 + 对账），运行中借 `c4efSabF` 的每秒 402 走 `C4EF_SyncForm7(sp)`；
    堕落 `c4efSj[12]-` 的 `177` 改 `402 → C4EFJS1`（归零）。
  - 时长 = `6 + 6*档位`（18–19 级 12 秒 … 34 级以上 60 秒）+ 120 秒硬上限；`Infinity_GetGameTicks` 走的是「30 × 帧率」的游戏时钟、暂停冻结（单位口径见下面两条修正，**以 2026-12-10 那条为准**）。
    没有起始时刻（老档/异常）一律按到期还原；上一型 `Jedi_Style ∉ 1..6` 时退回一型（沿用原 fallback 语义）。
  - 删除 `baf/styles_form7_last/end/fallback.baf`、`c4efJj7Y.spl` 与两个标记 EFF；`script.tpa` 的 16 次追加去掉。
  - 已装产物核对：`c4efOBV1.bcs` **41 段**、无任何 `c4efJj7`/`Form7` 引用；`c4efJj7-` = 321(Y)+321(Z)+402 JS0+402 ER5+143；
    `c4efJj71..76` 不再含 321(Y/Z) 与 177(Z)；`ni validate --strict` 9 支全 ok。
  - `tools/test_c4ef.lua` 新增七型一节（武装/12 秒与 60 秒到期/切走只清标记/入口与堕落 402/读档清写入者），两运行时 0 failure。**尚未进游戏实测。**
- 2026-12-09 七型计时单位修正：`FORM7_TPS` 从 30 改为 **1000**。（⚠️ **已被 2026-12-10 那条取代**：1000 只在 30 fps 下近似成立，60 fps 下会短一半。留在这里作为历史记录，别名别再照抄。）
  - 当时的判断：`Infinity_GetGameTicks()` 实测像**毫秒**（gsCombatStats 2026-12-05 游戏内校准：3 秒墙钟涨 2460–2940），
    EEex 文档写的 `m_gameTime × TIMER_UPDATES_PER_SECOND(30)` 与实际不符。按 30 算阈值小 33 倍，
    12 秒的七型约 0.36 秒就被判到期（又会表现成「秒回」）。
  - 同步：`tools/test_c4ef.lua` 的时钟桩改为按毫秒推进；断言数与两运行时结果不变（125 条 / 0 failure）。**仍需进游戏确认一次实际时长。**
- **2026-12-10 时钟单位定案（以本条为准）：`Infinity_GetGameTicks()` 的 ticks/秒 = 30 × 帧率。**
  - 真因：返回值的定义是 `2 × TIMER_UPDATES_PER_SECOND × m_gameTime`——`m_gameTime` 固定 15 Hz，
    `TIMER_UPDATES_PER_SECOND` 跟「Maximum Frame Rate」走 → **30 fps = 900、60 fps = 1800**。
    它不是固定毫秒；2026-12-05 量到的「毫秒级」只是 30 fps 的 900 落在噪声里（低帧率下按 1000 算已经多报 11%）。
  - 证据：gsCombatStats 用户把游戏刷新率改成 60 后，统计出的 DPR 只剩实际的一半（时长算长 1.8 倍）；
    该 mod 0.26.0 先把比例改成「读 `Maximum Frame Rate` → 30 × fps」（正确），但同时加的
    「SDL 毫秒实测校准」是错的：`Infinity_GetClockTicks()` 量的是**真实秒**，而游戏时钟在 60 fps 下
    比真实时间快一倍（`m_gameTime` 每秒涨 帧率/2），真实 ticks/s ≈ **帧率²**（30 → 900、60 → 3600）——
    校准把 1800 抬成 3600、日志写成「帧率≈120」，0.90.4 把校准整段删掉、比例只认配置值。
  - 对七型的含义：`FORM7_TPS = 1000` 在 30 fps 下偏长 11%（12 秒 ≈ 13.3 秒），
    在 60 fps 下只有 **0.55 倍**（12 秒 ≈ 6.7 秒，60 秒 ≈ 33 秒）——表现是「七型提前消失」，
    不是秒回，所以不会像 12-09 那次那么显眼。**用户当前是 60 fps，这条是实打实生效的偏差，待修。**
  - 正确写法（照 gsCombatStats 0.26.0 的定比例部分）：别写死常量。启动时读 `Maximum Frame Rate` 定
    `TICKS_PER_SEC = 30 × fps`，手写 `TICK_SCALE` 可覆盖；所有时长阈值（七型时长、120 秒硬上限、巡检间隔）
    从这一个常量派生。**不要拿 `Infinity_GetClockTicks()` 反推比例**（真实秒 ≠ 游戏秒，见上条）。
    换 30↔60 fps 后必须重测一次时长。
- 2026-12-11 七型计时按帧率取比例（落实 12-10 定案，代码已改）：
  - `M_C4EF.lua` 删掉写死的 `FORM7_TPS`，改 `Form7Tps()`：读 `Program Options / Maximum Frame Rate` → `30 × fps`，
    读不到按 30 fps（900）；`c4EF_Form7Start` 的注释从「毫秒」改成「ticks（30 × 帧率）」。
    比对仍是 `(now - start) >= 时长(秒) × ticks/秒`，所以 30 fps 与 60 fps 下都是 12–60 秒游戏时间。
  - `tools/test_c4ef.lua` 的时钟桩改成按 `30 × fps` 推进，并新增 60 fps 用例（11 秒不到期 / 12 秒到期还原二型）——
    若仍写死 1000，这条会在 11 秒前就还原、用例失败。断言 125 → **127 条**，两运行时 0 failure、输出一致。
  - 仍待进游戏确认：60 fps 下七型的实际持续时间与 120 秒硬上限。
