    -- A bank-less initial layer is allowed only on our own freshly verified
    -- prefab. Diagnostics, a name match or a visible provider arm never grant it.
    function api.private_motion(id,key,arm)
        local token=private
        if token and owns(token) and same(token.object,arm) and api.motion_current(id,key)
            and token==private then return PRIVATE_ARM_BANK end
    end
    -- A detached, retired, partially loaded or foreign mesh cannot supply
    -- particle joints. Hold no transform or joint across frames.
    function api.spark_target(wp)
        local p=mod.active_plugin
        if not private or not p or p.wp_type~=wp or not owns(private) then return end
        local arm,key=verified_target(p.id,true)
        if not arm or not private or not same(private.object,arm) then return end
        local tr=arm:call("get_Transform")
        for i=1,4 do
            if not live(tr,"via.Transform") or
                not live(tr:call("getJointByName(System.String)","parts_0"..i.."_HJ_VFX"),"via.Joint") then
                st.joints=i-1
                return
            end
        end
        if api.motion_current(p.id,key) and owns(private) and same(arm,private.object) then
            st.joints=4
            return arm,key
        end
    end
    -- The native pair is only a read-only guard. A receipt may bypass it
    -- once the equivalent, newly created WB14 arm has a live lease.
    function api.idle_key(wp,a,mount,arm)
        local p=mod.active_plugin
        if not private or not private.idle or not p or p.wp_type~=wp then return end
        local token=private
        -- verified_target re-reads the complete pair, including its mesh
        -- and parent, so this precheck needs only the three supplied IDs.
        local prefix=identify(a,mount,arm)
        if not prefix or token.idle:sub(1,#prefix+1)~=prefix.."/" then return end
        local target,key=verified_target(p.id,true)
        if target and token==private and same(target,token.object) and owns(token)
            and api.motion_current(p.id,key) then return key end
    end
    function api.arm_loading()
        return loading~=nil or private~=nil and not lease
    end
