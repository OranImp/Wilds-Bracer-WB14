    -- The saved key remains yield_wpNN for 2.x compatibility. The visible
    -- control is positive. Never change another weapon or override a claim.
    local function set_arm(p,show)
        if not p or p~=mod.active_plugin or p.external_hud or p~=mod.weapons[p.wp_type]
            or not mod.cfg.gauntlet_model or sources[p.id]==nil then return end
        local key="yield_"..p.id
        local previous=mod.cfg[key]
        mod.cfg[key]=not show
        if not mod.save_config() then
            mod.cfg[key]=previous
            state.save_error=p.id
            return
        end
        state.save_error=nil
        mod.status_dirty=true
    end
    local function arm_choice(p,compact)
        if not p or p~=mod.active_plugin or p.external_hud or sources[p.id]==nil then return end
        local zh=mod.cfg.language=="zh"
        if not mod.cfg.gauntlet_model then
            imgui.text(zh and "护腕总开关已关闭，请在 HUD 与通用页开启。" or "Bracers are off. Enable them in HUD & General.")
            return
        end
        local visible=not model.yielded(p.id)
        if not compact or not visible then
            local label=zh and "显示当前武器的护腕、动画和火花" or "Show bracer, animation and sparks for this weapon"
            local changed,on=imgui.checkbox(label.."###WB14_Yield_"..p.id,visible)
            if changed then set_arm(p,on) end
        end
        if state.save_error==p.id then imgui.text(zh and "护腕设置未保存，已恢复。" or "Could not save. Previous bracer setting restored.") end
        if model.yielded(p.id) then
            imgui.text(zh and "当前武器已让出护腕。勾选上方选项后，在下次增幅时显示火花。" or
                "Bracer hidden for this weapon. Check above to see sparks on the next boost.")
            return
        end
        return true
    end
    function mod.arm_notice(p)
        -- Reuse the same checkbox on any other tab when the local override
        -- hides the model. No callbacks into the live model or effect owner.
        arm_choice(p,true)
    end
    function mod.player_menu(p)
        if not arm_choice(p,false) then return end
        local zh=mod.cfg.language=="zh"
        local st=mod.stats.bracer_model
        if st.private then
            imgui.text(zh and "当前护腕由 WB14 挂载" or "WB14 bracer attached")
        elseif st.state=="external" or st.state=="native_owner" then
            imgui.text(zh and "护腕由其他插件管理" or "Another plugin controls the bracer")
            return
        elseif st.state=="already_enabled" and not enabled then
            imgui.text(zh and "已有护腕保持原样" or "Existing gauntlet preserved")
        end
        chooser.draw(p.id)
    end
