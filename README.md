# WB14 L0 2.0.0-rc.6-hotfix.9 单人测试版

WB14 是《怪物猎人 荒野》的增幅护腕开发项目。14 个武器槽位用于分工。太刀、盾斧和操虫棍各有实机验证记录，双刀已接入二代观察包并完成离线验证。

**[Windows 安装助手 1.1.0](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.6-hotfix.9/WB14-Setup-1.1.0-win-x64.zip) · [手动安装包](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.6-hotfix.9/WB14-L0-2.0.0-rc.6-hotfix.9.zip) · [校验值](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.6-hotfix.9/SHA256SUMS.txt) · [发布说明](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v2.0.0-rc.6-hotfix.9)**

盾斧和操虫棍可独立运行。需要匹配游戏的 REFramework 和松散文件加载，D2D 可选，用于显示格数、秒数与盾斧覆盖层。太刀扩展需自备完整 [Ascendance Long Sword 1.20](https://www.caimogu.cc/post/2543355.html)。原始 rc.6 因界面创建异常已撤回，请勿使用或混装。

**安装**　退出游戏，解压助手，运行 `WB14-Setup.exe`。选中游戏根目录，点“检查”，再查看“安装 / 修复”预览。助手内含同版玩家包，和手动安装二选一。程序未签名，先核对 [SHA-256](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v2.0.0-rc.6-hotfix.9/SHA256SUMS.txt)。[安装、升级与撤回说明](docs/INSTALLER.md)

**从旧版升级**　由模组管理器安装时请先在管理器中停用旧 WB14。手动安装的 rc.3、rc.3-hotfix.1 或 HUD02 与本版有两份脚本、一份字体和 36 份新增资源的差异。先备份，核对预览后再允许替换。进入单人场景，按 F9 核对标题中的 `hotfix.9`。

**保留 P0 测试环境**　[rc.3-hotfix.1 及助手 1.0.1](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v2.0.0-rc.3) 仍供原测试组使用。旧助手和旧差分包只适用于对应版本。

**盾斧加载失败**　若显示 `wp09.load` 或武器为 `None`，请按[盾斧排查](docs/INSTALLER.md#盾斧加载与框架版本)核对两份 Lua、前置和启动日志。

本次接通[武器注册、护腕表现和资源回收](docs/L0_FOUNDATION.md)，保留 [SDK 2.x 兼容约定](bench/CONTRACT.md#2x-兼容承诺)和 [PR #8 的双刀诊断](docs/SDK_COMPLETION.md#复核-pr-8)。盾斧和操虫棍的付费动作接入[玩家 SDK](docs/PLAYER_SDK.md)，由原武器确认进入并使用原账本结算。

[开发指南](bench/GUIDE.md) · [接口](bench/CONTRACT.md) · [武器登记](docs/registry/weapons.csv) · [贡献说明](CONTRIBUTING.md) · [MIT License](LICENSE)

**后续武器从最新 [`main`](https://github.com/OranImp/Wilds-Bracer-WB14/tree/main) 派生功能分支，向 `main` 提交草稿 PR。** 记录基线提交，使用同一检出的生成器和[观察 SDK](docs/L0_SDK.md)，清单版本以当前检出的 `L0_SDK_VERSION` 为准。已有 alpha.2、rc.2、rc.3 或 rc.4 插件按[迁移步骤](bench/GUIDE.md#迁移已有观察器)更新。

| 用途 | 构建命令 | 内容 |
|---|---|---|
| 开发新武器 | `python -B build.py --l0-sdk` | 只读观察。可按武器启用独立输入和姿势诊断。缺失的原生数值保留为空。 |
| 复核同名动作 | `python -B build.py --l0-sdk --trace-entry` | 单独构建 EntryTrace。只增加本地进入调用计数，不读取动作参数、不下发请求。 |
| 独立玩家包 rc.6-hotfix.9 | `python -B build.py --l0-player <WB14-zip> --standalone --hud-template <catalog>` | 使用已备好的模型和音画素材构建。玩家可单独使用盾斧和操虫棍，完整太刀 1.20 可选。见[输入和验收](docs/L0_STANDALONE.md)。 |
| 1.20 兼容玩家包 | `python -B build.py --l0-player <zip>` | 太刀 1.20、盾斧和虫棍的玩家宿主。依赖与资源见[玩家版说明](docs/L0_PLAYER.md)。 |

以上产物共用 rc.5 接口，玩家构建名另列。分开构建，一次只装其中一个。新增观察器不会自动进入玩家版。用 `python -B bench/wb.py inspect` 查看各武器的观察模块、归属和玩家路线。

## [独立玩家版 2.0.0-rc.6-hotfix.9](docs/L0_STANDALONE.md)

装有完整 Ascendance Long Sword 1.20 时，由原作者插件负责太刀和原生界面。盾斧和操虫棍沿用各自的动作和扣费，L0 负责输入、切换、通用护腕、回充与 GUI025000。本人处决伤口回四分之一格，增幅中每次另补 10 秒，和盾斧角力共用三次补时机会。**闪避延迟默认关闭，太刀仍在可选范围内。** 需要时按 F9，在按键页选择“操虫棍和太刀”或“所有已接入武器”。旧配置不会自动开启该延迟。

盾斧与操虫棍默认单按 **G 只开增幅或重开**，单按 **Z 开增幅并出对应招式**。收刀时轻点一次 Z 后即可松开。盾斧确认拔刀后按剑、斧模式直接接招，虫棍接相杀大车轮。支持按住 Shift 奔跑时使用。每次成功扣一格，拔刀本身不扣费。按键可在 F9 修改。

**实体护腕、火花和普通命中分类由 L0 统一处理。** 独立包自带实体模型、贴图、关节约束和开合动作。盾斧和操虫棍无需安装太刀即可使用通用护腕。从太刀换回后，WB14 将已确认闲置的原生护腕留给太刀，只在自行挂载的实体上使用四个火花发射点。挂点不完整时使用前臂特效。太刀由原作者插件处理。

**护腕显示**　在 F9「HUD 与通用」确认总开关和“显示当前武器的护腕、动画和火花”都已勾选。当前武器隐藏时，其他页也能恢复显示。太刀新招式、命中与护腕的[本地音量补丁](docs/L0_STANDALONE.md#太刀-120-可选音量补丁)单独生成，HUD 提示声保持原样。

**实机进度**　[hotfix.8 独立短测](docs/L0_STANDALONE.md#hotfix8-独立短测结果)已确认两把武器的主槽、格数、倒计时、护腕与 HUD 提示声，虫棍收尾声正常。实体护腕与蓝色火花已有前轮确认。hotfix.9 保留这套资源，修正首次读取设置和状态写入重试，通过离线回归，尚未进游戏复测。[共存记录](docs/L0_STANDALONE.md#2026-12-19-单人共存测试)对应更早的构建。

请使用同一次构建的脚本、字体、HUD 和效果，按清单整组核对。查看[独立版验收、依赖、构建与恢复](docs/L0_STANDALONE.md)或[旧版兼容说明](docs/L0_PLAYER.md)。仓库不附带原作者 1.20，请勿叠装多份 WB14 入口。

## 当前可验证的内容

| 路径 | 作用 | 限制 |
|---|---|---|
| [独立玩家版 2.0.0-rc.6-hotfix.9](docs/L0_STANDALONE.md) | 盾斧和操虫棍可单独使用底座和配套音画，完整 1.20 可选。 | 最新脚本已离线验证，音画实机证据来自 hotfix.8。 |
| [兼容玩家版 2.0.0-rc.5](docs/L0_PLAYER.md) | 三把武器共用一个宿主。盾斧和虫棍区分直接增幅与拔刀出招，太刀保留 1.20。 | 需要完整 1.20 和匹配的本地资源。收刀 Z 修复、虫棍音画和跨武器实战仍待实机验收。 |
| [L0 观察 SDK 2.0.0-rc.5](docs/L0_SDK.md) | 观察本地猎人、武器切换、输入、原生储备、增幅序号和 GUI025000 状态。提供护腕动画来源选择接口。 | 独立观察包不执行战斗动作。缺少已验证的原生请求入口时返回 `unavailable`。 |
| [盾斧 CB07 兼容候选](docs/CB07.md) | 在固定 HUD02 基线上保留武器引擎，处理 G 重开动作、新版计时与储备显示，以及直接进场时的前臂特效。 | 直接以盾斧进场已确认特效可见。实测为收刀 G 首开、拔刀 Z 重开，拔刀 G 重开仅通过离线测试。完整构建需要指定的 HUD02 输入包。 |
| [双刀 wp02](docs/wp02.md) | 原观察器只在可信的增幅区间内记录裂空回避第一段候选。独立诊断可记录普通鬼人闪身和按键前后帧。 | 未接入玩家版。普通动作、同名进入和音画都不能证明增幅成功。 |
| [历史兼容回归](bench/EXISTING.md) | 单独检查既有盾斧和操虫棍逻辑。 | 仅用于维护。新插件使用二代清单。 |

武器自带护腕动画优先。提供可逆开关的武器可选择 L0 通用动画。现有模型归属不清或引用失效时，L0 跳过接管。

## 快速验证

从上述开发基线派生分支，使用同一检出目录和 Python 3.12。装好 [Lua 运行时依赖](bench/requirements.txt) 后在仓库根执行以下命令。

```powershell
python -B bench/wb.py demo
python -B bench/wb.py inspect wp02
python -B bench/wb.py check wp02
python -B tests/check_l0_sdk.py
python -B tests/check_sdk_diagnostics.py
python -B tests/check_weapon_sdk.py
python -B tests/check_cb07.py
python -B tests/check_player.py
python -B bench/wb.py existing l0
python -B bench/kit.py audit
python -B bench/selftest.py --l0
python -B build.py --l0-sdk
```

以上命令生成观察包 `dist/WB14-L0-SDK-2.0.0-rc.5.zip` 并运行本地模拟。持有指定 HUD02 和原作者 1.20 包时，在同一目录构建玩家版。

```powershell
python -B tests/check_player.py --hud02 WB14-L0-115-HUD02.zip --ascendance Ascendance_Long_Sword_v1.20_FMM.zip
python -B build.py --l0-player WB14-L0-115-HUD02.zip --ascendance Ascendance_Long_Sword_v1.20_FMM.zip
```

没有 HUD02 时可用[固定版本公开资源与本地模板](docs/L0_PLAYER.md#可复现构建)。完整包、HUD02 两脚本更新和校验清单位于 `dist/l0-player/` 下。所有命令都不会自动安装或启动游戏。实机只在授权的单人环境中测试，先备份并演练恢复。

## 历史版本

<details>
<summary>展开 WB14 1.2.2 旧版说明。以下安装包、数值和命令只供核对历史版本。</summary>

> 本节不适用于 L0 二代或 CB07，禁止用其中的旧太刀替代完整 1.20。

## WB14 1.2.2 测试版

[MIT License](LICENSE) · [适用范围](CONTRIBUTING.md#开源许可)

[参与开发](CONTRIBUTING.md) · [14 武器认领](docs/registry/weapons.csv) · [SDK 与观察包](bench/DEVELOP.md) · [Agent 指南](AGENTS.md)

> **v1.2.2-test 全量预发布** 已撤回新招式登记和派生提示试验。修订 B、C 在使用一闪时出现闪退，请勿混装。保留增幅 HUD 和招式操作。

[下载完整 Fluffy 统一安装包](https://github.com/OranImp/Wilds-Bracer-WB14/releases/download/v1.2.2-test/WB14-AllWeapons-Fluffy.zip) · [版本说明与校验文件](https://github.com/OranImp/Wilds-Bracer-WB14/releases/tag/v1.2.2-test)

太刀逆袈裟斩追击命中时加入 EX026 音轨，次击或动作结束时停止，实际听感待验证。太刀和操虫棍的回避组合键保护默认从 60 ms 缩短至 35 ms，进入翻滚后清除旧输入。

**增幅重开**　太刀、盾斧、操虫棍在增幅中再次按下增幅键或双摇杆，直接消耗一豆（100 点），舍弃旧计时，按本次强化持续重新计满。长按不连扣。储备不足一豆时保持当前计时。没有按比例返还选项，后续武器沿用 L0 规则。

盾斧在集中模式下，追解按住、长按双攻击自动装瓶的超解、全解出手前和增幅蓄力开红剑期间可用左摇杆调整朝向。左摇杆回中后交还原生瞄准。待实机验证转向手感。

三把武器共用 L0 储备、计时、暂停与收尾规则。直接切换只保留储备，攻击不续时。旧配置首次迁移会关闭必定异常积累，之后可手动开启。详见 [动作值与已知限制](docs/DEMO_1.2.0.md)。

本版优化操虫棍的空中加速与大车轮扣能，调整 HUD 加载、护腕音效与特效、太刀镜头。已补齐太刀与盾斧的五个音库，修正护腕和 HUD 音库内部引用。本机使用 REFramework Nightly 01473，完整包不含前置。拔刀二连斩整招基础耐力为 40。仅用于本地单人测试。

## 安装与武器识别

统一包支持 **太刀、盾斧、操虫棍**。WB14 是面向 14 把武器的框架名，其余 11 把尚未接入。**武器设置页只显示当前手持武器的专属选项**，不会同时列出三把武器。请在单人训练场实际换到目标武器，再查看设置窗口中的当前武器名。

1. 退出游戏。准备 REFramework 和 REFramework-D2D，启用 Loose File Loader。先停用旧版 WB14、单武器包和独立的太刀、盾斧增幅模组。
2. 用 Fluffy Mod Manager 安装上方的 `WB14-AllWeapons-Fluffy.zip`。GitHub 自动生成的 Source code 压缩包不含完整运行资源。
3. 从桌面重新启动游戏。进入场景，等本地猎人加载稳定后再打开设置。标题界面还在等待玩家，不能据此判断武器是否加载。D2D 未就绪时增幅条隐藏，原生面板等待超时后改用完整贴图。
4. 更新后首次测试建议先关闭实验音效，确认动作与 HUD 正常后，再分别打开护腕和 HUD 的本次运行音效。

## 三把武器的实现进度

以下为 v1.2.2-test 已接入的代码和资源。离线检查覆盖模块加载和武器切换，尚未完成正式版实战验收。

### 太刀 · wp03

- 已接入拔刀二连斩、增幅纳刀【光芒】、居合【刹那】、抵消斩【一闪】与追击、无双连斩及疾走居合。二连斩成功发动时整招扣一次基础耐力，默认 40，保留游戏减耗效果。
- 增幅下默认赤刃斩Ⅱ、Ⅲ加速 20%，气刃大回旋斩和赤刃旋转斩加速 10%。两组可分别关闭。赤刃斩Ⅰ不套用这些加速。
- 新招按 [DEMO 动作值对照](docs/DEMO_1.2.0.md) 处理，未额外叠加作者强化倍率。待核对连续命中、动作打断、近墙运镜和护腕发光时机。

### 盾斧 · wp09

- 已接入剑、斧两种模式。剑模式包含增幅蓄力、单／双回旋、超高压属性斩、耗瓶与剑强化。满足耗瓶条件后可回复剑能量，仍需装填。
- 斧模式包含增幅起手、防御反击、属性解放与高解／超解派生。已接入瓶数和回能显示、精准防御、相杀及解放斩加速选项。
- 取消普通增幅和超解的通用增伤。剑解后两斩每耗一瓶增加 5%，消耗 2 至 5 瓶分别获得 10、20、40、60 秒基础回能。待实测普通瓶和过充能瓶混用、蓄力打断、换武器后的回能计时，以及盾斧专用 HUD 与共享 HUD 的显示。

### 操虫棍 · wp10

- 已修复计时到零后增幅状态残留，调整首击卡肉和猎虫连斩伤害。大车轮在增幅中不重复扣能、不续时。未增幅时，大车轮和启动动作在引擎接受动作切换后扣能，等待超时或请求被拒绝时不扣能。
- 三色精华与增幅同时生效时，符合条件的空中动作按进入时速度的 1.2 倍播放。退出时仅恢复本模组仍在控制的速度。

- 使用统一入口内置插件和独立动作库，已接入增幅相杀大车轮、猎虫连斩、飞圆斩派生、输入缓冲和取消窗口。
- 已接入部分空中动作加速及攻击倍率换算。多色精华和粉尘相关事件已有跟踪，实际采集、粉尘效果与伤害仍需逐项实测。
- 待验证起跳、落地、受击取消和切换武器后的动作恢复。没有单独的 `wp10_engine.lua` 属于正常情况。

## 看不到武器时

| 现象 | 检查与恢复 |
|---|---|
| 只看到一把武器 | 关闭设置，实际切换当前使用的武器，再查看当前武器名和武器页。只更换备用栏不会切换页面。 |
| 太刀或盾斧没有专属功能 | 检查游戏目录下的 `reframework/autorun/wb14/wp03_engine.lua` 和 `wp09_engine.lua`，以及 `natives/stm/ls_boost/` 和 `natives/stm/cb_boost/`。只有入口脚本也可能显示武器名。 |
| 操虫棍没有动作 | 检查 `reframework/autorun/wb14_all_weapons_boost.lua` 和 `natives/stm/wb_boost/wp10/` 下的动作库与动作列表。 |
| 热重载后太刀、盾斧失效 | 离线复现过同一 Lua 环境保留旧模块缓存时两个引擎均加载失败。完整退出游戏，确认只启用一个统一包，再重新启动。 |
| 仍未恢复 | 核对版本、模组总开关和前置。记录当前武器、操作步骤、设置页及诊断页截图。查看 `reframework/data/wb14_all_status.json` 的版本和启动阶段。进入场景后，`weapon_host.mounted` 正常为 2，`load_errors` 为 0。操虫棍内置，不计入这两个外部引擎。 |

## 卸载、保留设置与回滚

先退出游戏。需要保留设置时，备份游戏目录 `reframework/data/` 下的 `wb14_all_config.json`、`mhwilds_long_sword_boost.json`、`mhwilds_charge_blade_offset.json`（如存在）。

- **Fluffy 安装**：在管理器里停用 WB14 统一包，确认卸载完成后再移除下载包。回滚时先停用新版，再启用之前备份的版本。
- **项目脚本安装**：仅在本机仍保有对应的 `dist/wb14_local_installed.json` 时，从该项目目录运行 `python -B tools/stage_local.py --uninstall`。脚本按清单移除文件，如其他模组后来覆盖了同一路径，先备份并核对。
- **手动解压安装**：用安装时的原 ZIP 对照相对路径。先将仅属于 WB14 且内容未变的文件移到游戏目录外，重名文件从安装前备份还原。不要整目录删除 `natives`、`reframework`、共享字体或贴图。
- **仅重置设置**：退出游戏后将以上配置文件移到备份目录，下次启动会使用默认值。太刀、盾斧独立版本可能共用配置，切回独立版时请还原原配置。

卸载后重新启动，确认 WB14 设置入口消失。无需操作 Steam 存档，也无需卸载其他模组使用的 REFramework、D2D 或 Loose File Loader。

## 默认键位与独立设置窗口 / Controls & Standalone UI

默认键位对齐 Ascendance Beta 习惯，进游戏会自动扫描 `app.GameInputManager` 并选择一个**未被游戏与 WB14 占用的空闲快捷键**（默认从 `F9` 起，实际以 HUD 为准 挑选，并在 HUD 旁显示 `[热键] UI`），直接按下即可独立唤起 **多标签设置窗口**（也可在 `Insert -> Script Generated UI` 点击打开），支持实时改键、开关组合键、自定义手柄组合与一键重新扫描（自动保存至 `wb14_<tag>_config.json`）：

表中按键以游戏默认布局为例。只设置 WB14 新增的增幅和驱动。已改键的玩家按游戏中对应动作操作。

- 键鼠可设置通用增幅和驱动单键，也可按当前武器覆盖，支持鼠标中键和侧键。各武器默认跟随通用设置。组合驱动使用增幅键和游戏的两种攻击。
- 手柄有通用组合规则，各武器默认跟随通用规则，也可单独选择预设或自定义。自定义时勾选一个或多个动作，同时按住所选项。驱动还需要同时按两种攻击。例如勾选锁定目标和重置视角，使用游戏中这两个动作当前绑定的键。建议使用组合以避免单个动作与日常操作重叠。修改通用规则会同步影响跟随通用规则的武器。

| 功能 | 键鼠默认 | 手柄默认 |
|---|---|---|
| 开启 / 消耗下一豆重开（v1.2.2） | `G`（可改键） | `L3 + R3`（可选 `LB + L3` / 禁用） |
| 增幅驱动技（`Wp10`: 增幅相杀大车轮） | `G + 左键 + 右键` 或单键 `Z`（可改键/独立开关） | `RB + Y + B` / `R1 + △ + ○`（兼容 `L3 + R3 + Y + B`） |
| 大车轮后派生 | 左键（猎虫连斩）/ 右键（飞圆斩） | `Y`/`△`（猎虫连斩）、`B`/`○`（飞圆斩） |
| 紧急动作复位 | `Backspace`（可改键） | — |

---

## 仓库结构 / Repository Layout

```text
wb14/
├── src/
│   ├── core/            # native helpers, hotkey rebinding, JSON config, motion_banks, player, command_result, input
│   ├── boost/           # shared 3-stock / 25s timer / Focus & Power Prolonger / tent & mount pause state machine
│   ├── combat/          # safe shallow-cloned makeActualAttackParam multiplier & Offset/Parry controller
│   ├── ui/              # ZH/EN locales, native HUD + D2D artwork, REFramework ImGui menu
│   ├── weapons/         # L2 weapon plugins (wp03, wp09, wp10)
│   └── lifecycle.lua    # runtime hook & tick wiring
├── tools/
│   ├── build_motbank.py # byte-exact mbnk v4 compiler
│   ├── package_release.py # packs 00-Prerequisites + Fluffy zips + QuickTest bundle + SHA256SUMS
│   └── trim_ref_mods.py # reference mod dead-asset trimmer
├── docs/architecture.md # 14-weapon L0/L1/L2 design & analysis notes
├── build.py             # dual-target Fluffy packager (--weapon wp10 / --all)
└── test_wb14.py         # Lua 5.1 & Lua 5.4 offline test suite
```

详见 [docs/architecture.md](docs/architecture.md)。

---

## 本地构建与测试 / Building & Testing Locally

需要 Python 3.10+ 与 `lupa`（支持 Lua 5.1 / 5.4 离线回归测试），并将武器二进制资产放置于本地未追踪的 `assets/`（以及 HUD 精灵图）：

```bash
# 构建单武器与全武器 Fluffy 包
python -B build.py

# 运行 Lua 5.1 与 Lua 5.4 全量离线回归测试
python -B test_wb14.py

# 打包前置、Fluffy 包与一键测试包（产出位于 dist/release/）
python -B tools/package_release.py
```

---

</details>

## 致谢与说明 / Credits & Notice

- [Ascendance Long Sword](https://www.caimogu.cc/post/2543355.html) 的原作者是 [kassent](https://space.bilibili.com/2655132)。WB14 的护腕挂载、火花特效和普通命中分类参考了该模组的 1.20 版。
- [REFramework](https://github.com/praydog/REFramework) (`praydog`)
- [REFramework-D2D](https://github.com/cursey/reframework-d2d) (`cursey`)
- 本仓库当前为 **公开测试仓库**，核心代码架构参考已公开的 `LongSwordBoost` / `ChargeBladeBoost` 工程范式重构；后续计划逐步补充其余 11 种武器插件与 L1 Cancel/CLIP 重编工具链。
