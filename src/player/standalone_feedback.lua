    -- Called after the catalog update on the game thread. The paint callback
    -- reads only these plain values, and never invokes a managed getter.
    local function feedback(s)
        local p=mod.active_plugin
        nh.number_fallback=nil
        if st.source~="standalone" or not s or s.paused or not wanted()
            or mod.stats.l0.mode~="standalone" or mod.boost.in_tent then
            if st.number_fallback then st.number_fallback=nil;st.numbers=nil end
            nh.last_hud=nil
            return
        end
        if not nh.drawing then
            nh.last_hud=nil
            if (st.state=="failed" or st.state=="catalog_unavailable" or st.state=="instantiate_blocked")
                and not nh.instance and not st.cleanup_failed and current(p,s)
                and mod.bracer_source()=="standalone" then
                nh.number_fallback={weapon=p.id,generation=s.generation,stocks=s.ready_stocks,
                    seconds=s.active and math.ceil(s.remaining*10)/10 or 0}
            elseif st.number_fallback then
                st.number_fallback=nil;st.numbers=nil
            end
            return
        end
        local ba=mod.boost_audio
        local a=st.parameters
        if not a or not a.actual or a.serial~=s.serial or st.weapon~=p.id or st.generation~=s.generation
            or not ba or not ba.request.hud or mod.cfg.audio_hud==false or mod.cfg.boost_audio==false
            or not ba.stats.hud or mod.boost.paused then
            nh.last_hud=nil
            return
        end
        -- Establish a fresh baseline on entry, recovery from pause, bank warm-up
        -- and weapon changes. Do not replay transitions that occurred offscreen.
        local prev=nh.last_hud
        local edge={serial=s.serial,stocks=a.stocks,active=s.active,time=s.time,
            weapon=p.id,generation=s.generation}
        nh.last_hud=edge
        if not prev or prev.weapon~=p.id or prev.generation~=s.generation or s.serial<prev.serial then return end
        local primary,stock
        if s.active and s.serial>prev.serial then
            primary="hud_active"
        elseif s.serial==prev.serial then
            edge.warned=prev.warned
            if s.ending then
                edge.active=prev.active
            elseif prev.active and not s.active then
                primary="hud_end"
            elseif prev.active and s.active and not prev.warned and prev.time>.30 and s.time>0 and s.time<=.30 then
                edge.warned=true
                primary="hud_warn"
            end
            stock=a.stocks>prev.stocks
        end
        if not primary and not stock then return end
        local function still_current()
            return nh.last_hud==edge and nh.drawing and wanted() and current(p,s)
                and not mod.boost.in_tent and not mod.boost.paused and mod.cfg.audio_hud~=false
        end
        if primary and still_current() then ba.trigger(primary,{current=still_current}) end
        if stock and still_current() then ba.trigger("hud_stock",{current=still_current}) end
    end
