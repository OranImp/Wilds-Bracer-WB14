-- Reproduce the rc.6 transition from 1.15 to IG (or a stock Long Sword).
-- Neither catalog may ever be used as the other catalog's retry path.
local nh=mod.native_hud
local st=nh.stats
local mode=player_case
local initial=provider_mode=="present" and "provider" or "standalone"
local held=mod.cfg.native_hud
switch(3)
assert(not nh.instance and not nh.is_drawing())
ready=true
d2dInitCb();d2dPaintCb();d2dPaintCb()
if mode=="source_changed" then
    provider=initial=="provider" and "absent" or "present"
end
if mode=="instantiate_error" then fail=true end
wpType=10
tick(5,.05)
if mode=="source_changed" or mode=="unconfirmed" then
    assert(attempts==0 and not nh.instance and not nh.is_drawing())
    assert(mod.stats.l0.mode=="unknown" and mod.stats.errors==0)
    return
end
assert(st.source==initial and attempts==1)
if mode=="instantiate_error" then
    assert(st.instantiate_failed and st.instantiate_error:find("simulated HUD exception",1,true))
    assert(mod.stats.errors==1 and not nh.instance and not nh.is_drawing())
    fail=false
    mod.cfg.native_hud=false;tick(3,.05)
    mod.cfg.native_hud=held;tick(3,.05)
    for _,id in ipairs({3,10,9,10}) do wpType=id;tick(6,.05) end
    assert(mod.stats.errors==1 and attempts==1 and st.state=="instantiate_blocked",st.state)
    assert(not nh.instance and not nh.is_drawing() and st.source==initial)
else
    assert(st.controls==9 and nh.is_drawing() and mod.stats.errors==0)
    switch(9);tick(3,.05)
    assert(st.controls==9 and nh.is_drawing() and st.source==initial and attempts==2)
    switch(3)
    assert(not nh.instance and not nh.is_drawing() and mod.stats.errors==0)
end
