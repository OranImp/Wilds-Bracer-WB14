-- Both deployed ledger types. Faults are injected into the SDK callbacks,
-- never into a live game or an externally supplied weapon module.
local api,st=mod.weapon_sdk,mod.stats.weapon_sdk
local hosted=weapon=="wp09"
local route=hosted and "sword" or "spiral"
local command={boost_pressed=true,driver_pressed=true}
local mode=player_case
switch(hosted and 9 or 10)
local p=mod.active_plugin
local ledger=hosted and o.state or b.state
local cost=hosted and 100 or 200
b.policy.stop(ledger,"fixture")
ledger.reserve=cost*3
local initial=ledger.serial
local function request()
    return api.request(weapon,command,route,now+1)
end
local function pay(permit)
    return b.policy.pay(ledger,1,"fixture",true,permit)
end
local function fields()
    for _,v in pairs(st.last_error or {}) do
        assert(type(v)=="string" or type(v)=="number" or type(v)=="boolean")
    end
end
assert(not api.request(weapon,nil,route))
assert(not api.request(weapon,{driver_pressed=1},route))
assert(not api.request(weapon,{},route))
assert(not api.request(weapon,command,"unknown"))
assert(not api.request(weapon,command,route,now-1))
assert(not api.request("wp03",command,route))
assert(not api.request("wp02",command,route))
local token=assert(request())
assert(token.kind=="driver" and token.route==route)
assert(not api.submit_failed(deepcopy(token)))
if mode=="normal_cancel" then
    assert(api.cancel(token) and not api.cancel(token))
    assert(not st.last_error and not st.pending and not mod.hotkey.release_required)
    return
elseif mode=="ownership_error" then
    p.owns_receipt=function() error("owner unavailable") end
    api.sync()
elseif mode=="submit_error" or mode=="cleanup_error" or mode=="stale_error" then
    assert(api.submit_failed(token))
    assert(not api.submit_failed(token))
elseif mode=="unconfirmed" or mode=="partial" then
    local committed,why=api.settle(token,route,function(permit)
        if mode=="partial" then assert(api.authorize(ledger,permit)) end
        ledger.reserve=ledger.reserve-cost
        error("lost ack")
    end)
    assert(not committed and why=="payment_unknown" and not st.pending)
    assert(st.last_error.recovery=="reload" and mod.stats.player.blocked)
    assert(ledger.reserve==2*cost and st.paid==0 and not request())
    assert(not b.policy.pay(ledger,1,"blocked",true))
    api.sync()
    assert(not mod.active_plugin and mod.stats.player.recovery=="reload")
    fields();return
else
    local committed=api.settle(token,route,function(permit)
        if mode=="paid_error" then assert(pay(permit)) end
        error("callback error")
    end)
    assert(committed==(mode=="paid_error"))
end
assert(st.last_error.id==token.id and st.last_error.weapon==weapon and st.last_error.route==route)
assert(st.last_error.recovery=="release_required" and not st.pending)
assert(st.errors==1 and not api.settle(token,route,pay) and not request())
fields()
local spent=mode=="paid_error" and 1 or 0
assert(st.paid==spent and ledger.reserve==(3-spent)*cost and ledger.serial==initial+spent)
if mode=="lost_owner" then
    isMasterFlag=false
    api.sync()
    assert(st.last_error.reason=="owner_unknown" and mod.stats.player.recovery=="reload")
    assert(not mod.active_plugin and not request())
    fields();return
elseif mode=="cleanup_error" then
    p.on_controller_change=function() error("failed cleanup") end
    api.sync()
    assert(st.errors==2 and st.last_error.reason=="cleanup_error")
    assert(mod.stats.player.recovery=="reload" and not mod.active_plugin and not request())
    fields();return
elseif mode=="stale_error" then
    p.on_controller_change=function() error("stale callback") end
    wpType=3
    mod.sync_player()
    api.sync()
    assert(st.errors==1 and mod.active_plugin==mod.weapons[3] and not api.current("wp03"))
    return
end
-- A held input must not auto-retry. Use the real host input release gate.
keyState[90]=true
mod.input.update()
api.sync()
assert(not request() and st.offered==1 and mod.hotkey.release_required)
assert(ledger.serial==initial+spent and ledger.reserve==(3-spent)*cost)
keyState[90]=false
mod.input.update()
assert(not mod.hotkey.release_required)
keyState[90]=true
mod.input.update()
assert(mod.input.edge.driver)
local fresh=assert(api.request(weapon,{driver_pressed=mod.input.edge.driver},route,now+1))
assert(fresh.id~=token.id and not api.submit_failed(token) and not api.cancel(token))
assert(api.settle(fresh,route,pay))
assert(not api.settle(fresh,route,pay))
assert(st.paid==spent+1 and st.errors==1 and not st.pending)
assert(ledger.serial==initial+spent+1 and ledger.reserve==(2-spent)*cost)
