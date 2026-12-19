-- MODULE ui/menu
do
local initialize=(function()
-- Independent tabbed ImGui settings window + compact REFramework launcher & multi-package window arbitration.
return function(mod)
    _G.WildsBracer_Instances=_G.WildsBracer_Instances or {}
    _G.WildsBracer_Instances[mod.GLOBAL_KEY]=mod

    local ui={
        window_open=false,
        tab=mod.cfg.ui_tab or 1,
        width=760,
        height=620,
        font=nil,
        font_tried=false,
        font_name="WB14UI-v1.ttf",
    }
    mod.ui=ui

    local function collect_utf8_codepoints(str,set)
        if type(str)~="string" then return end
        local i,n=1,#str
        while i<=n do
            local b1=str:byte(i)
            if b1<0x80 then
                set[b1]=true; i=i+1
            elseif b1>=0xC2 and b1<0xE0 and i+1<=n then
                local b2=str:byte(i+1)
                set[(b1-0xC0)*64+(b2-0x80)]=true; i=i+2
            elseif b1>=0xE0 and b1<0xF0 and i+2<=n then
                local b2,b3=str:byte(i+1,i+2)
                set[(b1-0xE0)*4096+(b2-0x80)*64+(b3-0x80)]=true; i=i+3
            elseif b1>=0xF0 and b1<0xF5 and i+3<=n then
                local b2,b3,b4=str:byte(i+1,i+3)
                set[(b1-0xF0)*262144+(b2-0x80)*4096+(b3-0x80)*64+(b4-0x80)]=true; i=i+4
            else
                i=i+1
            end
        end
    end

    function ui.load_font()
        if ui.font_tried then return ui.font end
        ui.font_tried=true
        if not (imgui and imgui.load_font) then return nil end
        local cps={}
        for cp=0x20,0x7E do cps[cp]=true end
        collect_utf8_codepoints("△×□○—·•【】（）「」『』：；，。！？、％＋－×÷ⅠⅡⅢⅣⅤⅥ…",cps)
        if type(mod.UI)=="table" then
            for _,locale in pairs(mod.UI) do
                if type(locale)=="table" then
                    for _,val in pairs(locale) do
                        if type(val)=="string" then
                            collect_utf8_codepoints(val,cps)
                        elseif type(val)=="table" then
                            for _,sub in ipairs(val) do collect_utf8_codepoints(sub,cps) end
                        end
                    end
                end
            end
        end
        local sorted={}
        for cp in pairs(cps) do sorted[#sorted+1]=cp end
        table.sort(sorted)
        local ranges={}
        for _,cp in ipairs(sorted) do ranges[#ranges+1]=cp; ranges[#ranges+1]=cp end
        ranges[#ranges+1]=0
        local ok,f=pcall(imgui.load_font,ui.font_name,24,ranges)
        if ok and f then ui.font=f end
        return ui.font
    end

    local function push_ui_font()
        ui.load_font()
        if ui.font and imgui and imgui.push_font then
            local ok=pcall(imgui.push_font,ui.font)
            if ok then return true end
        end
        return false
    end

    function ui.open()
        ui.window_open=true
    end

    function ui.close()
        ui.window_open=false
        if mod.hotkey and mod.hotkey.capture then
            mod.hotkey.cancel()
        end
    end

    function ui.toggle()
        if ui.window_open then ui.close() else ui.open() end
    end

    function ui.can_own_hotkey()
        if ui.window_open then return true end
        if mod.active_plugin~=nil then return true end
        local list=_G.WildsBracer_Instances
        if type(list)~="table" then return true end
        local smallestKey=nil
        for k,inst in pairs(list) do
            if inst and inst.alive then
                if inst.active_plugin~=nil then return false end
                if smallestKey==nil or tostring(k)<tostring(smallestKey) then
                    smallestKey=k
                end
            end
        end
        return smallestKey==nil or smallestKey==mod.GLOBAL_KEY
    end

    local function key_labels(t)
        local cfg=mod.cfg
        local wpId=mod.active_plugin and mod.active_plugin.id
        local hk=mod.hotkey
        local uName=hk and hk.name(hk.get("ui_toggle_key"),hk.defaults.ui_toggle_key) or "F9"
        local bName=hk and hk.name(hk.get("boost_key",wpId),hk.defaults.boost_key) or "G"
        local dName=hk and hk.name(hk.get("driver_key",wpId),hk.defaults.driver_key) or "Z"
        local pbLabel=hk.pad_label(t,"boost",wpId)
        local pdLabel=hk.pad_label(t,"driver",wpId)
        return uName,bName,dName,pbLabel,pdLabel
    end

    local function draw_body(t,uName,bName,dName,pbLabel,pdLabel)
        local cfg=mod.cfg
        local dirty=false

        -- Header bar
        local wpName=tostring(mod.stats.player and mod.stats.player.active_name or "None")
        imgui.text(t.active_weapon..": "..wpName)
        if imgui.same_line then imgui.same_line() end
        if imgui.button((cfg.language=="en" and "中文" or "EN").."###WB14_QuickLang") then
            cfg.language=(cfg.language=="en") and "zh" or "en"
            dirty=true
        end
        if imgui.same_line then imgui.same_line() end
        if imgui.button(string.format(t.ui_close_btn or "Close (%s)",uName).."###WB14_CloseWin") then
            ui.close()
        end
        if imgui.separator then imgui.separator() end

        -- 5-Tab Bar using verified REFramework imgui buttons
        local tabs={
            t.tab_overview or "Overview",
            t.tab_controls or "Controls",
            t.tab_weapon or "Weapon",
            t.tab_hud or "HUD & General",
            t.tab_diag or "Diagnostics",
        }
        for i,label in ipairs(tabs) do
            if i>1 and imgui.same_line then imgui.same_line() end
            local btnText=(ui.tab==i) and ("[ "..label.." ]") or label
            if imgui.button(btnText.."###WB14_Tab"..i) then
                ui.tab=i
                cfg.ui_tab=i
                dirty=true
            end
        end
        if imgui.separator then imgui.separator() end

        local p=mod.active_plugin
        local external=p and p.external_hud
        if external then
            imgui.text(cfg.language=="zh" and "太刀增幅和界面由 Ascendance 1.20 管理。闪避延迟可在按键页单独启用。" or "Ascendance 1.20 owns Long Sword Boost and HUD. Dodge delay is optional under Input.")
        end
        if ui.tab==1 then
            local ce,ve=imgui.checkbox(t.enabled.."###WB14_ST_Enabled",cfg.enabled)
            if ce then cfg.enabled=ve; dirty=true end

            local b=mod.boost.current()
            if not mod.bracer_profiles then mod.diag.draw_controls() end
            if p and b and not external then
                local cap=(mod.boost.profile and mod.boost.profile() or mod.DEV).boost_capacity
                imgui.text(string.format("%s: %.0f / %.0f | %s: %.1fs (%s)",t.boost_reserve,b.reserve or 0,cap,t.boost_time,b.remaining or 0,b.phase))
                if not mod.bracer_profiles and imgui.button(t.fill_stocks.."###WB14_ST_Fill") then
                    if p.fill_boost then pcall(p.fill_boost)
                    elseif not p.hosted then b.reserve=cap end
                end
                if not mod.bracer_profiles and imgui.same_line then imgui.same_line() end
                if not mod.bracer_profiles and imgui.button(string.format(t.toggle_boost,bName).."###WB14_ST_Toggle") then
                    if p.toggle_boost then pcall(p.toggle_boost)
                    elseif not p.hosted then mod.boost.activate("menu",false) end
                end
            end

            if imgui.separator then imgui.separator() end
            imgui.text((t.ui_toggle_key or "Standalone UI Key")..": "..uName)
            if not external then
                imgui.text(string.format(t.key_hint_boost,bName,pbLabel))
                imgui.text(string.format(t.key_hint_driver,dName,bName,pdLabel))
                if mod.bracer_profiles and p and (p.wp_type==9 or p.wp_type==10) and cfg.enable_driver_hotkey~=false then
                    local hint=cfg.language=="zh" and "收刀时单按 %s，先拔刀，招式发动后扣一格。"
                        or "While sheathed, tap %s to draw. One stock is spent when the attack starts."
                    imgui.text(string.format(hint,dName))
                end
            end
        elseif ui.tab==2 then
            if not external and mod.hotkey and mod.hotkey.draw and mod.hotkey.draw(t) then
                dirty=true
            end
            if mod.dodge_delay and mod.dodge_delay.draw and mod.dodge_delay.draw(t) then
                dirty=true
            end
        elseif ui.tab==3 then
            local plugin=mod.active_plugin
            if plugin and not external then
                imgui.text(string.format(t.key_hint_boost,bName,pbLabel).." | "..string.format(t.key_hint_driver,dName,bName,pdLabel))
                if plugin.draw_menu then pcall(plugin.draw_menu,mod,t) end
            elseif not plugin then
                imgui.text(t.no_plugin)
            end
        elseif ui.tab==4 then
            if mod.bracer_profiles then
                local ch,vh=imgui.checkbox(t.native_hud_opt.."###WB14_ST_HudShow",cfg.boost_hud and cfg.native_hud)
                if ch then cfg.boost_hud=vh;cfg.native_hud=vh;dirty=true end
            else
                local ch,vh=imgui.checkbox(t.hud_show.."###WB14_ST_HudShow",cfg.boost_hud)
                if ch then cfg.boost_hud=vh; dirty=true end
                local cnh,vnh=imgui.checkbox((t.native_hud_opt or "Native GUI025000 HUD").."###WB14_ST_NativeHud",cfg.native_hud~=false)
                if cnh then cfg.native_hud=vnh; dirty=true end
            end
            local cgm,vgm=imgui.checkbox((t.gauntlet_model_opt or "Physical Gauntlet Model").."###WB14_ST_GauntletModel",cfg.gauntlet_model~=false)
            if cgm then cfg.gauntlet_model=vgm; dirty=true end
            if mod.player_menu then mod.player_menu(p) end
            if mod.weapons[3] and not mod.bracer_profiles then
                local cc,vc=imgui.checkbox((cfg.language=="zh" and "太刀 Beta 运镜（实验）" or "LS Beta camera (experimental)").."###WB14_Camera",cfg.beta_camera~=false)
                if cc then cfg.beta_camera=vc;dirty=true end
            end
            local cba,vba=imgui.checkbox((t.boost_audio_opt or "Full Event Boost Audio").."###WB14_ST_BoostAudio",cfg.boost_audio~=false)
            if cba then cfg.boost_audio=vba; dirty=true end
            if cfg.boost_audio and mod.boost_audio then
                local req=mod.boost_audio.request
                local zh=cfg.language=="zh"
                local cg,vg=imgui.checkbox((zh and "护腕与招式音效" or "Gauntlet and move audio").."###WB14_GAudio",req.gauntlet)
                if cg then req.gauntlet=vg;cfg.audio_arm=vg;dirty=true end
                local ch,vh=imgui.checkbox((zh and "HUD 音效" or "HUD audio").."###WB14_HAudio",req.hud)
                if ch then req.hud=vh;cfg.audio_hud=vh;dirty=true end
            end
            if not mod.bracer_profiles then
                local cui,vui=imgui.checkbox((t.ui_hint_show or "Show UI Key Hint").."###WB14_ST_UIHint",cfg.ui_show_hint~=false)
                if cui then cfg.ui_show_hint=vui; dirty=true end
            end
            local cs,vs=imgui.slider_float(t.hud_scale.."###WB14_ST_HudScale",cfg.hud_scale or 0.85,0.3,2.0)
            if cs then cfg.hud_scale=vs; dirty=true end
            local cx,vx=imgui.slider_float((t.hud_x_label or "HUD Position X").."###WB14_ST_HudX",cfg.hud_x or 0.5,0.0,1.0)
            if cx then cfg.hud_x=vx; dirty=true end
            local cy,vy=imgui.slider_float((t.hud_y_label or "HUD Position Y").."###WB14_ST_HudY",cfg.hud_y or 0.875,0.0,1.0)
            if cy then cfg.hud_y=vy; dirty=true end
            if imgui.button(t.hud_reset.."###WB14_ST_HudReset") then
                mod.hud.reset_position()
                dirty=true
            end

            if imgui.separator then imgui.separator() end
            local cib,vib=imgui.slider_float((t.input_buffer_label or "Pre-Input Buffer").."###WB14_ST_Buf",cfg.input_buffer or 0.35,0.15,0.60)
            if cib then cfg.input_buffer=vib; dirty=true end
            if mod.weapons[3] and not mod.bracer_profiles then
                local label=cfg.language=="zh" and "太刀二连斩基础耐力" or "LS Double Slash stamina"
                local ch,val=imgui.slider_float(label.."###WB14_DoubleCost",cfg.ls_double_cost,1,100)
                if ch then cfg.ls_double_cost=val;dirty=true end
            end
            local cbs,vbs=imgui.checkbox((t.boost_status_opt or "Boost Status").."###WB14_ST_Status",cfg.boost_status~=false)
            if cbs then cfg.boost_status=vbs; dirty=true end
            local cbf,vbf=imgui.checkbox((t.boost_focus_opt or "Focus Skill").."###WB14_ST_Focus",cfg.boost_focus~=false)
            if cbf then cfg.boost_focus=vbf; dirty=true end
            local cbp,vbp=imgui.checkbox((t.boost_prolonger_opt or "Power Prolonger").."###WB14_ST_Prolonger",cfg.boost_prolonger~=false)
            if cbp then cfg.boost_prolonger=vbp; dirty=true end
        elseif ui.tab==5 then
            if mod.bracer_profiles then mod.diag.draw_controls() end
            imgui.text(string.format("%s: %d | %s: %d",t.weapon_swaps,mod.stats.player.swaps or 0,t.bank_attached,mod.stats.motion_banks.attached or 0))
            imgui.text(string.format("%s: %d | %s: %d | %s: %d",t.cmd_overrides,mod.command_result.overrides or 0,t.dmg_modified,mod.damage.modified or 0,t.offset_triggers,mod.offset.triggers or 0))
            local is=(mod.stats and mod.stats.input) or {}
            imgui.text(string.format("Pre-input: Q %d / C %d / X %d / Native %d",is.queued or 0,is.consumed or 0,is.cancelled or 0,is.native_hits or 0))
            local ms=(mod.stats and mod.stats.motion_player) or {}
            imgui.text(string.format("Motion: plays %d / blends %d / rootRestores %d / staleBlocked %d",ms.plays or 0,ms.blends or 0,ms.root_restores or 0,ms.stale_blocked or 0))
            local ds=(mod.stats and mod.stats.dodge_delay) or {}
            imgui.text(string.format("DodgeDelay: start %d / chord %d / fallback %d / blocked %d",ds.started or 0,ds.chord_upgraded or 0,ds.fallback_dodges or 0,ds.blocked_early_dodge or 0))
            local info=mod.hotkey and mod.hotkey.auto_detect_info
            if info then
                imgui.text(string.format("UI Key Auto: %s | scannedGame=%s (%d keys)",
                    mod.hotkey.name(info.key),tostring(info.scanned_game),info.game_keys_count or 0))
            end
            imgui.text(string.format("%s: %d | v%s",t.status_errors,mod.stats.errors or 0,tostring(mod.VERSION)))
            if mod.bracer_profiles then
                local arm,fx=mod.stats.bracer_model,mod.stats.bracer_fx
                local cues=p and mod.stats.cues and mod.stats.cues[p.id]
                if cues then fx=cues.visual end
                imgui.text(string.format("Bracer %s | FX %s | %d plays / %d stops / %d rejected",
                    arm.state,fx.state,fx.plays,fx.stops,fx.rejects))
            end
            local nhs=mod.stats and mod.stats.native_hud
            if nhs then imgui.text(string.format("NativeHUD: state=%s drawing=%s ctrls=%d%s",tostring(nhs.state),tostring(nhs.drawing),nhs.controls or 0,nhs.error and (" err="..tostring(nhs.error)) or "")) end
            local gms=mod.stats and mod.stats.gauntlet_model
            if gms then imgui.text(string.format("Gauntlet3D: state=%s visible=%s clips=%d%s",tostring(gms.state),tostring(gms.visible),gms.deploys or 0,gms.error and (" err="..tostring(gms.error)) or "")) end
            local cam=mod.presentation.stats
            if cam.profile then imgui.text(string.format("LS camera | %s | %s | %.2f m | FOV %.1f",cam.last_key or "-",cam.profile,cam.distance or 0,cam.fov or 0)) end
            local bas=mod.stats and mod.stats.boost_audio
            if bas then imgui.text(string.format("BoostAudio: arm=%s HUD=%s banks=%d plays=%d verified=%d%s",tostring(bas.gauntlet),tostring(bas.hud),bas.banks or 0,bas.plays or 0,bas.verified or 0,bas.error and (" err="..tostring(bas.error)) or "")) end
            if mod.weapon_host then mod.weapon_host.draw_status() end
            if mod.stats.error then imgui.text(tostring(mod.stats.error)) end
        end

        if imgui.separator then imgui.separator() end
        imgui.text(string.format(t.ui_cursor_tip or "Press %s or Esc to close.",uName))
        if dirty and mod.save_config then mod.save_config() end
    end

    function mod.draw_standalone_ui()
        if not (mod.alive and ui.window_open and imgui and imgui.begin_window and imgui.end_window) then return end
        local cfg=mod.cfg
        local t=mod.UI[cfg.language=="en" and "en" or "zh"]
        local uName,bName,dName,pbLabel,pdLabel=key_labels(t)

        if imgui.set_next_window_size then
            pcall(imgui.set_next_window_size,{ui.width,ui.height},4)
        end
        local pushed=push_ui_font()
        local keepOpen=imgui.begin_window(t.title.." v"..tostring(mod.VERSION).."###WB14_Standalone_"..tostring(mod.GLOBAL_KEY),true,0)
        if keepOpen~=false then
            if not pushed and imgui.set_window_font_scale then
                pcall(imgui.set_window_font_scale,1.35)
            end
            local ok,err=pcall(draw_body,t,uName,bName,dName,pbLabel,pdLabel)
            if not ok and mod.fail then mod.fail("ui.standalone",err) end
        end
        imgui.end_window()
        if pushed and imgui.pop_font then pcall(imgui.pop_font) end
        if keepOpen==false then
            ui.close()
        end
    end

    function mod.draw_menu()
        if not mod.alive or not (imgui and imgui.tree_node) then return end
        local cfg=mod.cfg
        local t=mod.UI[cfg.language=="en" and "en" or "zh"]
        local uName,bName,dName=key_labels(t)
        local pushed=push_ui_font()
        if imgui.tree_node(t.title.." ["..uName.."]###WB14_Root") then
            local dirty=false
            imgui.text(t.active_weapon..": "..tostring(mod.stats.player and mod.stats.player.active_name or "None").." | v"..tostring(mod.VERSION))

            if imgui.button(string.format(t.ui_open_btn or "Open / Close Standalone Settings (%s)",uName).."###WB14_OpenUI") then
                ui.toggle()
            end
            if imgui.same_line then imgui.same_line() end
            if imgui.button((t.ui_auto_detect or "Auto-Detect Unused Key").."###WB14_RefAutoKey") then
                if mod.hotkey and mod.hotkey.auto_detect_ui_key then
                    mod.hotkey.auto_detect_ui_key(true)
                    dirty=true
                end
            end

            if imgui.tree_node((t.ui_quick_toggles or "Quick Toggles").."###WB14_Quick") then
                local ce,ve=imgui.checkbox(t.enabled.."###WB14_Enabled",cfg.enabled)
                if ce then cfg.enabled=ve; dirty=true end
                local cl,vl=imgui.combo(t.language.."###WB14_Lang",cfg.language=="en" and 2 or 1,{"简体中文","English"})
                if cl then cfg.language=(vl==2) and "en" or "zh"; dirty=true end
                if mod.active_plugin and mod.active_plugin.external_hud then
                    imgui.text("Ascendance 1.20 | WB14 UI  "..uName)
                else
                    imgui.text(string.format("Boost: %s | Driver: %s | UI: %s",bName,dName,uName))
                end
                imgui.tree_pop()
            end

            if dirty and mod.save_config then mod.save_config() end
            imgui.tree_pop()
        end
        if pushed and imgui.pop_font then pcall(imgui.pop_font) end
    end
end
end)()
initialize(mod)
end
