-- Weapon events contain only scalars. Draw requests, unpaid follow-ups,
-- action names and a visible HUD are never evidence of a new activation.
do
local shared,channels={},{}
mod.bracer_cues=shared
mod.stats.cues={}
local function channel(plugin,profile)
    local api={}
    local id,wp=plugin.id,plugin.wp_type
    local st={starts=0,opens=0,closes=0,skips=0}
    local fx,visual=mod.arm_channel(plugin,profile)
    local ba=mod.boost_audio
    api.fx=fx
    mod.stats.cues[id]={audio=st,visual=visual}
    if wp==10 then
        mod.glaive_cues=api;mod.glaive_fx=fx
        mod.stats.glaive_cues=st;mod.stats.glaive_fx=visual
    end
    local pending,last,heard
    local function owner()
        local p=mod.active_plugin
        return p==plugin and p==mod.weapons[wp] and p.bracer==profile and profile==mod.bracer_profiles[id]
            and not mod.bracer_model.has_provider(p,true) and p
    end
    local function attached()
        return mod.alive and mod.cfg.enabled and mod.cache.wp_type==wp and not mod.boost.paused
            and not mod.boost.in_tent and mod.active_plugin==plugin and mod.input_weapon_is_current(mod.cache.hunter)
    end
    function api.audio_owner()
        local p=owner()
        return p and not st.audio_error and p.bracer.audio=="shared" and not p.bracer_audio and not mod.boost.in_tent
    end
    function api.allowed()
        local p=owner()
        local s=mod.boost.state
        return p and not st.visual_error and profile.effect=="shared" and not mod.bracer_model.yielded(p.id) and not p.bracer_effect and mod.cfg.gauntlet_model and attached()
            and s.phase=="active" and s.remaining>0
    end
    function api.release()
        pending=nil;last=nil;heard=nil
        return fx.release()
    end
    local function visual_fault()
        st.visual_error="effect_unavailable"
        mod.status_dirty=true
        mod.cleanup_player("effect.stop."..id,fx.stop)
    end
    local function bind(p)
        local start,finish=p.on_boost_start,p.on_boost_end
        function p.on_boost_start(...)
            local s=mod.boost.state
            if p~=mod.active_plugin or s.phase~="active" or s.remaining<=0
                or s.serial<=0 or s.serial==last then return end
            last=s.serial;heard=nil
            pending={serial=s.serial,time=os.clock(),generation=mod.stats.player.generation,
                gesture=s.reason=="gesture",visual=true}
            st.serial=s.serial;st.route=s.reason;st.starts=st.starts+1
            mod.status_dirty=true
            if start then return start(...) end
        end
        function p.on_boost_end(host,reason)
            pending=nil
            if heard and heard==last and (reason=="timer expired" or reason=="current move ended") then
                pending={serial=heard,generation=mod.stats.player.generation,time=os.clock(),closing=true}
            end
            heard=nil
            if finish then return finish(host,reason) end
        end
    end
    local function ignite(r)
        if not api.allowed() then return end
        mod.arm_events.enable_shared()
        if pending~=r or not api.allowed() or r.generation~=mod.stats.player.generation then return end
        fx.ignite(mod,{serial=r.serial,time=r.time,gesture=r.gesture,
            hunter=mod.cache.hunter,go=mod.cache.go})
    end
    local function play(r)
        local function current()
            local s=mod.boost.state
            return s.serial==r.serial and r.generation==mod.stats.player.generation
                and (r.closing and s.phase=="inactive" or not r.closing and s.phase=="active" and s.remaining>0)
                and attached() and api.audio_owner()
        end
        if not current() then return end
        local arm=ba.trigger(r.closing and "off_arm" or "on_arm",{channel=id.."_arm",current=current})
        if not arm or not current() then return end
        ba.trigger(r.closing and "off_flash" or "on_flash",{channel=id.."_flash",current=current})
        if not current() then return end
        if r.closing then st.closes=st.closes+1
        else heard=r.serial;st.opens=st.opens+1 end
        mod.status_dirty=true
    end
    function api.sync(_,s)
        if not last then return end
        if not s or not s.visible or s.weapon_id~=id or s.in_tent or not owner() then
            api.release();return
        end
        if s.paused then pending=nil;return end
        if not st.visual_error and not pcall(fx.maintain,mod) then visual_fault() end
        if mod.stats.player.blocked then return end
        local r=pending
        if not r then return end
        -- Entry or expiry may occur after the tick's timestamp was read.
        -- Sample at consumption so a same-tick cue is not mistaken for a
        -- clock rollback. Keep the real rollback and stale cue guards.
        local age=os.clock()-r.time
        if age<0 or s.serial~=r.serial or mod.stats.player.generation~=r.generation or not attached()
            or (r.closing and s.phase~="inactive") or (not r.closing and not s.active) then
            pending=nil;return
        end
        if r.visual then
            r.visual=nil
            if age<.5 and not st.visual_error then
                local ok=pcall(ignite,r)
                if not ok then visual_fault() end
            end
        end
        if r~=pending or mod.stats.player.blocked then return end
        -- The bank loads only after the hunter has been stable for two
        -- seconds. Permit a bounded warm-up, never play stale sounds on resume.
        if mod.cfg.boost_audio==false or not ba.request.gauntlet or not api.audio_owner()
            or ba.disabled or age>(r.closing and .5 or 2.2) then
            pending=nil;st.skips=st.skips+1
        else
            local ok,ready=pcall(ba.is_ready,"gauntlet")
            if pending~=r then return end
            if not ok or ready then
                pending=nil
                if not ok or not pcall(play,r) then
                    st.audio_error=ok and "playback_failed" or "bank_unavailable"
                    mod.status_dirty=true
                end
            end
        end
    end
    bind(plugin)
    return api
end
function shared.attach(p,profile)
    assert(not channels[p] and not p.hosted and profile.dev and profile==mod.bracer_profiles[p.id])
    channels[p]=channel(p,profile)
end
function shared.audio_owner()
    local c=channels[mod.active_plugin]
    return c and c.audio_owner()
end
function shared.allowed(wp)
    local p=mod.active_plugin
    local c=channels[p]
    return c and p.wp_type==wp and c.allowed()
end
function shared.effect(p)
    local c=channels[p]
    return c and p.bracer.effect=="shared" and c.fx
end
function shared.sync(now,s)
    local c=channels[mod.active_plugin]
    if c then c.sync(now,s) end
end
function shared.release(p)
    if channels[p] then return channels[p].release() end
end
end
