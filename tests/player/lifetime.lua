local mode=player_case
local stats=mod.stats.player
local p=mod.weapons[10]
local function unloaded()
    assert(not mod.alive and not mod.active_plugin and not mod.cache.hunter)
    assert(mod.stats.bracer.profile=="idle" and not mod.stats.bracer.weapon)
    assert(not mod.native_hud.instance and not mod.stats.weapon_sdk.pending)
    assert(not next(mod.motion_banks.parts) and not next(mod.motion_banks.res_cache))
    assert(not next(mod.boost_audio.active) and not next(mod.boost_audio.banks))
    assert(not mod.boost_audio.container and not mod.boost.carry and not _G.WildsBracer_All)
end
if mode=="reloads" then
    local old={}
    for i=1,100 do
        if i>1 then
            -- A reset can reuse the module cache. The previous owner is gone.
            assert(not package.loaded["wb14.wp09_engine"])
            mod=load_player()
            tick(20,.1)
        end
        assert(mod.alive and mod.active_plugin==mod.weapons[10] and mod.stats.errors==0,mod.stats.error)
        old[i]=mod.tick
        for j=1,i-1 do old[j]() end
        assert(mod.stats.perf.ticks>0)
        mod.shutdown()
        unloaded()
        assert(not mod.stats.player.blocked and mod.stats.errors==0,mod.stats.error)
    end
elseif mode=="shutdown" then
    local n=0
    local close=p.on_teardown
    p.on_teardown=function(...)
        n=n+1;mod.shutdown();close(...)
    end
    mod.shutdown();mod.shutdown()
    assert(n==1 and not stats.blocked and mod.stats.resources.last_release.complete)
    unloaded()
elseif mode=="close_on_switch" or mode=="close_on_start" then
    local n=0
    if mode=="close_on_switch" then
        local teardown=p.on_teardown
        p.on_teardown=function(...)
            n=n+1;mod.shutdown();teardown(...)
        end
    else
        mod.weapons[9].on_activate=function()
            n=n+1;mod.shutdown()
        end
    end
    wpType=9
    assert(not mod.sync_player() and not mod.sync_player())
    assert(n==1 and not stats.blocked and not stats.close_requested and stats.closing)
    unloaded()
elseif mode=="cache_replaced" then
    local foreign={alive=true}
    package.loaded["wb14.wp09_engine"]=foreign
    mod.shutdown()
    assert(package.loaded["wb14.wp09_engine"]==foreign and foreign.alive)
    unloaded()
elseif mode=="shutdown_failure" then
    mod.vfx_sfx.reset=function() error("interrupted shutdown") end
    mod.shutdown()
    assert(stats.blocked=="effects.reset" and stats.recovery=="reload")
    assert(not mod.stats.resources.last_release.complete)
    unloaded()
elseif mode=="refused" or mode=="controller" or mode=="bank" then
    if mode=="refused" then
        p.on_teardown=function() return false end
        wpType=9
    elseif mode=="controller" then
        p.on_controller_change=function() return false end
        mod.cache.action_ctrl={}
    else
        mod.motion_banks.detach=function() return false end
        mod.motion_banks.parts.test={owner="wp10"}
        wpType=9
    end
    assert(not mod.sync_player() and not mod.sync_player())
    local r=mod.stats.resources
    assert(stats.blocked and stats.recovery=="reload" and not mod.active_plugin and not b.carry)
    assert(r.failures>=1 and r.last_failure.reason=="refused" and not r.last_release.complete)
    assert(not mod.native_hud.instance and not mod.cache.hunter)
elseif mode=="stress" then
    local n=stats.generation
    local vacant=0
    while mod.weapons[vacant] do vacant=vacant+1 end
    local ids={9,3,vacant,10}
    for i=1,1000 do
        local id=ids[(i-1)%4+1]
        wpType=id
        mod.sync_player()
        assert(mod.active_plugin==mod.weapons[id] and not stats.blocked and not mod.stats.weapon_sdk.pending)
        assert(stats.generation==n+i and not mod.native_hud.instance)
        if id~=10 then assert(not next(mod.motion_banks.parts) and not next(mod.motion_banks.res_cache)) end
    end
    local serial=b.state.serial
    for i=1,1000 do
        b.state.reserve=600
        assert(b.activate("test") and b.activate("test",true))
        assert(b.state.reserve==200 and b.state.serial==serial+2*i)
        assert(b.deactivate(false,"timer expired") and not b.is_active())
        tick(1,.016)
        assert(not mod.stats.weapon_sdk.pending and not stats.blocked)
    end
    assert(mod.stats.errors==0,mod.stats.error)
    mod.shutdown()
    unloaded()
end
