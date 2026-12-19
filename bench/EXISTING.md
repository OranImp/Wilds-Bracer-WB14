# 已有武器与兼容检查

新插件从 [L0 观察 SDK](GUIDE.md) 接入。此页用于回归已有路径。请在目标检出目录运行配套工具，避免混用不同分支的生成器。

## 玩家版 2.0.0

[玩家 SDK](../docs/PLAYER_SDK.md)核对武器、会话、原序号、动作路线和一次性付款。`python -B tests/check_weapon_sdk.py` 检查两把武器的授权与拒绝，持有固定公开包时追加 `--release <zip>` 验证实际盾斧回调。

[独立玩家包](../docs/L0_STANDALONE.md#离线构建)由 `tests/check_standalone.py` 验证，盾斧和操虫棍可独立使用。`tests/check_standalone_update.py` 单独验证升级与回退。对照[兼容包](../docs/L0_PLAYER.md)时，`python -B tests/check_player.py` 模拟三种起始武器。`--release <zip>` 另测固定公开包中的盾斧引擎，`--hud02 <zip> --ascendance <1.20 FMM>` 验证兼容包和三文件更新。两种构建均禁止使用旧太刀代测。

按默认键分别检查 G 直接增幅和 Z 增幅出招。盾斧收刀 Z 必须先观察到实际拔刀，再由剑或斧的招式回执结算。只看到开启动作、格数减少或特效出现均不足以认定通过。覆盖旧动作引用、改变武器或改键、请求被拒、长按、重复输入和储备不足。保留 CB07 独立用例作为历史基线，不把它的收刀 Z 结果计入玩家版验收。

[虫棍音画回归](../tests/player/wp10_cues.lua)从正常输入触发，核对开启与到期的声音事件、前臂 001 与 020、重复回调、两种载入顺序及切换清理。用失效模板、访问前缩短的资源槽、外部接管和不同对象的回调验证拒绝路径。模拟器不能确认实际音量、颜色或帧同步，实机记录请注明进场武器及 F9 开关状态。

复现收刀 Z 时，要同时记录物理键、合并虚拟输入和独立手柄输入。只模拟键盘按下无法覆盖 Build 26623353 的故障。[输入用例](../tests/player/driver_input.lua)验证额外攻击信号、松键、真实攻击和失效引用。[盾斧派生用例](../tests/player/wp09_input.lua)使用打包的盾斧脚本，检查合法接招优先、无豆和请求拒绝。条件与实机边界见 [P0 记录](../docs/P0_SAFETY.md)。

## 原生观察包

```powershell
python -B tests/check_l0_sdk.py
python -B tests/check_sdk_diagnostics.py
python -B bench/wb.py inspect wp02
python -B bench/kit.py audit
python -B build.py --l0-sdk
```

太刀保留完整 Ascendance 1.20，仅通过 `tools/wp03_ascendance_120.lua` 观察。盾斧和操虫棍由 `src/native2/host.lua` 登记。自研武器只使用新版 GUI025000。实机验证与离线观察需分开记录。

双刀由[二代清单](../src/native2/weapons/wp02.json)登记。运行 `python -B bench/wb.py check wp02` 验证[候选观察](../docs/wp02.md)，无需旧版引擎或独立安装包。`existing l0` 仍只回归盾斧和操虫棍。

## 盾斧 CB07 历史回归

使用 `python -B tests/check_cb07.py` 在 Lua 5.1 和 5.4 检查按键、显示、归属与异常路径。持有精确 HUD02 基线时，按 [CB07 验收记录](../docs/CB07.md) 运行 `--hud02`，执行实际差异包的入口。该参数与下方历史回归的 `--release` 使用不同输入。

CB07 的生成源为 `tools/build_cb07.py` 及其引用的 Lua 模块。只在离线环境生成两份脚本，保留历史引擎和武器回充机制。当前 L0 共存实测仅用完整太刀 1.20。直接从盾斧进场、从太刀切入盾斧应分别验收。G 重开需同时确认动作、特效、只扣一格和完整计时。

直接盾斧进场的首轮 CB07 已确认特效可见。该轮按键顺序为收刀 G、拔刀 Z。验证拔刀 G 重开时，核对第二次按键、`neutral_last.keyboard_restart`、支付序号和前臂容器清理，单凭增幅次数不能判定输入路径。

## SDK 1.x 兼容回归

```powershell
python -B bench/wb.py existing l0
python -B bench/wb.py existing wp10
python -B bench/wb.py existing wp09
```

第一行覆盖盾斧和操虫棍，后两行用于定位。太刀不进入旧引擎回归。操虫棍的原有动作与打断逻辑在 `src/weapons/wp10_insect_glaive.lua`，盾斧桥接见 `tools/port_ref_weapons.py`。旧输入与状态机的模拟结果不能证明二代能力已接入。

已有经审阅的 v1.2.2-test 全量包时可运行下列命令。脚本核对 SHA-256 `39ae5c6499bdfbb690587a033cc3b86633c7cd614bf1b28e94a6c77e873ee806`，托管引擎只执行盾斧，游戏 SDK 仍为模拟。

```powershell
$zip = (Resolve-Path ../WB14-AllWeapons-Fluffy.zip).Path
python -B bench/wb.py existing l0 --release $zip
python -B bench/selftest.py $zip --l0
python -B bench/kit.py pack l0 $zip --ci
```

兼容包输出在 `dist/bench/`，只供核验已有构建。勿将其用作新增武器的测试包或与观察包叠装。无需为普通新插件准备此压缩包。

## 维护盾斧桥接

`python -B bench/wb.py adapt wp09` 供首次创建盾斧转换入口。已有函数时直接维护现有代码，避免仅改生成文件。运行 `existing l0 --release` 检查转换及对应断言。

首次执行 `adapt` 创建 `refine_wp09(source)` 和 `tests/wp09_host.lua`，让维护者在 `integrate_engine` 后写出引擎前调用同一个函数。空模板会触发 `refinement has no effect`，用于阻止提交空修改。目标分支已有入口时直接复用。不要把参考工程、整份引擎或压缩包提交进仓库。

已在受信环境重新生成盾斧引擎时可用 `existing l0 --generated`，避免重复转换。不得自动运行会清理资源目录的生成脚本。不得更改游戏原件、存档、联机或认证。请用 [PR 清单](PR.md) 单独记录复现步骤、验证结果和缺口。
