-- L0 owns one particle session per combat binding. A hosted engine still
-- supplies its own receipt and clock. The observer SDK never gets a channel.
do
    local slots={}
    mod.stats.arm_effects={}
    local function create_channel(weapon,shared)
        -- CHECKED_EFFECT
        return fx,st
    end
    local function channel(wp,hosted)
        local id=string.format("wp%02d",wp)
        local slot=slots[id]
        if not slot then
            local fx,st=create_channel(wp,not hosted)
            slot={fx=fx,visual=st,hosted=hosted}
            slots[id]=slot
            mod.stats.arm_effects[id]=st
        end
        assert(slot.hosted==hosted,"conflicting arm receipt source")
        return slot.fx,slot.visual
    end
    function mod.arm_channel(p,profile)
        assert(p.id==string.format("wp%02d",p.wp_type) and profile==mod.bracer_profiles[p.id]
            and not profile.external and (profile.hosted or profile.dev),"unregistered bracer")
        return channel(p.wp_type,profile.hosted==true)
    end
    -- ABI for the hosted Charge Blade. This alias uses the same factory,
    -- resource verification, target selection and cleanup as new bindings.
    mod.bracer_fx,mod.stats.bracer_fx=channel(9,true)
end
