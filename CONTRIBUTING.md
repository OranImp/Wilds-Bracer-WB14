# 参与 WB14 开发

**新武器使用 L0 观察 SDK 2.0.0-rc.5。** 从上游最新 `main` 派生功能分支，向 `main` 提交草稿 PR。使用同一检出的 `bench/` 工具，确认存在 `src/native2/sdk.lua`。已有 alpha.2、rc.2、rc.3 或 rc.4 插件参照[迁移说明](bench/GUIDE.md#迁移已有观察器)和[双刀接入记录](docs/wp02.md)。历史 bench 分支使用 SDK 1.x。

`main` 受保护，须通过 PR、与主线同步、通过 `regression` 并解决评审对话后才能合并。当前最低批准数为 0，维护者可自行审阅后合并。禁止强推或删除主线。

## 先认领

维护[玩家版](docs/L0_PLAYER.md)时也从上述基线开始。记录基础提交、实际 SDK 版本及输入包摘要。现有三把武器的玩家宿主与[新武器观察接口](docs/L0_SDK.md)分别构建、分别验收。只读 SDK 不下发动作、不扣费、不接管实体。

查 [14 把武器](docs/registry/weapons.csv) 和[现有 Issue](https://github.com/OranImp/Wilds-Bracer-WB14/issues)，用[认领表单](https://github.com/OranImp/Wilds-Bracer-WB14/issues/new?template=claim.yml)写明范围。现有武器允许按不同问题并行协作。Issue 不会自动锁定武器。主负责人在 PR 中更新表格，协作者和分工记在关联 Issue。

- `open` 尚未接入，`claimed` 有人负责，`review` 等待评审，`active` 已接入并开放改进。已接入不代表完成实机验收。
- 认领行填 `@GitHub用户名`、纯数字 Issue 编号、具体范围。认领或送审状态必须填全。交接时同步更新 Issue 和表格。
- 数字 ID 依据项目现有对照排列。新插件仍需核对本机 `get_WeaponType()`，不要把 Xlsx/CSV 的分表序号当作武器编号。

## 一份 checkout 的最短路径

在自己的 Fork、从包含观察 SDK 的上游分支派生的功能分支中，使用 Python 3.12。以下均在仓库根运行。Windows 可使用 PowerShell。

```powershell
python -m venv .venv
$py = ".\.venv\Scripts\python.exe"
& $py -m pip install -r bench/requirements.txt
& $py -B bench/wb.py demo
& $py -B bench/wb.py inspect
& $py -B tests/check_l0_sdk.py
& $py -B tests/check_sdk_diagnostics.py
& $py -B tests/check_sdk_migration.py
& $py -B tests/check_sdk_contract.py
& $py -B tests/check_weapon_sdk.py
& $py -B tests/check_cb07.py
& $py -B bench/wb.py existing l0
& $py -B bench/selftest.py --l0
& $py -B build.py --l0-sdk
& $py -B bench/kit.py audit
```

- **新增武器**　`new wpNN slug` 只执行一次，再运行 `check wpNN`。见[详细生成和提交过程](bench/GUIDE.md)。
- **采集未增幅动作**　创建时加 `--diagnostics` 或在现有清单迁移后使用 `diagnostics wpNN --dry-run` 预览。记录[加载环境与观测限制](docs/SDK_COMPLETION.md)，保留原作者贡献。
- **接入战斗**　请先核对[玩家 SDK 评审清单](docs/PLAYER_SDK.md#新武器评审清单)。需要独立的请求、实机动作和拒绝证据。
- **优化太刀、盾斧或虫棍**　见[现有武器回归和修改](bench/EXISTING.md)。不要改被忽略的生成文件。
- **资源登记、数值查询、观察包构建、诊断**　见[开发工具手册](bench/DEVELOP.md)和[L0 接口](bench/CONTRACT.md)。
- **用 Agent 开发**　将[工作说明](AGENTS.md)和目标、证据一起提供给 Agent。

## 验收

[WB14 工作流](.github/workflows/wb14.yml)在 main 和 bench 的 push、目标为 main、bench、feat/l0-2-release 或历史 feat/l0-native-v2 的 PR 及手动运行时执行。先核对观察 SDK、清单迁移、动作样本、实际打包入口与负向用例，再用固定哈希的公开包回归盾斧和操虫棍。玩家版另测统一入口、盾斧实际引擎、虫棍输入、护腕所有权和太刀 1.15 只读适配。闪避延迟在默认和手动开启两种设置下分别测试。CI 使用只读权限，不上传成品，不创建 Release。CI 成功不代表自动合并或实机通过。

盾斧的 [CB07 兼容候选](docs/CB07.md) 单独验证。CI 运行不依赖原包的按键、界面和特效用例。在持有指定 HUD02 原包时，可另跑完整脚本回归。请分别注明输入包、角色起始武器、实测画面和恢复结果。

使用 [PR 清单](bench/PR.md)，说明实际执行和未验证项。禁止提交游戏资源原件、未授权的第三方工程、存档、私有配置、密钥或本地路径。只做单人测试，不得修改原始游戏文件、认证和联机限制。

## 开源许可

WB14 自有源代码、SDK、开发工具、示例和配套文档采用 [MIT 许可证](LICENSE)。提交贡献时，请确认你有权按 MIT 许可提供相关内容，并保留原有版权与许可声明。

游戏原始或转换资源、第三方 MOD 代码与素材、字体及外部数据仍遵循各自的授权条款。仓库引用这些内容或将其打入 Fluffy 安装包，不会将它们重新授权为 MIT。再分发前请分别核对来源与许可。
