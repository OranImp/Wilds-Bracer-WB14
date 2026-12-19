-- A session belongs to one local hunter, body, handling object and weapon.
-- Switch and error paths both invalidate commands before activating a successor.
do
    local stats={swaps=0,active_wp=-1,active_name="None",generation=0}
    mod.stats.player=stats
    -- Receipts for equipment changes use the existing release gate. Keep
    -- only the last sample per weapon and WB14 command, never physical keys.
    local previous_weapon,held
    function mod.sample_handoff(boost,driver,released)
        local p=mod.active_plugin
        local sdk=mod.stats.weapon_sdk
        if previous_weapon and p and p.id~=previous_weapon and (p.wp_type==9 or p.wp_type==10) then
            if not held and (boost or driver) then
                held={from=previous_weapon,weapon=p.id,generation=stats.generation,
                    kind=boost and (driver and "both" or "boost") or "driver",
                    offered=sdk.offered,paid=sdk.paid,frames=0}
                stats.handoffs=stats.handoffs or {}
                stats.handoffs[p.id.."_"..held.kind]=held
                mod.status_dirty=true
            end
            if held then
                if released then
                    held.release_offered=sdk.offered
                    held.release_paid=sdk.paid
                    mod.status_dirty=true
                elseif boost or driver then held.frames=held.frames+1 end
            end
        end
        if released then previous_weapon=nil;held=nil end
    end
    mod.weapons={}
    mod.cache={}
    local function live(o)
        if not o or not sdk.is_managed_object then return false end
        local ok,valid=pcall(sdk.is_managed_object,o)
        return ok and valid==true
    end
    local function same(a,b)
        return live(a) and live(b) and mod.same(a,b)
    end
    mod.live=live
    -- List<T> and System.Array can shrink while a bank is being released.
    -- Check the current length at the read site, not just at loop entry.
    function mod.checked_item(list,index,length)
        if not live(list) or not mod.valid(index) or index<0 or index%1~=0 then return nil end
        local n
        if length=="get_size" then n=list:get_size()
        elseif length=="get_Length" or length=="get_Count" then n=list:call(length)
        else return nil end
        if not mod.valid(n) or n%1~=0 or index>=n or not live(list) then return nil end
        if length=="get_Count" then return list:call("get_Item",index) end
        return list:get_element(index)
    end
    -- Every Charge Blade layer request, including the original driver's
    -- non-restart paths, is routed through this same bounds check.
    function mod.checked_layer(m,slot,expected)
        if not live(m) or not mod.valid(slot) or slot<0 or slot%1~=0 then return nil end
        local ok,count=pcall(m.call,m,"getLayerCount")
        if not ok or not mod.valid(count) or count%1~=0 or slot>=count
            or (expected and count~=expected) or not live(m) then return nil end
        local layer=m:call("getLayer",slot)
        if live(m) and live(layer) then return layer end
    end
    function mod.register_weapon(p)
        assert(type(p)=="table" and type(p.wp_type)=="number" and not mod.weapons[p.wp_type])
        mod.assign_bracer(p)
        mod.weapons[p.wp_type]=p
        if p.install then
            local ok,err=pcall(p.install,mod)
            p._installed=ok and err~=false and not p.load_failed
            if not p._installed and not p.load_failed then
                mod.fail("install."..p.id,ok and "installation refused" or err)
            end
        end
    end
    local function matches(h)
        local c=mod.cache
        if not mod.active_plugin or not same(c.hunter,h) or not live(c.handling)
            or not live(c.player) or not live(c.go) or not live(c.pm) then return false end
        return h:call("get_IsMaster")==true and h:call("get_IsUserControl")==true
            and same(sdk.get_managed_singleton("app.PlayerManager"),c.pm)
            and same(h:call("get_BaseActionController"),c.action_ctrl)
            and same(c.pm:call("getMasterPlayer"),c.player) and same(c.player:call("get_Character"),h)
            and same(c.player:call("get_Object"),c.go) and c.go:call("get_Valid")==true
            and same(h:call("get_WeaponHandling"),c.handling) and h:call("get_WeaponType")==c.wp_type
    end
    function mod.player_attached(h)
        local ok,owner=pcall(matches,h)
        return ok and owner==true
    end
    function mod.input_weapon_is_current(h)
        return not stats.blocked and not stats.leaving and not stats.starting and mod.player_attached(h)
    end
    -- Native callbacks can run between the game changing equipment and our
    -- next frame. A cached plugin alone is never permission to touch a hit.
    function mod.owns_glaive(h)
        return mod.alive and mod.cfg.enabled and not stats.leaving
            and mod.cache.wp_type==10 and mod.active_plugin==mod.weapons[10]
            and not mod.boost.paused and not mod.boost.in_tent
            and mod.input_weapon_is_current(h or mod.cache.hunter)
    end
    function mod.is_weapon_drawn(h)
        h=h or mod.cache.hunter
        if not mod.input_weapon_is_current(h) then return false end
        local ok,v=pcall(h.call,h,"get_IsWeaponOn")
        return ok and v==true
    end
    function mod.current_action(h)
        h=h or mod.cache.hunter
        local ctrl=mod.cache.action_ctrl
        if not same(h,mod.cache.hunter) or not live(ctrl) or not mod.input_weapon_is_current(h) then return nil end
        local ok,act=pcall(ctrl.call,ctrl,"get_CurrentAction")
        if not ok or not live(act) or not live(ctrl) then return nil end
        local cat,idx=-1,-1
        local read,aid=pcall(ctrl.call,ctrl,"get_CurrentActionID")
        if read and aid then
            pcall(function() cat=aid._Category or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Category") or -1 end)
            pcall(function() idx=aid._Index or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Index") or -1 end)
        end
        if not live(act) or not live(ctrl) or not same(h:call("get_BaseActionController"),ctrl) then return nil end
        local name=mod.typename(act) or ""
        return act,cat,idx,name:match("([^.]+)$") or name
    end

    -- Legacy callbacks return nothing on success. An explicit refusal and
    -- an exception both prevent handing resources to a successor.
    local resources={releases=0,failures=0}
    mod.stats.resources=resources
    local function cleanup(label,fn,...)
        local ok,result=pcall(fn,...)
        if ok and result~=false then return true end
        resources.failures=resources.failures+1
        resources.last_failure={stage=label,weapon=stats.active_wp,generation=stats.generation,
            reason=ok and "refused" or "exception"}
        stats.blocked=stats.blocked or label
        stats.recovery="reload"
        mod.fail(label,ok and "cleanup refused" or result)
        return false
    end
    mod.cleanup_player=cleanup
    local function invalidate_commands(prev)
        stats.generation=stats.generation+1
        cleanup("receipt.invalidate",mod.weapon_sdk.invalidate)
        cleanup("command.invalidate",mod.command_result.invalidate)
        cleanup("damage.release",mod.damage.release)
        cleanup("input.clear",mod.input.clear)
        mod.input.last_action_addr=nil;mod.input.last_action_short=nil
        mod.input.self_request_until=0
        cleanup("dodge.clear",mod.dodge_delay.clear)
        held=nil
        if prev then
            previous_weapon=prev.id
            mod.hotkey.release_required=true
        end
    end
    function mod.teardown_active(reason,keep)
        if stats.leaving then return end
        local prev=mod.active_plugin
        stats.leaving=true
        invalidate_commands(prev)
        -- Retire commands before a hosted stop can call back into the game.
        if keep~=nil then cleanup("boost.leave",mod.boost.leave,prev,keep) end
        cleanup("fx.stop",mod.bracer_fx.release)
        cleanup("cues.stop",mod.bracer_cues.release,prev)
        cleanup("arm.release",mod.release_bracer)
        if prev then
            if prev.on_teardown then cleanup("leave."..prev.id,prev.on_teardown,mod,reason) end
            cleanup("detach."..prev.id,mod.motion_banks.detach_owner,prev.id)
        end
        mod.active_plugin=nil
        mod.bracer_report(0,nil)
        cleanup("boost.clear",mod.boost.on_weapon_clear,reason)
        cleanup("hud.clear",mod.native_hud.on_weapon_switch)
        cleanup("audio.clear",mod.boost_audio.on_weapon_switch)
        resources.releases=resources.releases+1
        resources.last_release={weapon=stats.active_wp,generation=stats.generation,
            reason=reason,complete=not stats.blocked}
        mod.status_dirty=true
        stats.active_wp=-1;stats.active_name="None"
        if stats.blocked then
            -- A failed rollback can leave native resources in an unknown state.
            -- Finish other cleanups but never retry this instance or spend its carry.
            mod.cache={}
            mod.boost.carry=nil
            stats.recovery="reload"
            if mod.weapon_host then cleanup("host.shutdown",mod.weapon_host.shutdown_all) end
        end
        stats.leaving=false
        if stats.close_requested then mod.shutdown() end
    end
    local function suspend(h,reason)
        local c=mod.cache
        local keep=same(c.hunter,h)
        if mod.active_plugin or (c.hunter and not keep) then
            mod.teardown_active(reason,keep)
        end
        mod.cache=not stats.blocked and not stats.closing and keep and {hunter=h} or {}
        return false
    end
    -- The old plugin can synchronously change equipment or lose control.
    -- A failed handoff must not consume carry in an unconfirmed successor.
    local function master(pm,p,h)
        return same(sdk.get_managed_singleton("app.PlayerManager"),pm)
            and same(pm:call("getMasterPlayer"),p) and same(p:call("get_Character"),h)
            and h:call("get_IsMaster")==true
    end
    local function requires_motion(wp)
        local p=mod.weapons[wp]
        return p and p.bracer and p.bracer.dev~=nil
    end
    local function confirm(pm,p,h,wp,handling,go,ctrl,motion,layer)
        if stats.closing or stats.close_requested or not master(pm,p,h) or h:call("get_IsUserControl")~=true
            or not same(p:call("get_Object"),go) or go:call("get_Valid")~=true
            or not same(h:call("get_BaseActionController"),ctrl) then return false end
        if requires_motion(wp) then
            local typ=sdk.typeof("via.motion.Motion")
            if not typ or not same(go:call("getComponent(System.Type)",typ),motion)
                or not same(motion:call("get_GameObject"),go)
                or not same(mod.checked_layer(motion,0),layer) then return false end
        end
        return same(h:call("get_WeaponHandling"),handling) and h:call("get_WeaponType")==wp
    end
    local function abort(pm,p,h,reason)
        stats.aborts=(stats.aborts or 0)+1
        stats.last_abort=reason
        if mod.active_plugin then mod.teardown_active(reason) end
        if stats.blocked or stats.closing then return false end
        if master(pm,p,h) then mod.cache={hunter=h}
        else mod.boost.leave(nil,false);mod.cache={} end
        return false
    end
    -- A controller can be replaced without a weapon swap. Retire only the
    -- action scope. The paid ledger, private HUD, banks and bracer stay bound.
    local function rebind_controller(plugin)
        stats.leaving=true
        invalidate_commands(plugin)
        if plugin and plugin.on_controller_change then
            cleanup("controller."..plugin.id,plugin.on_controller_change)
        end
        stats.leaving=false
        if stats.close_requested then mod.shutdown();return false end
        if stats.blocked then
            mod.teardown_active("controller_failed",false)
            return false
        end
        stats.controller_changes=(stats.controller_changes or 0)+1
        mod.status_dirty=true
        return true
    end
    local function read_player()
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        local p=live(pm) and pm:call("getMasterPlayer")
        local h=live(p) and p:call("get_Character")
        if not live(h) or h:call("get_IsMaster")~=true then return suspend(nil,"no_hunter") end
        if h:call("get_IsUserControl")~=true then return suspend(h,"control_lost") end
        local wp=h:call("get_WeaponType")
        local handling=h:call("get_WeaponHandling")
        local go=p:call("get_Object")
        local ctrl=h:call("get_BaseActionController")
        if not mod.valid(wp) or not live(handling) or not live(go) or go:call("get_Valid")~=true
            or not live(ctrl) then return suspend(h,"loading") end
        local plugin=mod.weapons[wp]
        local motion,layer,weapon
        if requires_motion(wp) then
            local typ=sdk.typeof("via.motion.Motion")
            motion=typ and go:call("getComponent(System.Type)",typ)
            if not live(motion) or not same(motion:call("get_GameObject"),go) then return suspend(h,"motion") end
            layer=mod.checked_layer(motion,0)
            if not live(layer) then return suspend(h,"layer") end
            weapon=h:call("get_Weapon")
        end
        if not same(h:call("get_BaseActionController"),ctrl)
            or not same(h:call("get_WeaponHandling"),handling) or h:call("get_WeaponType")~=wp
            or not same(p:call("get_Character"),h) or not same(p:call("get_Object"),go) then
            return suspend(h,"changed_during_read")
        end
        local c=mod.cache
        local keep=same(c.hunter,h)
        if stats.suspended_wp==wp and keep then return false end
        local changed=not keep or c.wp_type~=wp or not same(c.handling,handling) or not same(c.go,go)
            or not same(c.player,p) or not same(c.pm,pm)
            or (requires_motion(wp) and (not same(c.motion,motion) or not same(c.layer,layer)))
        if changed then
            mod.teardown_active("weapon_change",keep)
            if stats.blocked then return false end
            if not confirm(pm,p,h,wp,handling,go,ctrl,motion,layer) then
                return abort(pm,p,h,"changed_during_teardown")
            end
            stats.suspended_wp=nil;stats.recovery=nil
        elseif not same(c.action_ctrl,ctrl) then
            if not rebind_controller(mod.active_plugin) then return false end
            if not confirm(pm,p,h,wp,handling,go,ctrl,motion,layer) then
                return suspend(master(pm,p,h) and h or nil,"changed_during_rebind")
            end
        end
        mod.cache={pm=pm,player=p,hunter=h,go=go,handling=handling,wp_type=wp,action_ctrl=ctrl,
            motion=motion,layer=layer,weapon=weapon}
        if changed then
            if plugin and plugin._installed~=false then
                mod.active_plugin=plugin
                if plugin.on_activate then
                    stats.starting=true
                    local ok,err=pcall(plugin.on_activate,mod)
                    stats.starting=false
                    if stats.close_requested then mod.shutdown();return false end
                    if not ok or err==false or stats.blocked then
                        mod.fail("activate."..plugin.id,ok and "activation rejected" or err)
                        abort(pm,p,h,"activation_failed")
                        -- A complete rollback permits a verified different
                        -- weapon (or a new hunter) to resume, never a hot loop.
                        if not stats.blocked then
                            stats.suspended_wp=wp;stats.recovery="switch_weapon"
                        end
                        return false
                    end
                end
                if not confirm(pm,p,h,wp,handling,go,ctrl,motion,layer) then
                    return abort(pm,p,h,"changed_during_activation")
                end
                mod.boost.enter(plugin)
                stats.active_wp=wp;stats.active_name=plugin.name_zh or plugin.name
            end
            stats.swaps=stats.swaps+1
        end
        return mod.active_plugin~=nil
    end
    function mod.sync_player()
        if stats.blocked or stats.leaving or stats.syncing or stats.closing then return false end
        if not sdk.is_managed_object then
            if mod.active_plugin or mod.cache.hunter or mod.boost.carry~=nil then
                mod.teardown_active("no_validity_check",false)
            end
            mod.cache={}
            return false
        end
        stats.syncing=true
        local ok,res=pcall(read_player)
        stats.syncing=false
        if ok then return res end
        -- Never continue a tick using a partially populated or previous cache.
        mod.fail("read_player",res)
        suspend(nil,"read_error")
        return false
    end
end
