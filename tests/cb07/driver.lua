if cb_case=="ignition" then
    observer();o.initialized=false;switch(9)
    o.restore(nil,"local","field");o.ready=true;o.paused=false
    tick(3,.016)
    assert(mod.active_plugin.engine==cb and cb.wb14==mod)
    cb.cache.hunter=hunterObj;cb.cache.handling=nil;cb.cache.go=goObj
    assert(mod.bracer_fx and mod.stats.bracer_fx.requests==0)
    o.area_blocked=function()return false end
    local installs=0
    cb.jet.start=function()error("legacy activation jet")end
    cb.flame.bound=false
    cb.flame.wanted=function()return true end
    cb.flame.install=function()installs=installs+1;cb.flame.bound=true end
    cb.flame.disabled=true
    cb.flame.update();assert(installs==0)
    cb.flame.disabled=false
    sdk.create_resource=function()error("unexpected resource request")end
    sdk.create_instance=function()error("unexpected effect allocation")end
    o.current_state={category=0,index=1,hunter=hunterObj,go=goObj}
    local function step()
        cb.flame.update()
        cb.jet.update()
        assert(installs==1 and not cb.flame.current and not cb.jet.current and not o.ignition)
    end
    assert(o.pay({},"neutral") and o.state.reserve==200 and o.ignition)
    step();step()
    assert(o.pay({},"sword") and not o.ignition and o.state.reserve==200)
    step()
    assert(o.pay({},"neutral") and o.state.reserve==100 and o.ignition)
    step();step()
    cb.flame.retire("test");cb.flame.reset()
    assert(not cb.flame.native_start and not cb.flame.native_update and not cb.flame.current)
    assert(mod.stats.bracer_fx.requests==0 and not mod.stats.bracer_fx.error)
    mod.teardown_active("test")
    return
end
if cb_case=="catalog" or cb_case=="no_selector" then
    observer();o.initialized=false;switch(9)
    local ledger=o.state
    if o.restore then o.restore(nil,"local","field");o.ready=true;o.paused=false end
    tick(4,.016)
    local function verify(points,remaining,serial,expected,duration)
        duration=duration or 25
        ledger.reserve=points;ledger.duration=duration;ledger.remaining=remaining;ledger.serial=serial
        ledger.phase=remaining>0 and "active" or "inactive"
        mod.weapon_host.sync_all()
        nh.sync(now)
        assert(nh.is_drawing() and nh.stats.controls==9 and not guide and heal,nh.stats.error)
        local data=nh.stats.parameters
        near(values.Gauge_Current,points*2)
        near(data.actual.Gauge_Current,points*2)
        near(data.actual.Gauge_Timer,remaining*100/duration)
        assert(values.Gauge_Max==600 and values.Gauge_Threshold==200)
        assert(data.stocks==math.floor(points/100+1e-6) and data.serial==serial)
        assert(nh.stats.timer_mode==expected and nh.stats.main_mode==expected)
        if cb_case=="no_selector" then assert(not nh.stats.selector_ok)
        else assert(nh.stats.selector_ok and selectorValue==expected) end
        assert(nativeHudState.playStates["PNL_Timer:visible"]==(remaining>0))
        assert(nativeHudState.playStates["PNL_TimeFew:visible"]==(remaining>0 and remaining<=duration*.3))
        local before=#d2dTexts
        d2dPaintCb()
        local label=string.format("%d/3",data.stocks)
        if remaining>0 then label=label..string.format("   %.1fs",math.ceil(remaining*10)/10) end
        assert(#d2dTexts>=before+2 and label==nh.stats.numbers,nh.stats.number_error or tostring(nh.stats.numbers))
        assert(ledger.reserve==points and ledger.remaining==remaining)
        assert(mod.stats.errors==0 and not mod.hud.visible() and not mod.gauntlet_model.instance)
    end
    do
        verify(300,0,0,"ACTIVE")
        verify(200,25,1,"BOOST")
        verify(235.625,10.125,1,"BOOST")
        local changes=selectorWrites
        verify(135.625,25,2,"BOOST")
        verify(35.625,25,3,"BOOST")
        assert(changes==selectorWrites)
        verify(35,7.5,3,"BOOST")
        verify(35,.05,3,"BOOST")
        verify(35,0,3,"CHARGE")
        verify(99.99,0,3,"CHARGE")
        verify(100,0,3,"ACTIVE")
        verify(101,27,4,"BOOST",30)
        mod.cfg.native_hud=false;tick(2,.016)
        local before=#d2dTexts
        d2dPaintCb()
        assert(#d2dTexts==before and not nh.is_drawing())
    end
    observer()
    local before=#d2dTexts
    d2dPaintCb()
    assert(#d2dTexts==before and not nh.is_drawing() and not nh.parameters)
    return
end

-- Check direct entry and switching from a live IG catalog.
local unit=200
if cb_case=="boot" then
    local nh=mod.native_hud
    ready=true
    d2dInitCb();d2dPaintCb();d2dPaintCb();tick(4,.05)
    assert(mod.active_plugin==mod.weapons[9] and nh.is_drawing() and nh.stats.controls==9)
    assert(values.Gauge_Max==unit*3 and values.Gauge_Threshold==unit and values.Gauge_Timer==0)
    assert(math.abs(values.Gauge_Current-o.state.reserve*unit/100)<.001)
    assert(not mod.presentation.cb_main(true,true) and not mod.hud.visible())
    return
end
if handoff_vk then
    -- The key was already down when the new handler first became eligible.
    assert(wpType==10)
    s.reserve=600
    mod.input.queue(handoff_vk==90 and "driver" or "boost")
    keyState[handoff_vk]=true
    if via_ls then switch(3) end
else
    observer()
end
o.initialized=false
switch(9)
local ledger=o.state
if o.restore then
    o.restore(nil,"local","field")
    o.ready=true;o.paused=false
end
tick(3,.016)
near(ledger.reserve,300)
assert(mod.active_plugin.bracer.hud=="catalog" and mod.active_plugin.hosted)
assert(nh.is_drawing() and nh.stats.controls==9 and nh.stats.binding=="catalog",nh.stats.error or nh.stats.state)
assert(not guide and not mod.hud.visible() and not mod.presentation.cb_main(true,true))
assert(values.Gauge_Max==unit*3 and values.Gauge_Threshold==unit and values.Gauge_Current==unit*3 and values.Gauge_Timer==0)
local function gauge()
    tick(2,.016)
    assert(nh.is_drawing() and not mod.presentation.cb_main(true,false))
    near(values.Gauge_Current,ledger.reserve*unit/100)
    near(values.Gauge_Timer,100*ledger.remaining/ledger.duration)
    assert(mod.stats.errors==0,mod.stats.error)
    assert(not mod.gauntlet_model.instance and not mod.gauntlet_model.stats.attempts)
end
if cb_case=="hud" then
    if o.pay then
        o.area_blocked=function()return false end
        assert(o.pay({},"neutral"))
    else assert(b.activate("host")) end
    gauge()
    near(ledger.reserve,200)
    assert(ledger.duration==25 and values.Gauge_Timer>99)
    ledger.remaining=6;gauge()
    assert(values.Gauge_Timer<=24 and nativeHudState.playStates["PNL_TimeFew:visible"])
    inTentFlag=true;tick(2,.02)
    assert(not nh.is_drawing() and not mod.presentation.cb_main(true,true))
    inTentFlag=false;gauge()
    mod.cfg.native_hud=false;tick(2,.02)
    assert(not nh.is_drawing() and not mod.presentation.cb_main(true,true))
    mod.cfg.native_hud=true;gauge()
    ledger.reserve=176.75
    wpType=10;mod.sync_player()
    near(s.reserve,353.5)
    tick(2,.016)
    assert(nh.is_drawing() and values.Gauge_Max==600 and values.Gauge_Threshold==200)
    observer()
    assert(not nh.instance and not nh.is_drawing())
    return
elseif cb_case=="missing" or cb_case=="foreign" then
    observer()
    if cb_case=="missing" then nativeHudPanels.state_all=false else foreign=true end
    wpType=9;tick(70,.1)
    assert(not nh.is_drawing() and not mod.hud.visible() and not mod.presentation.cb_main(true,true))
    if cb_case=="missing" then
        assert(nh.stats.state=="catalog_unavailable" and mod.stats.errors==0,nh.stats.state)
    else
        assert(nh.stats.state=="failed" and mod.stats.errors==1,nh.stats.state)
    end
    return
end
assert(cb.driver115 and o.pay)
local api=cb.api
local axe=cb_case=="axe"
local calls,refuse,blocked,dodge=0,false,false,false
local action={get_address=function()return 7721 end}
function action:get_type_definition()
    return {get_full_name=function()return weaponDrawn and "app.Wp09Action.cSwordDashSlash" or "app.PlayerCommonAction.cIdle" end}
end
local input={get_field=function()return false end}
function input:call(_,idx)
    return {call=function()return idx==api.boost_dodge and dodge end}
end
api.sword_mode=0;api.axe_mode=1;api.boost_dodge=7
api.axe_request_method="test_axe";api.quick_request_method="test_sword"
api.quick_attack_index=21;api.axe_attack_index=23
local mode=axe and api.axe_mode or api.sword_mode
local route=axe and "axe" or "sword"
local control=axe and cb.axe or cb.quick
local function stow(flag)
    weaponDrawn=not flag
    o.current_state=flag and {category=0,index=1,action="app.PlayerCommonAction.cIdle"} or {category=1,index=14}
end
stow(false)
local saved=hunterObj.call
-- Keep this test's action controller stable. The replacement case has a
-- separate probe, independent of the existing neutral input assertions.
local controller=ctrlObj
local baseController=controller.call
function controller:call(name,...)
    if name=="get_CurrentActionID" then return {_Category=o.current_state.category,_Index=o.current_state.index} end
    if name=="get_CurrentAction" then return action end
    return baseController(self,name,...)
end
function hunterObj:call(k,...)
    if k=="get_BaseActionController" then return controller end
    if k=="get_IsInLifeArea" or k=="get_IsInBaseCamp" or k=="isDisabledWpAction" then return blocked end
    if k=="test_axe" or k=="test_sword" then
        assert(k=="test_"..route and weaponDrawn)
        calls=calls+1;return not refuse
    end
    return saved(self,k,...)
end
function handling3:call(k)
    if k=="get_Mode" then return mode end
    if k=="get_SwordEnergyPoint" then return 10 end
end
sdk.get_native_field=function(obj,t,key)return obj[key]end
cb.cache.hunter=hunterObj;cb.cache.handling=nil;cb.cache.go=goObj
cb.stats.techniques.ready=true;cb.full_release.neutral_ready=true
cb.stats.axe_boost.ready=true;cb.stats.sword_boost.ready=true
cb.quick.disabled=false;cb.axe.disabled=false
cb.cfg.sword_boost=true;cb.cfg.axe_boost=true;cb.alive=true
cb.input_compat={driver_map={},hotkey_allowed=function()return true end}
cb.dismount_input.current=function()return nil end
cb.dismount_input.capture=function()end
cb.dismount_input.dispatch=function()end
cb.dismount_input.valid=function()return true end
cb.axe_wound.capture=function()end
o.pad_chord.poll=function()return false end
o.pad_chord.flush=function()end
o.action_source=function()return nil end
o.clash_state=function()return false end
o.discharge_state=function()return false end
o.guard_state=function()return false end
cb.stats.boost.reactivations=0
local function press(on,sample)
    keyState[cb.cfg.driver_key]=on
    o.inputs(input,sample or false)
end
local function release()
    press(false);press(false)
end
if handoff_vk then
    local function unspent()
        assert(not o.intent and not o.key_pending and not o.neutral and not control.pending
            and not cb.driver115.drawing and not mod.input.peek() and calls==0)
        assert(mod.stats.weapon_sdk.paid==0 and mod.stats.weapon_sdk.offered==0
            and ledger.reserve==300 and ledger.serial==0)
    end
    for n=1,28 do
        now=now+.016;o.inputs(input,n%2==0);unspent()
    end
    keyState[handoff_vk]=false
    tick(3,.016);o.inputs(input,false);o.inputs(input,false)
    unspent()
    assert(not mod.hotkey.release_required and not cb.hotkey.release_required)
    local row=assert(mod.stats.player.handoffs[handoff_vk==90 and "wp09_driver" or "wp09_boost"])
    assert(row.frames>0 and row.generation==mod.stats.player.generation and row.from~="wp09")
    assert(row.release_offered==row.offered and row.release_paid==row.paid and not row.next_paid)
end
release()
assert(cb.cfg.driver_key==90 and o.ready and o.initialized and not o.paused)
local function start()
    assert(o.pay({},"neutral"))
    near(ledger.reserve,200)
    ledger.remaining=11
end
if cb_case:sub(1,2)=="g_" then
    -- Use the engine's real neutral gesture, including layer selection,
    -- playback confirmation, flash marker and release. Native objects are mocks.
    local stowed=cb_case=="g_stowed"
    inTentFlag=false
    if cb_case=="g_axe" then mode=api.axe_mode end
    stow(stowed)
    local slot=stowed and 13 or mode==api.axe_mode and 512 or 361
    local clip=assert(cb.DEV.gauntlet[slot])
    local count,frame,changes,cues,touch,active=18,2,0,0,0,false
    local pose={bank=20,motion=0}
    function pose:get_address()return 7801 end
    function pose:call(k,v,u)
        assert(not self.dead,"retired layer accessed")
        if k=="get_MotionBankID" then return self.bank end
        if k=="get_MotionID" then return self.motion end
        if k=="get_Frame" then return frame end
        if k=="get_Enabled" then return active end
        if k=="set_Enabled" then active=v;return end
        if k=="get_BlendMode" or k=="get_JointMaskID" then return 0 end
        if k=="get_Speed" or k=="get_BlendRate" then return 1 end
        if k=="set_Speed" or k=="set_BlendRate" then return end
        if k:find("changeMotion",1,true) then
            assert(v==743 and u==1100+slot)
            self.bank=v;self.motion=u;changes=changes+1
            return
        end
        error(k)
    end
    local motion={get_address=function()return 7800 end}
    function motion:call(k,i)
        if k=="getLayerCount" then return count end
        assert(k=="getLayer" and i>=0 and i<count and i==17,"out of range layer")
        touch=touch+1
        return pose
    end
    sdk.is_managed_object=function(v)return type(v)=="table" and not v.dead end
    cb.cache.motion=motion
    cb.full_release.neutral_bank=743
    cb.ignition_audio.begin_gesture=function()cues=cues+1 end
    cb.ignition_audio.tick_gesture=function()end
    cb.ignition_audio.end_gesture=function()end
    assert(cb.cfg.boost_key==71)
    local function key(value)
        keyState[71]=value
        o.inputs(input,false)
    end
    if handoff_vk then
        key(true);key(true);key(false)
        assert(o.neutral and changes==1 and ledger.reserve==300 and not o.neutral.g_restart)
        o.maintain_neutral()
        assert(ledger.reserve==200 and ledger.serial==1 and mod.stats.weapon_sdk.paid==1)
        local row=mod.stats.player.handoffs.wp09_boost
        assert(row.next_paid==1 and row.next_offered==1 and row.route=="neutral")
        assert(mod.stats.errors==0 and not mod.stats.weapon_sdk.pending);return
    end
    if cb_case=="g_twice" then
        -- Direct shield entry. Start via the key, then reproduce the two
        -- distinct G restarts, including one point of normal recovery.
        key(true);key(false)
        assert(o.neutral and not o.neutral.g_restart and ledger.reserve==300)
        o.maintain_neutral()
        assert(ledger.reserve==200 and ledger.remaining==25 and not o.ignition and cues==1)
        frame=clip.flash;o.maintain_neutral()
        assert(o.ignition and o.ignition.gesture and o.ignition.serial==ledger.serial)
        frame=clip.frames-1;o.maintain_neutral()
        assert(not o.neutral and not active and changes==1)
        frame=2;changes=0;cues=0
        ledger.remaining=11
        o.add(1)
        assert(ledger.reserve==201)
    else
        start()
    end
    o.ignition=nil
    local prior=ledger.serial
    if cb_case=="g_empty" then ledger.reserve=99 end
    if cb_case=="g_zero_layers" then count=0 end
    if cb_case=="g_no_draw" then o.current_state.no_draw=true end
    if cb_case=="g_tent" then inTentFlag=true end
    if cb_case=="g_disabled" then cb.full_release.neutral_ready=false end
    key(true)
    if cb_case=="g_hold" then now=now+.1;key(true) else key(false) end
    assert(ledger.serial==prior and ledger.remaining==11 and not o.ignition and cues==0)
    if cb_case=="g_empty" or cb_case=="g_zero_layers" or cb_case=="g_no_draw"
        or cb_case=="g_tent" or cb_case=="g_disabled" then
        assert(not o.neutral and changes==0 and touch==0)
        return
    end
    local req=assert(o.neutral)
    assert(req.g_restart and req.record.keyboard_restart and not req.pose_ready and changes==1 and active)
    if cb_case=="g_expire" then ledger.phase="inactive";ledger.remaining=0 end
    if cb_case=="g_stale" then ledger.serial=prior+1 end
    if cb_case=="g_swap" then mode=api.axe_mode end
    if cb_case=="g_lost" then pose.dead=true end
    if cb_case=="g_reject" then o.current_state.category=2;o.current_state.index=23 end
    if cb_case=="g_damage" then
        o.current_state={category=0,index=17,action="app.PlayerCommonAction.cDamaged"}
        o.maintain_neutral()
        assert(not req.pose_ready and not o.neutral and not mod.stats.weapon_sdk.pending)
        assert(ledger.reserve==200 and ledger.serial==prior and cues==0)
        stow(false);key(false);key(true);key(false)
        assert(o.neutral and o.neutral~=req)
        o.maintain_neutral()
        assert(ledger.reserve==100 and ledger.serial==prior+1 and cues==1)
        assert(not mod.stats.weapon_sdk.pending and mod.stats.errors==0)
        return
    end
    if cb_case=="g_shrink" then count=1 end
    if cb_case=="g_late_block" then blocked=true end
    if cb_case=="g_miss" then pose.motion=-1;now=now+.6 end
    if cb_case=="g_pause" then
        o.paused=true;o.maintain_neutral()
        assert(ledger.reserve==200 and not req.pose_ready)
        o.paused=false
    end
    o.maintain_neutral()
    if not req.pose_ready then
        assert(cb_case=="g_expire" or cb_case=="g_stale" or cb_case=="g_swap" or cb_case=="g_reject"
            or cb_case=="g_shrink" or cb_case=="g_lost" or cb_case=="g_late_block" or cb_case=="g_miss",cb_case)
        assert(not o.neutral and ledger.reserve==200 and not o.ignition and cues==0)
        return
    end
    assert(cb_case=="g_sword" or cb_case=="g_axe" or cb_case=="g_stowed"
        or cb_case=="g_pause" or cb_case=="g_hold" or cb_case=="g_twice",cb_case)
    local extra=cb_case=="g_twice" and 1 or 0
    assert(ledger.reserve==100+extra and ledger.serial==prior+1 and ledger.remaining==25)
    assert(req.jet and not o.ignition and cues==1)
    frame=clip.flash-1;o.maintain_neutral()
    assert(not o.ignition and req.jet)
    frame=clip.flash;o.maintain_neutral()
    local receipt=assert(o.ignition)
    assert(receipt.serial==prior+1 and receipt.gesture and not req.jet)
    o.ignition=nil
    o.maintain_neutral()
    assert(not o.ignition and ledger.reserve==100+extra and cues==1 and cb.stats.boost.reactivations==1)
    frame=clip.frames-1;o.maintain_neutral()
    assert(not o.neutral and not active)
    if cb_case=="g_hold" then
        key(true);key(true)
        assert(not o.neutral and changes==1 and ledger.reserve==100)
        key(false)
    elseif cb_case=="g_twice" then
        frame=2;ledger.remaining=19
        key(true);key(false)
        assert(o.neutral and ledger.reserve==101 and changes==2)
        o.maintain_neutral()
        assert(ledger.reserve==1 and ledger.remaining==25 and ledger.serial==prior+2 and cues==2)
        frame=clip.flash;o.maintain_neutral()
        assert(o.ignition and o.ignition.serial==prior+2)
        -- Verify that the actual gesture receipt reaches the existing effect
        -- callback. Ignore other hunters and stale posts, and transfer no object.
        cb.cfg.boost_flame=true;cb.cfg.enabled=true;mod.cfg.gauntlet_model=true
        local pre,post,storage=nil,nil,{}
        cb.flame.bound=false
        cb.bind_method=function(_,name)return name end
        cb.bind_enum=function()return 1 end
        sdk.find_type_definition=function(t)return t end
        sdk.hook=function(name,before,after)
            assert(name=="update(app.HunterCharacter)" and not pre)
            pre,post=before,after
        end
        thread={get_hook_storage=function()return storage end}
        sdk.to_managed_object=function(o)return o end
        cb.flame.install()
        cb.jet.wanted=function()return false end
        cb.jet.update()
        local fx,stats=mod.bracer_fx,mod.stats.bracer_fx
        assert(not o.ignition and fx.pending() and stats.serial==prior+2,stats.error or stats.state)
        assert(stats.gesture and stats.frame==clip.flash)
        pre({[3]=goObj})
        assert(not storage.cb07_token and post(123)==123)
        pre({[3]=hunterObj})
        assert(type(storage.cb07_token)=="number")
        local token=storage.cb07_token
        local original=fx.post
        local dispatched=0
        fx.post=function(engine,id)
            assert(engine==cb and id==token)
            dispatched=dispatched+1
        end
        assert(post(123)==123 and not storage.cb07_token)
        post(124)
        assert(dispatched==1)
        fx.post=original
        o.stop("test")
        assert(not fx.pending() and stats.requests==0)
    end
    return
end
-- Invoke the packaged sword / axe entry callbacks. Only the engine-owned
-- action, catalog, motion, and post-entry visuals are simulated.
local function confirm_driver()
    local get=pmObj.call
    local params={get_field=function(_,key)return key=="_SwordEnergyPoint_ReloadS" and 20 or 40 end}
    function pmObj:call(key,...)
        if key=="get_Catalog" then return {call=function()return params end} end
        return get(self,key,...)
    end
    cb.cache.motion={call=function(_,k,slot)
        if k=="getLayerCount" then return 1 end
        assert(k=="getLayer" and slot==0,"invalid driver layer read")
        return layerObj
    end}
    cb.sword_owner=function()return hunterObj,handling3 end
    cb.player_state=function()return {category=2,index=axe and api.axe_attack_index or api.quick_attack_index} end
    cb.reload_snapshot=function()return {energy=10} end
    if axe then
        cb.axe.update_enhance=function()return true end
        cb.begin_axe_boost(action)
    else
        cb.quick.add_energy_to=function()return 20 end
        cb.quick.driver={open=function()return true end}
        cb.quick.update=function()end
        cb.quick.enter_dash(action)
    end
    pmObj.call=get
    assert(not control.pending and cb.stats[route.."_boost"].started>=1,
        route.." pending="..tostring(control.pending).." started="..cb.stats[route.."_boost"].started.." paid="..ledger.serial)
    control.session=nil
end
if cb_case=="sword" or cb_case=="axe" then
    if handoff_vk then
        press(true);press(true)
        assert(calls==1 and control.pending and ledger.reserve==300)
        o.current_state={category=2,index=axe and api.axe_attack_index or api.quick_attack_index}
        confirm_driver();press(true)
        assert(calls==1 and ledger.reserve==200 and ledger.serial==1 and mod.stats.weapon_sdk.paid==1)
        local row=mod.stats.player.handoffs.wp09_driver
        assert(row.next_paid==1 and row.next_offered==1 and row.route==route)
        assert(mod.stats.errors==0 and not mod.stats.weapon_sdk.pending);return
    end
    start()
    local serial=ledger.serial
    press(true)
    assert(calls==1 and control.pending,"no "..route.." request "..calls)
    local ticket=control.pending
    assert(ticket.driver_restart and ticket.boost_serial==serial)
    near(ledger.reserve,200)
    press(true);assert(calls==1)
    confirm_driver()
    assert(ledger.serial==serial+1 and ledger.remaining==25 and ledger.reserve==100)
    assert(o.pay(ticket,route) and ledger.reserve==100)
    control.pending=nil
    press(true);assert(calls==1)
    release();press(true)
    assert(calls==2 and control.pending)
    confirm_driver()
    assert(ledger.reserve==0 and ledger.serial==serial+2)
    control.pending=nil;ledger.remaining=9
    release();press(true)
    assert(calls==2 and not control.pending and ledger.reserve==0 and ledger.remaining==9)
    assert(cb.stats.boost.reactivations==2)
    local ordinary={}
    assert(o.pay(ordinary,route) and ordinary.boost_reused==ledger.serial and ledger.remaining==9)
    return
end
if cb_case=="reject" then
    start()
    local serial=ledger.serial
    refuse=true
    press(true);assert(calls==1 and not cb.quick.pending and ledger.reserve==200)
    o.intent=nil;release()
    refuse=false
    press(true,true)
    assert(o.intent and not cb.quick.pending)
    press(true)
    local pending=assert(cb.quick.pending)
    assert(ledger.reserve==200 and ledger.remaining==11)
    -- Another accepted action supersedes an unconfirmed driver request.
    assert(o.pay({},"neutral") and ledger.serial==serial+1)
    assert(not o.pay(pending,"sword"))
    assert(ledger.reserve==100 and ledger.remaining==25)
    return
elseif cb_case=="switch" then
    start();press(true)
    local pending=assert(cb.quick.pending)
    mod.active_plugin=mod.weapons[3]
    assert(not o.pay(pending,"sword"))
    mod.active_plugin=mod.weapons[9]
    b.in_tent=true;assert(not o.pay(pending,"sword"));b.in_tent=false
    b.paused=true;assert(not o.pay(pending,"sword"));b.paused=false
    ledger.phase="ending";assert(not o.pay(pending,"sword"))
    assert(ledger.reserve==200 and ledger.remaining==11)
    return
elseif cb_case=="invalid" then
    stow(true)
    local function no_start()
        press(true);release()
        assert(not o.neutral and not o.key_pending and not o.intent and calls==0 and ledger.reserve==300)
    end
    blocked=true;no_start();blocked=false
    dodge=true;no_start();dodge=false
    cb.input_compat.driver_map[90]="game";no_start();cb.input_compat.driver_map[90]=nil
    mod.cfg.enable_driver_hotkey=false;no_start();mod.cfg.enable_driver_hotkey=true
    o.current_state.no_draw=true;no_start();o.current_state.no_draw=false
    o.current_state.index=23;no_start();o.current_state.index=1
    weaponDrawn=true;no_start();weaponDrawn=false
    press(true,true);assert(o.key_pending)
    stow(false);press(true);release()
    assert(not o.neutral and not o.intent and not o.key_pending and calls==0 and ledger.reserve==300)
    stow(true);press(true,true);assert(o.key_pending);now=now+1;release()
    assert(not o.neutral and not o.key_pending and ledger.reserve==300)
    return
end
local pose={}
function pose:call(k)
    if k=="get_MotionBankID" then return 743 end
    if k=="get_MotionID" then return 13 end
    if k=="get_Frame" then return 2 end
end
cb.full_release.neutral_bank=743
cb.brace.begin=function(req,bank,slot)
    assert(req.stowed and bank==743 and slot==13)
    req.upper=slot;req.layer=pose;req.pending=false
    return true
end
cb.brace.valid=function()return true end
cb.ignition_audio.begin_gesture=function()end
cb.ignition_audio.tick_gesture=function()end
local function confirm_stowed()
    assert(o.neutral and o.neutral.stowed and not o.neutral.pose_ready)
    o.maintain_neutral()
    assert(o.neutral and o.neutral.pose_ready)
end
if cb_case=="stowed" then
    stow(true)
    press(true,true)
    assert(o.key_pending and not o.neutral and ledger.reserve==300)
    press(true);assert(ledger.reserve==300)
    confirm_stowed()
    assert(ledger.reserve==200 and ledger.remaining==25 and calls==0)
    press(true);assert(ledger.reserve==200)
    release()
    -- An input during the existing gesture cannot commit again.
    press(true);assert(ledger.reserve==200)
    o.neutral=nil;release()
    ledger.remaining=9
    press(true);assert(ledger.reserve==100 and ledger.remaining==25)
    press(true);assert(ledger.reserve==100)
    release()
    ledger.reserve=99;ledger.remaining=8
    press(true);assert(ledger.reserve==99 and ledger.remaining==8)
    return
end
assert(cb_case=="replay")
-- The four drawn Z edges during the first MODEL02 timer. Separate these
-- from sheathed presses to replay the original starting balance exactly.
start()
local base=ledger.serial
for i=1,4 do
    press(true)
    if i<=2 then
        assert(cb.quick.pending)
        confirm_driver()
        assert(ledger.reserve==200-100*i and ledger.remaining==25)
        ledger.remaining=21
    else
        assert(not cb.quick.pending and ledger.reserve==0 and ledger.remaining==21)
    end
    release()
end
assert(ledger.serial==base+2 and calls==2)
