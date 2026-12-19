local native={_BoostTriggerSuccess=false,_KijinOrSlashComboLevel=1,_WpOffBoostHoldSeconds=0,
    _IsShortMikiriToKijinCharge=false,_IsIaiLoop=false,get_field=function(t,k)return t[k] end}
function handling3:get_field(k)
    if k=="_AscendanceWp03State" then return native end
end
local paused=false
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return paused end end
inTentFlag=false
local function switch(id)
    wpType=id
    tick(2,.1)
    assert(mod.active_plugin and mod.active_plugin.wp_type==id,mod.stats.error)
end
assert(mod.startup.phase=="waiting_player")
tick(20,.12)
assert(mod.stats.ready and mod.alive,mod.startup.error)
assert(mod.active_plugin.wp_type==wpType and mod.stats.native2.latest.state=="no_status")
assert(next(hooks)==nil and not d2dInitCb and not mod.motion_player and not mod.boost.state)
assert(not mod.gauntlet_model and not mod.hud and not mod.native_hud)
wpType=99 -- outside the 14 slots, even if every observer is registered
tick(2,.05)
keyState[0x5A]=true
tick(1,.05)
assert(not mod.active_plugin and not mod.input.buf and mod.input.stats.queued==0)
keyState[0x5A]=false
switch(3)
local obs=mod.stats.weapon_host.engines.wp03
assert(obs.ready and obs.version=="1.20" and not obs.sheathed)
weaponDrawn=false
keyState[0x5A]=true
native._WpOffBoostHoldSeconds=.2
tick(2,.05)
assert(obs.sheathed and obs.last_input.slot=="driver" and obs.last_input.hold_seen)
native._BoostTriggerSuccess=true
keyState[0x5A]=false
native._WpOffBoostHoldSeconds=0
tick(2,.05)
assert(obs.last_input.trigger_seen and not obs.native_hold)
assert(mod.input.stats.queued==0 and next(hooks)==nil)
keyState[0x5A]=true
tick(1,.05)
switch(10)
assert(not obs.ready and not obs.last_input and not mod.input.edge.driver)
keyState[0x5A]=false
tick(1,.05)
paused=true
tick(1,.05)
assert(mod.boost.paused)
paused=false
inTentFlag=true
tick(1,.05)
assert(mod.boost.in_tent and mod.boost.paused)
inTentFlag=false
isMasterFlag=false
tick(1,.05)
assert(not mod.stats.native2.latest and not mod.active_plugin)
isMasterFlag=true
switch(9)
assert(not mod.boost.in_tent and not mod.boost.paused)
mod.hotkey.pad_set("pad_boost_preset",4,"wp09")
mod.hotkey.pad_set("pad_boost_mask",6,"wp09")
assert(mod.input.pad_chords(false,true,true,false,false,false,"wp09"))
assert(not mod.input.pad_chords(false,true,true,false,false,false,"wp10"))
assert(mod.save_config())
mod.cfg.weapon_keys={}
mod.load_config()
assert(mod.hotkey.pad_get("pad_boost_mask","wp09")==6)
local scope=mod.command_result.scope()
local plugin=mod.active_plugin
switch(10)
switch(9)
assert(not mod.command_result.current(scope,plugin,hunterObj))
assert(mod.command_result.current(mod.command_result.scope(),plugin,hunterObj))
keyState[mod.hotkey.get("ui_toggle_key")]=true
tick(1,.05)
assert(mod.ui.window_open and winBeginCount==winEndCount and winBeginCount>0)
keyState[mod.hotkey.get("ui_toggle_key")]=false
mod.ui.close()
tick(2,.05)
assert(mod.stats.errors==0,mod.stats.error)
