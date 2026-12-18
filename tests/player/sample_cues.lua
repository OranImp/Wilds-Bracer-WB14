local function purchase()
    local api=mod.weapon_sdk
    p.token=assert(api.request(p.id,{driver_pressed=true},"fixture_route"))
    assert(api.settle(p.token,"fixture_route",function(permit)
        return b.activate("fixture_route",true,permit)
    end))
    p.token=nil
    p.on_boost_start(mod) -- duplicate dispatch for an already paid serial
    tick(3,.016);callback();callback()
end
s.reserve=240
purchase()
assert(plays==2 and count==1 and #soundMock.plays==2 and p.starts==1 and s.reserve==160)
assert(fx.weapon==test_slot and fx.plays==1 and mod.stats.glaive_fx.plays==0)
assert(mod.stats.glaive_cues.starts==0 and mod.stats.bracer_fx.plays==0)
tick(140,.016)
purchase()
assert(plays==4 and kills==2 and #soundMock.plays==4 and count==1 and p.starts==2)
tick(140,.016);s.remaining=.016;tick(4,.016)
assert(p.finishes==1 and kills==4 and cues.closes==1 and #soundMock.plays==6)
switch(10);callback()
assert(count==1 and kills==4 and plays==4 and unsafe==0 and stale==0)
