# WB14 开发工具手册

从包含 `src/native2/sdk.lua` 的检出目录使用 Python 3.12 与 `bench/requirements.txt`，不要用 `-O`。本地检查和构建均可离线运行。先看 [贡献流程](GUIDE.md) 和 [接口约定](CONTRACT.md)。

## 版本与命令

| 场景 | 入口与版本 |
|---|---|
| 新增武器 | `build.py --l0-sdk` 生成 `dist/WB14-L0-SDK-2.0.0-rc.5.zip`。`L0_SDK_VERSION` 与 `L0_VERSION` 同源，运行时 `mod.SDK_VERSION` 和清单必须精确匹配。 |
| 迁移 alpha.2、rc.2、rc.3 或 rc.4 | `bench/wb.py migrate wpNN --dry-run` 预览。去掉预览参数写清单，再运行 `check wpNN` 和 `audit`。详见[迁移步骤](GUIDE.md#迁移已有观察器)。 |
| 双刀 wp02 | `bench/wb.py check wp02` 运行[裂空回避候选](../docs/wp02.md)的打包入口检查。使用观察 SDK，读取新版 GUI025000 模式。 |
| 无提供方诊断 | `bench/wb.py inspect wp02` 查看接入。`tests/check_sdk_diagnostics.py` 验证输入、帧序列、回退和[PR #8 复核](../docs/SDK_COMPLETION.md)。 |
| 受信动作和付款 | 先查[玩家 SDK](../docs/PLAYER_SDK.md)，再运行 `tests/check_weapon_sdk.py`。观察清单不能声明战斗权限。 |
| 旧兼容回归 | `bench/wb.py existing l0` 仅覆盖 wp09、wp10 的 1.x 路径，原 `SDK_VERSION = "1.0.0"`。 |
| 盾斧 CB07 | `tests/check_cb07.py` 可离线模拟。持有指定 HUD02 输入包时可运行[脚本集成回归](../docs/CB07.md)。 |
| [L0 玩家版](../docs/L0_PLAYER.md) | `tests/check_player.py --release <zip>` 检查实际盾斧脚本和宿主。`build.py --l0-player <zip>` 生成独立玩家包，公开资源路线还需要 `--hud-template`。 |
| 太刀 | `tests/check_l0_sdk.py` 验证 1.20 观察接口。旧太刀不作为回归替代。 |

```powershell
python -B bench/kit.py claims
python -B bench/kit.py moves wp02
python -B bench/kit.py audit
python -B bench/wb.py demo
python -B bench/selftest.py --l0
python -B build.py --l0-sdk
```

`audit` 检查编号、路径、SDK 和观察器注册，并逐个运行打包入口上的插件测试。构建器按文件名顺序装入观察模块。新武器不得向旧注册表、1.x 测试分派或旧独立包追加代码。实机验证前审阅生成内容和依赖。

## 资源分配

[资源表](../docs/registry/resources.csv)初始登记 v1.2.2-test 的 22 个动作库条目、8 个音库、117 个特效路径。基线的 0 号为共享资源，不分配给新插件。新增前先搜索表和 Issue，在同一 PR 中增加 `owner,kind,id,path`。使用小写路径，ID 为十进制。每个命名空间内唯一，不能据此断言与游戏或所有第三方 MOD 无冲突。

| kind | 登记方式 |
|---|---|
| motion | 从 motbank.4 读取各条 bank_id，同一文件可有多条 |
| sound | Wwise BKHD 音库内部 ID，非声音事件 ID |
| effect | 完整路径去掉 .efx.版本，以目录区分同名效果 |
| vfx_id | 已有证据的数字特效 ID，需单独登记。工具不解析 EFX 内部事件 |

保留登记表用于核对编号冲突。后续武器专属资源预留目录为 `assets/wpNN/natives/stm/wb_boost/wpNN/`，表中 path 从 natives 开始。目前观察 SDK 不打包武器素材，不创建护腕或第二份 HUD。资源仍需记录来源和授权。

## DEMO 对照

[公开摘要](../docs/registry/moves.csv)包括 11 把近战武器的选定观察值与部分插件动作映射。动作值不等于最终伤害。数值参考流川神木的凌越 DEMO 手测与 [项目核对记录](../docs/DEMO_1.2.0.md)。未核实的帧、按键、库号和三把远程数据保持空缺。录入新观察时注明来源、版本和实测条件。维护者可在本地导入合法持有的中文汇总表。

```powershell
python -B bench/kit.py import-demo "路径/凌越DEMO动作改动_汇总.csv"
python -B bench/kit.py moves 逆袈裟 --local
```

输入列为武器、招式名、动作值、DEMO动作值。输出 `dist/bench/local-demo.csv`，仅保留对照字段和原行序号，控制台显示数量和源文件哈希。不提交原表。查不到时核对武器名或关键字。

## 诊断

使用 `python -B bench/sdk_status.py "wb14_l0_native2_status.json"` 读取保存的观察包状态副本。`ability=unavailable` 表示能力不可读。`ability=observed` 且 `request.result=unavailable` 表示这一帧看到了请求但没有可用的请求适配器。旧请求不会沿用，未知储备显示为 `null`。

`python -B tests/check_sdk_readiness.py` 运行观察能力和武器回执的[离线草案](../docs/SDK_COMPLETION.md)。加 `--release <zip> --report` 可使用固定的盾斧输入并在 `dist/sdk-prep` 保存摘要。草案不参与玩家版和观察包构建。

[CB07](../docs/CB07.md) 兼容候选的统一入口输出 `wb14_all_status.json`，通过 `bracer`、`native_hud`、`bracer_model` 和 `bracer_fx` 分别检查结算、界面、模型与特效。

L0 观察包默认按 F9 打开设置。观察包读取配置后的键鼠与手柄输入，未改写 1.20 的输入。读取 `wb14_l0_native2_status.json` 中的 `native2.latest`、最近 48 个事件和 `observers.wpNN`。状态无效时停止判定。不要把上一条历史记录当作当前状态。HUD 模式、模型标识和按键均需要画面或原生回读交叉验证。

旧开发者实时面板、D2D 贴图和独立 Fluffy 资源打包属于 1.x 流程。维护指定旧武器请看 [已有武器兼容检查](EXISTING.md)。
