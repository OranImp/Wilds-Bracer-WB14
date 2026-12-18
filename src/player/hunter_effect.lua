-- All reviewed adapters share the native HunterEffect context. Install this
-- callback once, regardless of which weapon enters the scene first.
do
    local api={}
    mod.arm_events=api
    local installed,shield
    local function before(args)
        local t=thread.get_hook_storage()
        if not t then return end
        t.wb14_fx=nil;t.wb14_cb=nil;t.wb14_gen=nil;t.wb14_wp=nil
        if not mod.alive then return end
        local p=mod.active_plugin
        if not p then return end
        local fx=mod.bracer_cues.effect(p)
        if fx then
            if fx.pending() then
                t.wb14_gen=mod.stats.player.generation
                t.wb14_wp=p.wp_type
                t.wb14_fx=fx.capture(sdk.to_managed_object(args[3]))
            end
        elseif shield and p==mod.weapons[9] and p.engine==shield.engine then
            t.wb14_cb=mod.stats.player.generation
            return shield.pre(args)
        end
    end
    local function after(ret)
        local t=thread.get_hook_storage()
        if not t then return ret end
        local token,generation=t.wb14_fx,t.wb14_cb
        local epoch,weapon=t.wb14_gen,t.wb14_wp
        t.wb14_fx=nil;t.wb14_cb=nil;t.wb14_gen=nil;t.wb14_wp=nil
        if not mod.alive or not mod.active_plugin then return ret end
        if token and epoch==mod.stats.player.generation and mod.active_plugin==mod.weapons[weapon] then
            local fx=mod.bracer_cues.effect(mod.active_plugin)
            if fx then fx.post(mod,token) end
        elseif generation and generation==mod.stats.player.generation and shield
            and mod.active_plugin==mod.weapons[9] and mod.active_plugin.engine==shield.engine then
            return shield.post(ret)
        end
        return ret
    end
    local function install()
        if installed then return end
        local m=mod.bind_method("app.cHunterEffect","update(app.HunterCharacter)")
        assert(sdk.hook(m,before,after)~=false,"HunterEffect hook rejected")
        installed=true
    end
    function api.bind_cb(engine,pre,post)
        assert(engine and engine.wb14==mod and type(pre)=="function" and type(post)=="function")
        install()
        shield={engine=engine,pre=pre,post=post}
    end
    function api.enable_shared()
        -- Cold Insect Glaive entry cannot rely on Charge Blade's flame.install.
        if api.shared then return end
        mod.bind_method("via.Transform","getJointByName(System.String)")
        for _,name in ipairs({"killAll()","getEffectNum","get_isFinished"}) do
            mod.bind_method("via.effect.script.CreatedEffectContainer",name)
        end
        install()
        api.shared=true
    end
end
