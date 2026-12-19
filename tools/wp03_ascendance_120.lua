-- MODULE weapons/wp03_ascendance_120
do
    -- The v1.20 DLL owns input, action selection, gauge, sounds and rendering.
    -- Only sample native state. Never force an action or charge the WB14 gauge.
    local p={
        id="wp03",wp_type=3,name="Ascendance Long Sword 1.20",name_zh="Ascendance v1.20",
        short_tag="Wp03",hosted=true,uses_hosted_hud=true,external_hud=true,external_gauntlet=true
    }
    local d={weapon_id=p.id,version="1.20",errors=0,ready=false,phase="inactive"}
    mod.weapon_host.stats.engines.wp03=d
    local function clear(phase)
        d.phase=phase;d.ready=false
        d.trigger=nil;d.combo=nil;d.mikiri_charge=nil;d.iai_loop=nil
        d.sheathed=nil;d.native_hold=nil;d.last_input=nil
        mod.boost.hosted_view=nil
        mod.status_dirty=true
    end
    function p.can_activate() return false end
    function p.set_boost() return false end
    function p.on_emergency_reset() return false end
    function p.on_activate() clear("waiting") end
    function p.on_teardown() clear("inactive") end

    local function read(handling,hunter)
        local state=handling:get_field("_AscendanceWp03State")
        if not state then return end
        return state:get_field("_BoostTriggerSuccess"),state:get_field("_KijinOrSlashComboLevel"),
            state:get_field("_WpOffBoostHoldSeconds"),state:get_field("_IsShortMikiriToKijinCharge"),
            state:get_field("_IsIaiLoop"),hunter:call("get_IsWeaponOn")
    end
    function p.on_tick(m,now)
        if m.active_plugin~=p or not m.alive or not m.cfg.enabled then return end
        local hunter=m.cache.hunter
        if not hunter or not m.input_weapon_is_current(hunter) then
            if d.phase~="waiting" then clear("waiting") end
            return
        end
        local ok,trig,combo,hold,mikiri,iai,drawn=pcall(read,m.cache.handling,hunter)
        if not ok or type(trig)~="boolean" or type(combo)~="number" then
            if d.phase~="state unavailable" then
                clear("state unavailable")
                if not ok then d.errors=d.errors+1 end
            end
            return
        end
        local holding=type(hold)=="number" and hold>0
        local off=drawn==false
        local edge=m.input.edge or {}
        local key=edge.driver and "driver" or edge.boost and "boost"
            or edge.pad_driver and "pad_driver" or edge.pad_boost and "pad_boost"
        if not d.ready and log and log.info then log.info("[WB14] Ascendance 1.20 native state ready") end
        if not d.ready or d.trigger~=trig or d.combo~=combo or d.sheathed~=off
            or d.native_hold~=holding or d.mikiri_charge~=mikiri or d.iai_loop~=iai then
            d.phase="native";d.ready=true;d.trigger=trig;d.combo=combo
            d.sheathed=off;d.native_hold=holding;d.mikiri_charge=mikiri;d.iai_loop=iai
            m.status_dirty=true
        end
        if key and off and not m.boost.in_tent and not m.boost.paused then
            d.last_input={slot=key,hold_seen=holding,trigger_seen=trig,iai_seen=iai==true,
                start_seq=m.input.action_seq,at=now}
            m.status_dirty=true
        end
        local sample=d.last_input
        if sample and not sample.finished then
            if now-sample.at>2.5 then
                sample.finished=true;m.status_dirty=true
                if log and log.info then
                    log.info(("[WB14] 1.20 sheathed %s hold=%s trigger=%s action=%s iai=%s"):format(
                        sample.slot,tostring(sample.hold_seen),tostring(sample.trigger_seen),
                        tostring(sample.next_action),tostring(sample.iai_seen)))
                end
            else
                sample.hold_seen=sample.hold_seen or holding
                sample.trigger_seen=sample.trigger_seen or trig
                sample.iai_seen=sample.iai_seen or iai==true
                if m.input.action_seq~=sample.start_seq and not sample.next_action then
                    local _,_,_,name=m.current_action(hunter)
                    sample.next_action=name
                end
            end
        end
    end
    mod.register_weapon(p)
end
