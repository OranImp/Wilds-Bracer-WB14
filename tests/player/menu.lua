local current=mod.cache.wp_type
assert(mod.SDK_VERSION==mod.VERSION and mod.VERSION==expected_version and mod.PLAYER_BUILD==expected_build and mod.stats.player_build==expected_build)
assert(not mod.observe_only and not mod.native2.register_observer)
local seen,missing={},{}
local function inspect(label)
    local key=label:match("###([%w_]+)")
    if not key then return end
    if key=="Wp10Preview" or key=="Wp10Slot" or key=="Wp10KCombo" or key=="Wp10Spiral"
        or key=="WB14_ST_Fill" or key=="WB14_ST_Toggle" or key=="WB14_Camera" or key=="WB14_DoubleCost" then
        missing[#missing+1]=key
    end
    seen[key]=(seen[key] or 0)+1
end
local function checkbox(label,v)
    inspect(label)
    return false,v
end
imgui.button=function(label)inspect(label);return false end
imgui.checkbox=checkbox;imgui.combo=checkbox;imgui.slider_float=checkbox
local labels={}
imgui.text=function(s)labels[#labels+1]=s end
local before=actionCtrlRequests
if current==10 then mod.weapons[10].bracer_animation=true;tick(2,.02) end
mod.ui.open()
for _,lang in ipairs({"zh","en"}) do
    mod.cfg.language=lang
    local zh=lang=="zh"
    local direct=zh and "仅开启或重开增幅  " or "Start or restart Boost only  "
    local attack=zh and "增幅并出招  " or "Boost and attack  "
    local draw=zh and "收刀时单按 " or "While sheathed, tap "
    mod.cfg.weapon_keys={[mod.active_plugin.id]={boost_key=zh and 71 or 74,driver_key=zh and 90 or 75}}
    for tab=1,5 do
        seen={};labels={}
        mod.ui.tab=tab
        mod.draw_standalone_ui()
        assert(mod.stats.errors==0,mod.stats.error)
        if tab==1 then
            local display=table.concat(labels,"\n")
            if current==3 then
                assert(not display:find(direct,1,true) and not display:find(attack,1,true) and not display:find(draw,1,true))
            else
                assert(display:find(direct..(zh and "G" or "J"),1,true),display)
                assert(display:find(attack..(zh and "Z" or "K"),1,true),display)
                assert(display:find(draw..(zh and "Z" or "K"),1,true),display)
                labels={};mod.cfg.enable_driver_hotkey=false;mod.draw_standalone_ui()
                assert(not table.concat(labels,"\n"):find(draw,1,true))
                mod.cfg.enable_driver_hotkey=true
            end
        end
        if tab==2 then assert(seen.WB14_DodgeScope==1 and not seen.WB14_DodgeMs) end
        if tab==4 then
            assert(seen.WB14_ST_HudShow==1 and not seen.WB14_ST_NativeHud)
            assert(seen.WB14_ST_GauntletModel==1 and not seen.WB14_ST_UIHint)
            if current==10 then
                assert(not seen.WB14_ArmSource_wp10)
                mod.weapons[10].bracer_animation={ready=function()return true end,set_enabled=function()return true end}
                tick(2,.02);seen={};mod.draw_standalone_ui()
                assert(seen.WB14_ArmSource_wp10==1)
                mod.weapons[10].bracer_animation=true;tick(2,.02)
            end
            if current==3 then assert(not seen.WB14_ArmSource_wp03) end
        end
    end
end
assert(not missing[1],table.concat(missing,","))
mod.ui.close()
assert(not mod.ui.window_open and before==actionCtrlRequests and not b.is_active())
