-- Opt-in developer channel. This stream has no stock, activation, request,
-- entity or combat API. Its continuity is independent from native Boost.
do
    local views={}
    mod.stats.diagnostics=views
    local function live(o)
        return o and sdk.is_managed_object and sdk.is_managed_object(o)==true
    end
    local function same(a,b)
        return live(a) and live(b) and mod.same(a,b)
    end
    local function id(o)
        local n=live(o) and mod.address(o)
        if mod.valid(n) and n>0 then return n end
    end
    local function scope(p,row,confirm)
        if not (mod.alive and mod.cfg.enabled and p==mod.active_plugin and p.ready and row and row.weapon==p.id)
            or row.sample_index~=mod.frame.index or mod.boost.in_tent or mod.boost.paused or mod.input.is_ui_open()
            or mod.hotkey.capture or mod.hotkey.release_required then return end
        if row.state~="unavailable" and row.state~="no_status"
            and not (row.state=="observed" and row.frame_index==mod.frame.index) then return end
        local c=mod.cache
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        if not same(pm,c.pm) then return end
        local player=pm:call("getMasterPlayer")
        if not same(player,c.player) then return end
        local h=player:call("get_Character")
        if not same(h,c.hunter) or not live(player) or not same(player:call("get_Object"),c.go)
            or not live(c.go) or c.go:call("get_Valid")~=true or not live(h) or h:call("get_IsMaster")~=true
            or not live(h) or h:call("get_IsUserControl")~=true
            or not live(h) or h:call("get_IsInAllTent")~=false
            or not live(pm) or pm:get_field("_IsCurrentFramePause")~=false
            or not live(h) or not same(h:call("get_WeaponHandling"),c.handling)
            or not live(h) or h:call("get_WeaponType")~=p.wp_type
            or (confirm and not mod.native2.same_source(h,row)) then return end
        local hunter,body,weapon=id(h),id(c.go),id(c.handling)
        if hunter and body and weapon then
            return ("%.0f/%.0f/%.0f/"):format(hunter,body,weapon)
                ..table.concat({row.state,row.status or "-",row.ability or "-",row.field_read or "-"},"/")
        end
    end
    -- A cached motion pointer is never proof of its current scene owner.
    function mod.native2.motion_attached()
        local c=mod.cache
        local t=sdk.typeof("via.motion.Motion")
        return t and live(c.go) and same(c.go:call("getComponent(System.Type)",t),c.motion)
            and live(c.motion) and same(c.motion:call("get_GameObject"),c.go)
    end
    local function pose(s)
        if s.weapon_drawn==nil then return end
        return {frame=s.frame_index,drawn=s.weapon_drawn,seq=s.action_seq,
            action=s.action_name,category=s.action_category,index=s.action_index,
            bank=s.motion_bank,motion=s.motion_id,at=s.motion_frame}
    end
    local function changed(a,b)
        return a.seq~=b.seq or a.action~=b.action or a.category~=b.category or a.index~=b.index
            or a.bank~=b.bank or a.motion~=b.motion
    end
    -- Constant-space interval totals. Entry counts only exist for adjacent
    -- samples with a working trace and a known local owner.
    local function account(view,s,before,now)
        local c=view.coverage
        c.samples=c.samples+1
        if not s.motion_continuous or not before or not before.drawn or not now or not now.drawn then
            if s.continuous then c.pose_gaps=c.pose_gaps+1 end
            return
        end
        local calls=s.entry_calls
        if calls==nil then return end
        c.entry_samples=(c.entry_samples or 0)+1
        c.entry_calls=(c.entry_calls or 0)+calls
        c.same_signature=(c.same_signature or 0)+((calls==1 and not changed(before,now)) and 1 or 0)
        c.multiple_calls=(c.multiple_calls or 0)+(calls>1 and 1 or 0)
    end
    local function transition(e,before,now,calls)
        if not before or not now then return end
        if calls and calls>1 then e.result="multiple_calls"
        elseif changed(before,now) then e.result="different"
        elseif calls==1 then e.result="same_signature"
        elseif now.at<before.at then e.result="rewind"
        else return end
        e.last_old=before
        e.after=now
        e.delay=now.frame-e.frame
        e.entry_calls=calls
    end
    -- Record observations, never infer an entry from elapsed time or a frame rewind.
    -- The sample budget only bounds the trace. It is not a move window.
    local function trace(view,s,before,now)
        local log=view.events
        local last=log[#log]
        local edge=s.boost_pressed or s.driver_pressed or s.dodge_pressed
        local dirty=false
        if last and last.result=="pending" then
            if not s.motion_continuous then last.result="gap"
            elseif edge then last.result="superseded"
            else
                transition(last,before,now,s.entry_calls)
                if last.result=="pending" and s.frame_index-last.frame>=24 then last.result="no_change" end
            end
            dirty=last.result~="pending"
        end
        if edge then
            if #log>=96 then table.remove(log,1) end
            view.edge_count=view.edge_count+1
            local e={frame=s.frame_index,boost=s.boost_pressed,driver=s.driver_pressed,dodge=s.dodge_pressed,
                pressed=now,result=not now and "incomplete" or not now.drawn and "sheathed" or "pending"}
            if s.motion_continuous then
                e.before=before
                transition(e,before,now,s.entry_calls)
            end
            log[#log+1]=e
        end
        return edge or dirty
    end
    function mod.native2.diagnostic_stream(p,callback)
        local stream={}
        local previous,view,disabled
        local epoch=0
        -- The live interval never survives a session change. Keep the last
        -- non-empty trace in the existing status file so it can be reviewed
        -- after logout. Exclude callback state, ledger, requests and identities.
        local function finish()
            if not view or view.edge_count==0 then return end
            local last=view.events[#view.events]
            if last.result=="pending" then last.result="gap" end
            mod.stats.last_diagnostic={closed=true,weapon=p.id,epoch=view.epoch,frame_index=view.frame_index,
                ability_state=view.ability_state,entry_mode=view.entry_mode,edge_count=view.edge_count,
                motion_continuous=view.motion_continuous,continuous=view.continuous,events=view.events,
                capabilities=view.capabilities,field_read=view.field_read,coverage=view.coverage}
        end
        function stream.clear()
            if view then mod.status_dirty=true end
            finish()
            if mod.native2.read_entries then mod.native2.read_entries(nil,false) end
            previous=nil;view=nil;views[p.id]=nil
        end
        function stream.start()
            stream.clear()
            disabled=nil
        end
        function stream.open(row,confirm)
            if not disabled then
                local ok,key=pcall(scope,p,row,confirm)
                if ok and key then return key end
            end
            stream.clear()
        end
        function stream.deliver(key,row,sample,ctrl,motion,layer)
            if not key or stream.open(row,true)~=key then stream.clear();return false end
            local index,now=sample.frame_index,sample.time
            local continuous=previous and previous.key==key and previous.index+1==index
                and now>=previous.time and now-previous.time<=.25 or false
            if not continuous then
                finish()
                epoch=epoch+1
                view={epoch=epoch,data={},events={},edge_count=0,entry_mode=mod.native2.entry_mode or "poll",
                    coverage={first_frame=index,samples=0,pose_gaps=0}}
                views[p.id]=view
                mod.status_dirty=true
            end
            sample.epoch=epoch
            sample.continuous=continuous
            sample.ability_state=row.state
            sample.motion_continuous=continuous and layer~=nil and previous.layer==layer
                and previous.ctrl==ctrl and previous.motion==motion
            if mod.native2.read_entries then
                sample.entry_calls=mod.native2.read_entries(id(mod.cache.hunter),sample.motion_continuous)
            end
            local position=pose(sample)
            account(view,sample,previous and previous.pose,position)
            local dirty=trace(view,sample,previous and previous.pose,position)
            previous={key=key,index=index,time=now,ctrl=ctrl,motion=motion,layer=layer,pose=position}
            view.frame_index=index;view.ability_state=row.state
            view.capabilities=row.capabilities;view.field_read=row.field_read
            view.continuous=continuous;view.motion_continuous=sample.motion_continuous
            local ok,changed=pcall(callback,view.data,sample)
            if not ok then
                disabled=true
                stream.clear()
                mod.fail("diagnostics."..p.id,changed)
            elseif dirty or changed==true then mod.status_dirty=true end
            return true
        end
        return stream
    end
end
