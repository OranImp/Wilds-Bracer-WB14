-- One down edge, then only released input until the real attack entry.
-- The draw API never awards a stock. Keep a fresh game pose on each poll.
local scenario=cb_case
local d=cb.driver115
local stats=mod.stats.wp09_driver
local draws,down=0,0
local old=hunterObj.call
api.base_layer=0
api.quick_attack_index=2
function hunterObj:call(name,base,id,force)
    if name=="changeActionRequest(app.AppActionDef.LAYER, ace.ACTION_ID, System.Boolean)" then
        assert(not weaponDrawn and base==0 and id._Category==1 and id._Index==0 and force==false)
        draws=draws+1;assert(draws<=2 and d.requesting)
        return scenario~="retry_refused" or draws==1
    end
    return old(self,name,base,id,force)
end
local function pose(short,cat,idx,bank,mot)
    o.current_state={action="app.PlayerCommonAction."..short,category=cat,index=idx,
        bank=bank,motion=mot,hunter=hunterObj,action_object=action}
end
function action:get_type_definition() return {get_full_name=function()return o.current_state.action end} end
local retry=scenario:match("^retry_")
local dash=scenario:match("^tap_dash")
local moving=scenario=="tap_moving" or scenario=="wrong_motion" or scenario=="tap_dash_move"
local interrupted=scenario=="tap_interrupted" or scenario=="tap_dash_axe_interrupt"
local refused=scenario=="tap_refused" or scenario=="tap_dash_axe_refused"
local single_sample=scenario=="tap_sample"
local function poll(held,sample)
    if held then down=down+1;assert(down==1) end
    set_driver_echo(held)
    if dash then mergedState[3]=true end
    press(held,sample)
end
stow(true)
input=mergedVInput;o.input_command=cmdCtrlObj
if dash then
    pose("cDash",0,9,201,100)
    keyState[16]=true;mergedState[11]=true;mod.hotkey.game_map={[16]="ATTACK_SP_B"}
elseif retry or scenario=="tap_stop" then pose("cRunStop",0,11,201,60)
elseif moving then pose("cRun",0,8,200,50)
else pose("cIdle",0,1,0,0) end
local initial,serial=ledger.reserve,ledger.serial
local function unpaid()
    assert(ledger.reserve==initial and ledger.serial==serial and mod.stats.weapon_sdk.paid==0)
end
poll(true,single_sample)
if single_sample then
    assert(o.key_pending and draws==0)
    now=now+.016;poll(false)
end
assert(draws==1 and d.drawing and calls==0)
unpaid()
local original=d.drawing
now=now+.016
if retry then
    pose("cRun",0,8,201,65)
    poll(false);assert(draws==1 and d.drawing==original)
    if scenario=="retry_dodge" then mergedState[7]=true end
    now=now+.08;poll(false)
    if scenario=="retry_dodge" or scenario=="retry_refused" then
        assert(not d.drawing and not control.pending and calls==0)
        assert(draws==(scenario=="retry_dodge" and 1 or 2))
        unpaid();return
    end
    assert(draws==2 and d.drawing==original and stats.redraws==1)
    now=now+.05;poll(false);assert(draws==2)
    if scenario=="retry_timeout" then
        now=original.start+.351;poll(false)
        assert(not d.drawing and draws==2 and calls==0);unpaid();return
    end
end
if moving then pose("cWpMoveOn",1,1,20,scenario=="wrong_motion" and 1 or 461)
else pose("cWpOn",1,0,20,1) end
if scenario=="tap_axe" or scenario:match("^tap_dash_axe") then
    axe=true;mode=api.axe_mode;route="axe";control=cb.axe
end
if scenario=="tap_ready" then weaponDrawn=true end
if scenario=="tap_poll_only" then
    weaponDrawn=true;poll(false,true);assert(d.drawing.entered and calls==0)
    pose("cIdle",1,14,20,0)
elseif scenario~="tap_ready" then
    poll(false);assert(calls==0);unpaid()
    if scenario=="wrong_motion" then assert(not d.drawing);return end
end
now=now+.016
weaponDrawn=true
if scenario=="tap_dash_damage" then
    pose("cDamaged",0,17,20,17);poll(false)
    assert(not d.drawing and not control.pending and stats.submitted==0)
    assert(stats.draw_exit:match("cDamaged$") and stats.draw_exit_serial==serial)
    pose("cIdle",1,14,20,0);poll(false)
    assert(calls==0 and not o.intent and not o.key_pending);unpaid();return
end
if interrupted then keyState[1]=true;mergedState[0]=true end
if refused then refuse=true end
poll(false)
if interrupted or refused then
    assert(not d.drawing and not control.pending and stats.submitted==0)
    poll(false);assert(calls==(interrupted and 0 or 1));unpaid();return
end
assert(stats.submitted==1 and not d.drawing and calls==1 and stats.route==route,"one tap did not submit")
assert(stats.carrier==(moving and "cWpMoveOn" or "cWpOn"))
assert(stats.attack_from==(scenario=="tap_poll_only" and "cIdle" or stats.carrier))
local ticket=assert(control.pending)
poll(false);unpaid();assert(control.pending==ticket and calls==1)
if scenario:match("_late_damage$") then
    local sdk=mod.weapon_sdk
    local token=assert(ticket.wb14_receipt)
    now=now+.016;pose("cDamaged",0,17,20,17);poll(false)
    assert(now<ticket.expires and not control.pending and not mod.stats.weapon_sdk.pending,
        "a hit before attack entry left a billable request")
    assert(stats.entry_cancelled==1 and stats.interrupt_serial==serial and stats.interrupt_action:match("cDamaged$"))
    assert(not sdk.settle(token,route,function() error("retired receipt") end))
    now=now+.016;pose("cIdle",1,14,20,0);poll(false)
    -- The engine's native entry may arrive before the original deadline.
    cb.sword_owner=function()return hunterObj,handling3 end
    cb.sample_axe_input=function()return nil end
    cb.quick.sample_input=function()return nil end
    api.axe_candidate_indices={[api.axe_attack_index]=true}
    o.current_state={category=2,index=axe and api.axe_attack_index or api.quick_attack_index,
        action=axe and "app.Wp09Action.cAxeDischargeSlash" or "app.Wp09Action.cSwordDashSlash"}
    if axe then cb.begin_axe_boost(action) else cb.quick.enter_dash(action) end
    assert(not control.session and not control.pending and not o.intent and calls==1)
    unpaid()
    -- Fresh press after recovery remains available. Only this one can pay.
    now=now+.016;pose("cIdle",1,14,20,0);press(true);press(false)
    assert(calls==2 and control.pending and control.pending~=ticket)
    ticket=control.pending
end
o.current_state={category=2,index=axe and api.axe_attack_index or api.quick_attack_index,
    action=axe and "app.Wp09Action.cAxeDischargeSlash" or "app.Wp09Action.cSwordDashSlash"}
confirm_driver()
assert(ledger.serial==serial+1 and ledger.reserve==initial-100 and mod.stats.weapon_sdk.paid==1)
assert(o.pay(ticket,route) and ledger.reserve==initial-100)
if scenario:match("_late_damage$") then
    pose("cDamaged",0,17,20,17);poll(false)
    assert(ledger.reserve==initial-100 and mod.stats.weapon_sdk.paid==1 and not control.pending)
    assert(draws==1 and calls==2 and mod.stats.errors==0)
else
    assert(draws==(retry and 2 or 1) and down==1 and calls==1 and mod.stats.errors==0)
end
