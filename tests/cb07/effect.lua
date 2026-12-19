-- No native engine calls. Fail if code touches a retired object or an empty slot.
local now,nextid=10,400
local plays,kills,writes,reads,unsafe=0,0,0,0,0
local current,foreign,first_container,retiring,last_slot
os.clock=function()return now end
local function check(v)
    if not v then unsafe=unsafe+1;error("unsafe operation") end
end
local function obj(kind,fields)
    nextid=nextid+1
    local o=fields or {}
    o.kind=kind;o.id=nextid
    function o:add_ref() check(not self.dead);return self end
    function o:get_field(k) check(not self.dead);return self[k] end
    function o:set_field(k,v) check(not self.dead and self.owned);self[k]=v end
    function o:call(name,a,b,rot,target,joint)
        check(not self.dead)
        if name==".ctor()" then check(self.owned);return end
        if name=="setResourcesCount(System.UInt64)" then
            check(self.owned and a==1);self.count=scenario=="slot" and 0 or 1;return
        elseif name=="getResourcesCount" then
            self.readcount=(self.readcount or 0)+1
            if self.readcount==4 and last_slot then last_slot() end
            if (scenario=="fx_slot_set" and self.readcount==1)
                or (scenario=="fx_slot_changed" and self.readcount==2)
                or (scenario=="fx_slot_get" and self.readcount==3) then self.dead=true end
            return self.count
        elseif name=="setResources(System.UInt64, via.effect.EffectResourceHolder)" then
            check(self.owned and a==0 and self.count==1);self.resource=b;writes=writes+1
            if scenario=="shrink" then self.count=0 end
            return
        elseif name=="getResources" then
            check(self.count==1 and a==0);reads=reads+1
            if scenario=="copy" or scenario=="substitute" or scenario=="wrong_type" or scenario=="dead_holder" then
                return obj(scenario=="wrong_type" and "other" or self.resource.kind,
                    {get_ResourcePath=scenario=="substitute" and "wrong.efx" or self.resource.get_ResourcePath,
                     dead=scenario=="dead_holder"})
            end
            return self.resource
        elseif name=="Add" then check(self.owned and not self.item);self.item=a;return
        elseif name=="get_Count" then
            if scenario=="fx_list" then self.dead=true end
            return (self.item and scenario~="list") and 1 or 0
        elseif name=="get_Item" then check(self.item and a==0 and scenario~="list");return self.item
        elseif name=="getJointByName(System.String)" then
            if scenario=="missing_joint" and a=="Spine_1" then return end
            if scenario=="missing_cog" and a=="COG" then return end
            if scenario=="bad_joint" then return obj("via.Joint",{dead=true}) end
            return obj("via.Joint")
        elseif name:match("^requestEffect%(") then
            local el=a.item
            if expect_wb14_blue then
                check(el.owned and el.ColorEnable==true and el.Color and el.Color.rgba==0xFFFF0000)
                check(el.resource.get_ResourcePath:find("/wb14_spark_",1,true))
            end
            check(not target.dead and el.Owner==target and el.JointName==joint)
            local attached=scenario=="arm120" or scenario=="arm120_loss"
            check(joint==(attached and "parts_02_HJ_VFX" or "L_ForearmTwist_HJ_02") and target.kind=="via.GameObject")
            check(el.resource.get_ResourcePath:find(plays%2==0 and (attached and "_000.efx" or "_001.efx") or "_020.efx",1,true))
            check(self.kind=="via.effect.script.EPVStandard" and el.RelationType==7)
            check(el.resource.get_ResourcePath:find("pl_gauntlet",1,true)~=nil)
            plays=plays+1
            current=obj("via.effect.script.CreatedEffectContainer",{getEPVDataElement=a,getEffectNum=2,
                IsReadyResource=scenario~="loading" or plays>1,get_isFinished=false})
            if plays==1 then first_container=current end
            if scenario=="after_swap" then target.get_Valid=false end
            if scenario=="foreign" then
                current.getEPVDataElement=obj("List",{item=obj("foreign")})
                foreign=current
            end
            return current
        elseif name=="killAll()" then check(self~=foreign and not self.dead);kills=kills+1;return end
        if scenario=="fx_container" and retiring and self==current and name=="getEPVDataElement" then
            self.dead=true
        end
        if scenario=="fx_count" and name=="getEffectNum" then self.dead=true end
        if self[name]~=nil then return self[name] end
        error(name)
    end
    return o
end
sdk={is_managed_object=function(x)return type(x)=="table" and x.kind~=nil and not x.dead end,
    find_type_definition=function(k)return k end,
    create_instance=function(k)return obj(k,{owned=true,get_Valid=scenario~="timeout"}) end}
function sdk.create_resource(k,path)
    check(k=="via.effect.EffectResource")
    local n=obj(k)
    function n:create_holder(t)
        if scenario=="canonical" then path="natives/stm/"..path:lower()..".5571972" end
        if scenario=="wrong_build" then path=path..".6227468" end
        if scenario=="stale_efx" then path=path:gsub("wb14_spark_", "11_pl_gauntlet_") end
        return obj(t,{get_ResourcePath=scenario=="path" and "other.efx" or path})
    end
    return n
end
ValueType={new=function(k)return obj(k,{owned=true}) end}
local provider=obj("via.effect.script.EPVStandard")
local ability=obj("app.AscendanceLongSword.cHunterBoostAbility",{_IsDisabled=false,_BoostCondition=0})
local hand=obj("weapon")
local hunter=obj("hunter",{get_IsMaster=true,get_IsUserControl=true,get_WeaponType=9,get_IsInAllTent=false,
    get_WeaponHandling=hand,get_HunterStatus=obj("status",{_AscendanceBoostAbility=ability}),
    _HunterEffect=obj("effect",{_OEM2=obj("oem",{StandardProvider=provider})})})
local body=obj("via.GameObject",{get_Valid=true,get_Transform=obj("via.Transform")})

local player=obj("player",{get_Object=body,get_Character=hunter})
local pm=obj("manager",{getMasterPlayer=player,_IsCurrentFramePause=false})
sdk.get_managed_singleton=function(k)assert(k=="app.PlayerManager");return pm end
local cache={hunter=hunter,go=body,handling=hand}
local state={serial=1,phase="active",remaining=25}
-- The shipped CB player_state caches hunter, go and motion only. Never
-- inject the host's handling field into that independent cache.
local cb={alive=true,cache={hunter=hunter,go=body},flame={},cfg={enabled=true,boost_flame=true},boost={state=state},
    bind_method=function(_,name)
        check(name:match("^requestEffect") or name=="getResourcesCount" or name=="getEPVDataElement")
    end,
    bind_enum=function(_,name)check(name=="FollowParent");return 7 end}
local p={id="wp09",engine=cb}
local claimed=scenario=="owner"
if scenario=="fx_provider" then last_slot=function()provider.dead=true end
elseif scenario=="fx_takeover" then last_slot=function()claimed=true end
elseif scenario=="fx_ability" then
    local read=ability.get_field
    function ability:get_field(k)
        local value=read(self,k)
        if k=="_BoostCondition" then self.dead=true end
        return value
    end
end
local mod={cfg={enabled=true,gauntlet_model=true},stats={},alive=true,weapons={[9]=p},
    active_plugin=p,boost={},cache=cache,typename=function(o)check(not o.dead);return o.kind end,
    valid=function(n)return type(n)=="number" end,address=function(o)check(not o.dead);return o.id end,
    bracer_model={has_provider=function()return claimed end}}
local attachedModel=obj("via.GameObject",{get_Valid=true})
if scenario=="arm120" or scenario=="arm120_loss" then
    function mod.bracer_model.spark_target(wp)
        check(wp==9)
        if not attachedModel.dead then return attachedModel,"arm120" end
    end
    function mod.bracer_model.arm_loading() return false end
end
-- EFFECT
local fx,st=mod.bracer_fx,mod.stats.bracer_fx
local function pay()
    fx.ignite(cb,{serial=state.serial,hunter=hunter,go=body,time=now,frame=25,gesture=true})
end
local function step(dt)
    now=now+dt
    fx.maintain(cb)
    assert(not fx.capture(obj("other")))
    if fx.pending() then fx.post(cb,fx.capture(hunter)) end
    assert(unsafe==0)
end
if scenario=="other" then mod.active_plugin={id="wp03"}
elseif scenario=="disabled" then cb.cfg.boost_flame=false
elseif scenario=="native" then ability._BoostGauntletEffectContainer=obj("existing")
elseif scenario=="mount" then ability._GauntletSlinger=obj("via.GameObject")
elseif scenario=="arm" then ability._GauntletObject=obj("via.GameObject")
elseif scenario=="claimed" then p.bracer_effect=true
elseif scenario=="engine" then cb.bracer_effect=true
elseif scenario=="tent" then hunter.get_IsInAllTent=true
elseif scenario=="dead" then hunter.dead=true
elseif scenario=="wrong_type_provider" then provider.kind="foreign"
elseif scenario=="pause" then cb.boost.paused=true
elseif scenario=="unpaid" then state.serial=0 end
if scenario=="late" then
    fx.ignite(cb,{serial=1,hunter=hunter,go=body,time=now-1})
elseif scenario=="no_receipt" then fx.ignite(cb,nil)
else pay() end
step(0)
assert(plays==0)
if scenario=="changed" then hunter.get_WeaponHandling=obj("other") end
if scenario=="swapped" then cb.cache.hunter=obj("replacement") end
if scenario=="swapped_go" then cb.cache.go=obj("replacement") end
if scenario=="stale" then cb.boost.current_state={hunter=hunter,go=obj("old")} end
if scenario=="new_owner" then
    local changed=obj("weapon")
    hunter.get_WeaponHandling=changed;mod.cache.handling=changed
end
if scenario=="replaced" then body.get_Transform=obj("via.Transform") end
if scenario=="lost_provider" then provider.dead=true end
if scenario=="stale_serial" then state.serial=2 end
if scenario=="late_callback" then now=now+1 end
step(.02)
if scenario=="arm120" or scenario=="arm120_loss" then
    assert(plays==2 and st.mount=="gauntlet" and st.loop_asset=="000" and st.burst_asset=="020",st.error or st.state)
    assert(st.tint_000=="blue" and st.tint_020=="blue" and st.visibility=="unverified")
    if scenario=="arm120_loss" then
        attachedModel.dead=true;step(.25)
        assert(st.state=="lost_arm" and not fx.pending())
    else fx.stop() end
    assert(kills==2 and plays==2 and unsafe==0)
elseif scenario=="fx_container" then
    assert(plays==2);retiring=true;fx.stop()
    assert(kills==1 and st.rejects==1)
elseif scenario=="fx_count" then
    assert(plays==2 and kills==1 and st.rejects==1 and st.state=="fault" and first_container.dead)
elseif scenario=="fx_list" or scenario=="fx_slot_set" or scenario=="fx_slot_get"
    or scenario=="fx_slot_changed" or scenario=="fx_provider" or scenario=="fx_takeover" or scenario=="fx_ability" then
    assert(plays==0 and st.state=="fault",st.error or st.state)
    if scenario=="fx_provider" then assert(provider.dead) end
    if scenario=="fx_takeover" then assert(claimed) end
    if scenario=="fx_ability" then assert(ability.dead) end
    if scenario=="fx_slot_changed" then assert(writes==1) end
    if scenario=="fx_slot_set" then assert(writes==0) end
    -- Both 001 and 020 are prepared before the first resource readback.
    if scenario=="fx_slot_get" then assert(writes==2 and reads==0) end
elseif scenario=="body" or scenario=="canonical" or scenario=="copy" then
    assert(st.state=="playing" and st.plays==1 and st.bursts==1 and plays==2,st.error or st.state)
    assert(st.loop_asset=="001" and st.burst_asset=="020" and st.verified=="020")
    if expect_wb14_blue then assert(st.preset=="sparks" and st.tint_001=="blue" and st.tint_020=="blue") end
    assert(st.gesture and st.frame==25 and st.copied_holder==(scenario=="copy"))
    now=now+.2
    local old=assert(fx.capture(hunter))
    pay();step(.3);assert(plays==2 and kills==0)
    state.serial=2;pay()
    assert(kills==2)
    fx.post(cb,old)
    step(.01);assert(plays==2)
    step(.02);assert(plays==4 and st.plays==2 and st.bursts==2)
    claimed=true;step(.01);assert(kills==4)
    fx.stop();assert(kills==4)
elseif scenario=="expire" or scenario=="swap" or scenario=="toggle" or scenario=="takeover" then
    assert(plays==2)
    if scenario=="expire" then state.remaining=0
    elseif scenario=="swap" then mod.active_plugin={id="wp03"}
    elseif scenario=="toggle" then cb.cfg.boost_flame=false
    else ability._BoostGauntletEffectContainer=obj("native") end
    step(.3);assert(kills==2 and plays==2)
    step(.3);assert(kills==2 and plays==2)
elseif scenario=="loading" then
    assert(plays==2 and st.state=="loading" and st.plays==0 and st.bursts==1,st.error or st.state)
    step(.1);assert(plays==2 and st.state=="loading")
    first_container.IsReadyResource=true;step(.1)
    assert(st.state=="playing" and st.plays==1 and plays==2)
    first_container.get_isFinished=true;step(.2)
    assert(st.state=="finished" and plays==2 and kills==2)
elseif scenario=="lost" then
    assert(plays==2);current.dead=true;fx.stop();assert(kills==1 and st.rejects==1)
elseif scenario=="replace" then
    assert(plays==2);current.getEPVDataElement=obj("list",{item=obj("replacement")})
    foreign=current;fx.stop();assert(kills==1 and st.rejects==1)
elseif scenario=="foreign" or scenario=="after_swap" then
    assert(plays==1 and kills==(scenario=="foreign" and 0 or 1) and st.state=="fault")
    step(.5);assert(plays==1)
elseif scenario=="stale_efx" or scenario=="slot" or scenario=="list" or scenario=="path" or scenario=="timeout" or
    scenario=="substitute" or scenario=="wrong_type" or scenario=="dead_holder" or
    scenario=="wrong_build" or scenario=="shrink" then
    step(2.5);assert(plays==0 and st.state=="fault",st.state)
    if scenario=="slot" then assert(writes==0 and reads==0) end
    if scenario=="shrink" then assert(writes==1 and reads==0) end
    local n=writes;step(2);assert(writes==n)
else
    step(.4);assert(plays==0 and writes==0 and st.state~="fault",st.error or st.state)
end
assert(unsafe==0)
