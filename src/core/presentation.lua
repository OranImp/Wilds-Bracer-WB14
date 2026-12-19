-- L0 camera profiles. Keep the native collision checks and original spring solver.
do
    local p={stats={switches=0}}
    mod.presentation=p
    mod.stats.presentation=p.stats
    -- XYZ, vertical FOV, in seconds, eye drop, out seconds, GUID prefix.
    -- Source camera values verified. Phase associations and easing are provisional.
    local ls={
        cuts={0,1.2,5,42,1,0,.5,"5a4b61a6"},launch={0,.9,4,45,.5,0,.5,"5feed8e8"},
        cross={0,.8,10,50,.5,0,.5,"6811de32"},settle={0,1.2,4.5,45,1,0,.5,"4ab4c467"},
        entry={.2,1.1,4.5,42,.4,0,.5,"c6b97e44"},seat={.2,1.2,4.5,42,.6,0,.5,"e2c299d8"},
        ready={.2,1.3,5,42,4,0,.5,"8ce64e70"},stride={0,1.4,6.5,42,.6,0,.5,"117c10bd"},
        swap={-.6,1,2.9,55,.5,0,.5,"8a941507"},ignite={-.5,.9,2.7,55,.6,0,.5,"5a4f2595"},
        chase={-.5,.8,2.7,50,1,0,2,"e27386fd"},contact={0,1.5,6,50,.5,0,2,"75789eb1"},
        snap={-.6,.8,2.5,50,.3,0,2,"34cdd330"}
    }
    ls.stop=ls.seat;ls.moving_cut=ls.launch;ls.insert=ls.entry
    local views={wp03=ls}
    function p.cb_main(visible,editing)
        if mod.active_plugin and mod.active_plugin.bracer and mod.active_plugin.bracer.hud=="catalog" then return false end
        return mod.active_plugin~=nil and mod.active_plugin.id=="wp09"
            and mod.hud.surface_ready() and mod.cfg.boost_hud~=false and (visible or editing)
            and not mod.native_hud.reserves_main()
    end

    -- Limit added distance independently of the native orbit. Only the
    -- crossing dash needs extra space. Keep the native camera near walls.
    function p.distance(key,dist,target,room)
        if key=="cross" then
            local t=math.max(0,math.min(1,(dist-4.35)/.65))
            return dist+math.min(1.25,math.max(0,target-dist))*t*t*(3-2*t)
        end
        return dist-math.min(1.1,math.max(0,dist-target))*room
    end
    -- Move the aim point and eye together so zoom never tilts the native orbit.
    -- Called before terrain and wall checks, only on newly allocated camera output.
    function p.keep_height(eye,look,native_y)
        local correction=native_y-eye.y
        return {x=eye.x,y=native_y,z=eye.z},{x=look.x,y=look.y+correction,z=look.z}
    end
    -- Absolute blend from the current shot. Do not run the author's spring
    -- on top of the interpolated position. Keep collision handling downstream.
    function p.camera(state,g,dt,x,y,z,fov)
        if not g and not state.demo and not state.exiting then return false end
        if state.demo~=g then
            state.duration=g and g[5] or state.demo[7]
            state.blend=0;state.from=state.from or {}
            for j=1,5 do state.from[j]=state.value[j];state.velocity[j]=0 end
            state.demo=g;state.exiting=not g
            if g then p.stats.profile=g[8] end
        end
        state.blend=math.min(1,state.blend+dt/state.duration)
        local t=state.blend
        t=t*t*(3-2*t)
        local out,origin=state.value,state.from
        out[1]=origin[1]+(x-origin[1])*t
        out[2]=origin[2]+(y-origin[2])*t
        out[3]=origin[3]+(z-origin[3])*t
        out[4]=origin[4]+(fov-origin[4])*t
        out[5]=origin[5]*(1-t)
        return true
    end
    -- Shared by existing renderers and the GUI025000 adapter. No duplicate clock.
    function p.gauge(v,state,cost,duration)
        v.reserve=math.max(0,math.min(3,(state.reserve or 0)/cost))
        v.active=state.phase=="active" and (state.remaining or 0)>0;v.ending=state.phase=="ending"
        v.time=v.active and duration>0 and math.max(0,math.min(1,(state.remaining or 0)/duration)) or 0
        return v
    end
    function p.active_state(out)
        local snap=out or {}
        local plug=mod.active_plugin
        local b=mod.boost
        local st
        if mod.bracer_profiles then st=b.current()
        elseif plug and plug.hosted then st=b and b.hosted_view
        else st=b and b.state end
        local hunter=mod.cache and mod.cache.hunter or nil
        local go=mod.cache and mod.cache.go or nil
        local in_tent=b and b.in_tent==true
        if mod.bracer_profiles and st then
            if not (mod.valid(st.reserve) and mod.valid(st.remaining) and mod.valid(st.duration)
                and mod.valid(st.serial) and st.serial>=0 and st.serial%1==0 and st.duration>0
                and (st.phase=="inactive" or st.phase=="active" or st.phase=="ending")) then st=nil end
        end
        local visible=mod.alive==true and mod.cfg and mod.cfg.enabled~=false and plug~=nil and st~=nil and hunter~=nil and not in_tent
        local profile=b and b.profile and b.profile() or mod.DEV or {}
        local cost=profile.boost_cost or 100
        local dur=(st and st.duration and st.duration>0) and st.duration or (profile.boost_seconds or 25.0)
        snap.visible=visible
        snap.in_tent=in_tent
        snap.weapon_id=plug and plug.id or nil
        if mod.bracer_profiles then snap.generation=mod.stats.player.generation end
        snap.hosted=plug and plug.hosted==true or false
        snap.hunter=hunter
        snap.go=go
        snap.paused=(st and st.paused~=nil) and st.paused or (b and b.paused or false)
        snap.serial=st and st.serial or 0
        snap.phase=st and st.phase or "inactive"
        snap.cost=cost
        snap.duration=dur
        snap.remaining=st and st.remaining or 0
        if st then
            p.gauge(snap,st,cost,dur)
        else
            snap.reserve=0;snap.active=false;snap.ending=false;snap.time=0
        end
        snap.ready_stocks=math.floor(snap.reserve+1e-6)
        snap.available=visible and not snap.paused and not snap.active and not snap.ending and snap.ready_stocks>=1
        return snap
    end
    function p.view(id,key,fallback)
        local map=views[id]
        local g=mod.cfg.beta_camera~=false and map and map[key] or nil
        if p.stats.stage~=key or p.stats.weapon~=id or p.stats.demo~=(g~=nil) then
            p.stats.stage=key;p.stats.weapon=id;p.stats.demo=g~=nil
            p.stats.switches=p.stats.switches+1
        end
        return g or fallback,g~=nil and g~=false
    end
end
