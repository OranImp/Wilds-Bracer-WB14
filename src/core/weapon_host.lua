-- MODULE core/weapon_host
do
local initialize=(function()
return function(mod)
    local host={mounted={},plugins={},stats={mounted=0,syncs=0,load_errors=0,errors=0,engines={}}}
    mod.weapon_host=host
    mod.stats.weapon_host=host.stats
    local fields={enabled="enabled",language="language",boost_hud="boost_hud",
        boost_scale="hud_scale",boost_x="hud_x",boost_y="hud_y",boost_key="boost_key",
        driver_key="driver_key",boost_status="boost_status",boost_focus="boost_focus",
        boost_prolonger="boost_prolonger"}
    -- Shared focus steering. The weapon supplies only a live windup session.
    -- Leave native camera/aim alone on neutral input, UI, or loss of ownership.
    function host.focus_turn(e,s,state,input)
        local p=mod.active_plugin
        if not p or p.engine~=e or not e.alive or not mod.cfg.enabled or not e.cfg.enabled
            or not input or not s or not state or state.category~=2 or e.wb14_menu()
            or mod.boost.paused or mod.boost.in_tent or e.boost.paused then return end
        local h=state.hunter
        if not h or not e.same(h,e.cache.hunter) or not e.same(h,s.hunter)
            or not e.same(s.action,state.action_object) then return end
        local x,z=e.focus_direction(input,e.boost.input_command)
        if not x or not e.same(s.handling,h:call("get_WeaponHandling")) then return end
        local ctx=h:call("get_HunterContext")
        if not ctx or ctx:call("get_IsAim")~=true
            or h:call("checkHunterContinueFlag(app.HunterDef.CONTINUE_FLAG)",84)==true then return end
        h:call("turnDirection_MotionSequence(via.vec3, System.Single)",Vector3f.new(x,0,z),180.0)
        return true
    end
    local function fault(p,op,err)
        local msg=p.id.."."..op..": "..tostring(err)
        if p.last_error~=msg then
            p.last_error=msg;host.stats.errors=host.stats.errors+1
            if mod.fail then mod.fail("weapon_host",msg) end
        end
        return false
    end
    local function value(p,key)
        if key=="boost_key" or key=="driver_key" then return mod.hotkey.get(key,p.id) end
        return mod.cfg[key]
    end
    -- The host is the only persistent owner of shared fields. The engine's
    -- own config still owns its animation, VFX, SFX and camera options.
    function host.apply(eng,id)
        local p=host.plugins[id]
        if not p or eng~=p.engine or not eng.cfg then return false end
        local changed=false
        for dst,key in pairs(fields) do
            local v=value(p,key)
            if v~=nil and eng.cfg[dst]~=v then eng.cfg[dst]=v;changed=true end
        end
        if changed then host.stats.syncs=host.stats.syncs+1 end
        return true
    end
    local function sync(p)
        local e=p.engine
        if not e then return end
        local ok,result
        if e.wb14_sync then ok,result=pcall(e.wb14_sync,mod)
        else ok,result=pcall(host.apply,e,p.id) end
        if not ok or not result then return fault(p,"sync",result) end
        local st=e.stats or {}
        local d=p.diag
        d.version=e.VERSION or "unknown";d.ready=st.ready~=false and e.alive~=false
        d.errors=st.errors or 0;d.error=st.error
        local cut=st.double_slash
        if cut then
            d.cost=cut.base_stamina;d.payments=cut.stamina_requests
            d.before=cut.stamina_before;d.after=cut.stamina_after_tick
        end
        local hit=st.boost_damage and st.boost_damage.last
        if hit and type(hit.physical)=="number" and type(hit.scaled_physical)=="number" then
            d.move=hit.move or "other";d.raw=hit.physical;d.scaled=hit.scaled_physical
        end
        local ctl=st.controller_boost
        if ctl then d.pad_attempts=ctl.attempts;d.pad_accepted=ctl.accepted end
        local b=e.boost and e.boost.state
        if b then
            d.phase=b.phase or "inactive";d.reserve=b.reserve or 0
            d.remaining=b.remaining or 0;d.duration=b.duration or 25;d.serial=b.serial or 0
            d.paused=e.boost and e.boost.paused or false
        end
        if mod.active_plugin==p then mod.boost.hosted_view=b and d or nil end
    end
    function host.native_hud_drawing()
        return mod.native_hud~=nil and mod.native_hud.is_drawing~=nil and mod.native_hud.is_drawing()==true
    end
    function host.route_gauntlet_audio(name,serial,frame)
        if mod.active_plugin and mod.active_plugin.external_hud==true then return false end
        if not (mod.boost_audio and mod.boost_audio.trigger_hosted) then return false end
        return mod.boost_audio.trigger_hosted(name,serial,frame)==true
    end
    function host.sync_all()
        for _,p in pairs(host.plugins) do sync(p) end
    end
    function host.draw_status()
        for id,d in pairs(host.stats.engines) do
            imgui.text(string.format("%s v%s | ready=%s | errors=%d | %s",id,d.version or "?",tostring(d.ready),d.errors or 0,d.phase or "-"))
            if d.cost then imgui.text(string.format("Double | base %.2f | requests %d | %s -> %s",d.cost,d.payments or 0,tostring(d.before),tostring(d.after))) end
            if d.raw then imgui.text(string.format("%s | physical %.2f -> %.2f",tostring(d.move),d.raw,d.scaled)) end
            if d.error then imgui.text(tostring(d.error)) end
        end
    end
    function host.register(spec)
        assert(type(spec.wp_type)=="number" and type(spec.engine_module)=="string")
        local p=spec
        p.hosted=true;p.uses_hosted_hud=true
        p.diag={weapon_id=p.id,ready=false}
        host.plugins[p.id]=p;host.stats.engines[p.id]=p.diag
        function p.install()
            if p.engine or p.load_failed then return end
            local previous=_G.WB14_HOST
            _G.WB14_HOST=mod
            local ok,e=pcall(require,p.engine_module)
            _G.WB14_HOST=previous
            if not ok or type(e)~="table" or not e.boost or not e.cfg or (e.wb14 and e.wb14~=mod)
                or (mod.bracer_profiles and (e.wb14~=mod or e.player_version~=mod.VERSION
                    or type(e.driver115)~="table" or type(e.driver115.key_confirm)~="function"
                    or type(e.driver115.begin_draw)~="function" or type(e.driver115.step_draw)~="function"
                    or type(e.driver115.cancel_draw)~="function" or type(e.driver115.can_settle)~="function"
                    or type(e.driver115.controller_changed)~="function"
                    or type(e.driver115.offer)~="function" or type(e.driver115.cancel_receipt)~="function"
                    or type(e.driver115.owns_receipt)~="function")) then
                if mod.bracer_profiles and ok and type(e)=="table" and e.wb14==mod then
                    if type(e.shutdown)=="function" then pcall(e.shutdown) end
                    e.alive=false
                end
                p.load_failed=true;host.stats.load_errors=host.stats.load_errors+1
                return fault(p,"load",ok and "engine version or host mismatch" or e)
            end
            p.engine=e;host.mounted[p.id]=e
            host.stats.mounted=host.stats.mounted+1
            sync(p)
        end
        function p.on_activate()
            p.install();return sync(p)
        end
        function p.on_emergency_reset()
            local e=p.engine
            if mod.active_plugin~=p or not e or not e.alive or not e.clear_player then return false end
            local ok,err=pcall(e.clear_player)
            if not ok then return fault(p,"reset",err) end
            mod.hotkey.release_required=true
            mod.status_dirty=true
            return true
        end
        function p.on_controller_change()
            local driver=p.engine and p.engine.driver115
            if driver and driver.controller_changed then driver.controller_changed() end
        end
        function p.owns_receipt(receipt,route)
            local driver=p.engine and p.engine.driver115
            return driver and driver.owns_receipt and driver.owns_receipt(receipt,route)
        end
        function p.on_teardown()
            local driver=p.engine and p.engine.driver115
            if driver and driver.controller_changed then driver.controller_changed("weapon_change")
            elseif driver and driver.cancel_draw then driver.cancel_draw("weapon_change") end
            mod.boost.hosted_view=nil
        end
        local function owned()
            local e=p.engine
            return mod.alive and mod.active_plugin==p and e and e.alive~=false
                and (not e.stats or e.stats.ready~=false) and e.boost and e.boost.state
        end
        local function checkpoint()
            local e=p.engine
            e.status_written=false;mod.status_dirty=true
            sync(p)
            if e.boost.checkpoint then
                local ok,err=pcall(e.boost.checkpoint)
                if not ok then fault(p,"checkpoint",err) end
            end
        end
        function p.fill_boost()
            local s=owned()
            if not s then return false end
            s.reserve=(p.engine.DEV or {}).boost_capacity or 300
            p.engine.boost.dirty=true;checkpoint()
            return true
        end
        function p.can_activate()
            local s=owned()
            return not not (s and mod.cfg.enabled and not mod.boost.paused and not mod.boost.in_tent and not p.engine.boost.paused and mod.boost.policy.can_pay(s,true))
        end
        function p.set_boost(enable)
            local s=owned()
            if not s or (enable and not p.can_activate()) then return false end
            if not enable and s.phase~="active" and s.phase~="ending" then return false end
            sync(p)
            local b=p.engine.boost
            local ok,res
            if enable then ok,res=pcall(b.pay,{boost_serial=s.serial},"neutral")
            else ok,res=pcall(b.deactivate,{boost_serial=s.serial}) end
            if not ok then return fault(p,"boost",res) end
            if res~=true then sync(p);return false end
            checkpoint();return true
        end
        function p.toggle_boost()
            local s=owned()
            return not not (s and p.set_boost(true))
        end
        function p.draw_menu()
            local e=p.engine
            if not e or not e.draw_menu then imgui.text("Unavailable: "..p.id);return end
            sync(p)
            local ok,err=pcall(e.draw_menu)
            if not ok then return fault(p,"menu",err) end
            local dirty=false
            for dst,key in pairs(fields) do
                local v=e.cfg[dst]
                if v~=nil and v~=value(p,key) then
                    if key=="boost_key" or key=="driver_key" then
                        if mod.hotkey.set(key,v,p.id) then dirty=true end
                    else mod.cfg[key]=v;dirty=true end
                end
            end
            if dirty then host.sync_all();mod.save_config() end
        end
        mod.register_weapon(p)
        return p
    end
    function host.shutdown_all()
        local clean=true
        for _,p in pairs(host.plugins) do
            if not p.closed and p.engine and p.engine.shutdown then
                p.closed=true
                local ok,err=pcall(p.engine.shutdown)
                if not ok or err==false then
                    clean=false
                    fault(p,"shutdown",ok and "shutdown refused" or err)
                elseif mod.bracer_profiles and p.engine.wb14==mod then
                    -- A reset may reuse the Lua cache. Never discard a module
                    -- which has been replaced by a different owner.
                    p.engine.alive=false
                    if package and package.loaded and package.loaded[p.engine_module]==p.engine then
                        package.loaded[p.engine_module]=nil
                    end
                end
            end
        end
        return clean
    end
end
end)()
initialize(mod)
end
