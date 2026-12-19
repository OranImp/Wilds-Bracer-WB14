-- Player host: no sidecar engine for the long sword and no second combat clock.
do
    local profiles={
        wp03={owner="Ascendance-1.20",external=true,hud="native",arm="native"},
        -- PLAYER_PROFILES
    }
    mod.bracer_profiles=profiles
    mod.stats.player_build=mod.PLAYER_BUILD
    mod.bracer_native=profiles.wp10.dev -- cold start, rebound on ledger entry
    mod.native2={}
    mod.stats.native2={}
    -- Compatibility for hosted plug-ins that inspect the old renderer. No
    -- factory, prefab, attachment or motion bank exists behind this table.
    mod.gauntlet_model={stats={state="retired"}}
    function mod.assign_bracer(p)
        local id=string.format("wp%02d",p.wp_type)
        local profile=assert(profiles[id],"unknown player weapon")
        assert(p.id==id and not p.bracer,"invalid weapon registration")
        if profile.external then
            assert(p.external_hud and p.external_gauntlet and p.hosted and not p.engine)
        else
            assert(profile.hud=="catalog" and not p.external_hud)
            -- The model adapter uses this marker to retire the old renderer.
            -- Arm audio and forearm effects have their own ownership checks.
            if profile.dev then p.external_gauntlet=true end
            if profile.hosted then
                local fx,visual=mod.arm_channel(p,profile)
                assert(fx==mod.bracer_fx and visual==mod.stats.bracer_fx)
            elseif profile.audio=="shared" or profile.effect=="shared" then
                mod.bracer_cues.attach(p,profile)
            end
        end
        p.bracer=profile
    end
    function mod.bracer_rate()
        local h=mod.cache.hunter
        local ok,v=pcall(function() return h:call("get_IsCombat") end)
        local units=mod.bracer_native
        local mode=ok and type(v)=="boolean" and (v and "combat" or "natural") or "unknown"
        return ok and v==true and units.boost_combat_per_second or units.boost_natural_per_second,mode
    end

    local nextReport=0
    local info={profile="idle"}
    mod.stats.bracer=info
    function mod.bracer_report(now,s)
        local id=s and mod.active_plugin and mod.active_plugin.id==s.weapon_id and s.weapon_id or nil
        if info.weapon~=id then
            local profile=profiles[id]
            info={profile=profile and profile.owner or "idle",weapon=id,
                hud_owner=profile and profile.hud,arm_owner=profile and profile.external and "native" or nil}
            mod.stats.bracer=info;mod.status_dirty=true;nextReport=0
        end
        if not id or profiles[id].external then return end
        local hud,arm=mod.stats.native_hud.state,mod.stats.bracer_model.state
        local plugin,profile=mod.active_plugin,profiles[id]
        local selection=mod.stats.native2.animation
        local animation=selection.weapon==id and selection.effective or "none"
        local channel=mod.stats.cues[id]
        local audio=plugin.bracer_audio and "weapon" or profile.audio
        local effect=plugin.bracer_effect and "weapon" or profile.effect
        local yielded=mod.bracer_model.yielded(id)
        if audio=="shared" and (mod.cfg.boost_audio==false or not mod.boost_audio.request.gauntlet
            or mod.boost_audio.disabled or not mod.bracer_cues.audio_owner()) then audio="off" end
        if effect=="shared" and (yielded or not mod.cfg.gauntlet_model or mod.bracer_model.has_provider(plugin)
            or channel.audio.visual_error or channel.visual.state=="fault") then effect="off" end
        -- A different module may flush its status between periodic reports.
        -- Keep the snapshot in step with the HUD without adding disk writes.
        local quiet=now<nextReport and info.serial==s.serial and info.phase==s.phase and info.hud==hud
            and info.arm==arm and info.visible==s.visible and info.paused==s.paused and info.in_tent==s.in_tent
            and info.yielded==yielded and info.animation==animation and info.audio_owner==audio and info.effect_owner==effect
        info.serial=s.serial;info.phase=s.phase
        info.hud=hud;info.arm=arm;info.arm_owner=mod.stats.bracer_model.private and "shared" or (arm=="external" or arm=="manual" or arm=="native_owner"
            or arm=="already_enabled") and "external" or arm=="enabled" and "shared" or "none"
        info.yielded=yielded;info.animation=animation;info.audio_owner=audio;info.effect_owner=effect
        info.degraded=hud=="catalog_unavailable" or hud=="failed" or arm=="fault"
            or (channel~=nil and (channel.audio.visual_error~=nil or channel.audio.audio_error~=nil
                or channel.visual.state=="fault"))
        info.cost=s.cost;info.capacity=s.cost*3;info.reserve=s.reserve*s.cost;info.stocks=s.ready_stocks
        info.remaining=s.remaining;info.duration=s.duration
        info.visible=s.visible;info.in_tent=s.in_tent;info.paused=s.paused
        if quiet then return end
        nextReport=now+2
        mod.status_dirty=true
    end

    -- Only serialize numbers, text and flags. Keep dirty state if Windows
    -- reports a failed replacement, and never attempt it on every render tick.
    local nextWrite,backoff=nil,2
    function mod.save_status(force)
        local now=os.clock()
        -- Coalesce early attach / HUD / audio changes into one snapshot.
        -- A forced shutdown still flushes immediately, even during backoff.
        if not nextWrite then nextWrite=now+(mod.stats.l0 and 1 or 0) end
        if not force and now<nextWrite then return end
        local stats=mod.stats
        local previous=stats.status_recoveries
        if backoff>2 then stats.status_recoveries=(previous or 0)+1 end
        local ok,result=pcall(json and json.dump_file,mod.STATUS_FILE,mod.stats)
        mod.status_dirty=not ok or result==false
        if mod.status_dirty then
            stats.status_recoveries=previous
            stats.status_failures=(stats.status_failures or 0)+1
            nextWrite=now+backoff
            backoff=math.min(8,backoff*2)
        else
            nextWrite=now+.5
            backoff=2
        end
    end
end
