local selectorValue,selectorWrites,heal="ACTIVE",0,false
local originalGui=nativeGuiComp.call
local originalPanel=makePanelObj
function nativeGuiComp:get_address() return 9088 end
function nativeGuiComp:call(k,arg,extra)
    if k=="findParameterVariable(System.String)" and arg=="State_GaugeMode" then
        if cb_case=="no_selector" then return end
        return {call=function(_,name,value)
            if name=="IsValid" then return true end
            if name=="get_Name" then return arg end
            if name=="get_Component" then return nativeGuiComp end
            if name=="get_ParameterType" then return 20 end
            if name=="get_ValueState" then return selectorValue end
            if name=="set_ValueState" then
                assert(value=="ACTIVE" or value=="BOOST" or value=="CHARGE")
                selectorValue=value;selectorWrites=selectorWrites+1;return
            end
            error(name)
        end}
    end
    if k=="getObject(System.String, System.Type)" and arg:match("/PNL_TimerHeal$") then
        return {call=function(_,name,v) assert(name=="set_Visible");heal=v end}
    end
    return originalGui(self,k,arg,extra)
end
makePanelObj=function(short)
    local panel=originalPanel(short)
    local call=panel.call
    panel.call=function(self,k,v)
        if k=="get_PlayState" then return nativeHudState.playStates[short] or "ACTIVE" end
        return call(self,k,v)
    end
    return panel
end

-- Run the actual packaged entry point in the existing SDK harness.
local native={_BoostTriggerSuccess=false,_KijinOrSlashComboLevel=1,_WpOffBoostHoldSeconds=0,
    _IsShortMikiriToKijinCharge=false,_IsIaiLoop=false,get_field=function(t,k)return t[k] end}
function handling3:get_field(k)
    if k=="_AscendanceWp03State" then return native end
end
local combat=false
local hunterCall=hunterObj.call
function hunterObj:call(k,...)
    if k=="get_IsCombat" then return combat end
    return hunterCall(self,k,...)
end
local attempts,standby,ready,fail=0,0,false,false
local defaults={Gauge_Max=600,Gauge_Threshold=200,Gauge_Current=555,Gauge_Timer=75}
local values,guide,foreign,initialWeapon={},true,false,wpType
local guiCall=nativeGuiComp.call
function nativeGuiComp:call(k,arg,extra)
    if k=="getObject(System.String, System.Type)" and arg=="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_Guide" then
        return {call=function(_,method,v)
            if method=="set_Visible" then guide=v elseif method=="get_Visible" then return guide end
        end}
    end
    if k=="findParameterVariable(System.String)" and arg~="State_GaugeMode" then
        assert((wpType==10 or wpType==9) and mod.active_plugin==mod.weapons[wpType] and defaults[arg])
        return {call=function(_,method,v)
            if method=="IsValid" then return true end
            if method=="get_Name" then return arg end
            if method=="get_Component" then return foreign and {} or nativeGuiComp end
            if method=="get_ParameterType" then return 4 end
            if method=="get_ValueFloat" then return values[arg] end
            if method=="set_ValueFloat" then assert((wpType==10 or wpType==9) and mod.active_plugin==mod.weapons[wpType]);values[arg]=v;return end
            error(method)
        end}
    end
    return guiCall(self,k,arg,extra)
end
local ref={add_ref=function(s)return s end}
function ref:call(k,v)
    if k=="get_Data" or k=="get_EpvRef" then return self end
    if k=="get_Path" then
        if provider_mode=="absent" then return "w14/hud_v120/wb_boost/hud/wb14_hud_gui025000.pfb" end
        return "l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb"
    end
    if k=="get_Ready" then return ready end
    if k=="set_Standby" then assert(v);standby=standby+1;return end
    if k=="instantiate(via.vec3)" then
        attempts=attempts+1
        if fail then error("simulated HUD exception") end
        values=deepcopy(defaults);guide=true
        return makeNativePrefabInstance(self:call("get_Path"))
    end
    error(k)
end
local original=sdk.create_userdata
sdk.create_userdata=function(t,path)
    if t~="app.user_data.WeaponEquipUseAssets" then return original(t,path) end
    local expected=provider_mode=="absent" and "w14/catalog/hud120.user" or "wb_boost/catalog/hud.user"
    assert((wpType==10 or wpType==9) and mod.active_plugin==mod.weapons[wpType] and path==expected,path)
    return ref
end
local function switch(id)
    wpType=id;tick(2,.016)
    assert(mod.active_plugin==mod.weapons[id] and mod.stats.errors==0,mod.stats.error)
    -- Direct payment tests skip the native callback which binds the hunter.
    local sidecar=id==9 and mod.active_plugin.engine
    if sidecar and sidecar.cache then sidecar.cache.hunter=hunterObj end
end
tick(20,.1)
assert(mod.startup.phase=="ready" and mod.alive,mod.startup.error)
local b=mod.boost
local cb=assert(mod.weapons[9].engine)
local o=cb.boost
assert(cb.DEV.boost_capacity==300 and (cb.DEV.boost_cost or 100)==100)
assert(mod.DEV.boost_capacity==300 and mod.DEV.boost_cost==100)
assert(not package.loaded["wb14.wp03_engine"] and not mod.weapons[3].engine)
assert(b.state.reserve>=200 and b.state.reserve<201 and b.state.duration==24)
local function observer()
    switch(3)
    assert(mod.stats.weapon_host.engines.wp03.ready)
    assert(not b.current() and not b.is_active() and not b.activate("menu"))
    assert(not mod.presentation.active_state().visible and not mod.hud.visible())
    assert(not mod.native_hud.instance and not mod.gauntlet_model.instance)
    assert(not mod.arm115)
    assert(mod.stats.bracer.profile=="Ascendance-1.15" and not mod.stats.bracer.reserve)
    local value,carry,serial=b.state.reserve,b.carry,b.state.serial
    local pressed=0
    local button=imgui.button
    imgui.button=function(label)
        if label:find("WB14_ST_Fill") or label:find("WB14_ST_Toggle") then pressed=pressed+1;return true end
        return false
    end
    mod.ui.tab=1;mod.ui.open();tick(2,.05);mod.ui.close();imgui.button=button
    assert(pressed==0)
    weaponDrawn=false;tick(2,.016);keyState[90]=true;tick(1,.016)
    native._WpOffBoostHoldSeconds=.2;tick(3,.1)
    keyState[90]=false;weaponDrawn=true;native._WpOffBoostHoldSeconds=0;tick(2,.016)
    local sample=mod.stats.weapon_host.engines.wp03.last_input
    assert(sample and sample.hold_seen and sample.slot=="driver")
    assert(b.state.reserve==value and b.carry==carry and b.state.serial==serial)
    assert(mod.stats.errors==0,mod.stats.error)
end
observer()
switch(10)
local nh=mod.native_hud
local s=b.state
assert(b.profile().boost_cost==200 and b.profile().boost_capacity==600)
mod.cfg.boost_audio=true;mod.cfg.gauntlet_model=true
d2dInitCb();d2dPaintCb();d2dPaintCb();tick(3,.05)
assert(nh.stats.state=="waiting_resource" and standby==1 and attempts==0,nh.stats.state)
ready=true;tick(2,.016)
assert(nh.stats.controls==9 and nh.stats.binding=="catalog" and nh.is_drawing(),nh.stats.error or nh.stats.state)
assert(not mod.hud.visible() and standby==1 and attempts==1 and nh.stats.readback)
local v=mod.presentation.active_state()
assert(v.cost==200 and v.duration==24)
local function near(a,c) assert(math.abs(a-c)<.00001,tostring(a).." expected "..tostring(c)) end
s.reserve=200
b.policy.advance(b,.25);near(s.reserve,200.25)
combat=true;b.policy.advance(b,.25);near(s.reserve,201.25);combat=false
s.reserve=200;nh.sync(now)
assert(nh.stats.parameters.initial.Gauge_Current==555 and not guide)
assert(values.Gauge_Current==200 and values.Gauge_Threshold==200 and values.Gauge_Max==600 and values.Gauge_Timer==0)
b.add_reserve(999);near(s.reserve,600)
nh.sync(now);assert(values.Gauge_Current==600)
