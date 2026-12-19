-- Invoke the registered native callbacks against the player bundle. Use a
-- real gesture or driver, never a synthetic paid receipt.
local mode=player_case
local p,s,ba=mod.weapons[10],b.state,mod.boost_audio
local cues,fx=mod.stats.glaive_cues,mod.stats.glaive_fx
local provider=obj("via.effect.script.EPVStandard")
local tr=obj("via.Transform")
local nativeEffect=obj("effect",{_OEM2=obj("oem",{StandardProvider=provider})})
local playerGo=goObj.call
goObj.kind="via.GameObject"
function goObj:call(name,...)
    if name=="get_Transform" then return tr end
    return playerGo(self,name,...)
end
function hunterObj:get_field(k) if k=="_HunterEffect" then return nativeEffect end end
local create=sdk.create_instance
function sdk.create_instance(kind,...)
    if kind:find("^via%.effect%.") or kind:find("^System%.Collections%.Generic%.List") then
        return obj(kind,{owned=true,get_Valid=mode~="timeout"})
    end
    return create(kind,...)
end
if mode=="visible" then mesh.Enabled=true;mesh.DrawDefault=true
elseif mode=="alien" then arm.Name="unknown"
elseif mode~="model" and mode~="changed_arm" then
    ability._GauntletObject=nil;ability._GauntletSlinger=nil
end
if mode=="native" then ability._BoostGauntletEffectContainer=obj("native") end
if mode=="claim" then assert(model.claim("wp10","other",true)) end
if mode=="owns_audio" then p.bracer_audio=true end
if mode=="manual_yield" then mod.cfg.yield_wp10=true end
if mode=="owns_effect" then p.bracer_effect=true end
if mode=="dead_provider" then last_slot=function() provider.dead=true end end
if mode=="takeover" then last_slot=function() assert(model.claim("wp10","other",true)) end end
if mode=="no_method" then mockMethods["via.Transform"]=nil end
local register=sdk.hook
local count,pre,post=0,0,0
function sdk.hook(m,...)
    if m.tname=="app.cHunterEffect" then
        count=count+1
        if mode=="hook_fail" then return false end
    end
    return register(m,...)
end
local function bind()
    mod.arm_events.bind_cb(cb,function()pre=pre+1 end,function(ret)post=post+1;return ret end)
end
if mode=="shield_first" then bind() end
nativeMockEnabled=true
mod.cfg.boost_audio=mode~="muted"
mod.cfg.gauntlet_model=mode~="model_off"
ba.request.hud=false
ba.request.gauntlet=mode~="arm_off"
local late=mode=="delayed" or mode=="late_bank"
if mode=="late_bank" then nativeMockEnabled=false end
if not late then tick(64,.055) end
local audio_failure=mode=="audio_check_error" or mode=="audio_play_error"
local silent=mode=="muted" or mode=="arm_off" or mode=="claim" or mode=="owns_audio" or audio_failure or expect_unknown_audio
if expect_unknown_audio then
    assert(mod.stats.l0.mode=="unknown" and not ba.is_ready("gauntlet") and not ba.is_ready("hud"))
    assert(#soundMock.loaded==1 and soundMock.loaded[1]=="sound/wwise/vanilla.sbnk" and #soundMock.plays==0)
end
if not silent and not late then assert(ba.is_ready("gauntlet"),ba.stats.error or "bank") end
local bad=mode=="dead_clone" or mode=="stale_clone" or mode=="replaced_sound"
if bad then
    local clone=ba.template.call
    function ba.template:call(name,...)
        local o=clone(self,name,...)
        if name=="MemberwiseClone()" then
            if mode=="dead_clone" then o.dead=true end
            function o:add_ref() check(not self.dead);return self end
            function o:set_field(k,v)
                check(not self.dead);self[k]=v
                if mode=="stale_clone" then self.dead=true
                elseif mode=="replaced_sound" then soundContainerObj.dead=true end
            end
        end
        return o
    end
end
local function arm_audio(n,closing)
    local a,f=soundMock.plays[n],soundMock.plays[n+1]
    assert(a and f and a.joint==0x28a88b85 and f.joint==0xffffffff)
    assert(a.event==(closing and 0xffecdbb4 or 0x9beb3ebb) and a.trigger==(closing and 0x3d1a2ecb or 0x83c38017))
    assert(f.event==(closing and 0xefc541e0 or 0x19a77cd8) and f.trigger==(closing and 0x7b59e949 or 0x7d430135))
end
local function idle(drawn)
    keyState[71]=false;keyState[90]=false
    weaponDrawn=drawn;curActionShort="cIdle";curActionCat=drawn and 1 or 0;curActionIdx=drawn and 14 or 1
    tick(3,.016)
end
local function press(key)
    keyState[key]=true;tick(1,.016);keyState[key]=false;tick(8,.016)
end
local function callback(who)
    local hook=assert(hooks["app.cHunterEffect::update"],cues.visual_error or "missing post")
    hook.pre({[3]=who or hunterObj})
    if mode=="stale_hook" then mod.stats.player.generation=mod.stats.player.generation+1 end
    if mode=="switch_hook" then switch(3) end
    assert(hook.post(17)==17)
end
-- The frame timestamp precedes entry confirmation. Real time can advance
-- within a single update, unlike the default fixed-clock fixture.
if cue_clock=="advancing" then
    local frame,elapsed
    os.clock=function()
        if frame~=now then frame=now;elapsed=0 end
        elapsed=elapsed+0.000001
        return frame+elapsed
    end
elseif cue_clock=="rollback" then
    local sync=mod.sync_bracer
    function mod.sync_bracer(frame,snapshot)
        local clock=os.clock
        if s.serial==1 then os.clock=function()return frame-.001 end end
        sync(frame,snapshot)
        os.clock=clock
    end
end
local request,requested=mod.weapon_sdk.request,{}
mod.weapon_sdk.request=function(id,command,route,expires)
    local ticket,why=request(id,command,route,expires)
    if ticket then requested[route]=(requested[route] or 0)+1 end
    return ticket,why
end
s.reserve=600
idle(mode~="holstered" and mode~="stowed_z")
if mode=="empty" then s.reserve=10 end
local faults=0
local function interrupted() faults=faults+1;error("presentation interrupted") end
if mode=="maintain_error" then mod.glaive_fx.maintain=interrupted end
if mode=="audio_check_error" then ba.is_ready=interrupted end
if mode=="audio_play_error" then ba.trigger=interrupted end
if mode=="reject" or mode=="no_pose" then layerObj.reject=true end
local attempts=0
if mode=="submit_error" or mode=="spiral_submit_error" then
    local play=mod.motion_player.play
    mod.motion_player.play=function(spec)
        attempts=attempts+1
        if attempts==1 then error("fixture submit fault") end
        return play(spec)
    end
end
local function submission_fault(key)
    keyState[key]=true;tick(6,.016)
    local stats=mod.stats.weapon_sdk
    assert(attempts==1 and stats.last_error.stage=="submit" and not stats.pending)
    assert(stats.paid==0 and s.serial==0 and s.reserve==600 and cues.starts==0)
    idle(true)
    press(key)
    assert(attempts==2 and stats.paid==1 and s.reserve==400 and s.serial==1)
end
if mode=="submit_error" then submission_fault(71);return end
if mode=="effect_callback_error" then
    p.on_boost_start=function() error("presentation callback") end
    press(71)
    local stats=mod.stats.weapon_sdk
    assert(stats.last_error.paid and stats.last_error.stage=="after_payment")
    assert(stats.paid==1 and not stats.pending and s.serial==1 and s.reserve==400)
    assert(s.phase=="active" and s.remaining>23 and not mod.stats.player.blocked)
    return
end
local z=mode=="spiral_submit_error" or mode=="z" or mode=="stowed_z" or mode=="ordinary" or mode=="no_pose"
if z then
    local prior=hunterObj.call
    function hunterObj:call(k,...)
        if k:find("^changeActionRequest") then
            local _,aid=...
            if aid._Category==1 and aid._Index==0 then
                curActionCat=1;curActionIdx=0;curActionShort="cWpOn";return true
            end
            assert(aid._Category==2 and aid._Index==22)
            curActionCat=2;curActionIdx=22;curActionShort="cHoldAttackSuper";return true
        end
        return prior(self,k,...)
    end
    if mode=="spiral_submit_error" then submission_fault(90);return end
    keyState[90]=true;tick(1,.016)
    assert(s.serial==0 and cues.starts==0 and #soundMock.plays==0)
    weaponDrawn=true;keyState[90]=false;tick(9,.016)
else press(71) end
if mode=="empty" or mode=="reject" or mode=="no_pose" then
    assert(s.serial==0 and cues.starts==0 and count==0 and #soundMock.plays==0)
    return
end
assert(s.serial==1 and cues.starts==1 and s.reserve==400,mode.."/"..s.serial.."/"..cues.starts)
assert(mod.stats.weapon_sdk.paid==1 and requested[z and "spiral" or "gesture"]==1)
if cue_clock=="rollback" then
    assert(cues.opens==0 and #soundMock.plays==0 and fx.requests==0 and not fx.serial)
    tick(8,.016)
    assert(cues.opens==0 and #soundMock.plays==0 and s.serial==1 and mod.stats.errors==0)
    return
end
if not silent and not late and not bad then
    assert(cues.opens==1 and #soundMock.plays==2,ba.stats.error or tostring(cues.opens))
    arm_audio(1,false)
else assert(#soundMock.plays==0 and unsafe==0) end
if mode=="maintain_error" or audio_failure then
    local report=mod.stats.bracer
    assert(faults==1 and report.degraded and not mod.stats.player.blocked)
    if audio_failure then assert(cues.audio_error and report.audio_owner=="off" and report.effect_owner=="shared")
    else assert(cues.visual_error and report.effect_owner=="off" and report.audio_owner=="shared") end
end
if mode=="hook_fail" or mode=="no_method" or mode=="maintain_error" then
    assert(cues.visual_error and not hooks["app.cHunterEffect::update"] and fx.requests==0)
elseif mode=="manual_yield" or mode=="claim" or mode=="model_off" or mode=="owns_effect" then
    assert(count==0 and fx.requests==0 and not cues.visual_error)
else
    if mode=="glaive_first" then bind() end
    assert(count==1 and not cues.visual_error,cues.visual_error)
    if mode=="late_claim" then assert(model.claim("wp10","late",true)) end
    if mode=="paused" then b.paused=true end
    if mode=="foreign_user" then callback(obj("alien")) else callback() end
    assert(plays==0)
    if mode=="changed_arm" then arm.dead=true end
    if mode~="switch_hook" and mode~="paused" then tick(1,.016);callback() end
    if mode=="stale_hook" or mode=="foreign_user" or mode=="switch_hook" or mode=="paused"
        or mode=="changed_arm" or mode=="native" or mode=="late_claim" or mode=="alien"
        or mode=="missing_joint" or mode=="missing_cog" or mode=="bad_joint" then
        assert(plays==0 and fx.requests==0)
    elseif mode=="slot" or mode=="shrink" or mode=="path" or mode=="fx_slot_get" or mode=="fx_slot_set"
        or mode=="fx_list" or mode=="dead_provider" or mode=="takeover" then
        assert(fx.state=="fault" and plays==0 and fx.requests==0,fx.state)
    elseif mode=="foreign" then
        assert(fx.state=="fault" and plays==1 and kills==0)
    elseif mode=="timeout" or mode=="loading" then
        tick(42,.055);callback()
        assert(fx.state=="fault" and kills==plays and plays==(mode=="loading" and 2 or 0),fx.state)
    elseif mode=="fx_count" then assert(fx.state=="fault" and plays==2)
    else
        assert(fx.state=="playing" and plays==2 and fx.plays==1 and fx.bursts==1,fx.error or fx.state)
        if expect_wb14_blue then assert(fx.preset=="sparks" and fx.tint_001=="blue" and fx.tint_020=="blue") end
        assert(fx.mount=="forearm" and fx.gesture==not z)
        if mode=="visible" then assert(sets==0) end
        if mode=="model" then assert(ms.writes==2) end
        if mode=="restart" then
            tick(140,.016);idle(true);press(71);callback();callback()
            assert(s.serial==2 and s.reserve==200 and cues.starts==2 and cues.opens==2)
            assert(kills==2 and plays==4 and #soundMock.plays==4 and count==1)
            arm_audio(3,false)
        elseif mode=="ordinary" then
            mod.motion_player.stop("test",false);idle(true)
            assert(p.trigger_spiral());tick(6,.016)
            assert(plays==2 and s.serial==1 and #soundMock.plays==2 and cues.starts==1)
        elseif mode=="expiry" then
            tick(140,.016);s.remaining=.016;tick(5,.016)
            assert(s.phase=="inactive" and kills==2 and cues.closes==1 and #soundMock.plays==4,s.phase)
            arm_audio(3,true)
        elseif mode=="switch" or mode=="tent" or mode=="shield_first" or mode=="glaive_first" then
            if mode=="tent" then inTentFlag=true;tick(4,.016)
            elseif mode=="switch" then switch(3);callback()
            else switch(9);callback();assert(pre==1 and post==1 and count==1) end
            assert(kills==2 and plays==2 and #soundMock.plays==2 and cues.closes==0)
            assert(not next(ba.active) and not ba.owner)
        elseif late then
            tick(55,.05);nativeMockEnabled=true;tick(60,.05)
            if mode=="delayed" then assert(cues.opens==1 and #soundMock.plays==2);arm_audio(1,false)
            else assert(cues.opens==0 and #soundMock.plays==0) end
        else
            tick(12,.016);callback()
            assert(plays==2 and #soundMock.plays==((silent or bad) and 0 or 2))
        end
    end
end
assert(stale==0 and unsafe==0 and mod.stats.bracer_fx.requests==0)
if mode=="reacquire" then
    isMasterFlag=false;tick(2,.016)
    assert(not mod.active_plugin and kills==2 and not ba.owner and s.serial==0)
    isMasterFlag=true;tick(60,.05);idle(true)
    assert(mod.active_plugin==p and ba.is_ready("gauntlet"))
    s.reserve=600;press(71)
    assert(s.serial==1 and cues.starts==2 and #soundMock.plays==4)
    callback();callback()
    assert(plays==4 and fx.plays==2 and kills==2 and count==1,fx.state)
elseif mode=="reset" then
    mod.shutdown();callback();assert(not mod.alive and plays==2 and kills==2 and not next(ba.active))
elseif mode=="revoked" then
    assert(model.claim("wp10","other",true,"active"));tick(2,.016);callback()
    assert(plays==2 and kills==2 and not next(ba.active))
    assert(model.claim("wp10","other",false));tick(60,.055);callback()
    assert(plays==2 and kills==2 and #soundMock.plays==2)
elseif mode=="toggle" then
    mod.cfg.gauntlet_model=false;ba.request.gauntlet=false;tick(4,.016);callback()
    assert(plays==2 and kills==2 and not next(ba.active))
    mod.cfg.gauntlet_model=true;ba.request.gauntlet=true;tick(60,.055);callback()
    assert(plays==2 and kills==2 and #soundMock.plays==2)
end
assert(stale==0 and unsafe==0 and mod.stats.errors==0,mod.stats.error)
