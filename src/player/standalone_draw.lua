-- Additional motion and Shift handling for the independent player only.
do
    -- Capture 33172. Only recognize grounded movement by BOTH action ID
    -- and class. Never promote an attack or an airborne action to idle.
    local running={[8]="cRun",[9]="cDash",[11]="cRunStop",[12]="cDashStop"}
    function mod.driver_run(cat,idx,short)
        return cat==0 and short~=nil and running[idx]==short
    end
    function mod.glaive_driver_pose(cat,idx,short)
        -- Normalize only for the Z draw controller, never global movement,
        -- attack cancel frames or the separate boost gesture.
        if mod.driver_run(cat,idx,short) then return "cRun" end
        if cat==1 and idx==16 and short=="cMoveStop" and mod.is_weapon_drawn() then return "cMove" end
        if cat==1 and idx==1 and short=="cWpMoveOn" then return "cWpOn" end
        return short
    end
    -- Shift can already be holding DASH and ATTACK_SP_B when Z adds
    -- the other two merged buttons. Only the observed sprint and its
    -- own draw may treat that Shift as movement. Raw pad stays separate.
    function mod.driver_dash(merged,pad,button)
        local slot=mod.input.pad_indices.dash
        if not mod.hotkey.down(0x10) or not mod.valid(slot) or slot<0
            or button(merged,slot)~=true or button(pad,slot)~=false then return false end
        local _,cat,idx,short=mod.current_action(mod.cache.hunter)
        if cat==0 then return mod.driver_run(cat,idx,short) and not mod.is_weapon_drawn() end
        local shield=mod.cache.wp_type==9
        local state=mod.stats[shield and "wp09_driver" or "wp10_driver"]
        if not state then return false end
        local from=state.from
        if from~="cDash" and from~="cRun" and from~="cRunStop" and from~="cDashStop"
            and not running[from] then return false end
        if cat==1 and state.state=="drawing" then
            return (idx==0 and short=="cWpOn") or (idx==1 and short=="cWpMoveOn")
        end
        -- Holding Shift through the strike must not turn another Z into
        -- a real primary attack. An independent mouse or pad still wins.
        if cat~=2 or state.state~="submitted" then return false end
        if not shield then
            local clip=mod.motion_player.active
            return clip and clip.stage=="spiral" and clip.carrier_short==short
        end
        local engine=mod.active_plugin.engine
        local session=engine.quick.session or engine.axe.session
        return session and mod.live(session.hunter) and mod.same(session.hunter,mod.cache.hunter)
    end
end
