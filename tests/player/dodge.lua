local dd=mod.dodge_delay
local slot="player_dodge_scope"
local which=mod.cache.wp_type
assert(mod.stats.ready and mod.stats.errors==0 and (which==3 or which==9 or which==10))
assert(mod.cfg[slot]==(player_scope==1 and 1 or player_scope==2 and 2 or 3))
if legacy_scope then assert(mod.cfg.dodge_delay_ms==48) end
local function set_scope(n)
    local old=imgui.combo
    local changes=0
    imgui.combo=function(label,current,options)
        assert(label:find("###WB14_DodgeScope") and options[3]:find("关闭") and current==mod.cfg[slot])
        changes=changes+1;return true,n
    end
    assert(dd.draw(mod.UI.zh) and changes==1)
    imgui.combo=old
    assert(mod.save_config() and savedFiles[mod.CONFIG_FILE][slot]==n)
    if legacy_scope then assert(savedFiles[mod.CONFIG_FILE].dodge_delay_scope==legacy_scope) end
    assert(not dd.state and not dd.until_time)
end
local function roll(delayed)
    keyState[32]=false;weaponDrawn=true
    curActionShort="cIdle";curActionCat=1;curActionIdx=14
    tick(2,.02)
    local input=actionCtrlRequests
    local old=dd.stats.started
    keyState[32]=true;tick(1,.01)
    assert(dd.is_active_for_weapon()==delayed)
    assert(dd.stats.started==old+(delayed and 1 or 0))
    assert(evalCmd(103,true)==(not delayed))
    if delayed then
        assert(dd.state.mode=="delaying")
        tick(1,mod.cfg.dodge_delay_ms/1000+.001)
        assert(dd.state.mode=="fallback_dodge" and evalCmd(103,false))
    else
        assert(not dd.state and not evalCmd(103,false))
    end
    keyState[32]=false;tick(6,.02)
    assert(not dd.state and actionCtrlRequests==input)
    if which==3 then
        assert(mod.active_plugin.external_hud and not mod.native_hud.instance)
        assert(not mod.boost.current() and not mod.boost.is_active() and layerReads==0)
        assert(not mod.active_plugin.engine and mod.stats.bracer.profile=="Ascendance-1.20")
        assert(mod.stats.bracer_model.writes==0 and mod.stats.bracer_fx.requests==0)
    end
end
roll(mod.cfg[slot]==2 or mod.cfg[slot]==1 and which~=9)
set_scope(1);roll(which~=9)
set_scope(2);roll(true)
keyState[32]=true;tick(1,.01)
assert(dd.state and dd.state.mode=="delaying")
set_scope(3);assert(evalCmd(103,true) and not evalCmd(103,false))
keyState[32]=false;roll(false)
assert(mod.stats.errors==0,mod.stats.error)
