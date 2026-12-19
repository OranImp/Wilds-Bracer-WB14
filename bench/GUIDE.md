# 从武器认领到 L0 观察插件 PR

## 1. 选对基线

查看[武器登记](../docs/registry/weapons.csv)和现有 Issue，先核对本地猎人的 `get_WeaponType()`。开发基线为 [L0 观察 SDK 2.0.0](../docs/L0_SDK.md)。从上游最新 `main` 派生功能分支，向 `main` 提交草稿 PR。使用当前检出的工具。旧 bench 分支的生成器会走 SDK 1.x。

在自己的 Fork 中设置好 upstream 后执行以下示例。将 wp00 和 sample 替换为已核实的编号及英文短名。已有模块直接修改，勿再次生成。

```powershell
git status -sb
$base = "main"
git fetch upstream $base
git switch -c feat/wp00-sample "upstream/$base"
git rev-parse HEAD
python -B -c "import build; print(build.L0_VERSION, build.L0_SDK_VERSION)"
python -B bench/wb.py inspect
python -B bench/wb.py demo
```

保存 `git rev-parse HEAD` 输出的基线 SHA。两个版本都应为 `2.0.0`。`demo` 在临时目录选择空闲编号，生成观察器并验证打包入口。若缺少 `src/native2/sdk.lua` 或看见生成器改动 `test_wb14.py`，请先检查分支和工具版本。

## 2. 生成观察器

```powershell
python -B bench/wb.py new wp00 sample
git status --short
python -B bench/wb.py check wp00
```

| 文件 | 职责 |
|---|---|
| `src/native2/weapons/wp00.json` | 声明 SDK、GUI025000 和自带护腕动画能力。 |
| `src/native2/weapons/wp00_sample.lua` | 实现 [观察回调](CONTRACT.md)，只处理传入的标量副本和本武器诊断表。 |
| `tests/wp00.lua` | 模拟键鼠、手柄及原生状态变化。补充武器特有的正反例、长按、打断和拒绝分支。 |
| `docs/wp00.md` | 记录证据、基线、限制、验收和回滚。 |

`new` 拒绝重名文件和已占用槽位。无须改动公共构建器或测试分派。已有 1.x 贡献请参阅[迁移表](CONTRACT.md#从-sdk-1x-迁移)，保留动作研究和实测记录。

已有插件直接运行 `python -B bench/wb.py check wp02` 等检查。以[双刀](../docs/wp02.md)为例，判断闪身需要前后两个有效动作样本和同一增幅序号。读取失败须丢弃配对，不能沿用旧帧或猜测缺失的库号。

### 按需记录未增幅时的输入

新武器可把上面的创建命令换成 `python -B bench/wb.py new wp00 sample --diagnostics`。生成器会额外写入 `wp00_diagnostics.lua`，并在清单增加 `diagnostics`。已有当前版本的插件可以按下列步骤增量接入。旧清单先按下一节迁移，不要重建模块。

```powershell
python -B bench/wb.py diagnostics wp00 --dry-run
python -B bench/wb.py diagnostics wp00
python -B bench/wb.py inspect wp00
python -B bench/wb.py check wp00
```

上述步骤不会覆盖原模块、测试或接入报告。详细字段见[独立诊断回调](CONTRACT.md#独立诊断回调)。双刀已经接入。先用默认包复核按键和普通动作，需要同名重入证据时另建 `python -B build.py --l0-sdk --trace-entry`。对照[PR #8 的采样步骤](../docs/SDK_COMPLETION.md#记录和对照)，保留实际环境记录。禁止同时安装两个观察包或叠加玩家入口。

### 迁移已有观察器

已有 alpha.2、rc.2、rc.3、rc.4 或 rc.5 插件时，先在保留原作者提交的开发分支上同步 2.0.0 工具。以下以 wp00 为例。命令只处理已有清单，不创建插件。先审阅模块和测试，再做本地回归。

```powershell
python -B bench/wb.py migrate wp00 --dry-run
python -B bench/wb.py migrate wp00
git diff -- src/native2/weapons/wp00.json
python -B bench/wb.py check wp00
python -B bench/kit.py audit
```

`migrate` 保留模块、诊断、编码、换行和字段顺序，只改目标清单的 `sdk` 字段。rc.3、rc.4 与 rc.5 可保留独立诊断。alpha.2 或 rc.2 中声明诊断会被拒绝，应先核对来源。重复执行不再写入。它会检查编号、GUI025000、动画声明、模块归属与接口，不执行插件。如有多个旧清单，逐个迁移后再运行 `check` 和 `audit`。清单版本仍须精确匹配。alpha.1 或 1.x 先按[接口约定](CONTRACT.md)人工移植，不能只改版本号。

记录中保留原始来源、版本与验证范围。补测 G 直接增幅和 Z 增幅出招的输入沿、收刀、重开、换武器、丢帧及失效引用。`sample.serial` 为空时停止依赖激活序号的判定。跨帧比较动作还要检查 `sample.motion_continuous`。日志里记录输入不代表武器已经发动。

### 正式版升级演练

当前 `build.py`、玩家登记表、观察清单和 `bench/sdk_status.py` 的默认格式已统一为 `2.0.0`。升级已有插件时只迁移它自己的清单。用 `python -B tests/check_sdk_migration.py` 在临时副本演练旧版直升、逐级迁移、重复执行与写入冲突。`python -B tests/check_installer.py --catalog-only` 核对玩家构建号、安装助手版本和内置摘要。保留已发布包的清单与摘要。

## 3. 验证实际打包入口

```powershell
python -B bench/wb.py check wp00
python -B bench/wb.py check wp02
python -B bench/kit.py audit
python -B tests/check_l0_sdk.py
python -B tests/check_sdk_diagnostics.py
python -B tests/check_sdk_migration.py
python -B tests/check_sdk_contract.py
python -B tests/check_foundation.py
python -B tests/check_weapon_sdk.py
python -B tests/check_cb07.py
python -B bench/selftest.py --l0
python -B build.py --l0-sdk
```

- `check` 解开临时生成的 L0 包，在 Lua 5.1 和 5.4 执行同一份 autorun 脚本，验证武器归属、接口版本、输入隔离、无额外结算、能力缺失、暂停、帐篷、切到操虫棍、切回和卸载。插件用例可用 `p.observation`、`ability`、`keyState`、`padState`、`tick(n,dt)`。只改模拟输入和能力，不能改真实储备。
- `audit` 检查所有清单和候选用例。只加入旧注册表、孤立模块、错误版本、旧 HUD 或旧 API 均应失败。CI 的负向测试会打印预期的 `PASS rejected`。
- 构建结果为 `dist/WB14-L0-SDK-2.0.0.zip`，只有 modinfo 和统一观察脚本，不需要旧包素材。勿使用旧独立武器构建命令验证新增插件。已有武器兼容测试见 [EXISTING](EXISTING.md)。

`check_cb07.py` 是现有盾斧的独立模拟，无需 HUD02 原包。新增二代观察器不能依赖盾斧引擎、兼容包或它的动作与特效回调。

如需执行战斗动作，先补齐[玩家 SDK 评审清单](../docs/PLAYER_SDK.md#新武器评审清单)。仅注册观察插件不会获得动作写入或付费权限。

编写受信战斗模块前，运行 `python -B tests/check_weapon_sdk.py --example-only`，参照[隔离样例和恢复说明](../docs/PLAYER_SDK.md#可独立运行的演示)。样例不更改实际武器登记。观察清单不能赋予战斗权限。

维护已接入的三把武器时，另读[玩家版说明](../docs/L0_PLAYER.md)。`tests/check_player.py` 验证 G、Z、闪避选项、界面和切换。新观察模块不会自动进入玩家版。

## 4. 提交和验收

附上 [PR 清单](PR.md)，写明 SDK、来源和未覆盖项。运行 `git diff --check` 和 `git diff --cached --check`，核对提交只包含本次源码、清单、用例、接入文档及必要认领记录。不提交生成产物、游戏资源、第三方原件、密钥或本机目录。

实机验证需单独安排。完整 Ascendance 1.20 保留，禁止与其他 WB14 包叠装。只在授权的单人环境中验证，事前备份并演练恢复。模拟通过不能证明原生增幅激活、动作播放、界面可见或护腕表现。
