local key="wb14.wp09_engine"
local old_host={marker=true}
_G.WB14_HOST=old_host
local before=package.path
mod=load_player()
assert(mod.PLAYER_BUILD==expected_build and package.path==before)
assert(load_calls==0 and not package.loaded[key] and not package.preload[key])
assert(_G.WB14_HOST==old_host and mod.startup.phase=="waiting_player")
-- 01427 resets package.path after autorun. 01428 preserves the directory.
package.path=after_path
package.cpath=""
tick(6,.1)
assert(load_calls==0 and not package.loaded[key] and mod.startup.phase=="waiting_player")
if player_case=="cancel" then mod.shutdown() end
tick(26,.1)
assert(_G.WB14_HOST==old_host and package.path==after_path and not package.preload[key])
assert(not package.loaded["wb14.wp03_engine"])
if player_case=="cancel" then
    assert(load_calls==0 and mod.startup.phase=="cancelled" and not package.loaded[key])
    assert(not _G.WildsBracer_All)
    return
end
assert(mod.stats.ready and mod.weapons[9])
local p=mod.weapons[9]
if expected_failure then
    assert(mod.weapon_host.stats.load_errors==1 and not p.engine and not p._installed)
    assert(not mod.active_plugin and mod.stats.error:find(expected_failure,1,true),mod.stats.error)
    assert(load_calls==(player_case=="throws" and 1 or 0), "unexpected engine execution")
    p.install();tick(4,.1)
    assert(mod.weapon_host.stats.load_errors==1 and not p.engine and _G.WB14_HOST==old_host)
    assert(not package.loaded[key] and not shadow_executed)
    wpType=10; tick(4,.1); assert(mod.active_plugin==mod.weapons[10])
    wpType=3; tick(4,.1); assert(mod.active_plugin==mod.weapons[3])
    return
end
assert(p._installed and p.engine and p.engine.wb14==mod and package.loaded[key]==p.engine,mod.stats.error)
assert(mod.active_plugin==mod.weapons[start_weapon] and load_calls==1)
wpType=10; tick(4,.1)
wpType=3; tick(4,.1)
wpType=9; tick(4,.1)
assert(load_calls==1 and mod.active_plugin==p and mod.stats.errors==0,mod.stats.error)
assert(_G.WB14_HOST==old_host and package.path==after_path and not package.preload[key])
