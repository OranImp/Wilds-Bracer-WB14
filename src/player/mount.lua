    -- Player-only extension inside the checked model adapter. Return a fresh
    -- reference on demand, never put an engine handle into the animation state.
    function api.yielded(id)
        return mod.cfg["yield_"..id]==true
    end
    function api.has_provider(p,audio)
        return blocked or owner(p,false,audio)~=nil
    end
    function api.motion_current(id,key)
        local p=mod.active_plugin
        return lease and lease.key==key and not restoring and not blocked
            and p and p.id==id and authorized(lease,p,true)
    end
    local function verified_target(id,allow_visible)
        local p,auth=mod.active_plugin,lease
        if not auth or restoring or blocked or owner(p) or p.id~=id or not authorized(auth,p,true) then return end
        if not (mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model) then return end
        if not (auth.Enabled or auth.DrawSelf or auth.DrawDefault or allow_visible) then return end
        local b=resolve(false,auth.wp)
        if not b or b.key~=auth.key or not authorized(auth,p,true) then return end
        for _,f in ipairs(flags) do if b.values[f[2]]==false then return end end
        return b.object,b.key
    end
    function api.motion_target(id,switched)
        -- An already visible model never grants implicit animation control.
        return verified_target(id,switched)
    end
    function api.forearm_key(arm,weapon)
        -- Read only. A known stock attachment can be visible before activation.
        -- Effects go on the hunter, never on the object or the slinger.
        local p=mod.active_plugin
        if not p or p.wp_type~=(weapon or 10) or p.bracer.effect~="shared" then return end
        local target,key=verified_target(p.id,true)
        if target and same(target,arm) and api.motion_current(p.id,key) then return key end
    end
