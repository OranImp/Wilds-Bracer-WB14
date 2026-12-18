-- Called after the packaged Charge Blade fixture has bound the real input
-- router and confirm_driver() entry callbacks. Only the game responses vary.
local scenario=cb_case
local d=cb.driver115
local stat=mod.stats.wp09_driver
local drawCalls=0
local old=hunterObj.call
api.base_layer=0
api.quick_attack_index=2  -- observed cSwordDashSlash, not the draw carrier
function hunterObj:call(k,base,id,force)
    if k=="changeActionRequest(app.AppActionDef.LAYER, ace.ACTION_ID, System.Boolean)" then
        assert(not weaponDrawn and base==api.base_layer and force==false and id._Category==1 and id._Index==0)
        drawCalls=drawCalls+1
        assert(drawCalls==1 and d.requesting and not o.neutral and not o.key_claim)
        if scenario=="draw_error" then error("request unavailable") end
        if scenario=="draw_reject" then return false end
        if scenario=="draw_nested" then
            o.inputs(input,true);o.request({},{});assert(drawCalls==1 and calls==0)
        end
        return true
    end
    return old(self,k,base,id,force)
end
stow(true)
local other={get_address=function()return 8901 end}
local function bind_pose()
    o.current_state.hunter=hunterObj
    o.current_state.action_object=action
end
local sprint=scenario:match("^sprint_")
if sprint then
    -- cDash -> cWpOn, weapon drawn on the following frame. Holding
    -- sprint would switch to cWpMoveOff after ~500 ms without an attack.
    if scenario=="sprint_shift" then
        function action:get_type_definition() return {get_full_name=function()return o.current_state.action end} end
        input=mergedVInput;o.input_command=cmdCtrlObj
        keyState[16]=true;mergedState[11]=true;set_driver_echo(true)
        mod.hotkey.game_map={[16]="ATTACK_SP_B"}
    end
    local stop=scenario=="sprint_stop"
    o.current_state={category=0,index=stop and 12 or 9,
        action="app.PlayerCommonAction."..(stop and "cDashStop" or "cDash"),
        bank=201,motion=stop and 110 or 100}
elseif scenario=="draw_motion_stop" then
    -- The other recorded transition began at 411336 ms, leaving a run.
    o.current_state={category=0,index=11,action="app.PlayerCommonAction.cRunStop",bank=11,motion=51}
    if echo_case then o.current_state.bank=201;o.current_state.motion=60 end
elseif scenario=="draw_off" then cb.cfg.axe_boost=false;cb.cfg.sword_boost=false
elseif scenario=="draw_unready" then cb.stats.axe_boost.ready=false;cb.stats.sword_boost.ready=false end
bind_pose()
if scenario=="stale_start" then o.current_state.action_object=other
elseif scenario=="dead_start" then action.dead=true end
if scenario=="draw_restart" then start() end
if scenario=="draw_empty" then ledger.reserve=99 end
local reserve,initial,remaining=ledger.reserve,ledger.serial,ledger.remaining
local function unchanged()
    assert(not o.neutral and ledger.reserve==reserve and ledger.serial==initial and ledger.remaining==remaining)
end
local function rejected()
    unchanged()
    assert(not d.drawing and not o.key_pending and not o.key_claim and not o.intent)
    assert(not cb.quick.pending and not cb.axe.pending)
    assert(stat.submitted==0 and calls==(scenario=="attack_reject" and 1 or 0),scenario)
end
if echo_case then
    input=mergedVInput;o.input_command=cmdCtrlObj
    set_driver_echo(echo_case=="same")
end
if scenario=="draw_sample" or scenario=="draw_sample_timeout" then
    press(true,true)
    assert(o.key_pending and drawCalls==0)
    if scenario=="draw_sample_timeout" then now=now+1 end
end
press(true)
if echo_case=="same" or scenario=="sprint_shift" then assert(mod.stats.driver_input.shield>0) end
unchanged()
if scenario=="draw_empty" or scenario=="draw_sample_timeout" or scenario=="draw_off" or scenario=="draw_unready"
    or scenario=="stale_start" or scenario=="dead_start" then
    assert(drawCalls==0);rejected();return
end
assert(drawCalls==1)
if scenario=="draw_error" or scenario=="draw_reject" then rejected();return end
assert(d.drawing and stat.state=="drawing" and calls==0)
local held=scenario=="sprint_shift" or scenario=="draw_hold" or scenario=="draw_nested" or echo_case~=nil
now=now+.01
if echo_case then set_driver_echo(true) end
press(held);unchanged()
if scenario=="draw_skipped" then stow(false);press(false);rejected();return end
if scenario=="draw_timeout" then now=now+.5;press(false);rejected();return end
local function current(name,category,index,bank,motion)
    o.current_state={action="app.PlayerCommonAction."..name,category=category,index=index,bank=bank,motion=motion}
    bind_pose()
end
current("cWpOn",1,0,20,1)
now=now+.016
if echo_case then
    weaponDrawn=true
    assert(mod.stats.driver_input.shield>0 and not evalCmd(112,true))
    if echo_case=="tap" then
        held=false;mod.driver_input.begin_frame()
    end
end
if scenario=="bad_pose" then o.current_state.motion=9 end
if scenario=="draw_stale_pose" then now=now+.50 end
-- A sample-only callback can now confirm the carrier without dispatch.
-- Keep this cancellation matrix before the first complete drawn poll.
local sample_carrier=echo_case~=nil and mod.driver_dash~=nil
press(held,sample_carrier)
if scenario=="bad_pose" or scenario=="draw_stale_pose" then rejected();return end
assert(d.drawing and d.drawing.entered and calls==0)
if sprint then
    if scenario=="sprint_interrupt" then
        current("cWpMoveOff",1,11,20,3);press(false);rejected();return
    end
    if scenario=="sprint_shift" then set_driver_echo(false);mergedState[3]=true end
    weaponDrawn=true;now=now+.016
    if scenario=="sprint_axe" then axe=true;mode=api.axe_mode;route="axe";control=cb.axe
    elseif scenario=="sprint_stale" then o.current_state.action_object=other
    elseif scenario=="sprint_refuse" then refuse=true end
    press(false,true);assert(calls==0 and d.drawing)
    press(false)
    if scenario=="sprint_stale" then rejected();return end
    if scenario=="sprint_refuse" then
        unchanged();assert(calls==1 and not d.drawing and not control.pending)
        press(false);assert(calls==1);return
    end
    assert(stat.submitted==1 and stat.route==route and calls==1 and not d.drawing,"missed sprint window")
    local ticket=assert(control.pending)
    unchanged();press(true);unchanged();assert(calls==1)
    if scenario=="sprint_shift" then
        o.current_state={category=2,index=api.quick_attack_index,action="app.Wp09Action.cSwordDashSlash"}
    end
    confirm_driver()
    assert(o.pay(ticket,route) and ledger.reserve==reserve-100 and ledger.serial==initial+1)
    assert(drawCalls==1 and calls==1 and mod.stats.weapon_sdk.paid==1 and mod.stats.errors==0)
    return
end
if echo_case=="tap" then set_driver_echo(false);mod.driver_input.begin_frame() end
unchanged()
if scenario=="draw_interrupt" then current("cWpOff",1,10,20,2)
elseif scenario=="draw_pause" then o.paused=true
elseif scenario=="draw_tent" then mod.boost.in_tent=true
elseif scenario=="draw_disabled" then mod.cfg.enable_driver_hotkey=false
elseif scenario=="draw_conflict" then cb.input_compat.driver_map[90]="game"
elseif scenario=="draw_map_lost" then cb.input_compat.driver_map=nil
elseif scenario=="draw_rebind" then cb.cfg.driver_key=88
elseif scenario=="draw_leaving" then mod.stats.player.leaving=true
elseif scenario=="draw_new_host" then mod.cache.wp_type=10
elseif scenario=="draw_attack" then current("cSwordDashSlash",2,2,9324,363)
elseif scenario=="draw_guard" then o.current_state={category=2,index=19}
elseif scenario=="draw_dodge" then dodge=true;mergedState[7]=true
elseif scenario=="draw_mouse" then keyState[1]=true
elseif scenario=="draw_pad" then padState[1]=true
elseif scenario=="draw_special" then mergedState[2]=true
elseif scenario=="draw_g" then keyState[71]=true
elseif scenario=="draw_block" then blocked=true
elseif scenario=="draw_menu" then cb.wb14_menu=function()return true end
elseif scenario=="draw_dead" then handling3.dead=true
elseif scenario=="draw_swap" then wpType=3
elseif scenario=="draw_epoch" then mod.stats.player.generation=mod.stats.player.generation+1
elseif scenario=="draw_expire" then now=now+3
elseif scenario=="draw_other" then isMasterFlag=false
elseif scenario=="draw_release" then mod.active_plugin.on_teardown()
elseif scenario=="draw_repeat" then held=true
elseif scenario=="draw_serial" then ledger.serial=initial+1;initial=ledger.serial end
press(held,sample_carrier)
if not d.drawing then
    assert(stat.cancelled==1)
    local expected={draw_interrupt=true,draw_pause=true,draw_tent=true,draw_disabled=true,draw_conflict=true,
        draw_map_lost=true,draw_rebind=true,draw_leaving=true,draw_new_host=true,draw_attack=true,draw_guard=true,
        draw_dodge=true,draw_g=true,draw_block=true,draw_menu=true,draw_dead=true,draw_swap=true,
        draw_epoch=true,draw_expire=true,draw_other=true,draw_release=true,draw_serial=true,
        draw_mouse=true,draw_pad=true,draw_special=true}
    assert(expected[scenario],scenario)
    rejected();return
end
unchanged()
assert(calls==0 and stat.submitted==0)
-- Second live trace: 416239 ms cWpOn, 416969 ms drawn cIdle.
now=now+.730
stow(false)
current("cIdle",1,14,20,0)
if scenario=="draw_axe" then
    axe=true;mode=api.axe_mode;route="axe";control=cb.axe
elseif scenario=="wrong_mode" then mode=-1
elseif scenario=="draw_sword_off" then cb.cfg.sword_boost=false
elseif scenario=="stale_idle" then o.current_state.action_object=other
elseif scenario=="foreign_body" then o.current_state.hunter=other
elseif scenario=="dead_action" then action.dead=true
elseif scenario=="dead_ctrl" then controller.dead=true
elseif scenario=="stale_id" then
    local saved=controller.call
    function controller:call(k,...)
        if k=="get_CurrentActionID" then return {_Category=1,_Index=10} end
        return saved(self,k,...)
    end
elseif scenario=="not_drawn" or scenario=="draw_lag" or scenario=="draw_late" then weaponDrawn=false
elseif scenario=="attack_reject" then refuse=true end
press(held,true)
if scenario=="dead_ctrl" then
    -- Invalidate on this sample, before another command can arrive.
    assert(calls==0 and not d.drawing and stat.cancelled==1)
    unchanged()
else
    assert(calls==0 and d.drawing)
end
press(held)
if scenario=="not_drawn" or scenario=="draw_lag" or scenario=="draw_late" then
    assert(d.drawing and calls==0);unchanged()
    now=now+(scenario=="draw_lag" and .016 or .15)
    weaponDrawn=scenario~="not_drawn"
    press(held)
end
if scenario=="attack_reject" or scenario=="not_drawn" or scenario=="wrong_mode"
    or scenario=="draw_late" or scenario=="draw_sword_off" or scenario=="stale_idle"
    or scenario=="foreign_body" or scenario=="dead_action" or scenario=="dead_ctrl" or scenario=="stale_id" then
    release();rejected();return
end
assert(scenario=="stowed" or scenario=="draw_hold" or scenario=="draw_sample"
    or scenario=="draw_lag" or scenario=="draw_motion_stop"
    or scenario=="draw_restart" or scenario=="draw_repeat" or scenario=="draw_nested"
    or scenario=="draw_axe" or scenario=="settle_epoch" or scenario=="settle_area",scenario)
assert(stat.submitted==1 and stat.route==route and not d.drawing and calls==1)
local ticket=assert(control.pending)
local sdkstat=mod.stats.weapon_sdk
assert(sdkstat.offered==1 and sdkstat.paid==0 and sdkstat.pending==ticket.wb14_receipt.id)
assert(not o.pay(ticket,route) and not o.pay(ticket,route,true))
assert(sdkstat.confirmed==0 and sdkstat.paid==0)
assert(ticket.driver_restart and ticket.boost_serial==initial and ticket.driver_generation==mod.stats.player.generation)
unchanged()
press(held);unchanged();assert(calls==1)
if scenario=="settle_epoch" or scenario=="settle_area" then
    if scenario=="settle_epoch" then mod.stats.player.generation=mod.stats.player.generation+1 else blocked=true end
    assert(not o.pay(ticket,route));unchanged();return
end
confirm_driver()
assert(not sdkstat.pending and sdkstat.paid==1 and sdkstat.confirmed==1 and sdkstat.last.route==route)
assert(ledger.serial==initial+1 and ledger.remaining==25 and ledger.reserve==reserve-100 and not o.neutral)
assert(o.pay(ticket,route) and ledger.reserve==reserve-100)
press(held);release()
assert(drawCalls==1 and calls==1 and not d.drawing and ledger.serial==initial+1)
assert(mod.stats.errors==0,mod.stats.error)
