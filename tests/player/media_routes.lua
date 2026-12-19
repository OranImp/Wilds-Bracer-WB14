-- Exercise real bank selection, callbacks and UI transitions in the compiled
-- player. An accepted request without a playing ID must remain unverified.
local mode=player_case
local ba,nh=mod.boost_audio,mod.native_hud
local stats=ba.stats
local private=provider_mode=="absent"
local arm=private and "sound/wwise/wb14_arm_v120.sbnk" or "sound/wwise/wb14_gauntlet.sbnk"
local hud=private and "sound/wwise/wb14_hud_v120.sbnk" or "sound/wwise/wb14_hud_gui025000.sbnk"
local function loaded(name)
    for _,v in ipairs(soundMock.loaded) do if name==v then return true end end
    return false
end
mod.cfg.gauntlet_model=false
mod.cfg.boost_audio=true;mod.cfg.audio_arm=true;mod.cfg.audio_hud=true
ba.request.gauntlet=true;ba.request.hud=true
mod.cfg.native_hud=true;mod.cfg.boost_hud=true
d2dInitCb();d2dPaintCb();d2dPaintCb()
if mode=="cold_entry" then
    assert(private)
    ready=true;tick(1,.05)
    assert(attempts==0 and nh.stats.state=="waiting_dependencies")
    ready=false;tick(1,.05)
    assert(attempts==0 and nh.stats.state=="waiting_resource")
    ready=true;tick(1,.05)
    assert(attempts==0 and nh.stats.state=="waiting_dependencies")
    tick(1,.05)
    assert(attempts==1 and nh.is_drawing() and nh.stats.controls==9)
    return
end
if mode=="wrong_descriptor" then
    local get=sdk.create_userdata
    function sdk.create_userdata(kind,path)
        if path=="w14/sound/wb14_arm_v120.user" then
            return get(kind,"wb_boost/sound/wb14_gauntlet.user")
        end
        return get(kind,path)
    end
end
ready=true
nativeMockEnabled=true
tick(68,.055)
assert(nh.is_drawing() and nh.stats.controls==9 and not nh.stats.feedback_error,nh.stats.error)
if mode=="wrong_descriptor" then
    assert(not ba.is_ready("gauntlet") and ba.is_ready("hud"))
    assert(#soundMock.loaded==2 and loaded(hud) and not ba.trigger("on_flash"))
    assert(stats.error:find("Unexpected WB14 bank list path",1,true))
    return
end
assert(stats.source==(private and "standalone" or "provider"))
assert(stats.arm_bank==(private and 0x1ee39660 or 0xd795df8e))
assert(stats.hud_bank==(private and 0xc68d6913 or 0x339babf2))
assert(ba.is_ready("gauntlet") and ba.is_ready("hud"),stats.error)
assert(#soundMock.loaded==3 and loaded(arm) and loaded(hud))
assert(stats.plays==0 and #soundMock.plays==0)
if mode=="changed_bank_owner" then
    provider=private and "present" or "absent"
    assert(not ba.trigger("on_arm") and not ba.trigger("hud_stock"))
    tick(5,.05)
    assert(not next(ba.banks) and #soundMock.loaded==1 and stats.plays==0)
    assert(mod.stats.l0.mode=="unknown" and not nh.is_drawing())
    return
end
if mode=="silent" then
    assert(ba.trigger("on_arm") and ba.trigger("hud_stock"))
    assert(stats.requests.gauntlet==1 and stats.requests.hud==1)
    for i,play in ipairs(soundMock.plays) do soundMock.activeReqs[play.id]=i==1 and 0 or 0xffffffff end
    tick(64,.055)
    assert(stats.plays==2 and stats.verified==0 and not next(ba.active))
    assert(stats.playing_ids.gauntlet==0 and stats.playing_ids.hud==0)
    assert(stats.closed_without_id.gauntlet==1 and stats.closed_without_id.hud==1)
    return
end
if mode=="handover_audio" then
    assert(ba.trigger("on_arm"));tick(2,.05)
    assert(stats.playing_ids.gauntlet==1)
    switch(9)
    assert(#soundMock.loaded==1 and not next(ba.active))
    if o.restore then o.restore(nil,"local","field");o.ready=true;o.paused=false end
    tick(65,.055)
    assert(ba.is_ready("gauntlet") and loaded(arm) and loaded(hud))
    assert(mod.weapon_host.route_gauntlet_audio("on_flash",1,20))
    assert(mod.weapon_host.route_gauntlet_audio("on_flash",1,21))
    tick(2,.05)
    assert(stats.hosted_routed==1 and stats.playing_ids.gauntlet==2 and stats.plays==2)
    assert(soundMock.plays[2].event==0x19a77cd8 and soundMock.plays[2].trigger==0x7d430135)
    switch(3);assert(not next(ba.banks) and #soundMock.loaded==1 and not next(ba.active))
    assert(not ba.trigger("on_arm") and not ba.trigger("hud_warn"))
    return
end
local ledger=b.state
local cost,duration=200,24
if mode=="shield_hud" then
    switch(9)
    if o.restore then o.restore(nil,"local","field");o.ready=true;o.paused=false end
    tick(64,.055)
    ledger=o.state;cost=100;duration=25
end
local function frame(stocks,serial,fraction,phase,paused)
    ledger.reserve=stocks*cost;ledger.serial=serial;ledger.duration=duration
    ledger.phase=phase or (fraction>0 and "active" or "inactive")
    ledger.remaining=duration*fraction
    mod.weapon_host.sync_all()
    local snap=mod.presentation.active_state()
    assert(snap.serial==serial and snap.ready_stocks==stocks and snap.cost==cost)
    snap.paused=paused or false
    now=now+.05
    ba.sync(now,snap);nh.sync(now,snap)
    assert(not nh.stats.feedback_error,nh.stats.feedback_error)
    assert(stats.requests.gauntlet==0)
end
frame(0,0,0)
frame(1,0,0);frame(1,0,0)
frame(0,1,1);frame(0,1,.9)
frame(0,1,.30);frame(0,1,.20)
frame(0,1,.65);frame(0,1,.25)
frame(0,1,0,"ending");frame(0,1,0);frame(0,1,0)
if not private then
    assert(stats.plays==0 and #soundMock.plays==0)
    return
end
assert(stats.requests.hud==4 and stats.playing_ids.hud==4,stats.requests.hud)
for i,pair in ipairs({{0x0b8e69d7,0xde80560a},{0x17afc723,0xe34a053d},
                       {0xa8db54c3,0x1ea2c6ed},{0x0a1a1395,0x06f92c8c}}) do
    local row=soundMock.plays[i]
    assert(row.trigger==pair[1] and row.event==pair[2])
end
frame(1,1,0,nil,true);frame(1,1,0)
ba.request.hud=false;mod.cfg.audio_hud=false
frame(2,1,0);assert(not loaded(hud) and loaded(arm))
ba.request.hud=true;mod.cfg.audio_hud=true
frame(3,1,0);assert(not ba.is_ready("hud") and stats.banks==1)
for i=1,45 do frame(3,1,0) end
assert(ba.is_ready("hud") and #soundMock.plays==4)
mod.cfg.native_hud=false;frame(2,2,1)
mod.cfg.native_hud=true;frame(2,2,.9);frame(2,2,.8);frame(2,2,.7)
assert(nh.is_drawing() and #soundMock.plays==4)
mod.cfg.boost_audio=false;frame(2,2,.25)
assert(not ba.is_ready("hud") and #soundMock.loaded==1 and stats.plays==4)
assert(mod.stats.errors==0,mod.stats.error)
