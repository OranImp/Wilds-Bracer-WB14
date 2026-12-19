-- Synthetic ledger with different units. No real weapon, action or resource is supplied.
local demo=assert(mod.weapons[test_slot])
local ledger=b.state
ledger.reserve=450
switch(test_slot)
assert(b.profile().boost_cost==80 and ledger.reserve==180 and ledger.duration==17)
assert(mod.cache.motion and demo.bracer.hud=="catalog")
ready=true;d2dInitCb();d2dPaintCb();tick(3,.05)
local hud=mod.native_hud
assert(hud.is_drawing() and hud.stats.cost==80 and hud.stats.controls==9)
for _,stocks in ipairs({0,.125,.5,1,1.75,2,3}) do
    ledger.reserve=stocks*80
    hud.sync(now)
    assert(values.Gauge_Current==stocks*200 and values.Gauge_Max==600 and values.Gauge_Threshold==200)
end
ledger.reserve=180
local api=mod.weapon_sdk
local function pay()
    keyState[90]=true;tick(1,.016)
    assert(mod.input.edge.driver and not mod.input.edge.boost)
    local receipt=assert(api.request(demo.id,{driver_pressed=mod.input.edge.driver},"fixture_route"))
    demo.token=receipt
    assert(api.settle(receipt,"fixture_route",function(permit)
        return b.activate("fixture_route",true,permit)
    end))
    assert(not api.settle(receipt,"fixture_route",function() error("double debit") end))
    demo.token=nil
end
pay()
assert(ledger.reserve==100 and ledger.remaining==17)
local snap=mod.presentation.active_state()
assert(snap.reserve==1.25 and snap.time==1 and snap.cost==80)
tick(3,.016);assert(not mod.input.edge.driver)
keyState[90]=false;tick(1,.016)
assert(b.state.remaining<17 and b.state.reserve==100)
ledger.duration=34;ledger.remaining=8.5
hud.sync(now)
assert(values.Gauge_Timer==25 and values.Gauge_Current==250)
snap.generation=snap.generation-1
hud.sync(now,snap);assert(not hud.is_drawing())
snap=mod.presentation.active_state();snap.cost=200
hud.sync(now,snap);assert(not hud.is_drawing())
hud.sync(now);assert(hud.is_drawing())
switch(10)
assert(b.profile().boost_cost==200 and math.abs(ledger.reserve-250)<.1 and not demo.token)
assert(not mod.weapon_sdk.current(demo.id))
mod.shutdown()
assert(not mod.alive and not mod.active_plugin and not mod.stats.player.blocked)
