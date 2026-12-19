-- Exercise the compiled player on direct entry without a provider-created model.
;(function()
ability._GauntletObject=nil
ability._GauntletSlinger=nil
if test_slot then switch(test_slot) end
local slot=test_slot or (shield_case and 9 or 10)
local cfg=mod.cfg
local scenario=player_case
local native_access=0
if provider_mode=="absent" then
    status._AscendanceBoostAbility=nil
    function status:get_field()
        native_access=native_access+1
        error("extension field access without a provider")
    end
end
local function ref(self) return self end
local old=hunterObj.call
function hunterObj:call(k,...)
    if k=="get_Slinger" then return owner end
    return old(self,k,...)
end
mount.Folder=item(700,"via.Folder")
arm.add_ref=ref
arm.Transform.Parent=nil
mesh.Enabled=true
mesh.DrawDefault=true
local create,destroy,bind,joints=0,0,0,0
local request=scenario:match("^arm_request_(.+)$")
local wid=string.format("wp%02d",slot)
local early,asked,during_destroy,paths=false,false,false,0
local function claim()
    assert(not asked and model.claim(wid,"remote",true,request~="load" and "active" or nil))
    asked=true;early=model.released(wid,"remote")
    local other=slot==9 and "wp10" or "wp09"
    assert(model.claim(other,"remote",true) and model.released(other,"remote"))
    assert(model.claim(other,"remote",false))
end
local orig=arm.Transform.call
function arm.Transform:call(k,v,keep)
    if k=="setParent(via.Transform, System.Boolean)" then
        assert(v==mount.Transform and keep==false)
        bind=bind+1
        if scenario=="arm_parent" then return false end
        self.Parent=v
        if request=="parent" then claim() end
        return
    elseif k=="get_Parent" and bind==1 and request=="joint" and not asked then
        claim()
    elseif k=="set_SameJointsConstraint(System.Boolean)" then
        joints=joints+1;assert(v==true)
        return
    elseif k=="getJointByName(System.String)" then
        if scenario=="arm_partial" and v=="parts_04_HJ_VFX" then return nil end
        assert(v:match("^parts_0[1-4]_HJ_VFX$"))
        return item(707,"via.Joint")
    end
    return orig(self,k,v)
end
local origArm=arm.call
function arm:call(k,v)
    if k=="destroy(via.GameObject)" then
        assert(v==self and not self.dead)
        if asked then during_destroy=model.released(wid,"remote") end
        self.dead=true;destroy=destroy+1
        return
    end
    return origArm(self,k,v)
end
local folder=mount.Folder
local pf=item(701,"via.Prefab",{add_ref=ref,Ready=true,Path="w14/model/equip/_prefab/arm120/Gauntlet.pfb"})
local reader=pf.call
function pf:call(k,v,r,scale,f)
    if k=="get_Path" then
        paths=paths+1
        if not asked and ((paths==1 and request=="load") or (paths==2 and request=="ready")) then claim() end
    end
    if k=="set_Standby(System.Boolean)" then assert(v and not (asked and request=="load"));return end
    if k=="instantiate(via.vec3, via.Quaternion, via.vec3, via.Folder)" then
        assert(f==folder and scale.x==1 and scale.y==1 and r.w==1 and v.z==0)
        create=create+1
        if request=="create" then claim() end
        if scenario=="arm_failure" then error("simulated failure") end
        return arm
    end
    return reader(self,k,v)
end
local base=sdk.find_type_definition
function sdk.find_type_definition(n)
    if n=="app.AscendanceLongSword.cHunterBoostAbility" and provider=="present" then
        return {get_field=function(_,name)
            if scenario~="arm_legacy" and name:find("TrainingBoostMode",1,true) then return {} end
        end}
    end
    return base(n)
end
local data=item(702,"catalog data",{EpvRef=pf})
local cat=item(703,"catalog",{Data=data,add_ref=ref})
local read=sdk.create_userdata
function sdk.create_userdata(t,path)
    if path=="w14/catalog/model.user" then
        assert(t=="app.user_data.WeaponEquipUseAssets")
        return cat
    end
    return read(t,path)
end
ValueType={new=function()return {set_field=function(o,k,v)o[k]=v end,get_field=function(o,k)return o[k] end}end}
if scenario=="arm_published" then
    ability._GauntletPrefab=item(704,"via.Prefab",{Ready=true,Path="GameDesign/Equip/_Prefab/Armor/Gauntlet.pfb"})
    function ability._GauntletPrefab:call() error("must not borrow the native descriptor") end
end
if scenario=="arm_foreign" then owner.Hunter=goObj end
if scenario=="arm_bad_path" then pf.Path="Other.pfb" end
if scenario=="arm_disabled" then cfg.gauntlet_model=false end
local parked,parkedMesh
if scenario:match("^arm_idle") then
    assert(provider_mode=="present")
    -- A complete, nominally visible stock pair left by the idle 1.20
    -- provider. The WB14 copy must be a different object on this slinger.
    parked=item(740,"via.GameObject",{Valid=true,Name="Gauntlet",DrawSelf=true})
    parked.Transform=item(741,"via.Transform",{Parent=mount.Transform})
    parkedMesh=item(742,"via.render.Mesh",{GameObject=parked,Enabled=true,DrawDefault=true})
    parked["via.render.Mesh"]=parkedMesh
    ability._GauntletObject=parked
    ability._GauntletSlinger=mount
    if scenario=="arm_idle_owner" then ability._BoostCondition=1 end
    if scenario=="arm_idle_effect" then ability._BoostGauntletEffectContainer=item(749,"native") end
    if scenario=="arm_idle_foreign" then owner.Hunter=goObj end
    if scenario=="arm_idle_parent" then parked.Transform.Parent=item(743,"via.Transform") end
    if scenario=="arm_idle_claim" then assert(model.claim(string.format("wp%02d",slot),"other",true)) end
    if scenario=="arm_idle_hide" then cfg[string.format("yield_wp%02d",slot)]=true end
end
local verify_sparks
-- MOUNTED_CUES
local clips,layer={}
local close_test=scenario:match("^arm_close") or scenario=="arm_idle_close"
local check_test=scenario:match("^arm_check")
if scenario=="arm_motion" or scenario=="arm_foreign_bank" or close_test or check_test then
    layer=item(706,"via.motion.MotionLayer",{MotionBankID=0,MotionID=2,Frame=0})
    local path="natives/stm/w14/mb/gimmick/itemmodel/it5104_0000/it5104_0000.motbank.4"
    if scenario=="arm_foreign_bank" then path=mod.bracer_animation.resources().bank end
    local asset=item(707,"via.motion.MotionBankAsset",{ResourcePath=path})
    local motion=item(708,"via.motion.Motion",{Started=true,GameObject=arm,MotionBankAsset=asset})
    if scenario=="arm_close_nogetter" or scenario=="arm_check_fault" then
        local td=motion:get_type_definition()
        function td:get_method(k)
            assert(k=="get_MotionBankAsset")
            if scenario=="arm_check_fault" then return {} end
        end
        function motion:get_type_definition() return td end
    end
    if close_test or check_test then
        motion.MotionBankAsset=nil
        layer.TreeEmpty=true
        layer.MotionBankID=nil;layer.MotionID=nil
    end
    if scenario=="arm_check_parent" then motion.GameObject=mount end
    if scenario=="arm_check_started" then motion.Started=false end
    if scenario=="arm_check_foreign" then
        motion.MotionBankAsset=asset;asset.ResourcePath="natives/stm/another.motbank.4"
    end
    arm["via.motion.Motion"]=motion
    local get=motion.call
    function motion:call(k,bank,clip)
        if k=="get_MotionBankAsset" and (scenario=="arm_close_nogetter" or scenario=="arm_check_fault") then
            error("unavailable")
        end
        if k=="getLayerCount" then return scenario=="arm_check_multi" and 2 or 1 end
        if k=="getLayer" then assert(bank==0);return layer end
        if k=="hasMotion(System.UInt32, System.UInt32)" and (close_test or check_test) then
            assert(bank==0 and clip>=0 and clip<=2)
            return not (scenario=="arm_check_clip" and clip==2)
        end
        if k=="hasMotion(System.UInt32,System.UInt32)" then return bank==0 and clip>=0 and clip<=2 end
        return get(self,k,bank)
    end
    local readLayer=layer.call
    function layer:call(k,bank,clip,frame)
        if k=="get_MotionBankID" or k=="get_MotionID" then assert(not self.TreeEmpty) end
        if k=="changeMotion(System.UInt32, System.UInt32, System.Single)" then
            assert(ms.private and not arm.dead and bank==0 and frame==0 and wpType==slot)
            assert(not check_test)
            self.TreeEmpty=false;self.MotionBankID=0;self.StateEndOfMotion=false
            clips[#clips+1]=clip;self.MotionID=clip;self.Frame=0
            return true
        end
        return readLayer(self,k,bank)
    end
end
if scenario=="arm_positive" then
    if shield_case then switch(9) end
    local p=mod.active_plugin
    local key="yield_"..p.id
    local other=slot==10 and "yield_wp09" or "yield_wp10"
    local unchanged=cfg[other]
    cfg[key]=true;cfg.language="zh"
    local oldBox,oldText,oldSave=imgui.checkbox,imgui.text,mod.save_config
    local clicked,allow,changed,seen,notes=false,false,0,0,{}
    imgui.text=function(label) notes[#notes+1]=label end
    imgui.checkbox=function(label,value)
        if label:find("###WB14_Yield_"..p.id,1,true) then
            assert(label:find("显示当前武器的护腕、动画和火花",1,true))
            seen=seen+1
            assert(value==not cfg[key])
            return clicked,not value
        end
        return false,value
    end
    mod.save_config=function()
        assert(cfg[other]==unchanged)
        changed=changed+1
        return allow
    end
    mod.arm_notice(p)
    assert(seen==1 and changed==0 and cfg[key] and notes[1]:find("已让出",1,true))
    clicked=true
    mod.player_menu(p)
    assert(cfg[key] and changed==1 and cfg[other]==unchanged)
    allow=true;cfg.gauntlet_model=false
    mod.arm_notice(p)
    assert(cfg[key] and changed==1 and not cfg.gauntlet_model)
    cfg.gauntlet_model=true
    mod.arm_notice(p)
    assert(changed==2 and not cfg[key] and not model.yielded(p.id) and cfg[other]==unchanged)
    assert(create==0 and bind==0 and not ms.private)
    imgui.checkbox,imgui.text,mod.save_config=oldBox,oldText,oldSave
end
if shield_case then
    o.initialized=false
    switch(9)
    o.restore(nil,"local","field")
    o.ready=true;o.paused=false;o.area_blocked=function()return false end
    o.state.reserve=300
    if verify_sparks then
        cb.cfg.boost_flame=true;cb.cfg.enabled=true;cb.flame.disabled=false
        cb.cache.hunter=hunterObj;cb.cache.go=goObj
        o.current_state={category=0,index=1,hunter=hunterObj,go=goObj}
        cb.bind_method=function(_,name)return name end
        cb.bind_enum=function()return 7 end
    end
    assert(o.pay({},"neutral"))
    if verify_sparks then
        assert(o.ignition)
        cb.jet.wanted=function()return false end
        cb.jet.update()
        assert(not o.ignition and mod.bracer_fx.pending(),mod.stats.bracer_fx.state)
    end
elseif test_slot then
    local p=mod.weapons[slot]
    local api=mod.weapon_sdk
    s.reserve=240
    p.token=assert(api.request(p.id,{driver_pressed=true},"fixture_route"))
    assert(api.settle(p.token,"fixture_route",function(permit)
        return b.activate("fixture_route",true,permit)
    end))
    p.token=nil
    assert(mod.stats.arm_effects[p.id]==mod.stats.cues[p.id].visual)
    assert(mod.stats.arm_effects.wp09==mod.stats.bracer_fx)
    assert(mod.stats.arm_effects.wp10==mod.stats.glaive_fx)
    assert(not mod.stats.arm_effects.wp03)
else
    keyState[71]=true;tick(5,.016);keyState[71]=false
end
if verify_sparks then tick(10,.02) else tick(16,.04) end
if shield_case then
    assert(o.state.phase=="active" and o.state.reserve==200)
else
    assert(b.is_active() and s.serial==1 and s.reserve==(test_slot and 160 or 400))
end
if request then
    if request=="destroy" then
        assert(ms.private and bind==1 and joints==1)
        claim();tick(3,.04)
    end
    assert(asked and not early,"claimed release while private owner was still busy: "..request)
    assert(not during_destroy and not ms.private and not model.arm_loading() and model.released(wid,"remote"))
    assert(not ms.cleanup_failed and not ms.arm_error and destroy==create,ms.arm_error)
    if request=="load" or request=="ready" then
        assert(create==0 and bind==0 and joints==0)
        assert(model.claim(wid,"second",true) and model.released(wid,"second"))
        assert(model.claim(wid,"remote",false))
        tick(8,.04)
        assert(create==0 and not model.released(wid,"remote") and model.released(wid,"second"))
        assert(model.claim(wid,"second",false))
        asked=false
        tick(16,.04)
        assert(ms.private and create==1 and bind==1 and joints==1)
        model.release()
        assert(destroy==1)
    elseif request=="create" then assert(create==1 and bind==0 and joints==0)
    elseif request=="parent" or request=="joint" then assert(create==1 and bind==1 and joints==0)
    else assert(request=="destroy" and create==1) end
elseif scenario=="arm_legacy" or scenario=="arm_foreign" or scenario=="arm_disabled"
    or scenario=="arm_idle_owner" or scenario=="arm_idle_effect" or scenario=="arm_idle_foreign"
    or scenario=="arm_idle_parent" or scenario=="arm_idle_claim" or scenario=="arm_idle_hide" then
    assert(create==0 and bind==0 and destroy==0 and not ms.arm_error,ms.arm_error)
elseif scenario=="arm_failure" or scenario=="arm_parent" or scenario=="arm_bad_path" then
    assert(ms.arm_error and create==(scenario=="arm_bad_path" and 0 or 1),ms.arm_error or ms.state)
    assert(destroy==(scenario=="arm_parent" and 1 or 0))
    tick(8,.08);assert(create<=1)
else
    assert(create==1 and bind==1 and joints==1 and ms.private and ms.spawns==1,ms.arm_error or ms.error or ms.state)
    assert(ms.descriptor=="w14" and ms.arm_path==pf.Path)
    if parked then
        assert(ms.native_idle and ability._GauntletObject==parked and ability._GauntletSlinger==mount)
        assert(model.idle_key(slot,ability,mount,parked))
        assert(not model.idle_key(slot,ability,mount,arm))
        assert(not model.idle_key(slot,ability,goObj,parked))
        assert(not model.idle_key(3,ability,mount,parked))
    else assert(not ability._GauntletObject and not ability._GauntletSlinger) end
    if scenario=="arm_partial" then assert(not model.spark_target(slot) and ms.joints==3)
    else assert(model.spark_target(slot)==arm and ms.joints==4) end
    local motionStats=mod.stats.arm_motion
    if check_test then
        local blocked={arm_check_parent="parent",arm_check_started="started",arm_check_foreign="bank",
            arm_check_multi="layer",arm_check_clip="clip_2",arm_check_fault="bank"}
        assert(#clips==0 and motionStats.check==blocked[scenario],motionStats.check)
    elseif scenario=="arm_motion" or close_test then
        assert(#clips==1 and clips[1]==0,mod.stats.arm_motion.error or "missing deploy")
        if close_test then
            assert(motionStats.bank_source=="private_prefab" and motionStats.initial==-1)
        end
        if scenario=="arm_close_end" then layer.StateEndOfMotion=true else layer.Frame=25 end
        tick(3,.04)
        assert(#clips==2 and clips[2]==1 and mod.stats.arm_motion.phase=="loop")
    elseif scenario=="arm_foreign_bank" then assert(#clips==0) end
    if verify_sparks then verify_sparks() end
    if close_test then
        local ledger=shield_case and o.state or s
        local serial=ledger.serial
        ledger.remaining=.001
        if shield_case then b.policy.advance(o,.016,nil,false) end
        tick(2,.016)
        assert(#clips==3 and clips[3]==2 and ms.private and destroy==0,
            "missing retract: "..ledger.phase.."/"..motionStats.phase.."/"..tostring(motionStats.check))
        assert(ledger.phase~="active" and ledger.serial==serial and motionStats.retracts==1)
        assert(motionStats.loops==1 and motionStats.phase=="retract")
        if scenario=="arm_close_swap" then switch(3)
        elseif scenario=="arm_close_claim" then assert(model.claim(mod.active_plugin.id,"remote",true,"active"))
        elseif scenario=="arm_close_hide" then cfg.gauntlet_model=false
        elseif scenario=="arm_close_tent" then inTentFlag=true
        elseif scenario=="arm_close_timeout" then
            tick(12,.05);assert(motionStats.finish=="timeout")
        elseif scenario=="arm_close_replaced" then layer.get_address=function() return 760 end
        elseif scenario=="arm_close_restart" then
            if shield_case then assert(o.pay({},"neutral")) else assert(b.activate("test",true)) end
            tick(4,.016)
            assert(ledger.serial==serial+1 and #clips==4 and clips[4]==0 and ms.private and destroy==0)
            cfg.gauntlet_model=false
        else
            layer.Frame=14;tick(3,.04)
            assert(destroy==0 and ms.private and #clips==3)
            if scenario=="arm_close_end" then layer.StateEndOfMotion=true else layer.Frame=15 end
            tick(1,.016)
            assert(destroy==1 and motionStats.finish=="complete" and motionStats.closed==1)
        end
        tick(1,.016)
        assert(destroy==1 and not ms.private and #clips==(scenario=="arm_close_restart" and 4 or 3))
    elseif scenario=="arm_idle_handoff" then
        ability._BoostCondition=1
        assert(not model.idle_key(slot,ability,mount,parked) and not model.spark_target(slot))
    elseif scenario=="arm_idle_lost" then
        parked.Transform.Parent=nil
        assert(not model.idle_key(slot,ability,mount,parked) and not model.spark_target(slot))
    elseif scenario=="arm_idle_switch" or scenario=="arm_switch" then switch(3)
    elseif scenario=="arm_claim" then assert(model.claim(mod.active_plugin.id,"remote",true,"active"))
    elseif scenario=="arm_native" then ability._BoostCondition=1
    elseif scenario=="arm_provider_change" then provider="present"
    else cfg.gauntlet_model=false end
    tick(5,.05);model.release()
    if scenario=="arm_motion" then assert(#clips==2) end
    assert(destroy==1 and not ms.private and ms.destroys==1 and not ms.cleanup_failed)
end
if parked then
    assert(ability._GauntletObject==parked and ability._GauntletSlinger==mount)
    assert(parkedMesh.Enabled and parkedMesh.DrawDefault and parked.DrawSelf and not parked.dead)
    assert(not ms.native_idle)
end
assert(native_access==0 and stale==0 and sets==0 and not ms.error,ms.error)
end)()
