-- Optional 1.20 integration. A missing hunter instance is never proof that
-- the provider is absent. Probe definitions before registering its adapter.
do
    local function detect()
        if sdk.find_type_definition("app.AscendanceLongSword.cHunterBoostAbility") then return "provider" end
        local status=sdk.find_type_definition("app.cHunterStatus")
        if status and not status:get_field("_AscendanceBoostAbility") then return "standalone" end
        return "unknown"
    end
    local function probe()
        local ok,mode=pcall(detect)
        return ok and mode or "unknown"
    end
    local initial=probe()
    local st={mode=initial,adapter=initial=="provider",resources="w14"}
    mod.stats.l0=st
    -- A changed provider requires a clean reload. Never reinterpret a bad
    -- provider, ambiguous metadata or a revoked lease as a bare forearm.
    function mod.bracer_source()
        if st.mode~="unknown" and probe()~=initial then
            st.mode="unknown"
            mod.status_dirty=true
        end
        return st.mode
    end
end
