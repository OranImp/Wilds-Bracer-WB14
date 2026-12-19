-- Reproduce the rc.6 transition from 1.20 to IG (or a stock Long Sword).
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
    local before=#d2dTexts
    d2dPaintCb()
    if initial=="standalone" then
        assert(#d2dTexts==before+2 and st.number_fallback and st.numbers=="1/3",st.feedback_error or st.numbers)
        assert(not nh.ready and st.controls==0 and not st.parameters)
    else
        assert(#d2dTexts==before and not st.number_fallback)
    end
    fail=false
    mod.cfg.native_hud=false;tick(3,.05)
    before=#d2dTexts;d2dPaintCb()
    assert(#d2dTexts==before and not st.number_fallback and not st.numbers)
    mod.cfg.native_hud=held;tick(3,.05)
    for _,id in ipairs({3,10,9,10}) do wpType=id;tick(6,.05) end
    assert(mod.stats.errors==1 and attempts==1 and st.state=="instantiate_blocked",st.state)
    assert(not nh.instance and not nh.is_drawing() and st.source==initial)
    if initial=="standalone" then
        b.state.reserve=420;b.state.remaining=7.25;b.state.phase="active"
        local snap=mod.presentation.active_state()
        nh.sync(now,snap);d2dPaintCb()
        assert(st.number_fallback and st.numbers=="2/3   7.3s" and st.controls==0)
        before=#d2dTexts
        snap.paused=true;nh.sync(now,snap);d2dPaintCb()
        assert(#d2dTexts==before and not st.numbers)
        snap.paused=false;snap.in_tent=true;nh.sync(now,snap);d2dPaintCb()
        assert(#d2dTexts==before and not st.numbers)
        snap.in_tent=false;snap.generation=snap.generation-1;nh.sync(now,snap);d2dPaintCb()
        assert(#d2dTexts==before and not st.numbers)
        wpType=9;tick(5,.05)
        if o.restore then o.restore(nil,"local","field");o.ready=true;o.paused=false end
        o.state.reserve=100;o.state.phase="inactive";o.state.remaining=0;mod.weapon_host.sync_all()
        nh.sync(now,mod.presentation.active_state());d2dPaintCb()
        assert(st.number_fallback and st.numbers=="1/3" and attempts==1 and not st.drawing)
        provider="present";nh.sync(now,mod.presentation.active_state())
        before=#d2dTexts;d2dPaintCb()
        assert(#d2dTexts==before and not st.numbers and attempts==1)
    end
else
    assert(st.controls==9 and nh.is_drawing() and mod.stats.errors==0 and not nh.number_fallback)
    switch(9);tick(3,.05)
    assert(st.controls==9 and nh.is_drawing() and st.source==initial and attempts==2)
    switch(3)
    assert(not nh.instance and not nh.is_drawing() and mod.stats.errors==0)
end
