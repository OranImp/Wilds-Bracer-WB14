# 给 WB14 贡献 Agent

先读用户目标、工作区指令、[贡献说明](CONTRIBUTING.md)、[开发者指南](bench/GUIDE.md)、[接口约定](bench/CONTRACT.md) 和 [工具手册](bench/DEVELOP.md)。使用目标分支自带的工具。若两个目录并排，明确指出需要阅读的文件路径，另一个目录不会自动加载本文件。

## 开始前

1. 核对 `git status -sb`、`git log -1 --oneline`、`git remote -v` 和目标分支 SHA，保护未提交工作。观察 SDK、玩家接口与独立玩家包均为 `2.0.0`，兼容包标识为 `2.0.0+companion`。从上游最新 `main` 派生分支并向 `main` 提草稿 PR。双刀 wp02 已有观察模块，按增量方式维护。不要直接改用户 main，不整合 bench 分支。网络遵循用户的代理约束，不能自行启停代理。
2. 先执行 `python -B tests/check_l0_sdk.py` 与 `python -B bench/wb.py existing l0`。前者验证 1.20、盾斧和操虫棍的观察入口，后者回归盾斧和操虫棍的既有逻辑。禁止用旧太刀作为测试替代。仅执行已审阅的代码，模拟器无法隔离不可信脚本。
3. 新武器核对本地猎人的真实类型、登记表、Issue 和可用证据。使用 `python -B bench/wb.py new wpNN slug` 一次，再以 `python -B bench/wb.py check wpNN` 验证。已有 alpha.2、rc.2、rc.3、rc.4 或 rc.5 清单用 `python -B bench/wb.py migrate wpNN --dry-run` 预览，核对后移除预览参数执行。保留作者记录、原模块和测试。只增补二代清单、观察模块、用例及接入记录。不要向旧 WEAPON_REGISTRY 追加武器，不修改 1.x 测试分派。
4. 维护已有武器前读 [兼容检查](bench/EXISTING.md)。优先复现问题，禁止只改被忽略的生成脚本。使用受信、固定哈希的基线验证盾斧时，仅运行 `existing l0 --release <zip>`。不要自动下载、解压或上传第三方原件。

## 开发和验收

rc.3 的独立输入诊断和 PR #8 复核方法见 [SDK 验收](docs/SDK_COMPLETION.md)。玩家武器的清单、动作进入与一次性结算见[玩家 SDK](docs/PLAYER_SDK.md)。两者分别由 `tests/check_sdk_diagnostics.py` 和 `tests/check_weapon_sdk.py` 验证。

- 保留完整 Ascendance 1.20。自研武器统一使用 GUI025000。L0 统一提供独立音画资源、护腕挂载、火花和命中分类，优先保留武器自带动画。观察插件只接收状态副本，不操作实体，不注入指令，不自行扣费或计时。原生请求与动作接口尚未开放，缺口写入报告。
- 任何后续战斗接入都要验证普通派生不重复扣费、失败不收费、重开和储备不足行为。按 DEMO 证据核对参数，不猜测动作名、帧、SDK 名称或内存地址，不额外强化，不恢复撤回的原生招式登记。
- 提交前运行 `python -B bench/kit.py audit`、`python -B bench/selftest.py --l0` 和 `python -B build.py --l0-sdk`。补充触发、拒绝、打断、切换与释放测试。不要调低断言。另有受信基线时运行 `python -B bench/selftest.py <zip> --l0`，固定哈希不可自动更新。
- 用 `git diff --check`、`git diff --cached --check` 与 `git status --short` 核对范围。按 [PR 清单](bench/PR.md) 区分模拟、实机、推断和未验证项。关键项目未验收时保留 Draft。
- 不得更改工作流权限。禁止修改游戏原件、存档、联机、认证或反作弊。生成引擎、素材、安装包、本机配置不得入库。未经授权不得安装、启动、推送或发布。

盾斧的 [CB07 兼容候选](docs/CB07.md) 与观察包分开构建。`python -B tests/check_cb07.py` 不需要原包。使用已有 HUD02 输入包时，按文档单独执行 `--hud02` 集成测试。请区分直接盾斧开局、从太刀切入和离线模拟。

维护 [L0 玩家版](docs/L0_PLAYER.md) 时，运行 `python -B tests/check_player.py`。有固定的公开输入时加 `--release <zip>`，持有 HUD02 和原作者 1.20 时另测 `--hud02 <zip> --ascendance <FMM>`。验证玩家版默认关闭闪避延迟，显式启用后仍覆盖太刀。只用 `build.py --l0-player` 构建玩家版，勿改动 1.20 原件或用旧太刀测试。

[独立版](docs/L0_STANDALONE.md)使用 `--standalone`，完整太刀 1.20 可选。区分独立和共存测试结果，保持旧 P0 与已撤回版本不变。发布前核对 `tests/check_standalone.py`、`tests/check_standalone_update.py` 和[助手测试](docs/INSTALLER.md#命令行与维护)。

仅维护历史工作台时使用 bench 分支，先核对上游差异。新增二代武器必须纳入观察包和自动回归。
