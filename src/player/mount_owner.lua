        -- Only a compiled, native adapter with the legacy renderer retired
        -- may borrow a stock attachment. Hosted engines use their own checks.
        if _G["WildsBracer_Wp"..p.id:sub(3)] or p.engine or p.hosted then return "external" end
        local profile=mod.bracer_profiles[p.id]
        if not (profile and profile==p.bracer and profile.dev and profile.arm=="off"
            and profile.hosted==false and p.external_gauntlet and p==mod.weapons[p.wp_type]
            and p.id==string.format("wp%02d",p.wp_type)) then return "unregistered" end
    end
