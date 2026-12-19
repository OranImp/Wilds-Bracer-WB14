-- The Charge Blade Z key spans two actions. Only the original sword / axe
-- entry may charge a stock. Never call begin_neutral or pay from this adapter.
do
    local d=mod.driver115
    local host=mod.wb14
    local st={requests=0,submitted=0,cancelled=0}
    host.stats.wp09_driver=st
    local request="changeActionRequest(app.AppActionDef.LAYER, ace.ACTION_ID, System.Boolean)"
    local function report(state)
        st.state=state
        host.status_dirty=true
    end
    function d.cancel_draw(reason)
        if not d.drawing then return end
        if reason=="action_changed" or reason=="unconfirmed_draw" then
            local s=boost.current_state
            st.draw_exit=s and s.action
            st.draw_exit_generation=d.drawing.generation
            st.draw_exit_serial=d.drawing.serial
        end
        d.drawing=nil
        st.cancelled=st.cancelled+1
        report(reason)
    end
    -- Cancel unconfirmed actions from the old controller. Neither the paid
    -- boost ledger nor the phial and energy state belongs to the controller.
    function d.controller_changed(reason)
        reason=reason or "controller_changed"
        d.cancel_draw(reason)
        boost.intent=nil;boost.key_pending=nil;boost.key_claim=nil
        boost.action_pending=nil;boost.late_action=nil;boost.current_state=nil
        boost.input_command=nil;boost.disarmed=true;boost.pad_resync=true
        if boost.pad_chord then boost.pad_chord.reset() end
        quick.pending=nil;quick.input=nil;quick.candidate=nil;quick.intent=nil
        axe.pending=nil;axe.input=nil;axe.candidate=nil;axe.intent=nil
        if boost.neutral then boost.finish_neutral(reason) end
        mod.hotkey.release_required=true
    end
    function d.bound()
        return mod.alive and host.alive and host.cache.wp_type==9
            and host.active_plugin and host.active_plugin==host.weapons[9] and host.active_plugin.engine==mod
            and host.input_weapon_is_current(mod.cache.hunter)
    end
    local function owner(h)
        return cfg.enabled and host.cfg.enabled and d.bound() and host.live(h)
            and host.same(h,mod.cache.hunter) and not host.boost.in_tent
            and not host.boost.paused and not boost.paused and not mod.wb14_menu()
    end
    function d.can_settle(ticket)
        if not d.bound()
            or (ticket.wb14_generation and ticket.wb14_generation~=host.stats.player.generation) then return false end
        if not ticket.driver_generation then return true end
        return ticket.driver_generation==host.stats.player.generation and owner(mod.cache.hunter)
            and not boost.area_blocked(mod.cache.hunter,false)
    end
    local function ready(mode)
        if mode==nil then return false end
        return (mode==api.sword_mode and cfg.sword_boost and stats.sword_boost.ready and not quick.disabled)
            or (mode==api.axe_mode and cfg.axe_boost and stats.axe_boost.ready and not axe.disabled)
    end
    -- A native action can change between the state sample and the input
    -- callback. Match the live controller, action and ID before both requests.
    -- No game objects are retained by the draw record.
    local function current(h,s)
        if not host.live(s.hunter) or not host.same(h,s.hunter) or not host.live(s.action_object) then return false end
        local ctrl=h:call("get_BaseActionController")
        if not host.live(ctrl) then return false end
        local a=ctrl:call("get_CurrentAction")
        if not host.live(a) or not host.same(a,s.action_object) then return false end
        local id=ctrl:call("get_CurrentActionID")
        return id and sdk.get_native_field(id,api.action_id,"_Category")==s.category
            and sdk.get_native_field(id,api.action_id,"_Index")==s.index
    end
    local function pose_matches(h,s)
        local ok,matches=pcall(current,h,s)
        return ok and matches==true
    end
    -- A native request can outlive the draw. Once the hunter has entered a
    -- different action, a delayed sword/axe entry must not spend that Z.
    function d.check_entry(s)
        local lane=quick.pending and quick or axe
        local ticket=lane.pending
        if not (ticket and ticket.driver_restart and ticket.wb14_receipt and s) then return end
        if s.category==ticket.wb14_from_cat and s.index==ticket.wb14_from_idx then return end
        local target=lane==quick and api.quick_attack_index or api.axe_attack_index
        if s.category==2 and s.index==target then return end
        if (s.category==1 or s.category==2) and boost.neutral_state(s) then return end
        if s.category==1 and type(s.action)=="string" then
            local name=s.action:match("([^.]+)$")
            if (s.index==0 and name=="cWpOn") or (s.index==1 and name=="cWpMoveOn") then return end
        end
        if not pose_matches(mod.cache.hunter,s) or lane.pending~=ticket then return end
        lane.pending=nil
        d.cancel_receipt(ticket)
        st.entry_cancelled=(st.entry_cancelled or 0)+1
        st.interrupt_action=s.action
        st.interrupt_generation=ticket.wb14_generation
        st.interrupt_serial=ticket.boost_serial
        report("entry_interrupted")
    end
    local function attack_busy()
        return quick.pending or quick.session or axe.pending or axe.session or axe.counter
            or sword.spin or boost.neutral or mod.full_release.session
    end
    -- The physical down state is sampled even when this edge is discarded.
    -- Do not replace the first ticket, queue across recovery or block G.
    function d.busy()
        return d.drawing or d.requesting or attack_busy()
            or (boost.key_pending and boost.key_pending.driver_stowed)
            or (boost.intent and boost.intent.single and os.clock()<=boost.intent.expires)
    end
    -- Drop a rejected single-key attempt at the time of the press. It must
    -- not survive a recharge or a change of enabled techniques.
    function d.can_queue(mode)
        return boost.available() and ready(mode)
    end
    -- Three voluntary stock transitions observed after a rejected Z on
    -- Build 26623353. Do not suppress a different attack, forced reaction,
    -- our own carrier or a real manual follow-up.
    local branches={
        [5]={name="cSwordDoubleSlash",motion=366,target=7},
        [7]={name="cSwordShieldAttack",motion=368,target=35},
        [36]={name="cAxeDischargeSlash",motion=517,target=38},
    }
    function d.blocks_fallback(category,index,storage)
        local s=boost.current_state
        local path=s and branches[s.index]
        if not path or category~=2 or index~=path.target or s.category~=2
            or s.bank~=20 or s.motion~=path.motion or type(s.action)~="string"
            or s.action:match("([^.]+)$")~=path.name then return end
        local h=mod.cache.hunter
        if not owner(h) or not host.driver_input.matches() or not pose_matches(h,s)
            or not d.bound() or boost.current_state~=s then return end
        if boost.intent and boost.intent.single then boost.intent=nil end
        local trace=host.stats.driver_input
        trace.branches=trace.branches+1
        trace.last_branch=index
        storage.cb_boost_request_result=false
        return sdk.PreHookResult.SKIP_ORIGINAL
    end
    local function eligible(h,w,s)
        return s and not s.no_draw and owner(h) and host.live(w) and host.same(w,host.cache.handling)
            and host.cfg.enable_driver_hotkey~=false and not mod.hotkey.driver_conflict()
            and (not mod.input_compat or mod.input_compat.driver_map~=nil)
            and (ready(api.sword_mode) or ready(api.axe_mode))
            and boost.ready and boost.initialized and boost.available()
            and (boost.state.phase=="inactive" or boost.can_start())
            and not attack_busy()
            and not boost.area_blocked(h,s.category==0)
            and not mod.dismount_input.current(h)
    end
    function d.begin_draw(h,w,s,now)
        if d.drawing or not eligible(h,w,s) or s.category~=0 or not boost.neutral_state(s)
            or h:call("get_IsWeaponOn")~=false or not api.action_id or not api.base_layer
            or not pose_matches(h,s) then
            report("unavailable");return
        end
        -- Observed wp09 from local idle: cWpOn (1,0), then drawn idle (1,14).
        -- Use the verified non-forced base-layer API. Do not synthesize keys.
        local id=ValueType.new(api.action_id)
        id:set_field("_Category",1);id:set_field("_Index",0)
        local r={generation=host.stats.player.generation,serial=boost.state.serial,
            phase=boost.state.phase,start=now,key=cfg.driver_key}
        d.drawing=r
        st.requests=st.requests+1
        st.from=s.index;st.mode=nil;st.route=nil
        report("drawing")
        d.requesting=true
        local ok,accepted=pcall(h.call,h,request,api.base_layer,id,false)
        d.requesting=false
        if d.drawing==r and (not ok or accepted~=true) then d.cancel_draw("draw_rejected") end
    end

    function d.step_draw(h,w,s,now,sample,conflict)
        local r=d.drawing
        if not r then return end
        if conflict or cfg.driver_key~=r.key or now<r.start or now-r.start>2.5 or r.serial~=boost.state.serial
            or r.phase~=boost.state.phase or r.generation~=host.stats.player.generation
            or not eligible(h,w,s) then
            d.cancel_draw("interrupted");return
        end
        if sample then return end
        if not r.entered and now-r.start>.35 then d.cancel_draw("unconfirmed_draw");return end
        if s.category==1 and s.index==0 and type(s.action)=="string"
            and s.action:match("([^.]+)$")=="cWpOn" and s.bank==20 and s.motion==1 then
            r.entered=true;return
        end
        if not r.entered then
            if s.category~=0 or not boost.neutral_state(s) then
                d.cancel_draw("unconfirmed_draw")
            end
            return
        end
        if not boost.neutral_state(s) or (s.category~=1 and not boost.is_idle(s)) then
            d.cancel_draw("action_changed");return
        end
        -- The animation layer and the drawn flag can update on adjacent
        -- frames. Wait only in a verified neutral state, never across attacks.
        if r.waiting and now-r.waiting>.1 then d.cancel_draw("draw_not_ready");return end
        if h:call("get_IsWeaponOn")~=true then
            r.waiting=r.waiting or now
            return
        end
        local mode=w:call("get_Mode")
        if not ready(mode) then d.cancel_draw("mode");return end
        -- Drop the pending record before requesting the attack. Its native
        -- callback can execute synchronously. A rejection is never retried.
        d.drawing=nil
        boost.input_serial=(boost.input_serial or 0)+1
        local b={hunter=h,handling=w,mode=mode,serial=boost.input_serial,controller=false,
            single=true,driver_serial=r.serial,driver_generation=r.generation,time=now,
            expires=now+DEV.boost_input_buffer_seconds,category=s.category,index=s.index}
        st.mode=mode;st.route=mode==api.sword_mode and "sword" or "axe"
        if owner(h) and pose_matches(h,s) and boost.perform(b) then
            st.submitted=st.submitted+1;report("submitted")
        else
            st.cancelled=st.cancelled+1;report("attack_rejected")
        end
    end
end
