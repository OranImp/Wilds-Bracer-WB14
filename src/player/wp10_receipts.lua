-- Gesture and paid spiral only. The existing motion player validates carrier,
-- bank, motion and first pose before invoking on_entered. Ordinary follow-ups
-- never open a request, even when the same animation is used.
do
    local api=mod.weapon_sdk
    function mod.play_glaive(spec,options)
        local stage=spec.stage
        -- The native descending slash and our spiral share cHoldAttackSuper.
        -- Neither a free re-entry nor a paid request can replace a live clip.
        if stage=="spiral" and mod.weapons[10].driver_busy() then return false end
        local driver=stage=="spiral" and (options.manual or not options.already_active)
        if stage~="gesture" and not driver then return mod.motion_player.play(spec) end
        local p=mod.active_plugin
        if not p or p~=mod.weapons[10] or not spec.confirm_pose then return false end
        local receipt=api.request(p.id,{boost_pressed=stage=="gesture",driver_pressed=driver},stage)
        if not receipt then return false end
        local entered,finished=spec.on_entered,spec.on_finished
        spec.wb14_receipt=receipt
        if driver then
            spec.wait_for_entry=function(cat,idx,short)
                if p.wait_for_spiral(cat,idx,short) then return true end
                api.cancel(receipt)
                return false
            end
        end
        spec.on_entered=function(session)
            if not session or session~=mod.motion_player.active or session.spec~=spec
                or session.awaiting_entry or session.pose_pending then return false end
            return api.settle(receipt,stage,function(permit)
                return entered(session,permit)~=false
            end)
        end
        spec.on_finished=function(reason)
            api.cancel(receipt)
            if finished then finished(reason) end
        end
        local ok,accepted=pcall(mod.motion_player.play,spec)
        if not ok then
            if api.submit_failed(receipt) then return false end
            error(accepted)
        end
        if not accepted then api.cancel(receipt) end
        return accepted
    end
    function mod.glaive_owns_receipt(receipt,route)
        local mp=mod.motion_player
        local owner=mp.pending or mp.active
        local spec=owner and owner.spec
        return spec and spec.stage==route and spec.wb14_receipt==receipt
            and ((owner==mp.pending and os.clock()<=owner.expires) or owner.awaiting_entry==true)
    end
end
