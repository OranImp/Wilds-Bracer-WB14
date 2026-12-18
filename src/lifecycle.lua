-- MODULE lifecycle
do
local initialize=(function()
-- Runtime wiring for all L0 modules + registered L2 weapon plugins.
return function(mod)
    local function run(label,fn,...)
        local ok,err=pcall(fn,...)
        if not ok then mod.fail(label,err) end
        return ok
    end

    local okCore=run("command_result",mod.command_result.install)
        and run("input.install",mod.input.install)
        and run("dodge_delay.install",mod.dodge_delay.install)
        and run("motion_player.install",mod.motion_player.install)
        and run("boost",mod.boost.install)
        and run("damage",mod.damage.install)
        and run("offset",mod.offset.install)
        and run("hud",mod.hud.install)

    if mod.register_all_plugins then
        run("register_plugins",mod.register_all_plugins,mod)
    end

    mod.alive=not mod.bracer_profiles or okCore==true
    mod.stats.ready=okCore==true

    function mod.tick()
        if not mod.alive then return end
        local t0=os.clock()
        local now=t0
        if mod.player_conflict and mod.player_conflict(mod) then
            mod.fail("host","Another WB14 runtime became active")
            mod.shutdown()
            return
        end
        if not run("sync_player",mod.sync_player) and mod.bracer_profiles then
            run("abort",mod.teardown_active,"sync_failed")
            mod.cache={}
            return
        end
        if mod.bracer_profiles and mod.stats.player.blocked then
            if mod.active_plugin then mod.teardown_active("blocked",false) end
            if mod.status_dirty then mod.save_status() end
            return
        end
        run("pause",mod.boost.observe_pause)
        run("input",mod.input.update)
        if mod.weapon_sdk then run("weapon_sdk.sync",mod.weapon_sdk.sync) end
        if mod.bracer_profiles and (not mod.active_plugin or not mod.cfg.enabled or mod.boost.paused or mod.boost.in_tent) then
            mod.input.buf=nil;mod.input.pending_boost=nil;mod.input.clear_ex_window()
            if mod.active_plugin and mod.active_plugin.cancel_draw then mod.active_plugin.cancel_draw("interrupted") end
        end
        if mod.diag.enabled then run("diagnostics",mod.diag.sample,now) end
        -- Disabled modules still need the falling edge of the global switch.
        if mod.weapon_host then run("host.sync",mod.weapon_host.sync_all) end
        run("dodge_delay.step",mod.dodge_delay.step,now)
        run("motion_player.step",mod.motion_player.step)
        run("boost.step",mod.boost.step,now)
        if mod.cfg.enabled and mod.active_plugin and mod.active_plugin.on_tick then
            run("plugin.tick",mod.active_plugin.on_tick,mod,now)
        end
        local snap=mod.presentation and mod.presentation.active_state and mod.presentation.active_state() or nil
        if mod.boost_audio and mod.boost_audio.sync then run("boost_audio.sync",mod.boost_audio.sync,now,snap) end
        if mod.gauntlet_model and mod.gauntlet_model.sync then run("gauntlet_model.sync",mod.gauntlet_model.sync,now,snap) end
        if mod.native_hud and mod.native_hud.sync then run("native_hud.sync",mod.native_hud.sync,now,snap) end
        if mod.hud and mod.hud.step_snapshot then run("hud.snapshot",mod.hud.step_snapshot) end
        if mod.sync_bracer then run("bracer",mod.sync_bracer,now,snap) end
        if mod.bracer_report then run("bracer.report",mod.bracer_report,now,snap) end
        local dtMs=(os.clock()-t0)*1000
        local pf=mod.stats.perf or {ticks=0,max_ms=0,last_ms=0}
        pf.ticks=(pf.ticks or 0)+1;pf.last_ms=dtMs
        if dtMs>(pf.max_ms or 0) then pf.max_ms=dtMs end
        mod.stats.perf=pf
        if mod.status_dirty then mod.save_status() end
    end

    function mod.render()
        if not mod.alive then return end
        if mod.diag.enabled then pcall(mod.diag.overlay) end
        if mod.hud and mod.hud.draw_fallback then
            mod.hud.draw_fallback()
        end
        if mod.draw_standalone_ui then
            pcall(mod.draw_standalone_ui)
        end
    end

    function mod.shutdown()
        if not mod.alive and not mod.cleanup_player then return end
        if mod.cleanup_player then
            local player=mod.stats.player
            if player.closing then return end
            if player.leaving or player.starting then player.close_requested=true;return end
            player.close_requested=nil;player.closing=true
            local clean=mod.cleanup_player
            if mod.ui and mod.ui.close then clean("ui.close",mod.ui.close) end
            clean("shutdown.leave",mod.teardown_active,"shutdown",false)
            mod.alive=false;mod.stats.ready=false
            clean("host.shutdown",mod.weapon_host.shutdown_all)
            clean("effects.reset",mod.vfx_sfx.reset)
            clean("motion.stop",mod.motion_player.stop,"shutdown",false)
            clean("motion.detach",mod.motion_banks.detach_all)
            clean("hotkey.cancel",mod.hotkey.cancel)
            local release=mod.stats.resources.last_release
            if release and player.blocked then release.complete=false end
            mod.cache={};mod.boost.carry=nil
            if _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
            if _G.WildsBracer_Instances and _G.WildsBracer_Instances[mod.GLOBAL_KEY]==mod then
                _G.WildsBracer_Instances[mod.GLOBAL_KEY]=nil
            end
            mod.save_status(true)
            return
        end
        if mod.ui and mod.ui.close then mod.ui.close() end
        if _G.WildsBracer_Instances and mod.GLOBAL_KEY then
            _G.WildsBracer_Instances[mod.GLOBAL_KEY]=nil
        end
        mod.teardown_active("shutdown")
        if mod.native_hud and mod.native_hud.release then pcall(mod.native_hud.release) end
        if mod.gauntlet_model and mod.gauntlet_model.release then pcall(mod.gauntlet_model.release) end
        if mod.boost_audio and mod.boost_audio.release then pcall(mod.boost_audio.release) end
        if mod.weapon_host and mod.weapon_host.shutdown_all then mod.weapon_host.shutdown_all() end
        if mod.vfx_sfx and mod.vfx_sfx.reset then mod.vfx_sfx.reset() end
        if mod.motion_player then mod.motion_player.stop("shutdown",false) end
        if mod.motion_banks then mod.motion_banks.detach_all() end
        if mod.hotkey then mod.hotkey.cancel() end
        if mod.dodge_delay then mod.dodge_delay.clear() end
        if mod.input then mod.input.clear() end
        mod.alive=false
        if mod.bracer_profiles then
            mod.cache={}
            if _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
        end
        mod.save_status(true)
    end

    if re and re.on_application_entry then
        re.on_application_entry("UpdateBehavior",mod.tick)
    end
    if re and re.on_frame then
        re.on_frame(mod.render)
    end
    if re and re.on_script_reset then
        re.on_script_reset(mod.shutdown)
    end
end
end)()
initialize(mod)
end
