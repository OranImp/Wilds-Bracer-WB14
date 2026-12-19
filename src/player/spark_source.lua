        local joint=arm
        local target=body
        local model=mod.bracer_model
        if s.arm_mode~="forearm" and model.spark_target and (mode=="provider" or mode=="standalone") then
            local obj,key=model.spark_target(weapon)
            if obj and key and valid(obj,"via.GameObject") then
                target=obj;attachment=key;joint="parts_02_HJ_VFX"
                st.mount="gauntlet";s.arm_mode="gauntlet"
            elseif s.arm_mode=="gauntlet" then
                return nil,"lost_arm"
            elseif model.arm_loading() and os.clock()-s.start<.32 then
                return nil,"model_pending"
            end
        end
        if target==body then s.arm_mode="forearm" end
