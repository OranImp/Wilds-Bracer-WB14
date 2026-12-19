# L0 玩家 SDK 2.0.0-rc.5

此接口用于随玩家宿主编译并通过评审的武器。新武器先用[只读观察器](../bench/CONTRACT.md)收集证据。玩家版与观察包使用不同入口，不互相加载。Lua 代码需要独立审查，构建器的静态检查无法隔离不可信代码。

rc.5 的[底座接入说明](L0_FOUNDATION.md)列出源码注册、可选素材、护腕控制权、故障恢复与实机验收要求。

## 先看现有接入

```powershell
python -B bench/wb.py inspect
python -B bench/wb.py inspect wp09
python -B bench/wb.py inspect wp10
```

| 武器 | 请求 | 允许付款的原有位置 |
|---|---|---|
| 太刀 wp03 | 由完整 Ascendance 1.20 处理 | L0 不登记战斗路线、不给付费许可。闪避延迟默认关闭，可以显式启用。 |
| 盾斧 wp09 | `neutral` 对应 G，`sword` 和 `axe` 对应单键 Z | 原手势首个确认帧，或相应的剑、斧进入回调。在收刀 Z 的拔刀阶段不扣费。 |
| 操虫棍 wp10 | `gesture` 对应增幅手势，`spiral` 对应需要付费的相杀大车轮 | [动作播放器](../src/core/motion_player.lua)检查承载动作、动画库、动作编号和有效帧后调用 `on_entered`。增幅中的普通免费派生沿用原路径。 |
| 双刀 wp02 | [输入和动作诊断](SDK_COMPLETION.md) | 未登记付费路线。普通鬼人闪身、进入事件和储备变化不能证明裂空回避发动。 |

玩家版仍由武器判断招式许可、收刀流程、输入缓冲、适用期限和打断条件。L0 负责本地归属、换装与控制器代次、输入协调、GUI025000、通用护腕和一次性付款许可。保留现有技能、回充与消耗。盾斧一格 100 点、基础 25 秒。虫棍一格 200 点、基础 24 秒。新武器需单独取证。

## 2.x 接口边界

[兼容约定](../bench/CONTRACT.md#2x-兼容承诺)适用于下表中的查询、意图、请求、提交失败、取消和结算调用。新适配器优先用 `request`。保留 rc.3 的 `intent` 和 `offer`，同一次请求二选一。宿主维护的 `sync`、`invalidate`、`authorize`、`paid` 和 `presentation_failed` 仅供内部使用。观察插件无权访问任何玩家对象。

## 受信接口

[实现](../src/player/weapon_sdk.lua)挂在玩家宿主 `mod.weapon_sdk`。观察回调不接收此对象。单个本地会话最多有一个待确认请求。所有令牌只用于本次调用链，不写文件，不跨武器转交。`current` 读取已绑定的武器账本，和观察包的 `_AscendanceBoostAbility` 检查相互独立。

| 方法 | 约定 |
|---|---|
| `current(id)` | 返回当前武器、更新序号、会话代次、增幅序号、阶段、储备、剩余秒数和可支付性的标量副本。不可用时返回 `nil, "unavailable"`。 |
| `intent(id, boost_pressed, driver_pressed)` | 仅由受信输入代码在接受一次新指令时调用。两个按下沿同时到达时优先 `driver`。按住不松的过滤和原始按键到指令的映射归输入模块。 |
| `offer(intent, route, expires)` | 同一次更新内将意图换成独立回执。路线必须匹配武器和指令。到期时间为武器给出的脚本时钟绝对值。由已验证动作播放器管理有效期时可省略。提交成功不会扣费。 |
| `request(id, command, route, expires)` | 在同一次更新内申请意图与回执。输入路由已去重的 `command.boost_pressed`、`command.driver_pressed` 为布尔值，省略表示未按下。两键同时到达时驱动优先。成功返回回执，否则返回 `nil, reason`。 |
| `submit_failed(receipt)` | 动作提交抛错时调用。只有当前匹配的未结算回执可被撤销。返回真表示已处理。旧回执无权干扰新请求。 |
| `cancel(receipt)` | 请求被拒绝、打断、失效或动作结束时撤销。旧回执不能撤销后来的请求。 |
| `settle(receipt, route, pay)` | 仅在原武器的进入证据成立后调用。宿主先消耗回执，重新检查本机身份和账本，再调用一次 `pay(permit)`。复制、改写、错路、过期和重入均不得收费。 |
| `sync()`、`invalidate()` | 由宿主调用。每次更新核对 `p.owns_receipt(receipt, route)` 与原动作是否一致。切换、控制器替换和卸载会使旧指令失效。 |

`permit` 只传给**已经存在的**付款路径。公共 [`policy.pay`](../src/boost/state.lua) 在技能和场景读取后核对本次许可和实际账本，更新成功时回报原序号加一。不要在武器回调里再次减储备、补扣、改计时或制作第二套账本。调用成功而没有实际付款不会生成成功记录。付款后的表现错误会保留真实付款结果，避免恢复时再扣一次。

### 如何接入一条路线

下例说明调用关系。`weapon` 代表经过评审的武器实现。示例没有动作编号、默认时间窗或可执行的招式。

```lua
local sdk = mod.weapon_sdk
local function start(weapon, command)
    local route, expires = weapon.choose_route(command)
    local token, reason = sdk.request(weapon.id, command, route, expires)
    if not token then return false, reason end
    -- Submission may synchronously enter the action.
    weapon.pending = token
    local ok, accepted = pcall(weapon.submit, route)
    if not ok or not accepted then
        if weapon.pending == token then
            weapon.pending = nil
            if ok then sdk.cancel(token) else sdk.submit_failed(token) end
        end
        return false
    end
    return true
end

local function entered(weapon, token, route)
    if not token or weapon.pending ~= token then return false end
    if not weapon.matches_entry(route) then
        weapon.pending = nil
        sdk.cancel(token)
        return false
    end
    weapon.pending = nil
    return sdk.settle(token, route, function(permit)
        return weapon.pay_once(route, permit)
    end)
end
```

实装参考[盾斧请求](../src/player/wp09_receipts.lua)、[盾斧付款](../src/player/wp09_payment.lua)、[虫棍动作](../src/player/wp10_receipts.lua)。盾斧使用固定哈希脚本，由[构建器](../tools/build_player.py)逐段校验并进行可逆替换。手柄组合、普通派生、虫棍连段中的无缝增幅和盾斧其他战斗路径继续由既有武器逻辑负责。没有将这些路径统一改写为新路线。

### 可独立运行的演示

运行 `python -B tests/check_weapon_sdk.py --example-only`。它将[示例武器](../tests/player/sdk_example.lua)和一条测试路线放进内存中的宿主副本，模拟动作拒绝、同步进入、延迟回执、重复进入、提交异常、重新按键和切走。示例借用测试账本，不提供真实武器的费用、帧数或动作。现有登记表、玩家包和观察器保持隔离。

武器实现 `owns_receipt(token, route)` 以核对仍在等待的原动作。实现 `on_controller_change()` 清除未确认的输入与动作，不更改已付款的账本。返回 `false` 或抛错表示清理失败。实现 `on_teardown` 释放本武器状态。动作被拒绝、确认前取消及提交抛错应区分处理。同步进入可能先于提交返回，禁止凭提交返回值再次结算。

## 异常与恢复

| 原因或状态 | 处理 |
|---|---|
| `invalid_command`、`no_edge`、`unavailable`、`busy` | 检查输入类型、按下沿、控制权、储备和已有请求。未签发回执，不排队补发。 |
| `refused`、`unmatched`、`expired` | 检查路线、原回执、动作期限、武器和代次。拒绝错误或过期请求，保留无关的有效请求。 |
| `payment_failed` | 没收到真实付款确认且账本未变。不得自行补扣。普通拒绝和打断无需重载。 |
| `callback_error`，恢复为 `release_required` | 提交、归属检查或结算回调抛错。只清理本次未付请求，松开按键后可重新按下。付款后回调报错仍返回付款成功，保留扣费与计时。 |
| `invalidated` | 已离开原会话。不得对新武器执行旧清理或重试。 |
| `payment_unknown`、`cleanup_error`、`owner_unknown` | 付款未确认但账本变化、清理失败或恢复时无法确认原归属。宿主停止接管，`player.recovery=reload`。保留脱敏诊断，结束该轮，核对同一版的脚本对和备份。不尝试退款、补扣或自动重放。 |

检查 `weapon_sdk.errors` 和 `weapon_sdk.last_error`。后者保留最后一次错误的武器、路线、回执编号、代次、付款前序号、更新号、阶段、原因、付款确认标志和当时的恢复策略。只记录标量。该历史记录不会因下一次成功而消失。`paid=false` 在付款不明时仅表示没有确认。

## 新武器评审清单

1. 在[登记表](registry/weapons.csv)认领并保留来源。在观察包记录武器类型、动作对象、按键前后姿势、动作进入和打断。实测、DEMO、推断和合成数据分别标注。
2. 核实动作、音效和特效的资源编号、文件归属和许可。对照[资源表](registry/resources.csv)及[动作证据](registry/moves.csv)。`evidence` 用来核对已有动作记录，单条记录不能代替所有路线的实机确认。不能依据双刀摘要中的伤害合计反推动作编号。
3. 审阅动作入口、拒绝与退出回调、原始支付位置后，再同时更新[显式授权](../tools/player_registry.py)、[接入清单](registry/player_adapters.json)与宿主源码。清单禁止指定可执行路径。禁止把双刀观察清单改成玩家插件，或向 1.x 注册表追加武器。
4. 自研武器统一使用 GUI025000。保留外部模型与自带动画优先级。[护腕动画接口](L0_SDK.md#通用护腕动画)要求可逆开关。无法核实有效引用、层数或模型归属时停止，不创建替代护腕。
5. 补充正常、重复、打断、拒绝、储备不足、技能、暂停、换装、控制器替换、回调重入和卸载用例。验证完整太刀 1.20、两个脚本的成对恢复和默认关闭闪避延迟。新武器实机验收前保持草稿。

## 验证与排错

```powershell
python -B tests/check_weapon_sdk.py
python -B tests/check_player.py
python -B tests/check_foundation.py
python -B bench/kit.py audit
```

有经核验的公开输入时，前两条可追加 `--release WB14-AllWeapons-Fluffy.zip`。`wb14_all_status.json` 的 `weapon_sdk` 仅记录本次受信通道的 `offered`、`confirmed`、`paid`、`cancelled`、`rejected` 计数、当前待确认编号和上次结果。查询历史时核对 `weapon`、`generation` 与原 `serial`。其它既有结算路径不会全部计入这些计数。构建、部署与回退见[玩家版说明](L0_PLAYER.md)。

## L0 通用护腕和命中回充

独立玩家包 rc.6-hotfix.9 由底座负责实体、粒子和普通命中分类。新武器只需要声明接入方式、账本参数和付费路线。查看 [隔离样例](../tests/check_foundation.py) 中的第三个绑定。

- 注册自研战斗插件，沿用现有清单字段 `arm="off"` 停用旧渲染器，`effect="shared"` 使用通用粒子。可选的 `audio="shared"` 独立控制音频。武器声明外部接管或用户在 F9 取消勾选当前武器显示时，L0 停止该武器的模型与效果。旧键 `yield_wpNN=true` 仍表示让出。太刀闲置对象不作为 WB14 火花的挂点。
- 通过 `weapon_sdk.request` 和 `settle` 确认实际出招。底座按激活序号处理一次开启动画与粒子，换装、到期和失去归属时释放。盾斧保留已有引擎的付费回执和时钟，使用同一个特效实例管理器。不要重复挂接 HunterEffect 或另建计时器。
- [模型](../src/player/arm120.lua)只对归属明确的实体生效。独立包通过 `w14/catalog/model.user` 读取私有预制体。无太刀插件时以本机猎人状态校验归属，不读扩展字段。已安装 1.20 且原生对象为空时也使用同一份私有模型。自建成功后 `bracer_model.descriptor` 为 `w14`，四个挂点都有效时发射 `000`，否则使用前臂粒子。查看 `bracer_model` 和 `arm_effects[武器编号]`。原生太刀与仅观察的武器不进入这套战斗逻辑。
- [普通命中](../src/player/enemy_category.lua)按同一目标的敌人类别和当前武器每格点数折算。插件不得另挂回充或重复发放。独立样例覆盖不同格值、大小型判定、错误类型、同次目标改变及组件归属。
