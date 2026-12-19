-- MODULE core/input
do
local initialize=(function()
-- Hybrid native + L0 fresh-edge pre-input engine with action-token invalidation, held-key anti-leak, and chords.
return function(mod)
    local inp={
        buf=nil,
        followup=nil,
        ex_tag=nil,
        entry_held={},
        prev={},
        prev_ui_key=false,
        prev_esc_key=false,
        edge={},
        down={},
        pending_boost=nil,
        pad_indices={},
        cmd_types={},
        pad_resync=false,
        action_seq=0,
        last_action_addr=0,
        last_action_short=nil,
        self_request_until=0,
        hook_installed=false,
        listeners={},
        cc=nil,
        merged=nil,
        stats={queued=0,consumed=0,cancelled=0,expired=0,native_hits=0},
    }
    -- Only remapped PAD actions may supply the modifier. Merged PC inputs
    -- are deliberately excluded, even when they share a game action.
    -- Bit order matches the settings panel. Only sample remapped PAD actions.
    local function matches(mask,l3,r3,shoulder,lb)
        return mask and mask>0 and (mask%2==0 or l3) and (mask%4<2 or r3)
            and (mask%8<4 or shoulder) and (mask<8 or lb)
    end
    function inp.pad_chords(l3,r3,shoulder,lb,primary,secondary,weapon_id)
        local sticks=l3 and r3
        local get=mod.hotkey and mod.hotkey.pad_get or function(slot) return mod.cfg[slot] end
        weapon_id=weapon_id or (mod.active_plugin and mod.active_plugin.id)
        local bp,dp=get("pad_boost_preset",weapon_id) or 1,get("pad_driver_preset",weapon_id) or 1
        local neutral=(bp==1 and sticks) or (bp==2 and lb and l3)
            or (bp==4 and matches(get("pad_boost_mask",weapon_id),l3,r3,shoulder,lb))
        local modifier=(dp==1 and (shoulder or sticks)) or (dp==2 and sticks)
            or (dp==4 and matches(get("pad_driver_mask",weapon_id),l3,r3,shoulder,lb))
        return not not neutral,not not (modifier and primary and secondary),not not modifier
    end

    mod.input=inp
    function inp.flash_press(k,old)
        if not old or k.dodge or k.secondary or k.special_b or k.combo_sp_primary or k.combo_sp_secondary
            or k.combo_primary_secondary or k.combo_sp_all or k.combo_sp_02 then return false end
        return (k.spirit and not old.spirit and not k.primary) or (k.primary and not old.primary and not k.spirit) or false
    end
    mod.stats.input=inp.stats

    function inp.add_action_listener(fn)
        if type(fn)=="function" then
            inp.listeners[#inp.listeners+1]=fn
        end
    end

    inp.VK={
        G=0x47, Z=0x5A, X=0x58, C=0x43, V=0x56,
        BACKSPACE=0x08, SPACE=0x20, ESCAPE=0x1B,
        LMB=0x01, RMB=0x02, MMB=0x04, M4=0x05, M5=0x06,
    }

    local function key_down(vk)
        if type(vk)~="number" or not (reframework and reframework.is_key_down) then return false end
        local ok,v=pcall(function() return reframework:is_key_down(vk) end)
        return ok and v==true or false
    end

    local function menu_open()
        if reframework and reframework.is_drawing_ui then
            local ok,v=pcall(function() return reframework:is_drawing_ui() end)
            if ok then return v==true end
        end
        return false
    end

    function inp.is_ui_open()
        return menu_open() or (mod.ui and mod.ui.window_open==true) or false
    end

    local function vkey_on(stream,idx)
        if not stream or idx==nil then return false end
        local okSeal,sealed=pcall(function() return stream:get_field("_SealAll") end)
        if okSeal and sealed==true then return false end
        local okK,k=pcall(function() return stream:call("getKey",idx) end)
        if not okK or not k then return false end
        local okOn,on=pcall(function() return k:call("get_On") end)
        return okOn and on==true or false
    end

    local function sample_streams()
        local pm=sdk and sdk.get_managed_singleton and sdk.get_managed_singleton("app.PlayerManager")
        local p=pm and pm:call("getMasterPlayer")
        if not p then return nil,nil,nil end
        local okC,ctrl=pcall(function() return p:call("get_Controller") end)
        if not okC or not ctrl then return nil,nil,nil end
        local okH,holder=pcall(function() return ctrl:call("get_ControllerEntityHolder") end)
        if not okH or not holder then return nil,nil,nil end
        local okM,master=pcall(function() return holder:call("get_Master") end)
        if not okM or not master then return nil,nil,nil end
        local okCC,cc=pcall(function() return master:call("get_CommandController") end)
        if not okCC or not cc then return nil,nil,nil end
        local okV,merged=pcall(function() return cc:call("get_MergedVirtualInput") end)
        local okP,pad=pcall(function() return cc:call("get_VirtualInput") end)
        if not okP then inp.pad_resync=true end
        return okV and merged or nil, okP and pad or nil, cc
    end

    function inp.mark_self_request(ttl)
        inp.self_request_until=os.clock()+(ttl or 0.15)
    end

    function inp.begin_ex_window(tag)
        inp.ex_tag=tag
        inp.followup=nil
        inp.entry_held={
            primary=inp.down.primary==true,
            secondary=inp.down.secondary==true,
            special=inp.down.special==true,
            dodge=inp.down.dodge==true,
        }
        if mod.current_action then
            local a,_,_,sh=mod.current_action(mod.cache.hunter)
            inp.last_action_addr=mod.address and mod.address(a) or 0
            inp.last_action_short=sh
        end
    end

    function inp.clear_ex_window()
        inp.ex_tag=nil
        inp.followup=nil
        inp.entry_held={}
    end

    function inp.on_action_enter(cat,idx,short)
        inp.action_seq=inp.action_seq+1
        for _,fn in ipairs(inp.listeners) do
            pcall(fn,cat,idx,short)
        end
        -- The chord grace period can straddle a forced action. Retire the
        -- previous edge before a key-up can turn it into a fresh request.
        local p=mod.active_plugin
        if short and (inp.pending_boost or inp.buf) and p and p.interrupt_buffer
            and p.interrupt_buffer(cat,idx,short) then
            inp.pending_boost=nil;inp.buf=nil
            inp.stats.cancelled=inp.stats.cancelled+1
        end
        if os.clock()<=inp.self_request_until then return end
        inp.clear_ex_window()
        local keep=false
        if cat==0 or cat==1 or short=="cIdle" or short=="cMove" then
            keep=true
        end
        if not keep and inp.buf then
            inp.buf=nil
            inp.stats.cancelled=inp.stats.cancelled+1
        end
    end

    function inp.bind_layout()
        local t=mod.try_bind_enum
        local idx=inp.pad_indices
        idx.l3=t and t("app.PlayerKey.PAD","DASH_TOGGLE") or nil
        idx.r3=t and t("app.PlayerKey.PAD","CAMERA_LOCK_CHANGE") or nil
        idx.rb=t and t("app.PlayerKey.PAD","WEAPON_OFF") or nil
        idx.dash=t and t("app.PlayerKey.PAD","DASH") or nil
        idx.lb=t and (t("app.PlayerKey.PAD","CAMERA_RESET") or t("app.PlayerKey.PAD","ITEM_SELECT")) or nil
        idx.primary=(t and t("app.PlayerKey.PAD","ATTACK_00")) or 0
        idx.secondary=(t and t("app.PlayerKey.PAD","ATTACK_01")) or 1
        idx.special=(t and t("app.PlayerKey.PAD","ATTACK_SP")) or 2
        idx.dodge=(t and t("app.PlayerKey.PAD","DODGE")) or 7

        local ct=inp.cmd_types
        ct.primary=t and t("app.PlayerCommand.TYPE","ATTACK_00") or nil
        ct.secondary=t and t("app.PlayerCommand.TYPE","ATTACK_01") or nil
        ct.special=t and t("app.PlayerCommand.TYPE","ATTACK_SP") or nil
        ct.dodge=t and t("app.PlayerCommand.TYPE","DODGE") or nil
    end

    function inp.install()
        inp.bind_layout()
        if not inp.hook_installed and mod.try_bind_method and sdk and sdk.hook then
            local mEnter=mod.try_bind_method("app.HunterCharacter","doBaseActionEnter(ace.ACTION_ID)")
            local aidTD=sdk.find_type_definition and sdk.find_type_definition("ace.ACTION_ID")
            if mEnter then
                sdk.hook(mEnter,function(args)
                    local st=thread.get_hook_storage()
                    st.wb14_enter=nil
                    if not mod.alive or not mod.cfg.enabled then return end
                    local h=sdk.to_managed_object(args[2])
                    if not mod.input_weapon_is_current(h) then return end
                    mod.command_result.invalidate()
                    local cat,aidx=nil,nil
                    pcall(function()
                        if aidTD and sdk.get_native_field then
                            cat=sdk.get_native_field(args[3],aidTD,"_Category")
                            aidx=sdk.get_native_field(args[3],aidTD,"_Index")
                        end
                        if cat==nil and type(args[3])=="table" then
                            cat=args[3]._Category; aidx=args[3]._Index
                        end
                    end)
                    local pending=mod.motion_player and mod.motion_player.pending
                    if pending then
                        st.wb14_enter={scope=mod.command_result.scope(),plugin=mod.active_plugin,hunter=h,cat=cat,idx=aidx,pending=pending}
                    else
                        inp.on_action_enter(cat,aidx,nil)
                    end
                end,function(ret)
                    -- The game's enter routine sets the stock clip. Commit our
                    -- replacement afterwards so it cannot overwrite frame zero.
                    local st=thread.get_hook_storage()
                    local e=st.wb14_enter
                    st.wb14_enter=nil
                    if e and mod.command_result.current(e.scope,e.plugin,e.hunter) then
                        if mod.motion_player.pending==e.pending then
                            local short=nil
                            if e.cat==nil or e.idx==nil then
                                local _,_,_,cur=mod.current_action(e.hunter)
                                short=cur
                            end
                            inp.on_action_enter(e.cat,e.idx,short)
                        end
                    end
                    return ret
                end)
                inp.hook_installed=true
            end
        end
        return true
    end

    function inp.clear()
        inp.buf=nil
        inp.clear_ex_window()
        inp.prev={};inp.edge={};inp.down={}
        inp.pending_boost=nil
        inp.pad_resync=true
        inp.cc=nil; inp.merged=nil
    end

    function inp.queue(kind,ttl)
        local now=os.clock()
        inp.buf={
            kind=kind,
            time=now,
            expire=now+(ttl or mod.cfg.input_buffer or 0.35),
            seq=inp.action_seq,
        }
        inp.stats.queued=inp.stats.queued+1
    end

    function inp.peek()
        if not inp.buf then return nil end
        if os.clock()>inp.buf.expire then
            inp.buf=nil
            inp.stats.expired=inp.stats.expired+1
            return nil
        end
        return inp.buf.kind
    end

    function inp.consume(kind)
        if not inp.buf then return false end
        if os.clock()>inp.buf.expire then
            inp.buf=nil
            inp.stats.expired=inp.stats.expired+1
            return false
        end
        if kind==nil or inp.buf.kind==kind then
            inp.buf=nil
            inp.stats.consumed=inp.stats.consumed+1
            return true
        end
        return false
    end

    function inp.native_buffered(kind)
        if inp.entry_held and inp.entry_held[kind] then return false end
        local ct=inp.cmd_types and inp.cmd_types[kind]
        if inp.cc and ct~=nil then
            local ok,hit=pcall(function() return inp.cc:call("checkCommand",ct) end)
            if ok and hit==true then
                inp.stats.native_hits=inp.stats.native_hits+1
                return true
            end
        end
        local idx=inp.pad_indices and inp.pad_indices[kind]
        if inp.merged and idx~=nil and vkey_on(inp.merged,idx) then
            return true
        end
        return false
    end

    function inp.consume_followup(allowed)
        if inp.followup and os.clock()>inp.followup.expire then
            inp.followup=nil
            inp.stats.expired=inp.stats.expired+1
        end
        local allowSet={}
        for _,k in ipairs(allowed or {}) do allowSet[k]=true end
        if inp.followup and inp.followup.tag==inp.ex_tag and allowSet[inp.followup.kind] then
            local k=inp.followup.kind
            inp.followup=nil
            inp.stats.consumed=inp.stats.consumed+1
            return k
        end
        for _,k in ipairs(allowed or {}) do
            if inp.native_buffered(k) then
                inp.stats.consumed=inp.stats.consumed+1
                return k
            end
        end
        return nil
    end

    function inp.attack_down(which)
        if inp.entry_held and inp.entry_held[which] then return false end
        if which=="primary" then
            return inp.down.primary==true or inp.down.lmb==true
        elseif which=="secondary" then
            return inp.down.secondary==true or inp.down.rmb==true
        elseif which=="special" then
            return inp.down.special==true
        end
        return false
    end

    local function sync_prev(state)
        for k,v in pairs(state) do
            inp.prev[k]=v
            inp.down[k]=v
        end
    end

    function inp.update()
        local isRefMenu=menu_open()
        local isStandalone=mod.ui and mod.ui.window_open==true
        if mod.hotkey and mod.hotkey.capture and not isRefMenu and not isStandalone then
            mod.hotkey.cancel()
        end

        if mod.hotkey then
            if mod.hotkey.refresh_game_bindings then
                mod.hotkey.refresh_game_bindings(false)
            end
            if mod.hotkey.ensure_auto_ui_key then
                mod.hotkey.ensure_auto_ui_key()
            end
        end

        local uiKey=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("ui_toggle_key")) or mod.cfg.ui_toggle_key or 0x77
        local uiDown=key_down(uiKey)
        local escDown=key_down(inp.VK.ESCAPE)
        if not (mod.hotkey and mod.hotkey.capture) then
            if uiDown and not inp.prev_ui_key then
                if mod.ui and mod.ui.toggle and (not mod.ui.can_own_hotkey or mod.ui.can_own_hotkey()) then
                    mod.ui.toggle()
                    inp.buf=nil
                    inp.pending_boost=nil
                    inp.edge={}
                    isStandalone=(mod.ui.window_open==true)
                end
            elseif escDown and not inp.prev_esc_key and isStandalone then
                if mod.ui and mod.ui.close then mod.ui.close() end
                isStandalone=false
            end
        end
        inp.prev_ui_key=uiDown
        inp.prev_esc_key=escDown

        if not mod.cfg.enabled or isRefMenu or isStandalone or (mod.hotkey and mod.hotkey.capture) then
            inp.edge={}
            inp.pending_boost=nil
            return
        end

        if mod.current_action then
            local act,cat,aidx,short=mod.current_action(mod.cache.hunter)
            local addr=mod.address and mod.address(act) or 0
            if addr~=inp.last_action_addr or short~=inp.last_action_short then
                if inp.last_action_short~=nil then
                    inp.on_action_enter(cat,aidx,short)
                end
                inp.last_action_addr=addr
                inp.last_action_short=short
            end
        end

        local wpId=mod.active_plugin and mod.active_plugin.id
        local bk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("boost_key",wpId)) or mod.cfg.boost_key or inp.VK.G
        local dk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("driver_key",wpId)) or mod.cfg.driver_key or inp.VK.Z
        local rk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("reset_key",wpId)) or mod.cfg.reset_key or inp.VK.BACKSPACE

        local driverConflict=mod.hotkey and mod.hotkey.conflict and mod.hotkey.conflict("driver_key",wpId)
        local resetConflict=mod.hotkey and mod.hotkey.conflict and mod.hotkey.conflict("reset_key",wpId)

        local boost_down=key_down(bk)
        local driver_down=(mod.cfg.enable_driver_hotkey~=false) and (driverConflict==nil) and key_down(dk)
        local reset_down=(resetConflict==nil) and key_down(rk)
        local lmb_down=key_down(inp.VK.LMB)
        local rmb_down=key_down(inp.VK.RMB)
        local space_down=key_down(inp.VK.SPACE)

        local merged,pad,cc=sample_streams()
        inp.merged=merged; inp.cc=cc
        local idx=inp.pad_indices

        local pad_pri=vkey_on(pad,idx.primary)
        local pad_sec=vkey_on(pad,idx.secondary)
        local pad_sp=vkey_on(pad,idx.special)
        local pad_dg=vkey_on(pad,idx.dodge)

        local primary_down,secondary_down,special_down,dodge_down
        if merged then
            primary_down=pad_pri or vkey_on(merged,idx.primary)
            secondary_down=pad_sec or vkey_on(merged,idx.secondary)
            special_down=pad_sp or vkey_on(merged,idx.special)
            dodge_down=pad_dg or vkey_on(merged,idx.dodge)
        else
            primary_down=lmb_down or pad_pri
            secondary_down=rmb_down or pad_sec
            special_down=pad_sp
            dodge_down=space_down or pad_dg
        end

        local pad_l3=vkey_on(pad,idx.l3)
        local pad_r3=vkey_on(pad,idx.r3)
        local pad_rb=vkey_on(pad,idx.rb)
        local pad_dash=vkey_on(pad,idx.dash)
        local pad_lb=vkey_on(pad,idx.lb)

        local ok,seal=false,true
        if pad then ok,seal=pcall(pad.get_field,pad,"_SealAll") end
        if not ok or seal==true then inp.pad_resync=true end
        local pad_boost,pad_driver=inp.pad_chords(pad_l3,pad_r3,pad_rb or pad_dash,pad_lb,pad_pri,pad_sec)

        if inp.pad_resync then
            pad_boost=false;pad_driver=false
            if ok and not seal and not (pad_l3 or pad_r3 or pad_rb or pad_dash or pad_lb or pad_pri or pad_sec) then
                inp.pad_resync=false
            end
        end
        local kbm_chord=(mod.cfg.enable_driver_chord~=false) and boost_down and primary_down and secondary_down

        local cur={
            boost=boost_down,
            driver=driver_down,
            bs=reset_down,
            reset=reset_down,
            lmb=lmb_down,
            rmb=rmb_down,
            primary=primary_down,
            secondary=secondary_down,
            special=special_down,
            dodge=dodge_down,
            pad_boost=pad_boost,
            pad_driver=pad_driver,
            kbm_chord=kbm_chord,
        }

        for k,held in pairs(inp.entry_held) do
            if held and not cur[k] then
                inp.entry_held[k]=nil
            end
        end

        if mod.hotkey and mod.hotkey.release_required then
            inp.edge={}
            inp.pending_boost=nil
            if not boost_down and not driver_down and not reset_down and not pad_boost and not pad_driver then
                mod.hotkey.release_required=false
            end
            if mod.sample_handoff then mod.sample_handoff(boost_down,driver_down,not mod.hotkey.release_required) end
            sync_prev(cur)
            return
        end

        for k,v in pairs(cur) do
            inp.edge[k]=(v and not inp.prev[k])
        end

        if mod.observe_only then
            sync_prev(cur)
            return
        end
        if inp.edge.reset and mod.active_plugin and mod.active_plugin.on_emergency_reset then
            pcall(mod.active_plugin.on_emergency_reset,mod)
            inp.buf=nil
            inp.clear_ex_window()
            inp.pending_boost=nil
        end

        -- The active engine owns action windows. Do not leave a queued driver on swap.
        if mod.active_plugin and mod.active_plugin.hosted then
            inp.buf=nil;inp.pending_boost=nil;sync_prev(cur);return
        end

        -- Lane 2: Per-EX-stage follow-up pre-input (latest fresh edge wins; held entry buttons cannot leak)
        if inp.ex_tag then
            local now=os.clock()
            local ttl=mod.cfg.input_buffer or 0.35
            for _,fk in ipairs({"special","secondary","primary","dodge"}) do
                if inp.edge[fk] and not inp.entry_held[fk] then
                    inp.followup={kind=fk,tag=inp.ex_tag,expire=now+ttl,seq=inp.action_seq}
                    inp.stats.queued=inp.stats.queued+1
                end
            end
        end

        -- Cancel earlier buffered Boost/Driver intent if user inputs a competing dodge/special/attack
        if inp.buf then
            local attackCancel=(inp.edge.primary or inp.edge.secondary)
                and not kbm_chord and not pad_driver and not boost_down and not pad_boost
            if inp.edge.dodge or inp.edge.special or attackCancel then
                inp.buf=nil
                inp.stats.cancelled=inp.stats.cancelled+1
            end
        end

        -- Lane 1: Global Boost / Driver pre-input arbitration
        local driver_edge=inp.edge.driver or inp.edge.kbm_chord or inp.edge.pad_driver
        if driver_edge then
            inp.pending_boost=nil
            inp.queue("driver")
        else
            if inp.edge.pad_boost and not pad_driver then
                inp.pending_boost=nil
                inp.queue("boost")
            end

            if inp.edge.boost and not kbm_chord then
                if mod.cfg.enable_driver_chord~=false and not (primary_down and secondary_down) then
                    inp.pending_boost=os.clock()+0.06
                else
                    inp.queue("boost")
                end
            elseif inp.pending_boost then
                if not boost_down or os.clock()>=inp.pending_boost then
                    inp.pending_boost=nil
                    inp.queue("boost")
                end
            end
        end

        sync_prev(cur)
    end
end
end)()
initialize(mod)
end
