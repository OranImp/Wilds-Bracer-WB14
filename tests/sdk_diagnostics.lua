-- Actual observer ZIP plus synthetic local session. PR #8 supplies only selected
-- pre-press values/delays. Intermediate motion frames below are test inputs.
local paused,hasStatus=true,true
local ability={_GaugeValue=0,_BoostCondition=0,_IsDisabled=false}
local status={}
function ability:get_address() return 802 end
function ability:get_field(k) return self[k] end
function status:get_address() return 803 end
function status:get_field(k)
    if scenario=="field_error" then error("metadata unavailable") end
    return self[k]
end
function status:get_type_definition()
    if scenario=="unknown_schema" then error("no metadata") end
    local names={}
    for i=1,26 do names[i]={get_name=function() return "_Other" end} end
    if status._AscendanceBoostAbility or scenario=="nil_field" then
        names[27]={get_name=function() return "_AscendanceBoostAbility" end}
    end
    return {get_fields=function() return names end}
end
local find=sdk.find_type_definition
function sdk.find_type_definition(name)
    if name:find("Boost") then
        if scenario=="unknown_schema" then error("unknown") end
        if not status._AscendanceBoostAbility then return nil end
    end
    local td=find(name)
    if name=="app.HunterCharacter" then
        local m=td:get_method("doBaseActionEnter(ace.ACTION_ID)")
        m.get_param_types=function()
            return {{get_full_name=function() return scenario=="wrong_type" and "wrong" or "ace.ACTION_ID" end}}
        end
    end
    return td
end
local h,go,mot,layer=hunterObj.call,goObj.call,motionObj.call,layerObj.call
local valid,count,invalid,fault,reads,stale=true,1,nil,nil,0,0
local function managed(o) return type(o)=="table" and o~=invalid end
sdk.is_managed_object=managed
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return paused end end
function hunterObj:call(k,...)
    if k=="get_HunterStatus" then if hasStatus then return status end;return end
    if k=="get_IsUserControl" and fault=="no_control" then return false end
    return h(self,k,...)
end
function goObj:call(k,...)
    if k=="get_Valid" then return valid end
    if k=="getComponent(System.Type)" and fault=="swap_component" then return {} end
    return go(self,k,...)
end
function motionObj:get_address() return self.addr end
function layerObj:get_address() return self.addr end
function motionObj:call(k,i,...)
    if invalid==self then stale=stale+1;error("retired motion") end
    if k=="get_GameObject" then return fault=="wrong_owner" and {} or goObj end
    if k=="getLayerCount" then
        if fault=="before_layer" then invalid=self end
        return count
    end
    if k=="getLayer" then
        if i~=0 or count~=1 then stale=stale+1;error("out of range") end
        reads=reads+1
        if fault=="empty" then return nil end
    end
    return mot(self,k,i,...)
end
function layerObj:call(k,...)
    if invalid==self then stale=stale+1;error("retired layer") end
    if k=="get_MotionBankID" and fault=="after_bank" then invalid=self end
    if k=="get_Frame" then
        if fault=="shrink" then count=0 end
        if fault=="detach" then valid=false end
        if fault=="controller" then ctrlObj.addr=ctrlObj.addr+1 end
        if fault=="replace_layer" then layerObj.addr=layerObj.addr+1 end
        if fault=="replace_action" then currActObj.addr=currActObj.addr+1 end
        if fault=="change_id" then curActionIdx=curActionIdx+1 end
        if fault=="change_status" then status._AscendanceBoostAbility=ability end
        if fault=="lose_status" then status._AscendanceBoostAbility=nil end
    end
    return layer(self,k,...)
end
if scenario=="no_hook" then sdk.hook=function() error("unavailable hook") end end
if scenario=="null_hook" then sdk.hook=function() return false end end
local mod=load_observer()
-- TICK
local function step(n,dt) tick(n or 1,dt or .016) end
local function view() return assert(mod.stats.diagnostics.wp02,mod.stats.error or "missing view") end
local function edge()
    local v=view()
    return assert(v.events[#v.events],"missing edge")
end
local function press(keys,code,n)
    keys[code]=true;step(n);keys[code]=false;step()
    return edge()
end
local function setPose(clip,frame)
    curActionShort,curActionCat,curActionIdx=clip==86 and "cJustDodgeFront" or "cJustDodgeLeft",2,clip==86 and 48 or 50
    curBankId,curMotId,motionFrame=20,clip,frame
end
inTentFlag=false;paused=false;weaponDrawn=true
setPose(86,1)
local G,Z=0x47,0x5A
local commands=actionCtrlRequests
tick(20,.12)
local p=assert(mod.weapons[2])
local hook=hooks["app.HunterCharacter::doBaseActionEnter"]
local function enter(addr)
    assert(hook)
    assert(hook.pre({[2]=addr})==nil)
    assert(hook.post(1234)==1234)
end
local function clean()
    assert(not mod.stats.diagnostics.wp02 and not p.observation)
end
if scenario=="broken_callback" then
    assert(mod.stats.errors==1 and mod.stats.error:find("diagnostics.wp02",1,true))
    clean();status._AscendanceBoostAbility=ability;step(3)
    assert(p.observation and p.ready and mod.stats.errors==1 and not mod.stats.diagnostics.wp02)
    mod.shutdown()
    return
end
assert(mod.active_plugin==p and p.ready and not p.observation)
local v=view()
local row=mod.stats.native2.latest
assert(v.motion_continuous and v.ability_state=="unavailable" and row.gauge==nil)
assert(v.entry_mode==expected_mode)
if expected_mode~="hook" then assert(next(hooks)==nil) end
if scenario=="unknown_schema" then
    assert(row.capabilities.types.passive=="unknown" and row.capabilities.field=="unknown")
elseif scenario=="field_error" or scenario=="nil_field" then
    assert(row.field_read==(scenario=="field_error" and "unreadable" or "nil"))
    assert(row.capabilities.field==(scenario=="field_error" and "missing" or "present"))
elseif scenario=="archive" then
    press(mergedState,7)
    paused=true;step();clean()
    local stored=assert(mod.stats.last_diagnostic)
    assert(stored.closed and not stored.data and stored.events[1].result=="gap")
    assert(not stored.serial and not stored.ability and not stored.hunter)
    paused=false;step(2);assert(view().edge_count==0)
    capture("archive_missing",mod.stats)
    status._AscendanceBoostAbility=ability;step(2)
    assert(mod.stats.last_diagnostic==stored and view().ability_state=="observed")
    press(mergedState,7);mod.shutdown();clean()
    assert(mod.stats.last_diagnostic~=stored)
    capture("archive_present",savedFiles[mod.STATUS_FILE])
    return
elseif scenario=="provider" or scenario=="isolation" then
    assert(row.capabilities.field_count==26 and row.capabilities.field=="missing")
    for _,value in pairs(row.capabilities.types) do assert(value=="missing") end
    assert(press(keyState,G,4).boost and press(keyState,Z,3).driver and v.edge_count==2)
    assert(not p.observation and mod.stats.boost.requests==0 and not mod.boost.current())
    capture("absent",mod.stats)
    hasStatus=false;step(2)
    assert(view().ability_state=="no_status" and view()~=v and view().edge_count==0)
    hasStatus=true;status._AscendanceBoostAbility=ability;step(2)
    assert(p.observation and p.observation.gauge==0 and not p.observation.serial)
    assert(view().ability_state=="observed" and view().edge_count==0)
    assert(mod.stats.native2.latest.capabilities.field=="present")
    keyState[G]=true;step()
    assert(mod.boost.current().request=="unavailable" and p.observation.presses==1)
    assert(mod.stats.boost.requests==1 and edge().boost and not p.observation.serial)
    capture("zero",mod.stats)
    keyState[G]=false;step()
    ability._BoostCondition=1;step(3)
    assert(p.observation.serial and p.observation.previous and p.observation.previous.frame==1)
    press(mergedState,7)
    assert(p.observation.evade_events==1 and p.observation.evade_candidates==1)
    status._AscendanceBoostAbility=nil;step()
    assert(not p.observation and view().edge_count==0 and not mod.boost.current())
elseif scenario=="inputs" then
    mod.hotkey.set("boost_key",0x4A);step()
    keyState[G]=true;step(2);keyState[G]=false;step()
    assert(v.edge_count==0)
    assert(press(keyState,0x4A,5).boost)
    padState[28]=true;assert(press(padState,12,4).boost);padState[28]=false;step()
    assert(press(padState,7,3).dodge)
    keyState[Z]=true;local e=press(keyState,0x4A);keyState[Z]=false;step()
    assert(e.boost and e.driver and v.edge_count==4)
    weaponDrawn=false;step()
    local old=reads
    assert(press(keyState,Z).result=="sheathed" and reads==old)
elseif scenario=="delays" then
    for _,case in ipairs({{49.08,2},{49.70,1},{50.56,0},{53.82,0},{50.64,0},{46.30,13},{34.99,19}}) do
        local at,delay=case[1],case[2]
        setPose(86,at);step()
        mergedState[7]=true
        for i=1,delay do
            motionFrame=at+.25*i;step()
            mergedState[7]=false
        end
        if hook then enter(hunterObj.addr) end
        setPose(87,0);step()
        mergedState[7]=false;step()
        local e=edge()
        assert(e.before.at==at and e.before.motion==86 and e.after.motion==87)
        assert(e.result=="different" and e.last_old.at==at+.25*delay and e.delay==delay)
        assert(e.entry_calls==(hook and 1 or nil))
    end
    curBankId=520;step()
    assert(press(mergedState,7).before.bank==520)
    assert(v.data.paired==8 and v.data.retail==7 and v.data.bank520==1)
    assert(v.data.bins.from48==2 and v.data.bins.from50==3)
    assert(v.data.bins.from35==1 and v.data.bins.below35==1)
    capture("delays",mod.stats)
elseif scenario=="reentry" then
    setPose(86,52);step()
    local seq=mod.input.action_seq
    if hook then enter(hunterObj.addr+10);enter(hunterObj.addr) end
    setPose(86,.5);local e=press(mergedState,7)
    assert(e.before.seq==seq and e.after.seq==seq and e.delay==0)
    assert(e.result==(hook and "same_signature" or "rewind"))
    capture("reentry",mod.stats)
    if hook then
        enter(hunterObj.addr);enter(hunterObj.addr)
        assert(press(mergedState,7).result=="multiple_calls")
        enter(hunterObj.addr+1)
        assert(press(mergedState,7).result=="pending")
        enter(hunterObj.addr);ctrlObj.addr=ctrlObj.addr+10
        local gap=press(mergedState,7);assert(not gap.before and not gap.entry_calls)
        capture("gap",mod.stats)
        enter(hunterObj.addr);step(1,.3)
        assert(view()~=v and view().edge_count==0 and not view().continuous)
    end
elseif scenario=="references" then
    for _,bad in ipairs({0,-1,1.5,0/0,math.huge,"1",2147483648}) do
        local old=reads;count=bad
        local e=press(mergedState,7)
        assert(not e.pressed and not e.before and reads==old and e.result=="incomplete")
        count=1;step(2)
    end
    for _,kind in ipairs({"empty","wrong_owner","swap_component","before_layer","after_bank",
                          "shrink","controller","replace_layer","replace_action","change_id"}) do
        fault=kind
        mergedState[7]=true;step()
        assert(edge().result=="incomplete" and not edge().pressed and stale==0,kind)
        fault=nil;count=1;invalid=nil;mergedState[7]=false;step()
        assert(not view().motion_continuous)
        step();assert(view().motion_continuous)
    end
    for _,o in ipairs({motionObj,layerObj,ctrlObj,currActObj}) do
        invalid=o;assert(press(mergedState,7).result=="incomplete");invalid=nil;step(2)
    end
    local old=reads
    sdk.is_managed_object=nil;step()
    clean();assert(reads==old)
    sdk.is_managed_object=managed;step(2)
    fault="change_status";step();clean()
    fault=nil;step(2);ability._BoostCondition=1;step()
    assert(p.observation.serial)
    fault="lose_status";step();clean()
    assert(not mod.boost.current() and not mod.stats.native2.latest)
    fault=nil;step(2)
    assert(view().edge_count==0)
    fault="detach";step();clean();assert(stale==0)
elseif scenario=="intervals" then
    for _,kind in ipairs({"pause","tent","disabled","settings","swap","control","master","capture"}) do
        local old=view()
        keyState[G]=true
        if kind=="pause" then paused=true elseif kind=="tent" then inTentFlag=true
        elseif kind=="disabled" then mod.cfg.enabled=false elseif kind=="settings" then mod.ui.open()
        elseif kind=="swap" then wpType=10 elseif kind=="control" then fault="no_control"
        elseif kind=="master" then isMasterFlag=false else mod.ui.open();mod.hotkey.begin("boost_key") end
        step(2);clean()
        paused=false;inTentFlag=false;mod.cfg.enabled=true;wpType=2;fault=nil;isMasterFlag=true
        if kind=="settings" or kind=="capture" then mod.ui.close() end
        step(2);clean()
        keyState[G]=false;step(2)
        assert(view()~=old and view().edge_count==0,kind)
    end
    local old=view();step(1,.26)
    assert(view()~=old and not view().continuous)
    old=view();hunterObj.addr=hunterObj.addr+1;step()
    assert(view()~=old and not view().continuous)
    mod.stats.native2.latest.sample_index=mod.frame.index-1
    p.on_tick(mod,os.clock());clean()
elseif scenario=="performance" then
    -- The game-facing clock is deterministic. Measure only this mock loop
    -- with a separate wall clock supplied by the test harness.
    status._AscendanceBoostAbility=ability
    step(64)
    local current=view()
    local first=current.coverage.samples
    local start=wall_time()
    for i=1,4096 do
        mergedState[7]=i%32==0
        if hook and mergedState[7] then enter(hunterObj.addr) end
        step()
    end
    elapsed=wall_time()-start
    assert(current==view() and current.coverage.samples-first==4096)
    assert(current.edge_count==128 and #current.events==96)
    assert(current.coverage.entry_calls==(hook and 128 or nil))
    assert(current.coverage.same_signature==(hook and 128 or nil))
    capture("performance",mod.stats)
elseif scenario=="history" then
    for i=1,103 do press(mergedState,7) end
    assert(#v.events==96 and v.edge_count==103 and v.data.edges==103)
    assert(v.events[1].result=="superseded" and edge().result=="pending")
    step(23);assert(edge().result=="no_change")
    capture("history",mod.stats)
    press(mergedState,7);layerObj.addr=layerObj.addr+1;step()
    assert(edge().result=="gap")
elseif expected_mode=="unavailable" then
    assert(press(mergedState,7).result=="pending")
else error(scenario) end
assert(mod.stats.errors==0,mod.stats.error)
assert(stale==0 and actionCtrlRequests==commands and playerMotionCount==0 and mod.input.stats.queued==0)
assert(not mod.boost.state and mod.stats.boost.submitted==0 and not mod.native_hud and not d2dInitCb)
assert(not mod.cache.layer and ability._GaugeValue==0)
mod.shutdown();clean()
if hook then enter(hunterObj.addr) end
assert(not mod.alive and mod.stats.errors==0)
