local mode=player_case
local function disabled()
    assert(not mod.active_plugin and not nh.is_drawing() and not nh.instance and not mod.motion_player.active)
    assert(not mod.input.buf and not mod.input.pending_boost and not mod.dodge_delay.state)
    assert(not b.is_active() and not b.current() and not b.can_activate())
end
if mode=="layer_bounds" then
    local before=layerReads
    for _,n in ipairs({0,-1,1.5,0/0,math.huge,"1"}) do
        layerCount=n
        assert(not mod.checked_layer(motionObj,0))
    end
    layerCount=1
    for _,n in ipairs({-1,1,1.25,0/0,math.huge,"0"}) do assert(not mod.checked_layer(motionObj,n)) end
    assert(layerReads==before)
    layerObj.dead=true;assert(not mod.checked_layer(motionObj,0));layerObj.dead=nil
    assert(mod.checked_layer(motionObj,0)==layerObj and layerReads==before+2)
elseif mode=="lost_layer" or mode=="lost_body" or mode=="no_sdk" or mode=="no_master" or mode=="other" then
    local before=layerReads
    mod.input.queue("driver");mod.input.pending_boost=now+.1
    if mode=="lost_layer" then layerCount=0
    elseif mode=="lost_body" then motionOwner={}
    elseif mode=="no_sdk" then sdk.is_managed_object=nil
    elseif mode=="no_master" then isMasterFlag=false
    else wpType=2 end
    keyState[90]=true;tick(4,.016)
    disabled()
    assert(layerReads==before and mod.stats.errors==0,mod.stats.error)
elseif mode=="override" then
    local old=mod
    _G.WildsBracer_L0Native2={alive=true}
    tick(1,.016)
    assert(not mod.alive and not mod.active_plugin and not _G.WildsBracer_All)
    assert(not nh.instance and mod.stats.errors==1 and _G.WildsBracer_L0Native2.alive)
    assert(not load_player() and not _G.WildsBracer_All)
    _G.WildsBracer_L0Native2=nil
    _G.WildsBracer_Wp09={alive=true}
    assert(not load_player() and _G.WildsBracer_Wp09.alive)
elseif mode=="duplicate" then
    local prev=updateCb
    assert(not load_player() and mod.alive and _G.WildsBracer_All==mod and updateCb==prev)
elseif mode=="carry" or mode=="reset" then
    assert(b.activate("test"))
    s.reserve=97.125
    wpType=3;mod.sync_player()
    assert(b.carry==97.125/200 and not b.current() and not nh.instance)
    keyState[71]=true;keyState[90]=true;tick(3,.016)
    assert(not b.current() and b.carry==97.125/200 and s.phase=="inactive")
    if mode=="reset" then
        isMasterFlag=false;tick(2,.016);isMasterFlag=true
        assert(not b.carry);wpType=10;mod.sync_player()
        assert(s.reserve==200 and s.serial==0 and s.phase=="inactive")
    else
        wpType=9;mod.sync_player()
        near(o.state.reserve,97.125/2)
        assert(o.state.phase=="inactive" and o.state.remaining==0)
        wpType=10;mod.sync_player()
        near(s.reserve,97.125)
        assert(s.phase=="inactive" and s.remaining==0)
    end
    tick(3,.016)
    assert(not b.is_active() and not mod.input.buf and not mod.motion_player.pending)
elseif mode=="hit" then
    s.reserve=400;assert(b.activate("test"))
    local held=s.remaining
    b.policy.advance(b,.20)
    assert(s.reserve==200 and s.remaining<held)
    b.record_hit(currActObj);b.record_hit(currActObj);b.record_hit(currActObj)
    assert(s.reserve==202)
    b.record_wound_break();assert(s.reserve==252)
    b.paused=true;held=s.remaining;b.policy.advance(b,.25);assert(s.remaining==held)
    assert(b.add_reserve(50)==0 and s.reserve==252)
elseif mode=="stale_gui" or mode=="stale_instance" or mode=="wrong_gui" or mode=="bad_view" then
    local previous=nativeHudState.destroyed
    if mode=="stale_gui" then guiDead=true
    elseif mode=="stale_instance" then hudOwner.dead=true
    elseif mode=="wrong_gui" then guiOwner={}
    else nativeViewObj.dead=true end
    tick(3,.05)
    assert(not nh.instance and not nh.is_drawing() and not nh.parameters and nh.stats.state=="failed")
    assert(mod.stats.errors==1 and not nh.stats.cleanup_failed)
    assert(nativeHudState.destroyed==previous+(mode=="stale_instance" and 0 or 1))
    guiDead=false;nativeViewObj.dead=nil
    wpType=3;tick(3,.016);wpType=10;tick(3,.016)
    assert(nh.is_drawing() and mod.stats.errors==1 and hudOwner~=nil)
elseif mode=="hud_only" then
    d2d=nil
    wpType=3;tick(2,.1);wpType=10;tick(15,.1)
    assert(nh.is_drawing() and not mod.hud.surface_ready() and not mod.hud.visible())
elseif mode=="catalog_guard" then
    wpType=3;tick(2,.016)
    local before=attempts
    local old=ref.call
    function ref:call(k,v)
        if k=="get_Path" then return "wb_boost/gauntlet/wb14_gauntlet.pfb" end
        return old(self,k,v)
    end
    wpType=10;tick(6,.016)
    assert(mod.stats.errors==1 and not nh.instance and not nh.drawing and attempts==before)
elseif mode=="nan" then
    s.reserve=0/0;tick(3,.016)
    assert(not nh.is_drawing() and not mod.hud.visible())
    s.reserve=345;tick(2,.016)
    assert(nh.is_drawing() and values.Gauge_Current>=345 and values.Gauge_Current<346)
elseif mode=="fresh_report" then
    local snap=assert(mod.presentation.active_state())
    snap.reserve=1.5;snap.cost=200;snap.remaining=18
    mod.bracer_report(now,snap)
    local detail=mod.stats.bracer
    assert(detail.reserve==300 and detail.remaining==18)
    mod.status_dirty=false
    snap.reserve=1.625;snap.remaining=17.9
    mod.bracer_report(now+.1,snap)
    assert(detail.reserve==325 and detail.remaining==17.9 and not mod.status_dirty)
    mod.bracer_report(now+2.1,snap);assert(mod.status_dirty)
elseif mode=="status" then
    local calls=0
    local old=json.dump_file
    json.dump_file=function(path,data)
        if path~=mod.STATUS_FILE then return old(path,data) end
        calls=calls+1
        return calls~=1
    end
    mod.save_status(true);assert(mod.status_dirty)
    tick(20,.04);assert(calls==1)
    tick(21,.08);assert(calls==2 and not mod.status_dirty)
elseif mode=="bank_setup" or mode=="bank_write" or mode=="bank_foreign" or mode=="bank_rollback" then
    local pool=mod.motion_banks
    local size,slot,shrink,setup=0,nil,0,0
    local other={get_address=function() return 839102 end}
    local fake={call=function(_,k,i,o)
        if k=="getDynamicMotionBankCount" then return size
        elseif k=="getDynamicMotionBank" then
            assert(i==0 and size==1)
            return slot
        elseif k=="setDynamicMotionBankCount" then
            if i==0 then
                assert(size==1 and slot~=other)
                shrink=shrink+1
                if mode=="bank_rollback" then return false end
            end
            size=i
        elseif k=="setDynamicMotionBank" then
            assert(i==0 and size==1)
            slot=o
            if mode=="bank_write" then error("write raised after mutation") end
            if mode=="bank_foreign" then slot=other;return false end
        elseif k=="setupMotionBank" then
            setup=setup+1
            if size==1 then return false end
        else error(k) end
    end}
    local ok=pcall(pool.attach,fake,"test","wb_boost/wp10/wb10_ex.motbank",{},"mock")
    assert(not ok and not pool.parts["mock:test"])
    if mode=="bank_foreign" or mode=="bank_rollback" then
        assert(mod.stats.player.blocked=="motion.rollback" and mod.stats.player.recovery=="reload")
        assert(size==1 and shrink==(mode=="bank_foreign" and 0 or 1))
        tick(1,.016);disabled()
    else
        assert(size==0 and shrink==1 and setup==(mode=="bank_write" and 1 or 2))
        assert(mod.stats.motion_banks.rolled_back==1 and not mod.stats.player.blocked)
    end
elseif mode=="bank_shrink" or mode=="bank_resize" or mode=="bank_dead" or mode=="bank_recovered" then
    local pool=mod.motion_banks
    local accesses,writes=0,0
    local item={add_ref=function(o)return o end,call=function(_,k)
        if k=="get_MotionBank" then return {call=function()return "wb_boost/wp10/wb10_ex.motbank" end} end
    end}
    local stores=0
    local fake={call=function(_,k,slot)
        if k=="getDynamicMotionBankCount" then
            accesses=accesses+1
            if mode=="bank_shrink" then return accesses==1 and 1 or 0 end
            if mode=="bank_resize" then return 0 end
            return 1
        elseif k=="getDynamicMotionBank" then
            assert(slot==0 and mode=="bank_recovered","out of bounds read")
            return item
        elseif k=="setDynamicMotionBankCount" then
            assert(mode=="bank_resize" and slot==1)
            stores=stores+1
        elseif k=="setDynamicMotionBank" then writes=writes+1
        elseif k=="findMotionBank" or k=="setupMotionBank" then return nil
        else error(k) end
    end}
    if mode=="bank_dead" then fake.dead=true end
    local ok,part=pcall(pool.attach,fake,"test","wb_boost/wp10/wb10_ex.motbank",{},"mock")
    if mode=="bank_recovered" then
        assert(ok and not part.owned);pool.detach_owner("mock")
    else assert(not ok) end
    assert(writes==0 and stores==(mode=="bank_resize" and 1 or 0))
    if mode=="bank_dead" then assert(accesses==0) end
else error(mode) end
