-- Private GUI025000 instance only. A typed catalog may instantiate this HUD;
-- it cannot supply a mesh, a gauntlet, or a different prefab.
do
    local uri="l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb"
    local PANEL_PATHS={
        all="/RootWindow/PNL_All",
        scale="/RootWindow/PNL_All/PNL_Scale",
        pat00="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00",
        gauge_all="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll",
        gauge_main="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_GaugeMain",
        timer="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_Symbol/PNL_TimerHeal/PNL_Timer",
        mini_gauge="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeSmall/PNL_MiniBoostGauge",
        state_all="/PNL_ParamSetters/PNL_StateAll",
        time_few="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_Symbol/PNL_TimerHeal/PNL_Timer/PNL_GaugeTimer00/PNL_TimeFew",
    }
    local st={state="idle",controls=0,drawing=false,ready=false,syncs=0,fallbacks=0,attempts=0}
    local nh={stats=st,panels={}}
    mod.native_hud=nh;mod.stats.native_hud=st
    local live=mod.live
    local function owned()
        return live(nh.instance) and nh.id and mod.address(nh.instance)==nh.id and nh.instance:call("get_Valid")==true
    end
    local function attached(gui)
        local parent=live(gui) and gui:call("get_GameObject")
        return live(parent) and live(nh.instance) and mod.same(parent,nh.instance)
    end
    local function drawing(v)
        nh.drawing=v;st.drawing=v
        if not v then st.numbers=nil end
    end
    local function hide()
        if owned() and attached(nh.gui_comp) then
            local view=nh.gui_comp:call("get_View")
            if live(view) and live(nh.view) and mod.same(view,nh.view) then view:call("set_Visible",false) end
            if owned() and attached(nh.gui_comp) then nh.gui_comp:call("set_Enabled",false) end
        end
    end
    function nh.hide()
        if nh.drawing then pcall(hide) end
        drawing(false)
    end
    local function discard(state)
        pcall(hide)
        local ok=pcall(function()
            if owned() then assert(nh.instance:call("destroy",nh.instance)~=false,"HUD cleanup refused") end
        end)
        if not ok then st.cleanup_failed=true end
        nh.instance=nil;nh.id=nil;nh.gui_comp=nil;nh.view=nil;nh.panels={}
        nh.parameters=nil;nh.catalog=nil;nh.pfb_obj=nil;nh.ready=false;nh.pending=nil
        st.weapon=nil;st.cost=nil;st.generation=nil
        st.readback=nil;st.parameters=nil;st.binding=nil;st.controls=0;st.ready=false
        drawing(false)
        st.state=state
        return ok
    end
    function nh.release()
        local ok=discard("released")
        nh.disabled=nil;nh.next_retry=nil;nh.wait_surface=nil
        st.missing=nil;st.reason=nil;st.error=nil
        return ok
    end
    nh.on_weapon_switch=nh.release
    nh.stop=nh.hide
    local function wanted()
        local p=mod.active_plugin
        return mod.alive and mod.cfg.enabled and mod.cfg.boost_hud and mod.cfg.native_hud
            and p and p.bracer and p.bracer.hud=="catalog" and not p.external_hud
            and p==mod.weapons[mod.cache.wp_type]
    end
    function nh.is_drawing() return wanted() and nh.drawing==true or false end
    nh.reserves_main=nh.is_drawing
    local function lookup(view,path)
        local t=sdk.typeof("via.gui.Panel")
        if t then
            local ok,val=pcall(nh.gui_comp.call,nh.gui_comp,"getObject(System.String, System.Type)",path,t)
            if ok and live(val) then return val end
        end
        -- Only resolve a full checked path in this view. Never search globally
        -- by a short name shared with the native Long Sword HUD.
        for _,method in ipairs({"getObject","getPanelByPath","findPanel"}) do
            local ok,val=pcall(view.call,view,method,path)
            if ok and live(val) then return val end
        end
    end
    local function prepare(now)
        if nh.next_retry and now<nh.next_retry then return false end
        if not nh.instance then
            if not nh.catalog then
                local data=sdk.create_userdata("app.user_data.WeaponEquipUseAssets","wb_boost/catalog/hud.user")
                if not live(data) then st.state="catalog_missing";nh.next_retry=now+.5;return false end
                nh.catalog=data:add_ref()
            end
            if not live(nh.catalog) then error("catalog released") end
            if not nh.pfb_obj then
                local data=nh.catalog:call("get_Data")
                local obj=live(data) and data:call("get_EpvRef")
                if not live(obj) then st.state="catalog_pending";return false end
                assert(obj:call("get_Path")==uri,"unexpected HUD prefab")
                nh.pfb_obj=obj:add_ref()
                nh.pfb_obj:call("set_Standby",true)
                st.binding="catalog"
            end
            local obj=nh.pfb_obj
            assert(live(obj) and obj:call("get_Path")==uri,"HUD reference changed")
            if obj:call("get_Ready")~=true then st.state="waiting_resource";return false end
            local pos=Vector3f.new(0,0,0)
            st.attempts=st.attempts+1
            local inst=obj:call("instantiate(via.vec3)",pos)
            if not live(inst) then st.state="instantiate_pending";nh.next_retry=now+.25;return false end
            local id=mod.address(inst)
            assert(mod.valid(id) and id>0 and not mod.same(inst,mod.cache.go),"invalid HUD identity")
            nh.instance=inst:add_ref();nh.id=id
        end
        assert(owned(),"lost HUD instance")
        local gui=nh.instance:call("getComponent(System.Type)",assert(sdk.typeof("via.gui.GUI")))
        if not gui and not nh.ready then st.state="waiting_gui_component";return false end
        assert(attached(gui) and (not nh.gui_comp or live(nh.gui_comp) and mod.same(gui,nh.gui_comp)),"lost HUD component")
        local view=gui:call("get_View")
        if not view and not nh.ready then st.state="waiting_gui_view";return false end
        assert(live(view) and (not nh.view or live(nh.view) and mod.same(view,nh.view)),"lost HUD view")
        nh.view=view;nh.gui_comp=gui
        if nh.ready then
            for key in pairs(PANEL_PATHS) do assert(live(nh.panels[key]),"lost panel "..key) end
            return true
        end
        view:call("set_Visible",false)
        local controls=0
        for key,path in pairs(PANEL_PATHS) do
            local panel=lookup(view,path)
            nh.panels[key]=panel
            if panel then controls=controls+1 else st.missing=key end
        end
        st.controls=controls
        if controls~=9 then st.state="controls_unresolved";nh.next_retry=now+.25;return false end
        nh.ready=true;st.ready=true;st.missing=nil
        return true
    end
    local function check_readback()
        local result={}
        for _,key in ipairs({"gauge_main","mini_gauge","timer","state_all","time_few"}) do
            local panel=nh.panels[key]
            for _,field in ipairs({"Visible","PlayState","PlayFrame"}) do
                local ok,v=pcall(panel.call,panel,"get_"..field)
                if ok and (type(v)=="string" or type(v)=="boolean" or mod.valid(v)) then
                    result[key.."_"..field]=v
                else result.incomplete=true end
            end
        end
        st.readback=result
        local function visible(o,k)
            local ok,v=pcall(o.call,o,k)
            if not ok or type(v)~="boolean" then result.incomplete=true end
            return not (ok and v==false)
        end
        return visible(nh.gui_comp,"get_Enabled") and visible(nh.view,"get_Visible")
            and result.gauge_main_Visible~=false
    end
    -- Only a reviewed profile can project a ledger onto the three stock
    -- catalog. Keep the real units in diagnostics, not in GUI variables.
    local function current(p,s)
        return p and p==mod.active_plugin and p==mod.weapons[p.wp_type]
            and p.bracer==mod.bracer_profiles[p.id] and p.bracer.hud=="catalog"
            and s and s.visible and not s.in_tent and s.weapon_id==p.id
            and s.generation==mod.stats.player.generation
            and mod.valid(s.cost) and s.cost>0 and s.cost==p.bracer.cost
            and mod.valid(s.duration) and s.duration>0 and mod.valid(s.remaining)
            and mod.valid(s.reserve) and s.reserve>=0 and s.reserve<=3
            and mod.valid(s.time) and s.time>=0 and s.time<=1
            and mod.input_weapon_is_current(s.hunter) and mod.same(s.go,mod.cache.go)
    end
    local function update(now,s)
        if not wanted() then
            local p=mod.active_plugin
            local state=p and p.external_hud and "native" or (not mod.cfg.native_hud and "catalog_hidden" or "disabled")
            if nh.catalog or nh.instance or nh.disabled then nh.release() end
            st.state=state;return
        end
        if nh.disabled then return end
        local p=mod.active_plugin
        if not current(p,s) then
            nh.hide();nh.pending=nil;st.state=s and s.in_tent and "tent" or "hidden";return
        end
        -- A surface signal is useful on startup, but the native HUD must also
        -- work when the optional numeric renderer is missing or has failed.
        if not nh.instance and mod.hud.registered and not mod.hud.surface_ready() then
            nh.wait_surface=nh.wait_surface or now
            if now-nh.wait_surface<1 then st.state="waiting_surface";return end
        end
        if not prepare(now) then
            nh.pending=nh.pending or now
            if now-nh.pending>=6 then
                st.reason=st.state;nh.disabled=true;st.fallbacks=st.fallbacks+1
                discard("catalog_unavailable")
            end
            return
        end
        nh.pending=nil
        if not current(p,s) then nh.hide();return end
        local cfg=mod.cfg
        if not nh.drawing or nh.x~=cfg.hud_x or nh.y~=cfg.hud_y or nh.scale~=cfg.hud_scale then
            local scale=nh.panels.scale
            nh.x=cfg.hud_x;nh.y=cfg.hud_y;nh.scale=cfg.hud_scale
            pcall(function() scale:call("set_Scale",Vector3f.new(nh.scale,nh.scale,1)) end)
            pcall(function() scale:call("set_Position",Vector3f.new((nh.x-.5)*1920,(nh.y-.875)*1080,0)) end)
        end
        mod.drive_hud115(nh,s,lookup)
        if not current(p,s) then nh.hide();return end
        st.weapon=p.id;st.cost=s.cost;st.generation=s.generation
        if not nh.drawing then
            nh.gui_comp:call("set_Enabled",true)
            nh.view:call("set_Visible",true)
        end
        if not nh.drawing or st.syncs%60==0 then
            assert(check_readback(),"HUD still hidden")
        end
        drawing(true);st.state="drawing";st.syncs=st.syncs+1
    end
    function nh.sync(now,s)
        local ok,err=pcall(update,now,s or mod.presentation.active_state())
        if not ok then
            st.error=tostring(err);st.fallbacks=st.fallbacks+1;nh.disabled=true
            discard("failed")
            mod.fail("native_hud",err)
        end
    end
end
