-- Bind the configured keys for observation without installing action or command hooks.
do
    local ui={window_open=false}
    mod.ui=ui
    function ui.open() ui.window_open=true end
    function ui.close()
        ui.window_open=false
        mod.hotkey.cancel()
        mod.hotkey.release_required=true
    end
    function ui.toggle()
        if ui.window_open then ui.close() else ui.open() end
    end
    function mod.draw_menu()
        if imgui.button("WB14 L0 "..mod.VERSION.."###WB14_L0_Open") then ui.toggle() end
    end
    local function draw()
        local zh=mod.cfg.language=="zh"
        imgui.text(zh and "原生增幅只读，太刀保持 1.15 原生输入" or "Read only. Long Sword retains native 1.15 controls.")
        if imgui.button(zh and "English" or "中文") then
            mod.cfg.language=zh and "en" or "zh"
            mod.save_config()
        end
        mod.native2.draw()
        local b=mod.stats.boost
        imgui.text((zh and "观察帧 / 上次确认的激活序号  " or "Update / last confirmed activation  ")
            ..mod.frame.index.." / "..tostring(b.last_activation or "-"))
        if b.last_request and mod.active_plugin and b.last_request.weapon==mod.active_plugin.id then
            imgui.text((zh and "上次请求  " or "Last request  ")..b.last_request.kind.." / "..b.last_request.result)
        end
        if mod.hotkey.draw(mod.UI[mod.cfg.language]) then mod.save_config() end
    end
    local function render()
        if not (mod.alive and ui.window_open and imgui) then return end
        local open=imgui.begin_window("WB14 L0 "..mod.VERSION.."###WB14_L0",true,0)
        if open then
            local ok,err=pcall(draw)
            if not ok then mod.fail("native2.ui",err) end
        else ui.close() end
        imgui.end_window()
    end

    function mod.shutdown()
        if not mod.alive then return end
        ui.close()
        mod.teardown_active("shutdown")
        mod.alive=false
        mod.stats.ready=false
        mod.save_status()
        if _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
    end
    -- Cumulative observation cost only. Do not include status serialization
    -- or infer game frame rate from Lua's process clock.
    local perf={samples=0,total_ms=0,max_ms=0,clock_errors=0}
    mod.stats.observer_perf=perf
    local function sample(now)
        mod.frame.begin(now)
        if not mod.sync_player() then mod.boost.invalidate("no_player");return end
        mod.boost.observe_pause()
        mod.input.update()
        mod.native2.tick(now)
        local p=mod.active_plugin
        if p and p.on_tick and (mod.cfg.enabled or p.observer_sdk) then p.on_tick(mod,now) end
    end
    local standalone_keys={}
    for n=0,13 do standalone_keys[n+1]=("WildsBracer_Wp%02d"):format(n) end
    local function tick()
        if not mod.alive then return end
        if _G.WildsBracer_All then mod.shutdown();return end
        for _,key in ipairs(standalone_keys) do
            if _G[key] then mod.shutdown();return end
        end
        local now=os.clock()
        local ok,err=pcall(sample,now)
        local ms=(os.clock()-now)*1000
        if mod.valid(ms) and ms>=0 then
            perf.samples=perf.samples+1
            perf.total_ms=perf.total_ms+ms
            perf.max_ms=math.max(perf.max_ms,ms)
        else perf.clock_errors=perf.clock_errors+1 end
        if not ok then
            mod.teardown_active("sample_failed")
            mod.cache={}
            mod.fail("native2.tick",err)
        end
        if mod.status_dirty then mod.save_status() end
    end

    mod.input.bind_layout()
    re.on_application_entry("UpdateBehavior",tick)
    re.on_frame(render)
    re.on_script_reset(mod.shutdown)
    mod.alive=true
    mod.stats.ready=true
end
