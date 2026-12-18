-- Synthetic ledger with different units. No real weapon, action or resource is supplied.
local demo=assert(mod.weapons[0])
local ledger=b.state
ledger.reserve=450
switch(0)
assert(b.profile().boost_cost==80 and ledger.reserve==180 and ledger.duration==17)
assert(mod.cache.motion and demo.bracer.hud=="catalog")
local api=mod.weapon_sdk
local function pay()
    local receipt=assert(api.request(demo.id,{driver_pressed=true},"fixture_route"))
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
switch(10)
assert(b.profile().boost_cost==200 and math.abs(ledger.reserve-250)<.1 and not demo.token)
assert(not mod.weapon_sdk.current(demo.id))
mod.shutdown()
assert(not mod.alive and not mod.active_plugin and not mod.stats.player.blocked)
