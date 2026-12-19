-- Ownership and handoff probes against the assembled host. No game calls.
local mode=player_case
local p=mod.weapons[10]
if mode=="controller_ig" or mode=="controller_cb" or mode=="controller_ls" then
    local stats=mod.stats.player
    local ledger=s
    if mode=="controller_ig" then
        assert(b.activate("test"));tick(4,.05)
        assert(sets==2 and p.ready and s.phase=="active")
        mod.motion_player.pending={}
        p.state.driver_input={}
    elseif mode=="controller_cb" then
        s.reserve=397.125;wpType=9;assert(mod.sync_player())
        ledger=o.state
        assert(b.policy.pay(ledger,1,"test",true));near(ledger.reserve,98.5625)
        if cb.quick then
            cb.cache.hunter=hunterObj
            assert(cb.driver115.can_settle({}))
            cb.driver115.drawing={};o.key_pending={};o.intent={}
            cb.quick.pending={};cb.axe.pending={}
        end
    else
        s.reserve=97.125;wpType=3;assert(mod.sync_player())
        native._WpOffBoostHoldSeconds=.3125
        near(b.carry,.485625)
    end
    local paid,seconds,serial=ledger.reserve,ledger.remaining,ledger.serial
    local swaps,gen,cost,carry=stats.swaps,stats.generation,sets,b.carry
    local plugin,hud,bank=mod.active_plugin,nh.instance,p.bank_part
    mod.input.queue("driver")
    ctrlObj=setmetatable({addr=ctrlObj.addr+1},{__index=ctrlObj})
    assert(not mod.input_weapon_is_current(hunterObj))
    if cb.quick and mode=="controller_cb" then assert(not cb.driver115.can_settle({})) end
    assert(mod.sync_player() and mod.sync_player())
    assert(plugin==mod.active_plugin and swaps==stats.swaps and stats.generation==gen+1)
    assert(ledger.reserve==paid and ledger.remaining==seconds and ledger.serial==serial and b.carry==carry)
    assert(nh.instance==hud and p.bank_part==bank and sets==cost and not mod.input.buf and mod.hotkey.release_required)
    assert(mod.stats.errors==0 and mod.input_weapon_is_current(hunterObj))
    if mode=="controller_ig" then
        assert(p.ready and not p.state.driver_input and not mod.motion_player.pending and ledger.phase=="active")
    elseif mode=="controller_cb" then
        assert(ledger.phase=="active" and seconds==25)
        if cb.quick then
            assert(not cb.driver115.drawing and not o.key_pending and not o.intent and o.disarmed)
            assert(not cb.quick.pending and not cb.axe.pending)
        end
    else
        assert(not b.current() and not nh.instance and not plugin.engine and native._WpOffBoostHoldSeconds==.3125)
    end
elseif mode=="invalid_claim" then
    assert(not model.claim("wp14","test",true) and not model.claim("wp10","",true))
    assert(not model.claim("wp10","test",false,"active") and not model.claim("wp10","test",true,"off"))
    assert(not model.released("wp10","test") and not model.has_provider(p))
elseif mode=="foreign_claim" or mode=="legacy_claim" then
    assert(b.activate("test"));tick(4,.05)
    assert(sets==2 and mesh.Enabled and mesh.DrawDefault and ms.state=="enabled")
    local n=sets
    local phase=mode=="foreign_claim" and "active" or nil
    assert(model.claim("wp10","external_source",true,phase))
    local waiting=not model.released("wp10","external_source")
    tick(2,.05)
    assert(waiting and model.released("wp10","external_source") and ms.state=="external")
    if mode=="legacy_claim" then
        assert(sets==n+2 and not mesh.Enabled and not mesh.DrawDefault and ms.restores==2)
    else
        assert(sets==n and mesh.Enabled and mesh.DrawDefault and ms.restores==0)
    end
elseif mode=="foreign_mid_release" then
    assert(b.activate("test"));tick(4,.05)
    assert(sets==2 and mesh.Enabled and mesh.DrawDefault)
    local old=mesh.call
    function mesh:call(k,v)
        local r=old(self,k,v)
        if k=="set_DrawDefault" and v==false then model.claim("wp10","other",true,"active") end
        return r
    end
    model.release()
    assert(sets==3 and mesh.Enabled and not mesh.DrawDefault and ms.restores==1)
elseif mode=="invalid_layer" then
    local n=0
    local obj={call=function(self,k)
        if k=="getLayerCount" then self.dead=true;return 1 end
        if k=="getLayer" then n=n+1;return layerObj end
        error(k)
    end}
    local v=mod.checked_layer(obj,0)
    assert(n==0 and not v)
elseif mode=="late_dead" or mode=="late_switch" or mode=="late_claim" then
    assert(b.activate("test"))
    local n,old=0,arm.call
    function arm:call(k,v)
        local result=old(self,k,v)
        if k=="get_DrawSelf" then
            n=n+1
            if n==3 then
                if mode=="late_dead" then mesh.dead=true
                elseif mode=="late_switch" then wpType=3
                else model.claim("wp10","other",true) end
            end
        end
        return result
    end
    local early=0
    local setter=mesh.call
    function mesh:call(k,v)
        if k:match("^set_") and (self.dead or wpType~=10) then early=early+1 end
        return setter(self,k,v)
    end
    model.sync(now,mod.presentation.active_state())
    model.sync(now+.05,mod.presentation.active_state())
    assert(n>=3 and sets==0 and early==0 and stale==0 and not ms.error)
    assert(ms.state=="write_rejected" or ms.state=="external")
    if mode=="late_claim" then
        assert(model.released("wp10","other") and model.claim("wp10","other",false))
        tick(5,.05)
        assert(sets==2 and ms.state=="enabled")
    end
elseif mode=="controller" then
    local initial=mod.stats.player.generation
    local old=mod.command_result.scope()
    mod.input.queue("driver")
    local prev=ctrlObj
    ctrlObj=setmetatable({addr=prev.addr+1},{__index=prev})
    local before=mod.command_result.current(old,p,hunterObj)
    mod.sync_player()
    assert(not before and not mod.command_result.current(old,p,hunterObj))
    assert(mod.stats.player.generation==initial+1 and not mod.input.buf)
    assert(mod.input_weapon_is_current(hunterObj) and mod.hotkey.release_required)
elseif mode=="teardown_redirect" or mode=="teardown_abort" then
    local original=p.on_teardown
    local entered=0
    local cb9=mod.weapons[9]
    local activate=cb9.on_activate
    function cb9.on_activate(...)
        entered=entered+1
        return activate(...)
    end
    function p.on_teardown(...)
        original(...)
        if mode=="teardown_redirect" then wpType=3 else isMasterFlag=false end
    end
    s.reserve=97.125
    wpType=9;mod.sync_player()
    local initial=entered
    local active,gauge=mod.stats.player.active_wp,b.carry
    isMasterFlag=true
    if mode=="teardown_redirect" then
        mod.sync_player()
        assert(mod.active_plugin==mod.weapons[3] and not nh.instance)
    end
    wpType=9;mod.sync_player()
    assert(initial==0 and active==-1 and mod.stats.player.active_wp==9 and entered==1)
    if mode=="teardown_redirect" then near(gauge,.485625);near(o.state.reserve,48.5625)
    else assert(not gauge);near(o.state.reserve,300) end
elseif mode=="ctrl_during_read" then
    local ctrlCalls=0
    local original=hunterObj.call
    local alt=setmetatable({addr=ctrlObj.addr+1},{__index=ctrlObj})
    function hunterObj:call(k,...)
        if k=="get_BaseActionController" then
            ctrlCalls=ctrlCalls+1
            if ctrlCalls>=2 then return alt end
        end
        return original(self,k,...)
    end
    wpType=9;mod.sync_player()
    assert(ctrlCalls>=2 and mod.stats.player.active_wp==-1 and not mod.cache.action_ctrl)
elseif mode=="paused_unreadable" or mode=="tent_unknown" then
    assert(not b.paused)
    if mode=="paused_unreadable" then
        function pmObj:get_field(k) if k=="_IsCurrentFramePause" then error("unreadable") end end
    else inTentFlag=nil end
    b.observe_pause()
    assert(b.paused and not b.can_activate())
    function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return false end end
    inTentFlag=false;b.observe_pause()
    assert(not b.paused and b.can_activate())
elseif mode=="during_activation" then
    s.reserve=97.125
    mod.input.queue("driver")
    local nextPlugin=mod.weapons[9]
    local old=nextPlugin.on_activate
    function nextPlugin.on_activate(...)
        old(...)
        wpType=3
    end
    wpType=9;mod.sync_player()
    local active,carry=mod.stats.player.active_wp,b.carry
    nextPlugin.on_activate=old
    mod.sync_player();wpType=9;mod.sync_player()
    assert(active==-1 and not mod.input.buf and mod.stats.player.active_wp==9)
    near(carry,.485625);near(o.state.reserve,48.5625)
elseif mode=="cycle" then
    local valid=true
    for i=1,25 do
        for _,amount in ipairs({0,0.125,97.125,199.999,200,399.875,540.8,599.875,600}) do
            s.reserve=amount
            mod.input.queue("driver")
            local gen=mod.stats.player.generation
            wpType=3;mod.sync_player()
            valid=valid and not b.current() and b.carry and math.abs(b.carry-amount/200)<1e-6
                and not mod.input.buf and not nh.instance and not mod.motion_player.active
            wpType=9;mod.sync_player()
            valid=valid and math.abs(o.state.reserve-amount*.5)<1e-6 and o.state.phase=="inactive"
                and o.state.remaining==0 and not b.carry
            wpType=10;mod.sync_player()
            valid=valid and mod.stats.player.generation==gen+3 and math.abs(s.reserve-amount)<1e-6
                and s.phase=="inactive" and s.remaining==0 and not b.carry
        end
    end
    assert(valid and mod.stats.errors==0 and stale==0)
elseif mode=="unknown_bridge" then
    s.reserve=197.125
    wpType=0
    while mod.weapons[wpType] do wpType=wpType+1 end
    mod.sync_player()
    local first=b.carry
    local unknown=mod.active_plugin==nil and not nh.instance
    wpType=3;mod.sync_player()
    local same=first==b.carry
    wpType=9;mod.sync_player()
    assert(unknown and same);near(o.state.reserve,98.5625)
elseif mode=="stale_callback" then
    local cmd=assert(hooks["app.PlayerUtil::checkCommandResult"])
    local count=0
    mod.command_result.add_handler("test",function()return true end,function()
        count=count+1
        return true
    end)
    local work={call=function()return hunterObj end}
    cmd.pre({[2]=work,[3]=0,[4]=990})
    assert(threadStorage.wb14_cmd)
    local old=ctrlObj
    ctrlObj=setmetatable({addr=old.addr+1},{__index=old})
    local result=cmd.post(0)
    assert(count==0 and result==0 and not threadStorage.wb14_cmd)
elseif mode=="expired_arm" or mode=="expired_ability" or mode=="expired_slinger" then
    local object,method,when
    if mode=="expired_arm" then object,method,when=arm,"call","get_Name"
    elseif mode=="expired_slinger" then object,method,when=owner,"call","get_Started"
    else object,method,when=ability,"get_field","_BoostCondition" end
    local read=object[method]
    object[method]=function(self,k,...)
        local result=read(self,k,...)
        if k==when then self.dead=true end
        return result
    end
    assert(b.activate("test"))
    model.sync(now,mod.presentation.active_state())
    assert(object.dead and sets==0 and stale==0 and ms.state=="fault")
    assert(ms.error:find("expired bracer reference",1,true))
elseif mode=="read_dies" then
    assert(b.activate("test"))
    local prior=mesh.call
    function mesh:call(k,v)
        local result=prior(self,k,v)
        if k=="get_Enabled" then self.dead=true end
        return result
    end
    model.sync(now,mod.presentation.active_state())
    assert(sets==0 and stale==0)
elseif mode=="transient_claim" then
    assert(b.activate("test"));tick(4,.05)
    assert(sets==2)
    assert(model.claim("wp10","A",true,"active"))
    assert(model.claim("wp10","A",false))
    model.release()
    assert(sets==2 and mesh.Enabled and mesh.DrawDefault)
elseif mode=="repeat_claim" then
    assert(b.activate("test"));tick(4,.05)
    assert(sets==2)
    assert(model.claim("wp10","A",true,"active"))
    assert(model.claim("wp10","A",true))
    assert(model.claim("wp10","B",true))
    tick(2,.05)
    assert(sets==2 and mesh.Enabled and mesh.DrawDefault)
elseif mode=="nested_sync" then
    s.reserve=97.125
    local original=p.on_teardown
    local a=0
    local target=mod.weapons[9]
    local enter=target.on_activate
    target.on_activate=function(...) a=a+1;return enter(...) end
    function p.on_teardown(...)
        p.on_teardown=original
        original(...)
        mod.sync_player()
    end
    wpType=9;mod.sync_player()
    assert(a==1 and mod.stats.player.active_wp==9);near(o.state.reserve,48.5625)
elseif mode=="cleanup_throw" or mode=="activate_throw" or mode=="damage_throw"
    or mode=="activate_reject" or mode=="rollback_throw" then
    local target=mod.weapons[9]
    s.reserve=97.125
    local calls,clear=0,0
    local activate,teardown,hud=target.on_activate,p.on_teardown,nh.on_weapon_switch
    function target.on_activate(...)
        calls=calls+1
        if mode=="activate_throw" or mode=="rollback_throw" then error("injected activation failure") end
        if mode=="activate_reject" then return false end
        return activate(...)
    end
    function nh.on_weapon_switch(...)
        clear=clear+1
        return hud(...)
    end
    if mode=="cleanup_throw" then
        function p.on_teardown(...) teardown(...);error("injected leave failure") end
    elseif mode=="rollback_throw" then
        local rollback=target.on_teardown
        function target.on_teardown(...) rollback(...);error("injected rollback failure") end
    elseif mode=="damage_throw" then
        local previous=mod.damage.release
        function mod.damage.release(...)
            mod.damage.release=previous
            error("injected damage release failure")
        end
    end
    mod.input.queue("driver")
    wpType=9
    mod.sync_player()
    mod.sync_player()
    local status=mod.stats.player
    assert(status.active_wp==-1 and not nh.instance and not mod.input.buf and clear>0 and mod.stats.errors>0)
    if mode=="activate_throw" or mode=="activate_reject" then
        assert(calls==1 and status.suspended_wp==9 and not status.blocked and status.recovery=="switch_weapon")
        if cb.quick then
            cb.cache.hunter=hunterObj
            assert(not cb.driver115.bound() and not cb.driver115.can_settle({}))
        end
        target.on_activate=activate
        wpType=10;assert(mod.sync_player())
        assert(not status.suspended_wp and not status.recovery and b.state.reserve==97.125)
        wpType=9;assert(mod.sync_player());near(o.state.reserve,48.5625)
    else
        local labels={damage_throw="damage.release",cleanup_throw="leave.wp10",rollback_throw="leave.wp09"}
        assert(calls==(mode=="rollback_throw" and 1 or 0) and status.blocked==labels[mode])
        assert(status.recovery=="reload" and not mod.cache.hunter and not b.carry)
        wpType=10;assert(not mod.sync_player() and not mod.active_plugin)
    end
elseif mode=="stale_ticket" then
    wpType=9;assert(mod.sync_player())
    cb.cache.hunter=hunterObj
    local driver=cb.driver115
    local ticket={}
    driver.tag(ticket,{})
    assert(ticket.wb14_generation==mod.stats.player.generation and driver.can_settle(ticket))
    cb.quick.pending=ticket;cb.axe.pending={};o.intent={};o.key_pending={}
    wpType=10;assert(mod.sync_player())
    assert(not cb.quick.pending and not cb.axe.pending and not o.key_pending and not o.intent)
    wpType=9;assert(mod.sync_player())
    local reserve,serial,seconds=o.state.reserve,o.state.serial,o.state.remaining
    assert(not driver.can_settle(ticket) and not o.pay(ticket,"sword"))
    assert(o.state.reserve==reserve and o.state.serial==serial and o.state.remaining==seconds)
    local fresh={};driver.tag(fresh,{})
    assert(driver.can_settle(fresh) and fresh.wb14_generation~=ticket.wb14_generation)
else error(mode) end
