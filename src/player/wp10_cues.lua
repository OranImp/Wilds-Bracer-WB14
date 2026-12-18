-- Weapon events contain only scalars. Draw requests, unpaid follow-ups,
-- action names and a visible HUD are never evidence of a new activation.
do
    local api={}
    local st={starts=0,opens=0,closes=0,skips=0}
    mod.glaive_cues=api
    mod.stats.glaive_cues=st
    local fx,ba=mod.glaive_fx,mod.boost_audio
    local pending,last,heard
    local function owner()
        local p=mod.active_plugin
        return p and p==mod.weapons[10] and p.bracer==mod.bracer_profiles.wp10
            and not mod.bracer_model.has_provider(p,true) and p
    end
    function api.audio_owner()
        local p=owner()
        return p and p.bracer.audio=="shared" and not p.bracer_audio and not mod.boost.in_tent
    end
    function api.allowed()
        local p=owner()
        local s=mod.boost.state
        return p and not mod.bracer_model.yielded(p.id) and not p.bracer_effect and mod.cfg.gauntlet_model and mod.owns_glaive()
            and s.phase=="active" and s.remaining>0
    end
    function api.release()
        pending=nil;last=nil;heard=nil
        fx.stop()
    end
    function api.attach(p)
        assert(not p.on_boost_start and not p.on_boost_end)
        function p.on_boost_start()
            local s=mod.boost.state
            if p~=mod.active_plugin or s.phase~="active" or s.remaining<=0
                or s.serial<=0 or s.serial==last then return end
            last=s.serial;heard=nil
            pending={serial=s.serial,time=os.clock(),generation=mod.stats.player.generation,
                gesture=s.reason=="gesture",visual=true}
            st.serial=s.serial;st.route=s.reason;st.starts=st.starts+1
            mod.status_dirty=true
        end
        function p.on_boost_end(_,reason)
            pending=nil
            if heard and heard==last and (reason=="timer expired" or reason=="current move ended") then
                pending={serial=heard,generation=mod.stats.player.generation,time=os.clock(),closing=true}
            end
            heard=nil
        end
    end
    local function ignite(r)
        if not api.allowed() then return end
        mod.arm_events.enable_glaive()
        if pending~=r or not api.allowed() or r.generation~=mod.stats.player.generation then return end
        fx.ignite(mod,{serial=r.serial,time=r.time,gesture=r.gesture,
            hunter=mod.cache.hunter,go=mod.cache.go})
    end
    local function play(r)
        local function current()
            local s=mod.boost.state
            return s.serial==r.serial and r.generation==mod.stats.player.generation
                and (r.closing and s.phase=="inactive" or not r.closing and s.phase=="active" and s.remaining>0)
                and mod.owns_glaive() and api.audio_owner()
        end
        if not current() then return end
        local arm=ba.trigger(r.closing and "off_arm" or "on_arm",{channel="wp10_arm",current=current})
        if not arm or not current() then return end
        ba.trigger(r.closing and "off_flash" or "on_flash",{channel="wp10_flash",current=current})
        if not current() then return end
        if r.closing then st.closes=st.closes+1
        else heard=r.serial;st.opens=st.opens+1 end
        mod.status_dirty=true
    end
    function api.sync(now,s)
        if not last then return end
        if not s or not s.visible or s.weapon_id~="wp10" or s.in_tent or not owner() then
            api.release();return
        end
        if s.paused then pending=nil;return end
        fx.maintain(mod)
        local r=pending
        if not r then return end
        local age=now-r.time
        if s.serial~=r.serial or mod.stats.player.generation~=r.generation or not mod.owns_glaive()
            or (r.closing and s.phase~="inactive") or (not r.closing and not s.active) then
            pending=nil;return
        end
        if r.visual then
            r.visual=nil
            if age<.5 and not st.visual_error then
                local ok,err=pcall(ignite,r)
                if not ok then st.visual_error=tostring(err);fx.stop() end
            end
        end
        if r~=pending then return end
        -- The bank loads only after the hunter has been stable for two
        -- seconds. Permit a bounded warm-up, never play stale sounds on resume.
        if mod.cfg.boost_audio==false or not ba.request.gauntlet or not api.audio_owner()
            or ba.disabled or age>(r.closing and .5 or 2.2) then
            pending=nil;st.skips=st.skips+1
        elseif ba.is_ready("gauntlet") then
            pending=nil
            play(r)
        end
    end
end
