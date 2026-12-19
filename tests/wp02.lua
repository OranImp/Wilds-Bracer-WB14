-- wp02 observer. Change only the fixture, never the hunter or a balance.
assert(p.observation.gauge==ability._GaugeValue)
local first=p.observation.frame_index
assert(first==mod.frame.index and p.observation.epoch==mod.frame.epoch)
local before=ability._GaugeValue
keyState[0x47]=true
tick(3,.016)
keyState[0x47]=false
tick(2,.016)
assert(p.observation.presses==1,"keyboard edge must not repeat")
assert(p.observation.frame_index==first+5 and p.observation.last_request=="unavailable")
assert(not p.observation.serial and mod.stats.boost.activations==0)
padState[28]=true
padState[12]=true
tick(3,.016)
padState[28]=false
padState[12]=false
tick(2,.016)
assert(p.observation.presses==2,"pad edge must not repeat")
assert(ability._GaugeValue==before and ability._BoostCondition==0)
ability._GaugeValue=431.5
ability._BoostCondition=1
tick(1,.016)
assert(p.observation.serial==1 and mod.boost.current().transition=="activated")
assert(p.observation.condition==1 and p.observation.gauge==431.5)
local prev=p.observation
ability._GaugeValue=221.5
tick(1,.016)
assert(p.observation~=prev and not p.observation.serial and p.observation.epoch>prev.epoch)
assert(mod.boost.current().transition=="uncertain" and mod.stats.boost.restarts==0)

-- Retail identifiers from PR #4. Exercise the compiled host, not a copy of the classifier.
local function check_evades()
    local original_managed,read_motion=sdk.is_managed_object,motionObj.call
    local read_layer,read_ctrl=layerObj.call,ctrlObj.call
    local invalid,count,reads,empty,fail=nil,1,0,false,nil
    local old_motion_id,old_layer_id=motionObj.get_address,layerObj.get_address
    function motionObj:get_address() return self.addr end
    function layerObj:get_address() return self.addr end
    sdk.is_managed_object=function(o) return type(o)=="table" and o~=invalid end
    function motionObj:call(k,i,...)
        if k=="getLayerCount" then
            if fail=="count" then error("layer count unavailable") end
            return count
        elseif k=="getLayer" then
            reads=reads+1
            if i~=0 or empty then return nil end
            if fail=="layer" then error("layer disappeared") end
        end
        return read_motion(self,k,i,...)
    end
    function layerObj:call(k,...)
        if fail=="motion" then error("lost layer") end
        return read_layer(self,k,...)
    end
    local function step(n,dt) tick(n or 1,dt or .016) end
    local function state() return assert(p.observation,mod.stats.error) end
    local function view(name,idx,mot,cat,bank,frame)
        curActionShort,curActionIdx,curMotId=name,idx,mot
        curActionCat,curBankId,motionFrame=cat or 2,bank or 20,frame or 5
    end
    local function idle() view("cIdle",0,0,0) end
    local function start()
        ability._BoostCondition=0;step(2)
        ability._BoostCondition=1;step()
        assert(state().serial and state().condition==1 and mod.boost.current().transition=="activated")
    end
    local function press(reason,device)
        local events=state().evade_events
        local keys,code=mergedState,7
        if device=="key" then keys,code=keyState,0x20 elseif device=="pad" then keys=padState end
        keys[code]=true;step()
        local st=state()
        local rec=st.last_evade
        assert(st.evade_events==events+1 and rec and rec.n==st.evade_events,"missing edge: "..reason)
        assert(rec.reason==reason,"expected "..reason..", got "..tostring(rec.reason))
        assert(rec.candidate==(reason:sub(1,9)=="candidate"))
        assert(rec.boost_serial==st.serial and rec.after.tick==mod.frame.index)
        assert(rec.before==nil or rec.before.tick+1==rec.after.tick)
        keys[code]=false;step()
        return rec
    end
    local function front() view("cJustDodgeFront",48,86) end
    local function left() view("cJustDodgeLeft",50,87) end
    local function right() view("cJustDodgeRight",51,88) end
    local function neutral() view("cJustDodge",47,86) end
    local function fresh(fn) idle();step();fn();step() end
    local gauge=ability._GaugeValue
    local total=actionCtrlRequests
    -- The initial test left the boost uncertain. No serial, no trusted snapshot.
    front();step();mergedState[7]=true;step();mergedState[7]=false;step()
    assert(not state().serial and not state().previous and state().evade_events==0 and reads==0)
    ability._BoostCondition=0;step()
    mergedState[7]=true;step();mergedState[7]=false;step()
    assert(not state().previous and state().evade_events==0 and reads==0)
    start()
    -- Historical tick 83531, then a repeated press in the new sequence.
    left()
    local rec=press("candidate_switched","key")
    assert(rec.before.short=="cJustDodgeFront" and rec.before.idx==48 and rec.before.mot==86)
    assert(rec.after.short=="cJustDodgeLeft" and rec.after.idx==50 and rec.after.mot==87)
    assert(rec.before.bank==20 and rec.after.cat==2 and rec.after.seq>rec.before.seq)
    assert(rec.after.epoch==state().epoch and rec.after.frame==5 and rec.after.drawn)
    press("already_counted","pad")
    -- PR #4 session 111446 n=95, followed by 113402 n=59.
    right();press("candidate_switched")
    front();step();neutral();press("candidate_switched")
    assert(state().evade_switched==3 and state().evade_same_seq==0)
    for _,fn in ipairs({neutral,front,left,right}) do
        fresh(fn)
        press("candidate_same_seq","pad")
        press("already_counted","key")
        idle();step();fn();press("prev_not_entry")
    end
    assert(state().evade_same_seq==4 and state().evade_candidates==7)
    -- A held dodge does not become another edge on an action switch.
    fresh(neutral)
    local n=state().evade_events
    mergedState[7]=true;step(2);left();step(3);mergedState[7]=false;step()
    assert(state().evade_events==n+1 and state().evade_candidates==8)
    -- New object, same name. Without an object/name change a rewind is not proof.
    currActObj.addr=currActObj.addr+1
    press("candidate_switched")
    fresh(front);motionFrame=1;press("uncertain_action")
    -- Neither a first dodge from aiming nor the ordinary family qualifies.
    -- Session 214815, presses 11/12/17. The fixture supplies boost state only.
    -- Entering Back from AimWalk does not establish a follow-up from Back.
    for _,frames in ipairs({{21.991,.893},{41.019,.851},{11.682,.846}}) do
        view("cAimWalk",153,473,1,20,frames[1]);step()
        view("cJustDodgeBack",49,89,2,20,frames[2])
        local back=press("prev_not_entry")
        assert(back.before.mot==473 and back.after.mot==89 and back.after.idx==49)
        assert(back.before.frame==frames[1] and back.after.frame==frames[2])
    end
    assert(state().evade_candidates==9)
    local misses={
        {"cKijinDodge",42,64},{"cKijinDodgeFront",43,64},{"cKijinDodgeBack",44,64},
        {"cKijinDodgeLeft",45,65},{"cKijinDodgeRight",46,66},{"cJustDodgeBack",49,86},{"cJustDodgeBack",49,89},
        {"cJustDodgeAttack",52,325},{"cDodge",19,60,1},{"cDamage",0,0,3},
        {"cJustDodge",47,86,1},{"cJustDodge",48,86},{"cJustDodge",47,86,2,21},
        {"cJustDodgeFront",48,87},{"cJustDodgeLeft",50,88},{"cJustDodgeRight",51,87},
        {"cJustDodgeRight",51,88,2,520},{"cJustDodgeLeft",50,87,2,21},
    }
    for _,v in ipairs(misses) do
        fresh(front);view(v[1],v[2],v[3],v[4],v[5])
        press(v[1]=="cJustDodgeFront" and "after_not_entry" or "after_not_followup")
        right();press("prev_not_entry")
    end
    assert(state().evade_candidates==9)
    fresh(left);weaponDrawn=false;press("not_drawn")
    weaponDrawn=true;press("prev_not_drawn")

    -- A failed read cannot reuse the last good layer or cross the failed sample.
    local function invalid_read(set,reset,no_index)
        fresh(neutral)
        local hits=reads
        set();press("incomplete")
        if no_index then assert(reads==hits,"layer indexed without a valid count") end
        assert(not state().previous)
        reset();press("no_prev")
    end
    for _,v in ipairs({0,-1,.5,0/0,math.huge,4294967295,"1"}) do
        invalid_read(function() count=v end,function() count=1 end,true)
    end
    invalid_read(function() count=nil end,function() count=1 end,true)
    invalid_read(function() empty=true end,function() empty=false end)
    for _,op in ipairs({"count","layer","motion"}) do
        invalid_read(function() fail=op end,function() fail=nil end,op=="count")
    end
    for _,obj in ipairs({motionObj,ctrlObj,currActObj,hunterObj,layerObj}) do
        invalid_read(function() invalid=obj end,function() invalid=nil end,obj~=layerObj)
    end
    invalid_read(function() sdk.is_managed_object=nil end,
        function() sdk.is_managed_object=function(o) return type(o)=="table" and o~=invalid end end,true)
    invalid_read(function() motionFrame=0/0 end,function() motionFrame=0 end)
    invalid_read(function() curActionIdx=-1 end,function() curActionIdx=47 end,true)
    invalid_read(function() curMotId="86" end,function() curMotId=86 end)
    invalid_read(function() layerObj.addr=0 end,function() layerObj.addr=3001 end)
    for _,obj in ipairs({ctrlObj,motionObj,layerObj}) do
        fresh(front)
        obj.addr=obj.addr+1
        press("motion_changed")
    end
    assert(state().evade_candidates==9)
    -- Same action sequence, repeated presses, and a bounded scalar-only event history.
    fresh(right)
    local first_event=state().evade_events
    press("candidate_same_seq")
    for i=1,27 do press("already_counted") end
    local st=state()
    assert(st.evade_events==st.evade_presses and st.evade_events==first_event+28)
    assert(st.evade_candidates==10 and st.evade_candidates==st.evade_switched+st.evade_same_seq)
    assert(#st.evade_log==24 and st.evade_log[1].n==st.evade_events-23 and st.evade_log[24]==st.last_evade)
    assert(st.evade_reasons.already_counted>=27 and st.evade_reasons.prev_not_entry>=#misses)
    local saved=assert(savedFiles[mod.STATUS_FILE].observers.wp02)
    assert(saved.evade_events==st.evade_events and #saved.evade_log==24)
    for _,event in ipairs(st.evade_log) do
        for _,pose in ipairs({event.before,event.after}) do
            for _,v in pairs(pose) do
                assert(type(v)=="string" or type(v)=="boolean" or type(v)=="number")
            end
        end
    end
    assert(not mod.cache.layer and not mod.native_hud and not mod.bracer_model)
    -- An activation edge is not a continuation, even if the action has not changed.
    ability._BoostCondition=0;step()
    assert(not state().previous and not state().serial)
    ability._BoostCondition=1;press("no_prev")
    local old=state()
    step(1,.251)
    assert(state()~=old and not state().previous and not state().serial)
    mergedState[7]=true;step();mergedState[7]=false;step()
    assert(state().evade_events==0 and state().evade_candidates==0)
    -- Every interrupted interval must detach, then reattach without trusting stale input.
    local function interrupt(enter,leave)
        start();fresh(left)
        local was=state()
        enter();step()
        assert(not p.observation and not mod.stats.observers.wp02)
        mergedState[7]=true
        leave();step(3);mergedState[7]=false;step()
        assert(state()~=was and not state().serial and not state().previous)
        assert(state().evade_candidates==0 and state().evade_events==0)
        start();fresh(right);press("candidate_same_seq")
        assert(state().evade_candidates==1)
    end
    interrupt(function() paused=true end,function() paused=false end)
    interrupt(function() inTentFlag=true end,function() inTentFlag=false end)
    interrupt(function() menuOpen=true end,function() menuOpen=false end)
    interrupt(mod.ui.open,mod.ui.close)
    interrupt(function() menuOpen=true;mod.hotkey.capture={} end,
        function() menuOpen=false;mod.hotkey.cancel() end)
    interrupt(function() wpType=10 end,function() wpType=target end)
    interrupt(function() isMasterFlag=false end,function() isMasterFlag=true end)
    interrupt(function() status._AscendanceBoostAbility=nil end,function() status._AscendanceBoostAbility=ability end)

    -- Same weapon, different source: neither a new hunter nor an unconfirmed
    -- drop in native gauge may inherit a previous activation or candidate.
    local was=state()
    hunterObj.addr=hunterObj.addr+1
    step(2)
    assert(state()~=was and not state().serial and not state().previous)
    start();fresh(front)
    ability._GaugeValue=gauge-1
    mergedState[7]=true;step();mergedState[7]=false;step()
    assert(state().evade_events==0 and not state().serial and not state().previous)
    ability._GaugeValue=gauge
    -- Only the fixture supplies a receipt. It must not be called to start an action.
    ability._BoostCondition=0;step()
    local receipt,submits=40,0
    mod.native2.register_boost_adapter("wp02",{
        activation_id=function() return receipt end,
        submit=function() submits=submits+1;return false end,
    })
    step(2)
    receipt=41
    ability._BoostCondition=1;step()
    local first_serial=assert(state().serial)
    left();step()
    receipt=42
    right();press("no_prev")
    assert(state().serial==first_serial+1 and state().evade_candidates==0)
    press("candidate_same_seq")
    receipt=44;step()
    assert(not state().serial and not state().previous and state().evade_candidates==0)
    ability._BoostCondition=0;step()
    ability._BoostCondition=1;step()
    assert(mod.boost.current().awaiting_receipt and not state().previous)
    receipt=45
    press("no_prev")
    assert(submits==0 and mod.stats.boost.submitted==0 and mod.input.stats.queued==0)
    assert(not mod.input.buf and not mod.boost.activate and next(hooks)==nil)
    assert(playerMotionCount==0 and mod.stats.errors==0)
    assert(actionCtrlRequests==total and ability._GaugeValue==gauge)
    sdk.is_managed_object=original_managed
    motionObj.get_address,layerObj.get_address=old_motion_id,old_layer_id
    motionObj.call,layerObj.call,ctrlObj.call=read_motion,read_layer,read_ctrl
    ability._BoostCondition=0;idle();step()
end
check_evades()
