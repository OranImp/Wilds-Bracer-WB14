-- Capture what ImGui actually receives, including the nested CB menu.
local ui=mod.ui
local wp=mod.cache.wp_type
local atlas,token,depth,loads=nil,{},0,0
imgui.load_font=function(name,size,ranges)
    loads=loads+1
    atlas={name=name,size=size,ranges=ranges}
    return token
end
imgui.push_font=function(font)
    assert(font==token)
    depth=depth+1
end
imgui.pop_font=function() depth=depth-1 end
local items={}
local function label(text)
    assert(depth>0,"UI text submitted without the player font")
    items[#items+1]=text
end
imgui.begin_window=function(text) label(text);return true end
imgui.tree_node=function(text) label(text);return true end
imgui.button=function(text) label(text);return false end
local function control(text,v,options)
    label(text)
    if type(options)=="table" then
        for _,item in ipairs(options) do if type(item)=="string" then label(item) end end
    end
    return false,v
end
imgui.checkbox=control;imgui.slider_float=control;imgui.combo=control
imgui.text=label
imgui.text_colored=function(a,b) label(type(a)=="string" and a or b) end
if wp==10 then mod.native2.animation.select("wp10") end
ui.open()
for _,lang in ipairs({"zh","en"}) do
    mod.cfg.language=lang
    for tab=1,5 do
        ui.tab=tab;items={}
        mod.draw_standalone_ui()
        assert(#items>4 and depth==0 and mod.stats.errors==0,mod.stats.error)
        local page=table.concat(items,"\n")
        if wp==9 and tab==3 and mod.weapons[9].engine.load_font then
            assert(page:find("###CBOffset",1,true) and page:find("##CB_enabled",1,true))
            assert(page:find(lang=="zh" and "键位不可用" or "Mapping unavailable",1,true))
            assert(not page:find("? +",1,true))
            assert(mod.stats.weapon_host.errors==0)
        end
        if wp==10 and lang=="zh" and tab==4 then
            if mod.arm_notice then
                assert(page:find("显示当前武器的护腕、动画和火花",1,true))
                assert(page:find("护腕模型与特效总开关",1,true))
            else
                assert(page:find("让出护腕模型、动画和前臂特效",1,true))
            end
            assert(page:find("当前护腕动画  未接入",1,true))
            assert(page:find("尚无可验证的切换接口，保持当前动画。",1,true))
        end
        verify_page(page)
    end
    items={}
    mod.draw_menu()
    assert(#items>1 and depth==0 and mod.stats.errors==0,mod.stats.error)
    verify_page(table.concat(items,"\n"))
end
assert(loads==1 and ui.font==token and atlas.ranges==ui.font_ranges)
local cb=mod.weapons[9].engine
if cb and cb.load_font then
    cb.load_font()
    assert(loads==1 and cb.font==token and cb.boost.font_ranges==ui.font_ranges)
    if wp==9 then
        local labels=cb.hud.pad_labels
        cb.hud.pad_labels=function(kind)
            if kind=="neutral" then return {"LS","RS"} end
            return {"RB","X","Y"}
        end
        items={};ui.tab=3;mod.draw_standalone_ui()
        local visible=table.concat(items,"\n")
        assert(visible:find("LS + RS",1,true) and visible:find("RB + X + Y",1,true))
        assert(not visible:find("Mapping unavailable",1,true))
        cb.hud.pad_labels=labels
    end
end
verify_atlas(atlas.name,atlas.size,atlas.ranges)
ui.close()
