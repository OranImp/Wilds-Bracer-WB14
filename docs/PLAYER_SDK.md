# L0 玩家 SDK 2.0.0-rc.4

此接口用于随玩家宿主编译并通过评审的武器。新武器先用[只读观察器](../bench/CONTRACT.md)收集证据。玩家版与观察包使用不同入口，不互相加载。Lua 代码需要独立审查，构建器的静态检查无法隔离不可信代码。

## 先看现有接入

```powershell
python -B bench/wb.py inspect
python -B bench/wb.py inspect wp09
python -B bench/wb.py inspect wp10
```

| 武器 | 请求 | 允许付款的原有位置 |
|---|---|---|
| 太刀 wp03 | 由完整 Ascendance 1.15 处理 | L0 不登记战斗路线、不给付费许可。闪避延迟默认关闭，可以显式启用。 |
| 盾斧 wp09 | `neutral` 对应 G，`sword` 和 `axe` 对应单键 Z | 原手势首个确认帧，或相应的剑、斧进入回调。在收刀 Z 的拔刀阶段不扣费。 |
| 操虫棍 wp10 | `gesture` 对应增幅手势，`spiral` 对应需要付费的相杀大车轮 | [动作播放器](../src/core/motion_player.lua)检查承载动作、动画库、动作编号和有效帧后调用 `on_entered`。增幅中的普通免费派生沿用原路径。 |
| 双刀 wp02 | [输入和动作诊断](SDK_COMPLETION.md) | 未登记付费路线。普通鬼人闪身、进入事件和储备变化不能证明裂空回避发动。 |

玩家版仍由武器判断招式许可、收刀流程、输入缓冲、适用期限和打断条件。L0 负责本地归属、换装与控制器代次、输入协调、GUI025000、通用护腕和一次性付款许可。保留现有技能、回充与消耗。盾斧一格 100 点、基础 25 秒。虫棍一格 200 点、基础 24 秒。新武器需单独取证。

## 受信接口

[实现](../src/player/weapon_sdk.lua)挂在玩家宿主 `mod.weapon_sdk`。观察回调不接收此对象。单个本地会话最多有一个待确认请求。所有令牌只用于本次调用链，不写文件，不跨武器转交。`current` 读取已绑定的武器账本，和观察包的 `_AscendanceBoostAbility` 检查相互独立。

| 方法 | 约定 |
|---|---|
| `current(id)` | 返回当前武器、更新序号、会话代次、增幅序号、阶段、储备、剩余秒数和可支付性的标量副本。不可用时返回 `nil, "unavailable"`。 |
| `intent(id, boost_pressed, driver_pressed)` | 仅由受信输入代码在接受一次新指令时调用。两个按下沿同时到达时优先 `driver`。按住不松的过滤和原始按键到指令的映射归输入模块。 |
| `offer(intent, route, expires)` | 同一次更新内将意图换成独立回执。路线必须匹配武器和指令。到期时间为武器给出的脚本时钟绝对值。由已验证动作播放器管理有效期时可省略。提交成功不会扣费。 |
| `cancel(receipt)` | 请求被拒绝、打断、失效或动作结束时撤销。旧回执不能撤销后来的请求。 |
| `settle(receipt, route, pay)` | 仅在原武器的进入证据成立后调用。宿主先消耗回执，重新检查本机身份和账本，再调用一次 `pay(permit)`。复制、改写、错路、过期和重入均不得收费。 |
| `sync()`、`invalidate()` | 由宿主调用。每次更新核对 `p.owns_receipt(receipt, route)` 与原动作是否一致。切换、控制器替换和卸载会使旧指令失效。 |

`permit` 只传给**已经存在的**付款路径。公共 [`policy.pay`](../src/boost/state.lua) 在技能和场景读取后核对本次许可和实际账本，更新成功时回报原序号加一。不要在武器回调里再次减储备、补扣、改计时或制作第二套账本。调用成功而没有实际付款不会生成成功记录。付款后的表现错误会保留真实付款结果，避免恢复时再扣一次。

### 如何接入一条路线

下例说明调用关系。`weapon` 代表经过评审的武器实现。示例没有动作编号、默认时间窗或可执行的招式。

```lua
local sdk = mod.weapon_sdk
local function start(weapon, command)
    local intent = sdk.intent(weapon.id, command.boost_pressed, command.driver_pressed)
    if not intent then return false end
    local route, expires = weapon.choose_route(command)
    local token = sdk.offer(intent, route, expires)
    if not token then return false end
    -- Submission may synchronously enter the action.
    weapon.pending = token
    if not weapon.submit(route) then
        sdk.cancel(token)
        if weapon.pending == token then weapon.pending = nil end
        return false
    end
    return true
end

local function entered(weapon, token, route)
    if weapon.pending ~= token or not weapon.matches_entry(route) then return false end
    weapon.pending = nil
    return sdk.settle(token, route, function(permit)
        return weapon.pay_once(route, permit)
    end)
end
```

实装参考[盾斧请求](../src/player/wp09_receipts.lua)、[盾斧付款](../src/player/wp09_payment.lua)、[虫棍动作](../src/player/wp10_receipts.lua)。盾斧使用固定哈希脚本，由[构建器](../tools/build_player.py)逐段校验并进行可逆替换。手柄组合、普通派生、虫棍连段中的无缝增幅和盾斧其他战斗路径继续由既有武器逻辑负责。没有将这些路径统一改写为新路线。

## 新武器评审清单

1. 在[登记表](registry/weapons.csv)认领并保留来源。在观察包记录武器类型、动作对象、按键前后姿势、动作进入和打断。实测、DEMO、推断和合成数据分别标注。
2. 核实动作、音效和特效的资源编号、文件归属和许可。对照[资源表](registry/resources.csv)及[动作证据](registry/moves.csv)。`evidence` 用来核对已有动作记录，单条记录不能代替所有路线的实机确认。不能依据双刀摘要中的伤害合计反推动作编号。
3. 审阅动作入口、拒绝与退出回调、原始支付位置后，再同时更新[显式授权](../tools/player_registry.py)、[接入清单](registry/player_adapters.json)与宿主源码。清单禁止指定可执行路径。禁止把双刀观察清单改成玩家插件，或向 1.x 注册表追加武器。
4. 自研武器统一使用 GUI025000。保留外部模型与自带动画优先级。[护腕动画接口](L0_SDK.md#通用护腕动画)要求可逆开关。无法核实有效引用、层数或模型归属时停止，不创建替代护腕。
5. 补充正常、重复、打断、拒绝、储备不足、技能、暂停、换装、控制器替换、回调重入和卸载用例。验证完整太刀 1.15、两个脚本的成对恢复和默认关闭闪避延迟。新武器实机验收前保持草稿。

## 验证与排错

```powershell
python -B tests/check_weapon_sdk.py
python -B tests/check_player.py
python -B bench/kit.py audit
```

有经核验的公开输入时，前两条可追加 `--release WB14-AllWeapons-Fluffy.zip`。`wb14_all_status.json` 的 `weapon_sdk` 仅记录本次受信通道的 `offered`、`confirmed`、`paid`、`cancelled`、`rejected` 计数、当前待确认编号和上次结果。查询历史时核对 `weapon`、`generation` 与原 `serial`。其它既有结算路径不会全部计入这些计数。构建、部署与回退见[玩家版说明](L0_PLAYER.md)。
