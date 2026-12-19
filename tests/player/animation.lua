local mode=player_case
local p=mod.weapons[10]
local settings=mod.bracer_animation
local played,decisions={},{}
local provider={
    ready=function(id) assert(id=="wp10");return true end,
    set_enabled=function(id,on)
        assert(id=="wp10");decisions[#decisions+1]=on
        if not on and mode=="refuse" then return false end
        if on and mode=="restore_fail" then return false end
        return true
    end,
}
local layer=item(45,"via.motion.MotionLayer",{MotionBankID=0,MotionID=2,Frame=0})
local asset=item(46,"via.motion.MotionBankAsset",{ResourcePath=settings.resources().bank})
local motion=item(47,"via.motion.Motion",{Started=true,GameObject=arm,MotionBankAsset=asset})
arm["via.motion.Motion"]=motion
local count,reads=1,0
local motionFn=motion.call
function motion:call(k,bid,clip)
    if k=="hasMotion(System.UInt32,System.UInt32)" then
        assert(not self.dead)
        assert(bid==0 and clip>=0 and clip<=2)
        if mode=="dead_has_motion" and clip==0 then self.dead=true end
        return not (mode=="no_clip" and clip==2)
    end
    if k=="getLayerCount" then return count end
    if k=="getLayer" then
        assert(bid==0 and count==1,"out-of-bounds layer")
        reads=reads+1
        if mode=="shrink" then count=0 end
        return layer
    end
    return motionFn(self,k,bid)
end
local layerFn=layer.call
function layer:call(k,bid,clip,frame)
    assert(not self.dead and not arm.dead)
    if k=="get_MotionBankID" and mode=="dead_in_layer" then self.dead=true;return 0 end
    if k=="get_MotionID" and reads>=3 and mode=="revoke_motion" then
        assert(model.claim("wp10","other",true,"active") and model.claim("wp10","other",false))
    end
    if k=="get_MotionID" and reads==3 and mode=="last_claim" then model.claim("wp10","other",true) end
    if k=="changeMotion(System.UInt32, System.UInt32, System.Single)" then
        assert(count==1 and bid==0 and frame==0 and wpType==10 and mod.cfg.gauntlet_model)
        if mode=="reject_clip" then return false end
        played[#played+1]=clip;self.MotionID=clip;self.Frame=0
        return true
    end
    return layerFn(self,k,bid)
end
if mode=="visible" or mode=="switch" or mode=="refuse" or mode=="restore_fail" then
    mesh.Enabled=true;mesh.DrawDefault=true
end
if mode=="own" or mode=="switch" or mode=="refuse" or mode=="restore_fail" then
    p.bracer_animation=provider
elseif mode=="native" then p.bracer_animation=true
elseif mode=="declared" then p.bracer_model=true
elseif mode=="alien" then asset.ResourcePath="other/it5104_0000.motbank"
elseif mode=="dead" then motion.dead=true
elseif mode=="lost_parent" then motion.GameObject=goObj
elseif mode=="layers" then count=0
elseif mode=="foreign_clip" then layer.MotionID=77 end
tick(2,.016)
if mode=="switch" or mode=="refuse" or mode=="restore_fail" or mode=="native" then
    assert(settings.prefer("wp10","common"))
end
assert(b.activate("test"))
tick(4,.05)
local stat=mod.stats.arm_motion
assert(not stat.error and mod.stats.errors==0,stat.error or mod.stats.error)
if mode=="switch" or mode=="restore_fail" then
    assert(#decisions==1 and decisions[1]==false and #played==1 and played[1]==0)
    assert(settings.prefer("wp10","auto"));tick(3,.05)
    assert(#decisions==2 and decisions[2]==true and #played==1 and sets==0)
    if mode=="restore_fail" then
        assert(mod.stats.native2.animation.state=="restore_failed")
        assert(mod.stats.player.recovery=="reload" and not mod.active_plugin)
        wpType=9;tick(4,.016)
        assert(not mod.active_plugin and #decisions==2)
    end
elseif mode=="refuse" then
    assert(#decisions==1 and decisions[1]==false and #played==0)
elseif mode=="normal" or mode=="swap" or mode=="takeover" or mode=="expired" or mode=="replaced"
    or mode=="restart" or mode=="interrupt" or mode=="late" or mode=="resume" or mode=="yield_recover" or mode=="lost_at_end" then
    assert(#played==1 and played[1]==0,stat.phase)
    layer.Frame=24;tick(1,.016);assert(#played==1)
    layer.Frame=25;tick(3,.016)
    assert(#played==2 and played[2]==1)
    if mode=="restart" then
        assert(b.activate("test"));tick(3,.016)
        assert(#played==3 and played[3]==0 and stat.phase=="deploy")
    elseif mode=="resume" or mode=="yield_recover" then
        if mode=="resume" then
            local old=pmObj.get_field
            pmObj.get_field=function() return true end
            tick(2,.05);pmObj.get_field=old
        else
            mod.cfg.yield_wp10=true;tick(2,.05);mod.cfg.yield_wp10=false
        end
        tick(8,.05)
        assert(#played==2 and b.is_active())
        assert(b.activate("test",true));tick(5,.05)
        assert(#played==3 and played[3]==0)
    elseif mode=="lost_at_end" then
        assert(model.claim("wp10","takeover",true,"active"))
        s.remaining=.003;tick(3,.016)
        assert(#played==2 and not stat.retracts)
    elseif mode=="normal" then
        s.remaining=.003;tick(2,.016)
        assert(#played==3 and played[3]==2 and not mesh.Enabled and not mesh.DrawDefault)
    else
        if mode=="swap" then wpType=3
        elseif mode=="takeover" then model.claim("wp10","example",true)
        elseif mode=="late" then p.bracer_animation=provider
        elseif mode=="expired" then layer.dead=true
        elseif mode=="interrupt" then inTentFlag=true
        elseif mode=="replaced" then layer.get_address=function() return 300 end end
        tick(4,.05)
        assert(#played==2 and not stat.error)
    end
else
    assert(#played==0 and #decisions==0)
    if mode=="last_claim" or mode=="revoke_motion" then assert(reads>=3) end
    if mode=="dead_has_motion" then assert(motion.dead and reads==0) end
    if mode=="dead_in_layer" then assert(layer.dead) end
    if mode=="layers" or mode=="visible" or mode=="own" or mode=="native" then assert(reads==0) end
    if mode=="visible" or mode=="declared" then assert(sets==0) end
end
assert(stale==0 and mod.stats.bracer_fx.requests==0 and mod.stats.errors==0)
