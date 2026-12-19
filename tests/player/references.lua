-- Supply the validity, count and attachment APIs the player requires.
-- The older harness has no notion of HUD instance identity.
local layerCount,layerReads=1,0
enumVals["app.PlayerKey.PAD.ATTACK_SP_B"]=3
enumVals["via.effect.script.EPVDataBase.EffectRelationType.FollowParent"]=7
for kind,names in pairs({
    ["app.cHunterEffect"]={"update(app.HunterCharacter)"},
    ["via.Transform"]={"getJointByName(System.String)"},
    ["via.effect.script.CreatedEffectContainer"]={"killAll()","getEffectNum","get_isFinished","getEPVDataElement"},
    ["via.effect.script.EPVStandardData.Element"]={"getResourcesCount"},
    ["via.effect.script.EPVStandard"]={"requestEffect"},
}) do
    mockMethods[kind]=mockMethods[kind] or {}
    for _,name in ipairs(names) do
        table.insert(mockMethods[kind],makeMethod(kind,name,name=="requestEffect" and 6 or 1))
    end
end
-- A physical Z looked like three buttons on the merged stream only.
local function set_driver_echo(on)
    mergedState[0]=on;mergedState[1]=on;mergedState[3]=on
end
-- The normal simulated scene is explicitly unpaused. Missing values are unsafe.
inTentFlag=false
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return false end end
local hudOwner,guiOwner,guiDead,instanceId=nil,nil,false,10000
local baseMotion,baseGo=motionObj.call,goObj.call
local motionOwner=goObj
function motionObj:call(k,a,...)
    if k=="getLayerCount" then return layerCount end
    if k=="get_GameObject" then return motionOwner end
    if k=="getLayer" then
        assert(a>=0 and a<layerCount and a%1==0,"layer overrun")
        layerReads=layerReads+1
    end
    return baseMotion(self,k,a,...)
end
function goObj:call(k,...)
    if k=="get_Valid" then return true end
    return baseGo(self,k,...)
end
local rawMake=makeNativePrefabInstance
makeNativePrefabInstance=function(path)
    local expected=provider_mode=="absent" and "w14/hud_v120/wb_boost/hud/wb14_hud_gui025000.pfb"
        or "l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb"
    assert(path==expected,path)
    local inst=rawMake(path)
    local original=inst.call
    instanceId=instanceId+1;inst.addr=instanceId
    function inst:get_address() assert(not self.dead);return self.addr end
    function inst:call(k,...)
        assert(not self.dead,"stale private HUD")
        if k=="get_Valid" then return self.valid~=false end
        return original(self,k,...)
    end
    hudOwner=inst;guiOwner=inst
    return inst
end
local baseGui=nativeGuiComp.call
function nativeGuiComp:call(k,...)
    assert(not guiDead,"stale GUI")
    if k=="get_GameObject" then return guiOwner end
    if k=="get_Enabled" then return nativeHudState.enabled end
    return baseGui(self,k,...)
end
sdk.is_managed_object=function(o)
    return type(o)=="table" and not o.dead and not (guiDead and o==nativeGuiComp)
end
local function evalCmd(cmd,native)
    local hook=assert(hooks["app.PlayerUtil::checkCommandResult"])
    local work={call=function(_,k) if k=="get_Character" then return hunterObj end end}
    hook.pre({[2]=work,[3]=0,[4]=cmd})
    local r=hook.post(native and 1 or 0)
    return r==1 or r==true
end
if legacy_scope then
    savedFiles["wb14_all_config.json"]={dodge_delay_scope=legacy_scope,dodge_delay_ms=48,dodge_window_v2=true,
        player_dodge_scope=player_scope,language="zh",hud_layout_v2=true,ui_key_v2=true,ls_cost_v2=true}
end
