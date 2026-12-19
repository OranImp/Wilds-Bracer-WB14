        local mode=mod.bracer_source()
        local attachment="forearm"
        local owner
        if mode=="standalone" then
            -- Same local hunter, status, transform and OEM provider must be
            -- present again at dispatch. Only the model owner can supply joints.
            local status_id=id(status)
            if not status_id or mod.bracer_model.has_provider(mod.active_plugin) then
                return nil,"foreign_owner"
            end
            owner="local:"..status_id..":"..mod.stats.player.generation
        elseif mode=="provider" then
            -- NATIVE_OWNER_CHECKS
            owner=id(a)
            if not owner then return nil,"native_owner" end
        else
            return nil,"unknown_owner"
        end
