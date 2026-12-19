-- MODULE core/bootstrap
local initialize_bootstrap=(function()
-- Deferred bootstrap: wait for stable local master hunter (1.5s, >=10 samples) before initializing runtime.
return function(mod,initialize_runtime)
    local boot={phase="waiting_player",stable_seconds=1.5,samples=0,attempts=0}
    mod.startup=boot;mod.alive=false
    mod.stats={version=mod.VERSION,errors=0,ready=false,startup=boot}
    local cancelled=false

    local function clear_candidate()
        boot.hunter=nil;boot.object=nil;boot.since=nil;boot.samples=0;boot.last_sample=nil
    end

    local function stop()
        cancelled=true
        clear_candidate()
        if boot.phase=="ready" or boot.phase=="failed" then return end
        boot.phase="cancelled";mod.alive=false
        if mod.player_conflict and _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
    end

    mod.shutdown=stop
    _G[mod.GLOBAL_KEY]=mod
    if re and re.on_script_reset then re.on_script_reset(stop) end

    if re and re.on_draw_ui then
        re.on_draw_ui(function()
            if cancelled or _G[mod.GLOBAL_KEY]~=mod or not mod.alive then return end
            if mod.draw_menu then mod.draw_menu() end
        end)
    end

    local function player_identity()
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        local p=pm and pm:call("getMasterPlayer")
        local hunter=p and p:call("get_Character")
        if not hunter or not hunter:call("get_IsMaster") or not hunter:call("get_IsUserControl") then return end
        local go=p:call("get_Object")
        local ctrl=hunter:call("get_BaseActionController")
        if not go or not ctrl or not ctrl:call("get_CurrentAction") then return end
        return hunter:get_address(),go:get_address()
    end

    if re and re.on_pre_application_entry then
        re.on_pre_application_entry("UpdateBehavior",function()
            if cancelled or boot.phase~="waiting_player" or _G[mod.GLOBAL_KEY]~=mod then return end
            local now=os.clock()
            if now<(boot.next_sample or 0) then return end
            boot.next_sample=now+0.1
            local ok,hunter,go=pcall(player_identity)
            if not ok or not hunter or hunter==0 or not go or go==0 then
                if not ok then boot.last_wait_error=tostring(hunter) end
                clear_candidate();return
            end
            if hunter~=boot.hunter or go~=boot.object or not boot.last_sample or now-boot.last_sample>0.5 then
                clear_candidate();boot.hunter=hunter;boot.object=go;boot.since=now
            end
            boot.last_sample=now;boot.samples=boot.samples+1
            if now-boot.since<boot.stable_seconds or boot.samples<10 then return end
            boot.phase="initializing";boot.attempts=boot.attempts+1;boot.started_at=now
            if mod.save_status then mod.save_status() end
            local started,err=pcall(initialize_runtime)
            if not started then
                local cleanup=mod.shutdown
                if cleanup~=stop and not mod.player_conflict then pcall(cleanup) end
                mod.alive=false;boot.phase="failed";boot.error=tostring(err)
                mod.stats.ready=false;mod.stats.errors=(mod.stats.errors or 0)+1
                if log and log.error then log.error("[WB14] bootstrap failed: "..tostring(err)) end
            else
                boot.phase=mod.stats.ready and "ready" or "failed"
                boot.finished_at=os.clock();boot.last_wait_error=nil
            end
            if mod.player_conflict and (not started or not mod.stats.ready or cancelled) then
                -- A module can fail after the shield engine loaded and before
                -- lifecycle registered its shutdown handler.
                if mod.shutdown~=stop then pcall(mod.shutdown)
                elseif mod.weapon_host and mod.weapon_host.shutdown_all then
                    pcall(mod.weapon_host.shutdown_all)
                end
                mod.alive=false;mod.stats.ready=false
                if cancelled then boot.phase="cancelled" end
                if _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
            end
            clear_candidate()
            if mod.save_status then mod.save_status() end
        end)
    end
    if mod.save_status then mod.save_status() end
end
end)()
