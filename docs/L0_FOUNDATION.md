# L0 底座接入与验收

[rc.6-hotfix.9 独立玩家包](L0_STANDALONE.md)自带护腕模型、四点火花与共同回充，完整太刀 1.20 可选。当前独立包的构建和测试请按链接中的步骤执行。下文记录历史兼容版 `2.0.0-rc.5-hotfix.2`。接口版本保持 `2.0.0-rc.5`。P0 单人测试仍在 `rc.3-hotfix.1` 上，助手 1.0.1 只对应那一版。玩家包、默认观察包和 EntryTrace 使用三种互斥的运行方式。完整 Ascendance Long Sword 1.15 始终保留，太刀的动作、扣费、增幅中命中回充、原生 HUD 与护腕仍归原作者。闪避延迟默认关。

## 接入范围

| 项目 | L0 的职责 | 武器或测试者仍需提供 |
|---|---|---|
| P1-01～03 | [显式升级和 2.x 兼容检查](../bench/CONTRACT.md#2x-兼容承诺)、[玩家接口](PLAYER_SDK.md)和五条付费路线 | G、Z 的合法动作入口、确认时机与原账本 |
| P1-04 | 编译已审阅的模块，核对槽位、权限、证据、资产和回归用例 | 新武器源码、实测动作证据、资源来源及授权 |
| P1-05 | 选择护腕动画来源，驱动已核实的通用片段并恢复来源 | 自带动画的能力声明与可选的可逆开关 |
| P1-06 | 申请、让出和释放已有护腕，提供逐武器 F9 开关 | 第三方主动声明或玩家手动让出 |
| P1-07 | 付费后去重，分开处理音库和前臂特效，共用一次猎人效果回调 | 武器自有音画的声明和具体招式特效 |
| P1-08 | GUI025000 主条、格数、计时和切换折算 | 武器基础费用、实际时长和专用副表 |
| P1-09 | 控制器和会话失效、撤销请求、资源清理、故障隔离 | 释放武器私有对象，明确报告清理失败 |
| P1-10 | 按区间记录动作进入和缺失样本，统计观察会话开销 | 同版本游戏中的同名重入、场景对照与帧时间记录 |

## 从观察器到玩家适配器

1. 按[开发指南](../bench/GUIDE.md)在空槽创建只读观察器。已有清单先预览迁移，再显式更新。用 `python -B bench/wb.py inspect wpNN` 核对槽位、观察入口、受信绑定和缺失素材。观察器不会自动获得玩家权限。双刀 wp02 保留作者的模块和测试，尚无战斗接入。
2. 有了可复核的真实证据后，在 [weapons.csv](registry/weapons.csv)、[moves.csv](registry/moves.csv) 和 [resources.csv](registry/resources.csv) 声明归属、动作与资源。在 [player_adapters.json](registry/player_adapters.json) 登记版本、角色、路线、GUI025000、动画优先级和引用。只接受 `observe`、`request`、`confirm` 这三项授权。清单不能指定代码路径。
3. 在 [player_registry.py](../tools/player_registry.py) 的 `APPROVED` 登记路线到 `boost` 或 `driver` 的映射。在 `BINDINGS` 同步声明模块、唯一测试名、拥有者、显示策略、计量和可选素材摘要。新增模块在 `src/player/adapters/wpNN_slug.lua`，按声明顺序编译，最后一个模块调用 `mod.register_weapon(p)`。回归位于 `tests/player/<test>.lua`。不得改写旧太刀或向 1.x 分派追加武器。
4. 新增武器使用 `hosted=False`、`arm="off"`。这里的 off 表示停用旧渲染器。L0 仍会按归属检查已有护腕。`audio`、`effect` 可各选 `weapon`、`shared` 或 `off`。`cost` 和 `seconds` 必须为有限正数，`initial` 不超过三格，`natural`、`combat`、`scar` 分别为自然回复、战斗回复与伤口回复。托管盾斧保留自己的账本。
5. 新素材源文件放在 `assets/wpNN/natives/stm/wb_boost/wpNN/`。在绑定的 `assets` 中以包内小写路径为键，值为文件 SHA-256。构建时核对命名空间、链接、路径冲突、摘要、动作库 ID 和动作列表引用、音库 ID 及特效路径。素材不全时停止完整构建。新增武器素材时不生成 HUD02 差异包。
6. 用 [隔离样例](../tests/check_foundation.py) 对照注册流程和[结算用例](../tests/player/binding_sample.lua)。样例在临时副本选择空槽，使用每格 80、时长 17 秒的模拟账本和合成素材，验证按键、一次性回执、跨武器折算和显示。测试素材与付费路线不进入交付包。真实招式确认与扣费仍遵循[玩家 SDK](PLAYER_SDK.md)。

## 护腕和主条

- 当前独立包的[私有实体模型](PLAYER_SDK.md)随底座提供。已确认本机猎人、投射器、装备和归属后，底座可以挂载自己的实体。原生太刀和其他提供方优先，关节不齐时保留前臂特效。下列条目描述兼容版的已有挂点行为。
- 武器可用 `bracer_animation=true` 保留不可切换的自带动画，明确没有时填 `false`。新适配器缺少声明时保留武器原表现。支持切换时提供 `ready(id)` 和 `set_enabled(id,on)`，均需明确返回 true。通过 `mod.bracer_animation.preference(id)` 查询，用同一接口的 `prefer(id,"common")` 或 `prefer(id,"auto")` 保存。保存失败回到原选择。
- 通用动画只认同一有效护腕的 `it5104_0000` 动作库、唯一动作层和片段 0、1、2。付费后展开，到第 25 帧或读到动作结束时进入循环，正常结束才在原挂点请求收起。从 hotfix.7 起会等私有护腕的 15 帧收起片段播放完成，超时即回收。暂停、失去归属、切换和卸载不向旧层写入。同一轮已展开的动画不在替换挂点上重播。
- 计划接管时调用 `mod.bracer_model.claim(id,who,true)`，等 `released(id,who)` 为真后再接管。已经控制模型的提供方调用 `claim(id,who,true,"active")` 立即撤销写入权。结束用 `claim(id,who,false)`，每个提供方只释放自己的声明。L0 只恢复自己成功修改、仍在原对象上且未被撤权的开关。未声明的第三方可能无法识别。
- 在 F9 勾选“让出护腕模型、动画和前臂特效”可单独让出当前武器的画面。设置保存在 `wb14_all_config.json` 的 `yield_wpNN`。声音与主条开关保持独立。偏好写入失败则恢复原值。没有有效挂点时跳过表现，不创建替代护腕，不改猎人动作层。
- 共享音画跟随实际支付的序号和会话代次。开启和付费重开各触发一次，正常结束才播放收尾音。拔刀、拒绝、免费派生和过期请求不触发。前臂使用 001 持续与 020 闪光，拒绝覆盖原生效果和外来容器。音库未就绪最多等 2.2 秒，开启闪光只在 0.5 秒内尝试。
- 主条只使用私有 GUI025000 的九个控件。显示值为实际储备除以每格费用再乘 200，三格上限 600，计时依据本次实际总时长。换武器按格数保留小数，盾斧 100 点与虫棍 200 点等价。切入太刀让出主条，失去猎人归属时清空转存。GUI 或快照失效时隐藏，不写旧实例。

## 异常与恢复

先保存当前包的清单、具体输入和脱敏的 `wb14_all_status.json` 副本。核对 `player.generation`、`weapon_sdk.last`、`bracer`、`native2.animation`、`cues.wpNN` 和 `resources.last_release`。归属字段说明可用的表现来源，实际播放还需核对计数和画面。

| 现象或标记 | 处理 |
|---|---|
| 清单、素材、动作或配对被拒 | 暂停构建或测试。按原始证据修正登记，再用同一版本的完整包或成对备份恢复，禁止通过改登记摘要绕过。 |
| 动作被拒、未进入或中断 | 撤销回执。若已支付，不再补扣。报告 `release_required` 时先松键，待输入恢复再试。 |
| 仅音库或特效故障 | 查 `cues.wpNN.audio.audio_error`、`visual_error` 和 `cues.wpNN.visual.state`。保留另一通道与原结算，不为补画面重放动作。 |
| `bracer_model.last_release` 为 `revoked` 或 `unverified` | 归属被收回或无法证明原对象仍有效。停止对旧对象写入，保留现场排查第三方，不强行隐藏现有模型。 |
| `switch_weapon` | 本次激活失败，清理已完成。切到不同的可用武器后再回切，不在原武器逐帧重试。 |
| `reload` 或 `resources.last_release.complete=false` | 立即停测并保存 `resources.last_failure` 与 `weapon_sdk.last_error`。清理其他资源、停止接管、丢弃转存。确认归属和版本后再重载，反复出现则退回同批备份。 |

切换前先使输入、回执和攻击上下文失效。控制器单独替换时保留已支付的计量。动作库写入发生异常时，只有当前末项确认为本次追加的对象才允许缩容。卸载只清除当前实例拥有的全局引用和已关闭的盾斧模块缓存。未核实归属的对象留给原所有者。

## 采样统计

保存各自的 `wb14_l0_native2_status.json` 副本。默认观察包轮询，EntryTrace 须精确匹配进入方法，失败后 `entry_mode=unavailable` 并继续轮询。以下命令对照同武器的两个已结束区间，使用前保留原始文件。

```powershell
python -B bench/sdk_status.py poll.json --last --events
python -B bench/sdk_status.py trace.json --last --events
python -B bench/sdk_status.py poll.json --last --compare trace.json
python -B tests/check_sdk_diagnostics.py --benchmark
```

- `coverage` 是本次连续区间的总计。`samples` 为样本数，`pose_gaps` 统计连续采样中无法比较相邻拔刀姿势的间隔。跨会话、长间隔或暂停后重新划段。
- 只有可确认本地归属、相邻姿势和计数的间隔才计入 `entry_samples`。`entry_calls` 是进入调用总数，`same_signature` 统计仅一次进入且动作签名未变的间隔，`multiple_calls` 统计多次进入的间隔。缺字段表示未知。动作帧回绕、同名进入和命中不能独立证明付费成功。
- `edge_count` 记录区间总输入沿，`retained_results` 汇总最近最多 96 条，超出的条数见 `omitted`。输入后的等待窗口最多 24 个采样帧。切走、丢失连续性、下一次按键会结束原判定。
- `session_perf` 取整个观察会话的 Lua 采样计时，报告 `samples`、`mean_ms`、`max_ms`、`clock_errors`。排除状态写盘，无法单独测量原生钩子开销。比较结果中 `mean_ms_delta` 是第二轮减第一轮。模拟耗时不能换算为游戏 FPS。

## 单人验收清单

独立版的界面、声音、开合动作、回充与切换请按[当前验收说明](L0_STANDALONE.md#hotfix8-重点验证)记录。下列清单保留历史兼容版的测试范围。

需另行授权安装和启动。不要动正在使用的 P0 测试环境。每组注明游戏 Build、REFramework 版本、包摘要、1.15 加载情况、当前武器、场景与按键设备。既有 P0 记录按版本保留。原 rc.5 仅完成一次太刀转虫棍的单人实测。热修复待实机验收。

- [ ] 以同一武器测试收刀和已拔刀状态。Z 启动后在起手、动作中及收招前分别短按或按住，检查首招不中断、无第二次扣费、松手无补招。收招后再按可正常出下一招。剑、斧、大车轮分别记录。另试闪避和手动派生。
- [ ] F9 标题应为 `2.0.0-rc.5-hotfix.2`。切换中英文，检查总览、按键、武器招式、HUD 与通用、诊断及 REFramework 入口。重点查看“让出护腕模型、动画和前臂特效”、动画状态和盾斧手柄提示。
- [ ] 玩家版从盾斧和虫棍分别进场。F9 核对版本、闪避延迟默认关闭。验证 G 开启和重开，Z 成功、拒绝和中断的实际动作、费用、主条和声音。收刀 Z 仅拔刀不能通过。
- [ ] 找到可验证的挂点后，记录展开、循环、收起、付费重开和正常到期。对照已有模型、其他提供方、F9 手动让出和重新取得控制。记录前臂 001 与 020 有无叠加、残留。找不到可接管挂点时记为未测。
- [ ] 在小数储备下往返盾斧、虫棍、完整太刀 1.15 与未接入武器，包含按住键、进出帐篷、失去控制、重载。检查储备折算、松键要求、太刀原生主条和命中回充。不得用旧太刀代测。
- [ ] 用两次独立观察会话复核 wp02。固定场景、时长与输入序列，分别使用默认包和 EntryTrace。对照可辨识的同名动作、普通换招、多个进入、帧回绕、无输入和打断。保存录像时间点及两份状态副本，按[双刀记录要求](SDK_COMPLETION.md#记录和对照)标注未覆盖区间。
- [ ] 同场景、相同帧率限制和预热条件下记录两轮游戏帧时间及异常峰值，结合观察会话计时和输入覆盖解释差异。缺少真实帧时间、有效钩子或对照时保持待验收。

## 离线复现与回退

```powershell
python -B bench/kit.py audit
python -B tests/check_sdk_migration.py
python -B tests/check_sdk_contract.py
python -B tests/check_foundation.py
python -B tests/check_weapon_sdk.py
python -B tests/check_player.py
python -B tests/check_sdk_diagnostics.py
```

本地有核验过的 HUD02 与完整太刀原件时，给 `check_foundation.py` 和 `check_player.py` 追加 `--hud02 <HUD02.zip> --ascendance <原作者1.15.zip>`。按[玩家构建说明](L0_PLAYER.md#可复现构建)生成完整包、差异包与清单。正式版只在临时副本[演练迁移](../bench/GUIDE.md#正式版升级演练)，检查 F9 与脚本双向拒载。

本轮源码独立于 rc.4 和 P0，回退开发可直接使用原有检出。HUD02 更新只适用于两份脚本和 WB14 字体均匹配清单 `before` 的基线。恢复时先核对 `after`，整组恢复原有两份 Lua 和字体，再校验 `before`。详见[本地热修复](L0_PLAYER.md#本地热修复)。完整包按原备份和[回退说明](L0_PLAYER.md#手动安装与恢复)处理。两个模组各有独立的 `modinfo.ini`，不能将它们作为游戏运行文件互相覆盖。
