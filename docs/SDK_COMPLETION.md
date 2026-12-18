# L0 SDK 2.0.0-rc.5 开发验收

rc.5 新增[通用武器接入、音画归属、资源回收与采样统计](L0_FOUNDATION.md)。继续执行 rc.4 的[兼容约定](../bench/CONTRACT.md#2x-兼容承诺)、[迁移演练](../tests/check_sdk_migration.py)和[接口检查](../tests/check_sdk_contract.py)。下文保留 rc.3 历史记录。rc.5 尚未单人实测。

## rc.5 离线验收

- `python -B tests/check_sdk_migration.py` 在临时副本验证直升、逐级升级、诊断模块、保留格式、写入冲突和正式版观察包构建。
- `python -B tests/check_sdk_contract.py` 对照接口基准，检查真实回调样本与受信状态字段，并故意注入不兼容修改。
- `python -B tests/check_weapon_sdk.py --example-only` 单独运行隔离样例。移除该参数执行玩家接口与异常恢复用例。附加 `--release <固定公开包>` 检查打包后盾斧的三条付费路线。
- [玩家测试](../tests/check_player.py)验证虫棍的两条付费路线、音画异常、切换及双脚本配对。参照[恢复说明](PLAYER_SDK.md#异常与恢复)区分可以松键重试和必须停测的错误。
- [底座测试](../tests/check_foundation.py)验证新武器的临时注册和资源冲突、显示折算、异常释放、反复切换与重载。有固定输入时追加 `--hud02 <zip> --ascendance <1.15 FMM>` 验证包含额外素材的临时包。
- `python -B tests/check_sdk_diagnostics.py --benchmark` 对照两种模拟采样路径。实机复核要求见[单人验收清单](L0_FOUNDATION.md#单人验收清单)。
- rc.5 独立构建，不能将 rc.3 的 P0 实机结果直接写成 rc.5 通过。恢复使用每轮自己的清单和备份。助手 1.0.1 只对应已发布的热修复版。

## rc.3 交付记录

本次在 [rc.2 的 ab95ebb](https://github.com/OranImp/Wilds-Bracer-WB14/commit/ab95ebb9c1ac019308fd9d3df4d4a6227d9749d1) 上接入 [#9 的引用与切换保护](P0_SAFETY.md)，并针对 [3abgtv 的 PR #8](https://github.com/OranImp/Wilds-Bracer-WB14/pull/8) 增加双刀诊断。**rc.3 是开发候选。** 玩家版完成了部分单人验收，[收刀 Z 的后续修复](L0_PLAYER.md#验收记录与剩余项目)仍待复测。两种只读 SDK 的构建结果未受这次修复影响。

| 需求 | 已实现 | 仍需确认 |
|---|---|---|
| 没有增幅字段时观察动作 | [独立诊断回调](../bench/CONTRACT.md#独立诊断回调)记录按键、姿势和字段可见性。原观察器保持原触发条件。 | 同一游戏版本加载完整 1.15 前后的实际字段与类型。 |
| 确认请求与扣费 | [玩家 SDK](PLAYER_SDK.md)接入盾斧手势、剑、斧以及操虫棍手势和付费大车轮。盾斧拔刀静止连续 G 已通过。 | 两把武器收刀 Z、盾斧拒绝输入、完整跨武器切换和长期稳定性。 |
| 生成器、迁移、构建和 CI | [开发指南](../bench/GUIDE.md)覆盖新建、按需启用诊断、升级旧清单、拒绝错误归属和资源冲突。 | 本地模拟无法替代 GitHub 对提交的实际 CI。 |
| 双刀与后续武器 | 保留[双刀原模块](../src/native2/weapons/wp02_dual_blades.lua)及[原测试](../tests/wp02.lua)。新增独立诊断示例。另用临时空槽验证生成器。 | 双刀专属动作和付费仍缺证据。其余 10 个槽位按[登记表](registry/weapons.csv)认领。 |

## 复核 PR #8

原作者在正式版 Build `26623353` 的单人训练场只加载了 rc.2 观察包，未加载 1.15 提供方。该环境的猎人状态有 26 个字段，读取 `_AscendanceBoostAbility` 得到空值，相关五个类型没有定义。此结论仅适用于所记录的环境。rc.3 把**定义是否可见、实例字段读取结果、储备数值、请求回执**分开显示。

| 状态 | 可据此判断的事实 |
|---|---|
| `field=missing` | 本次枚举的猎人状态字段中没有该项。`field_count` 来自实际枚举，不预设 26。 |
| `field=present`，`field_read=nil` | 此时可见字段定义，实例值为空。`unreadable` 表示读取出错或对象失效。 |
| `ability=no_status` 或 `unavailable` | 本帧无法提供原生增幅快照。储备和激活序号未知。有效的本地输入与姿势仍可独立记录。 |
| `ability=observed`，`gauge=0` | 确实读取到零储备。 |
| `request.result=unavailable` | 本帧存在符合条件的按键，但没有可用的原生请求适配器。`request=null` 表示当前样本没有可核对的新请求。 |
| `observation=attached / uncertain / unconfirmed` | 半途接入、证据中断或回执不充分。等待新的可信增幅序号。 |
| `entry_mode=poll / hook / unavailable` | 分别为默认轮询、附加进入计数已安装、附加计数不可用。`entry_calls` 缺失和零次含义不同。 |

`diagnostic.types` 按下表列出元数据。每项为 `present`、`missing` 或 `unknown`。类型存在并不能证明可以调用对应的方法。

| 键 | 检查的类型 |
|---|---|
| `hunter` | `app.cHunterBoostAbility` |
| `ascendance` | `app.AscendanceLongSword.cHunterBoostAbility` |
| `boost_on` | `app.PlayerCommonSubAction.cBoostOn` |
| `boost_off` | `app.PlayerCommonSubAction.cBoostOff` |
| `passive` | `app.PlayerCommonActionComponent.acBoostPassiveTrigger` |

### 记录和对照

1. 用 `python -B bench/wb.py inspect wp02` 核对双刀观察模块与诊断模块。用 `python -B build.py --l0-sdk` 构建默认观察包。仅为复核同名动作时，另用 `python -B build.py --l0-sdk --trace-entry` 构建 EntryTrace。两者使用同一个入口，一次只能安装其一。不要叠加玩家包或独立武器入口。
2. 单人实测需另行授权。保留已经安装的完整 1.15。无提供方的对照可以使用独立隔离环境或已有诊断记录，禁止降级太刀。分别记录 Build、REFramework 版本、包摘要、提供方实际加载情况、武器、起始状态和输入设备。
3. 先记录静止、收刀 G、收刀 Z、拔刀 G、拔刀 Z 和松开，再记录普通鬼人闪身与回避按下沿。分开记录菜单、切换和中断。观察包没有战斗写入。出现异常即停止。
4. 每轮保存 `wb14_l0_native2_status.json` 的副本。当前段与最近结束且有输入的区间分开保存。结束后的下一段非空记录会覆盖上一次历史。状态文件不可当作完整逐帧录像。

```powershell
python -B bench/sdk_status.py live.json --events
python -B bench/sdk_status.py previous.json --last --events
python -B bench/sdk_status.py first.json --last --compare second.json
```

命令只读指定副本。`--last` 选中已结束的诊断，不返回历史付款、储备或计时作为当前值。`--compare` 要求同一武器的两条有效诊断，按命令行顺序显示变化。两次环境由测试者标注。报告不会推断 1.15 的安装情况。旧 rc.2 状态仍可查看基础读数，无法还原当时没有保存的帧。

### 怎么读双刀数据

- 在 `retained_dodges` 查看保留的回避按下沿、可配对数、按键前处于普通库 `20/86–88` 的数量，以及单独的 `bank_520` 数量。分组使用按键**前一条**有效采样，区间为 `<35`、`[35,48)`、`[48,50)`、`>=50`。完整区间的累计数另见运行中 `diagnostics.wp02.data`。不得用这些区间决定战斗许可。
- `before`、`pressed`、`last_old`、`after` 分别是按键前、按键当次、变化前最后一条、变化后第一条观测。`at` 是当时读取的动画帧，`frame` 是更新编号，`delay` 是更新次数差。旧动作真实的退出时刻可能在两次采样之间。缺失值保持缺失。
- 原作者首轮共 56 次回避，27 次按键前在普通库，四组计数依次为 12、13、0、2。补充轮共 19 次，`49.08` 和 `49.70` 两次分别延迟 2、1 次更新，`50.56`、`53.82`、`50.64` 三次当次变化，`46.30` 一次延迟 13 次更新。原始逐帧文件未提供。回归采用这些已披露的片段值和延迟，其他姿势与中间帧均为合成输入。
- `same_signature` 只代表相邻采样动作标识相同且期间收到一次本地进入调用。多次调用、帧倒退、动作变化、采样中断分别记录。进入调用不证明该动作最终生效、命中或成功购买增幅。不能将普通库的 50 帧推断套到 DEMO 的 48 帧、扩展库 520、第二段或落地。

## 离线验收

```powershell
python -B tests/check_sdk_diagnostics.py
python -B tests/check_weapon_sdk.py
python -B tests/check_sdk_readiness.py
python -B tests/check_l0_sdk.py
python -B tests/check_player.py
python -B bench/kit.py audit
python -B bench/selftest.py --l0
```

若已有核验过的公开基线，可加做下列检查。构建器不自动下载原件。

```powershell
python -B tests/check_weapon_sdk.py --release WB14-AllWeapons-Fluffy.zip
python -B tests/check_sdk_readiness.py --release WB14-AllWeapons-Fluffy.zip --report
python -B tests/check_player.py --release WB14-AllWeapons-Fluffy.zip
```

| 检查 | 本地范围 |
|---|---|
| [独立诊断](../tests/check_sdk_diagnostics.py) | Lua 5.1 和 5.4 各 20 组，含默认轮询、进入事件、回退、插件错误隔离和记录对比。 |
| [玩家 SDK](../tests/check_weapon_sdk.py) | 每种环境 68 组，覆盖两个 Lua 宿主模拟和一次 Lua 5.4 打包盾斧，共 204 组。另有 13 组实际脚本路线计数和 19 组清单拒绝。 |
| [玩家回归](../tests/check_player.py) | 三种起始武器、切换保护、默认和可选闪避延迟、GUI025000、收刀出招、操虫棍护腕音画和盾斧共用回调。观察插件仍无音画写入权限。详细范围见[玩家文档](L0_PLAYER.md)。 |
| [历史对照](../tests/check_sdk_readiness.py) | 保留原生可用性基准与早期纯 Lua 草案。含固定基线时为 154 次。`tests/sdk_draft` 不进入任何成品，不能用这组结果代替玩家 SDK 检查。 |

这些组数包含同一场景跨 Lua 版本或不同引擎的重跑。尚未验证新的原生能力提供方、双刀战斗动作、同名重入的实机覆盖率和长期性能。
