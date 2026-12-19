-- MODULE core/motion_player
do
local initialize=(function()
-- L0 smooth motion player: two-phase carrier commit, CrossFade+Smooth blend, ActionRootTransRate guard,
-- 1-frame stale-frame barrier, and Weapon constraint/interpolation guard.
return function(mod)
    local mp={
        active=nil,
        pending=nil,
        installed=false,
        crossfade=nil,
        smooth=nil,
        base_layer=0,
        req_sig="changeActionRequestWithDamageCheck(app.AppActionDef.LAYER, ace.ACTION_ID, System.Boolean)",
        stats={
            plays=0,
            deferred=0,
            blends=0,
            root_restores=0,
            stale_blocked=0,
            timeouts=0,
            weapon_guards=0,
            carrier_requests=0,
            carrier_commits=0,
        },
    }
    mod.motion_player=mp
    mod.stats.motion_player=mp.stats

    local BLEND_SIG="changeMotion(System.UInt32, System.UInt32, System.Single, System.Single, via.motion.InterpolationMode, via.motion.InterpolationCurve)"
    local CHANGE_SIG="changeMotion(System.UInt32, System.UInt32, System.Single)"
    local ROOT_SET_SIG="set_ActionRootTransRate(via.vec3)"

    local function make_vec3(x,y,z)
        if Vector3f and Vector3f.new then
            local ok,v=pcall(Vector3f.new,x,y,z)
            if ok and v~=nil then return v end
        end
        return {x=x,y=y,z=z}
    end

    local function read_vec3(v)
        if not v then return nil end
        local ok,x,y,z=pcall(function() return v.x,v.y,v.z end)
        if ok and mod.valid(x) and mod.valid(y) and mod.valid(z) then
            return {x=x,y=y,z=z}
        end
        return nil
    end

    local function same_vec3(a,b)
        if not a or not b then return false end
        return (math.abs(a.x-b.x)+math.abs(a.y-b.y)+math.abs(a.z-b.z))<1e-4
    end

    local function apply_motion(layer,bank,mot,startFrame,blendFrames)
        if not layer then return false end
        if mod.live and not mod.live(layer) then return false end
        local sf=(startFrame or 0.0)+0.0
        local bf=blendFrames and (blendFrames+0.0) or 0.0
        if bf>0 and mp.crossfade~=nil and mp.smooth~=nil then
            local okB,result=pcall(function()
                return layer:call(BLEND_SIG,bank,mot,sf,bf,mp.crossfade,mp.smooth)
            end)
            if okB and result~=false then
                mp.stats.blends=mp.stats.blends+1
                return true
            end
            if okB and mod.bracer_profiles then return false end
        end
        local okC,result=pcall(function() return layer:call(CHANGE_SIG,bank,mot,sf) end)
        if not okC then
            okC,result=pcall(function() return layer:call("changeMotion",bank,mot,sf) end)
        end
        return okC and result~=false
    end

    local function normalize_root(hunter,rate,session)
        if not hunter or not session then return end
        local okG,cur=pcall(function() return hunter:call("get_ActionRootTransRate") end)
        local before=okG and read_vec3(cur) or nil
        if not before then return end
        local r=rate or {1.0,1.0,1.0}
        local rx,ry,rz=r[1] or r.x or 1.0, r[2] or r.y or 1.0, r[3] or r.z or 1.0
        local applied={x=rx,y=ry,z=rz}
        local okS=pcall(function() hunter:call(ROOT_SET_SIG,make_vec3(rx,ry,rz)) end)
        if okS then
            session.root_before=before
            session.root_applied=applied
        end
    end

    local function restore_root(session)
        if not (session and session.root_before and session.root_applied) then return end
        local hunter=session.hunter or mod.cache.hunter
        if not hunter or (mod.live and not mod.live(hunter)) then return end
        local okG,cur=pcall(function() return hunter:call("get_ActionRootTransRate") end)
        local curVec=okG and read_vec3(cur) or nil
        if curVec and same_vec3(curVec,session.root_applied) then
            local b=session.root_before
            local okR=pcall(function() hunter:call(ROOT_SET_SIG,make_vec3(b.x,b.y,b.z)) end)
            if okR then
                mp.stats.root_restores=mp.stats.root_restores+1
            end
        end
        session.root_applied=nil
    end

    local function stop_weapon_interp()
        local w=mod.cache.weapon
        if not w or (mod.live and not mod.live(w)) then return end
        if mod.owns_glaive and not mod.owns_glaive() then return end
        pcall(function() w:call("forceStopHandToOffInterpolation") end)
    end

    function mp.request_action(cat,idx)
        local h=mod.cache.hunter
        if not (h and cat~=nil and idx~=nil) then return false end
        if mod.bracer_profiles and (not mod.input_weapon_is_current(h) or mod.boost.paused or mod.boost.in_tent
            or mod.active_plugin~=mod.weapons[10] or not mod.cfg.enabled) then return false end
        local aidTD=sdk and sdk.find_type_definition and sdk.find_type_definition("ace.ACTION_ID")
        local ok=false
        if aidTD and ValueType and ValueType.new then
            ok=pcall(function()
                local aid=ValueType.new(aidTD)
                if aid.set_field then
                    aid:set_field("_Category",cat)
                    aid:set_field("_Index",idx)
                elseif sdk.set_native_field then
                    sdk.set_native_field(aid,aidTD,"_Category",cat)
                    sdk.set_native_field(aid,aidTD,"_Index",idx)
                end
                local called=false
                local okR,res=pcall(function() return h:call(mp.req_sig,mp.base_layer or 0,aid,false) end)
                if okR and res~=false then
                    called=true
                elseif not mod.bracer_profiles then
                    local okR2,res2=pcall(function() return h:call("changeActionRequest",mp.base_layer or 0,aid,false) end)
                    called=okR2 and res2~=false
                end
                assert(called,"action request failed")
            end)
        end
        if not ok and mod.cache.action_ctrl and not mod.bracer_profiles then
            ok=pcall(function() mod.cache.action_ctrl:call("changeActionRequest",cat,idx) end)
        end
        return ok==true
    end

    function mp.commit(spec)
        local layer=mod.cache.layer
        local hunter=mod.cache.hunter
        if not (spec and layer and hunter) then return false end
        if mod.owns_glaive and (not mod.owns_glaive(hunter) or not mod.live(layer)) then return false end
        if spec.can_enter and not spec.can_enter() then return false end
        local prevBank=layer:call("get_MotionBankID")
        local prevMot=layer:call("get_MotionID")
        local ok=apply_motion(layer,spec.bank_id,spec.mot_id,spec.start_frame or 0.0,spec.blend_in or 5.0)
        if not ok then return false end
        if mod.owns_glaive and (not mod.owns_glaive(hunter) or not mod.live(layer)) then return false end

        local _,_,_,curShort=mod.current_action(hunter)
        local session={
            spec=spec,
            hunter=hunter,
            bank_id=spec.bank_id,
            mot_id=spec.mot_id,
            end_frame=spec.end_frame or 120.0,
            stage=spec.stage,
            start_frame=spec.start_frame or 0.0,
            blend_out=spec.blend_out or 5.0,
            prev_bank=prevBank,
            prev_mot=prevMot,
            pose_pending=true,
            commit_clock=os.clock(),
            wait_ticks=0,
            carrier_short=curShort,
            lock_weapon_constraint=spec.lock_weapon_constraint==true,
        }
        normalize_root(hunter,spec.root_rate,session)
        if session.lock_weapon_constraint then
            stop_weapon_interp()
        end

        mp.active=session
        mp.stats.plays=mp.stats.plays+1
        mp.stats.carrier_commits=(mp.stats.carrier_commits or 0)+1
        if mod.input then
            mod.input.last_action_short=curShort
            local a=mod.current_action(hunter)
            mod.input.last_action_addr=mod.address and mod.address(a) or 0
        end
        if spec.ex_window and mod.input and mod.input.begin_ex_window then
            mod.input.begin_ex_window(spec.ex_window)
        end
        if spec.confirm_pose then
            session.awaiting_entry=true
        elseif spec.on_entered then
            pcall(spec.on_entered,session)
        end
        return true
    end

    function mp.commit_pending()
        local p=mp.pending
        mp.pending=nil
        if not p then return false end
        if os.clock()>p.expires then
            mp.stats.timeouts=mp.stats.timeouts+1
            return false
        end
        if mod.owns_glaive and not mod.owns_glaive(p.hunter) then return false end
        if not mod.same(p.hunter,mod.cache.hunter) then return false end
        return mp.commit(p.spec)
    end

    function mp.play(spec)
        if not spec then return false end
        local hunter=mod.cache.hunter
        local layer=mod.cache.layer
        if not (hunter and layer) then return false end

        -- Chain cleanly from an active clip without snapping back to idle first
        if mp.active then
            local old=mp.active
            restore_root(old)
            mp.active=nil
            if old.spec.on_finished then pcall(old.spec.on_finished,"chain") end
        end
        mp.pending=nil

        if spec.carrier then
            local c=spec.carrier
            if mod.input and mod.input.mark_self_request then
                mod.input.mark_self_request(0.25)
            end
            mp.pending={
                hunter=hunter,
                spec=spec,
                target_cat=c.cat,
                target_idx=c.idx,
                target_short=c.short,
                expires=os.clock()+0.25,
            }
            local _,_,_,curShort=mod.current_action(hunter)
            local wasSame=(curShort==c.short)
            if not wasSame or spec.reenter then
                local accepted=mp.request_action(c.cat,c.idx)
                mp.stats.carrier_requests=(mp.stats.carrier_requests or 0)+1
                if mod.bracer_profiles and not accepted then
                    mp.pending=nil
                    return false
                end
                -- The native enter hook can commit during request_action.
                if not mp.pending then return mp.active~=nil and mp.active.spec==spec end
                _,_,_,curShort=mod.current_action(hunter)
            end
            if curShort==c.short and not (wasSame and spec.reenter) then
                return mp.commit_pending()
            end
            mp.stats.deferred=mp.stats.deferred+1
            return true
        end

        return mp.commit(spec)
    end

    function mp.sample_frame()
        local s=mp.active
        local layer=mod.cache.layer
        if not (s and layer) then return nil,false end
        if mod.live and (not mod.live(layer) or not mod.input_weapon_is_current(s.hunter)) then return nil,false end
        local bid=layer:call("get_MotionBankID")
        local mid=layer:call("get_MotionID")
        if bid~=s.bank_id or mid~=s.mot_id then
            if s.pose_pending and (s.wait_ticks or 0)<2 then
                local _,_,_,curShort=mod.current_action(mod.cache.hunter)
                if curShort==s.carrier_short then
                    s.wait_ticks=(s.wait_ticks or 0)+1
                    apply_motion(layer,s.bank_id,s.mot_id,s.start_frame,s.spec.blend_in or 5.0)
                    return s.start_frame,false
                end
            end
            return nil,false
        end
        local f=layer:call("get_Frame")
        if s.awaiting_entry and (not mod.valid(f) or f<0) then return nil,false end
        f=f or 0.0
        if s.pose_pending then
            if f>(s.start_frame+12.0) and s.wait_ticks<2 then
                s.wait_ticks=s.wait_ticks+1
                mp.stats.stale_blocked=mp.stats.stale_blocked+1
                return s.start_frame,false
            end
            if os.clock()<=s.commit_clock then
                return s.start_frame,false
            end
            s.pose_pending=false
        end
        if s.awaiting_entry then
            local _,_,_,short=mod.current_action(s.hunter)
            if short~=s.carrier_short or f>s.start_frame+12 or not s.spec.can_enter() then return nil,false end
            s.awaiting_entry=nil
            local ok,paid=pcall(s.spec.on_entered,s)
            if not ok then mod.fail("wp10.entry",paid) end
            if not ok or paid==false then return nil,false end
        end
        return f,true
    end

    function mp.stop(reason,blendOut)
        local s=mp.active
        mp.active=nil
        mp.pending=nil
        if s then
            restore_root(s)
            local layer=mod.cache.layer
            if mod.owns_glaive and (not mod.owns_glaive(s.hunter) or not mod.live(layer)) then blendOut=false end
            if blendOut and s.spec.exit_to_idle and layer and
                layer:call("get_MotionBankID")==s.bank_id and layer:call("get_MotionID")==s.mot_id then
                -- Never rewind the underlying attack to frame 0 on completion.
                if reason=="completed" and mod.same(s.hunter,mod.cache.hunter) then
                    local _,_,_,short=mod.current_action(s.hunter)
                    if short==s.carrier_short then
                        local idle=s.spec.exit_to_idle
                        mp.request_action(idle.cat,idle.idx)
                    end
                end
            elseif blendOut and layer and s.prev_bank and s.prev_bank~=s.bank_id then
                local bid=layer:call("get_MotionBankID")
                local mid=layer:call("get_MotionID")
                if bid==s.bank_id and mid==s.mot_id then
                    apply_motion(layer,s.prev_bank,s.prev_mot or 0,0.0,s.blend_out or 5.0)
                end
            end
            if s.lock_weapon_constraint then
                stop_weapon_interp()
            end
        end
        if mod.input and mod.input.clear_ex_window then
            mod.input.clear_ex_window()
        end
        if s and s.spec and s.spec.on_finished then
            pcall(s.spec.on_finished,reason or "stop")
        end
    end

    function mp.handoff_carrier(cat,idx,short)
        mp.stop("handoff",false)
        if mod.input and mod.input.mark_self_request then
            mod.input.mark_self_request(0.25)
        end
        return mp.request_action(cat,idx)
    end

    -- Native entry notifications and frame polling can arrive in either
    -- order. Retire an interrupted, unpaid request on the first observation.
    local function observe_pending(p,cat,idx,short)
        local known=cat~=nil and idx~=nil and cat>=0 and idx>=0
        if (known and cat==p.target_cat and idx==p.target_idx)
            or (short and short==p.target_short and (not known or not p.spec.wait_for_entry)) then
            mp.commit_pending()
            return true
        end
        if p.spec.wait_for_entry then
            if not short then
                local _,c,i,name=mod.current_action(p.hunter)
                if not known or (c==cat and i==idx) then short=name end
            end
            if mp.pending==p and (known or short) and not p.spec.wait_for_entry(cat,idx,short) then
                mp.pending=nil
            end
        end
    end

    function mp.on_action_enter(cat,idx,short)
        local p=mp.pending
        if p and observe_pending(p,cat,idx,short) then return end
        if mp.active then
            local selfUntil=(mod.input and mod.input.self_request_until) or 0
            if os.clock()>selfUntil then
                mp.stop("interrupted",false)
            end
        end
    end

    function mp.step()
        if mod.bracer_profiles and (not mod.cfg.enabled or mod.boost.paused or mod.boost.in_tent) then
            if mp.pending or (mp.active and (mp.active.awaiting_entry or not mod.cfg.enabled)) then
                mp.stop("interrupted",false)
            end
            return
        end
        local p=mp.pending
        if p then
            local _,cat,idx,short=mod.current_action(mod.cache.hunter)
            observe_pending(p,cat,idx,short)
            if mp.pending==p and os.clock()>p.expires then
                mp.pending=nil
                mp.stats.timeouts=mp.stats.timeouts+1
            end
        end
        if mp.active then
            local f,ready=mp.sample_frame()
            if f==nil then
                mp.stop("carrier_exit",false)
            elseif ready and f>=(mp.active.end_frame-1.5) then
                mp.stop("completed",true)
            end
        end
    end

    function mp.stage()
        if mp.active then return mp.active.stage end
        if mp.pending and mp.pending.spec then return mp.pending.spec.stage end
        return nil
    end

    function mp.install()
        if mp.installed then return true end
        mp.crossfade=mod.try_bind_enum and mod.try_bind_enum("via.motion.InterpolationMode","CrossFade") or nil
        mp.smooth=mod.try_bind_enum and mod.try_bind_enum("via.motion.InterpolationCurve","Smooth") or nil
        mp.base_layer=(mod.try_bind_enum and mod.try_bind_enum("app.AppActionDef.LAYER","BASE")) or 0
        if mod.input and mod.input.add_action_listener then
            mod.input.add_action_listener(mp.on_action_enter)
        end
        if mod.try_bind_method and sdk and sdk.hook then
            for _,mname in ipairs({"doWeaponVisualTrack","constraint(System.Boolean)"}) do
                local m=mod.try_bind_method("app.Weapon",mname)
                if m then
                    sdk.hook(m,function(args)
                        if not (mod.alive and mod.cfg.enabled) then return end
                        if not (mp.active and mp.active.lock_weapon_constraint) then return end
                        local w=sdk.to_managed_object(args[2])
                        if mod.owns_glaive then
                            if not mod.owns_glaive() or not mod.live(w) or not mod.live(mod.cache.weapon) then return end
                            local h=mod.cache.hunter
                            local ok,current=pcall(h.call,h,"get_Weapon")
                            if not ok or not mod.live(current) or not mod.same(w,current) then return end
                        end
                        if mod.cache.weapon and mod.same(w,mod.cache.weapon) then
                            mp.stats.weapon_guards=mp.stats.weapon_guards+1
                            if sdk.PreHookResult and sdk.PreHookResult.SKIP_ORIGINAL then
                                return sdk.PreHookResult.SKIP_ORIGINAL
                            end
                        end
                    end,function(ret) return ret end)
                end
            end
        end
        mp.installed=true
        return true
    end
end
end)()
initialize(mod)
end
