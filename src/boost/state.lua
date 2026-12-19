-- MODULE boost/state
do
local initialize=(function()
-- Shared 14-weapon Boost Bracer resource state machine (profile units, skills, pauses, wound rewards).
return function(mod)
    local native=mod.bracer_native or mod.DEV
    local b={
        ready=false,paused=false,in_tent=false,hosted_view=nil,
        state={
            phase="inactive", -- "inactive" | "active" | "ending"
            reserve=native.boost_initial or native.boost_capacity or 300,
            remaining=0.0,
            duration=native.boost_seconds or 25.0,
            serial=0,
            reason="new session",
            action_hits=0,
            last_action=nil,
        },
    }
    mod.boost=b
    mod.stats.boost={activations=0,deactivations=0,hits=0,wound_rewards=0,counter_rewards=0}
    local st=mod.stats.boost
    local lastClock=nil

    -- Policy calls can arrive from a mounted engine outside its active tick.
    -- Select units by the actual ledger, never by the currently displayed weapon.
    local function units(s)
        if s==b.state then return native end
        return mod.DEV
    end
    function b.profile()
        local p=mod.active_plugin
        return p and p.hosted and mod.DEV or native
    end
    local function stock_cost(s) return units(s).boost_cost or 100 end

    -- One policy for native and hosted engines. Each engine advances its own
    -- action token exactly once, and retains its own presentation callbacks.
    local policy={}
    b.policy=policy
    function policy.stop(s,reason)
        s.phase="inactive";s.remaining=0;s.tail_unit=nil;s.tail_elapsed=0;s.reason=reason
    end
    function policy.credit(s,amount,rate)
        if not mod.valid(amount) or amount<=0 then return 0 end
        local n=math.min(math.max(0,(units(s).boost_capacity or 300)-s.reserve),amount*(rate or 1))
        s.reserve=s.reserve+n
        return n
    end
    -- Only an explicit activation may replace a live stock. Commit once,
    -- with no intermediate stop, refund, or extension of the old timer.
    function policy.can_pay(s,restart)
        return (s.phase=="inactive" or (restart==true and s.phase=="active" and s.remaining>0))
            and s.reserve+1e-6>=stock_cost(s)
    end
    function policy.pay(s,rate,reason,restart,permit)
        if mod.weapon_sdk and not mod.weapon_sdk.authorize(s,permit) then return false end
        if not policy.can_pay(s,restart) then return false end
        s.reserve=math.max(0,s.reserve-stock_cost(s))
        s.duration=(units(s).boost_seconds or 25.0)*(mod.valid(rate) and rate>=1 and rate<=4 and rate or 1)
        s.remaining=s.duration;s.phase="active";s.tail_unit=nil;s.tail_elapsed=0
        s.serial=(s.serial or 0)+1;s.reason=reason
        if mod.weapon_sdk and permit then mod.weapon_sdk.paid(s,permit) end
        return true
    end
    function policy.advance(owner,dt,token,finite,retain)
        local s=owner.state
        if s.phase=="active" and s.remaining<=0 then owner.stop("timer expired",true);return end
        if owner.paused or b.paused or b.in_tent or not mod.valid(dt) or dt<=0 or dt>(mod.DEV.passive_max_step_seconds or .25) then return end
        if s.phase=="active" then
            s.remaining=math.max(0,s.remaining-dt)
            if s.remaining<=0 then
                if finite and token then s.phase="ending";s.tail_unit=token;s.tail_elapsed=0
                else owner.stop("timer expired",true) end
            end
        elseif s.phase=="ending" then
            s.tail_elapsed=(s.tail_elapsed or 0)+dt
            if not finite or token~=s.tail_unit or (not retain and s.tail_elapsed>=8) then
                owner.stop("current move ended",true)
            end
        elseif s.phase=="inactive" then
            local rate=mod.bracer_rate and units(s)==native and mod.bracer_rate() or mod.DEV.boost_natural_per_second or 1
            owner.add(rate*dt,"natural")
        end
    end

    local skills={}
    function b.skill_rates(force)
        local h,now=mod.cache.hunter,os.clock()
        if not h then return 1,1 end
        if force or not skills.h or not mod.same(h,skills.h) or now>=skills.until_time then
            skills={h=h,until_time=now+.5,focus=1,prolong=1}
            local ok,skill=pcall(h.call,h,"get_HunterSkill")
            if ok and skill then
                local a,x=pcall(skill.call,skill,"getSkillConcentrationGaugeUpRate")
                local c,y=pcall(skill.call,skill,"getSkillPowerProlongeTimeRate(app.WeaponDef.TYPE)",mod.cache.wp_type)
                if a and mod.valid(x) and x>=1 and x<=4 then skills.focus=x end
                if c and mod.valid(y) and y>=1 and y<=4 then skills.prolong=y end
            end
        end
        return mod.cfg.boost_focus~=false and skills.focus or 1,mod.cfg.boost_prolonger~=false and skills.prolong or 1
    end

    local function hosted()
        local p=mod.active_plugin
        return p and p.hosted and p
    end
    function b.current()
        local p=hosted()
        if p then
            if mod.bracer_profiles and (p.external_hud or not p.engine) then return nil end
            return b.hosted_view
        end
        if mod.bracer_profiles and not mod.active_plugin then return nil end
        return b.state
    end
    function b.is_active()
        if mod.bracer_profiles and not mod.active_plugin then return false end
        if hosted() then
            local v=b.current()
            return v~=nil and v.phase=="active" and v.remaining>0
        end
        return b.state.phase=="active" and b.state.remaining>0.0
    end

    function b.can_activate()
        local p=hosted()
        if p then return p.can_activate() end
        if mod.bracer_profiles and not mod.active_plugin then return false end
        return mod.cfg.enabled and not b.paused and not b.in_tent and policy.can_pay(b.state,true)
    end

    function b.activate(reason,refreshIfActive,permit)
        local p=hosted();if p then return p.set_boost(true) end
        if not mod.cfg.enabled then return false,"disabled" end
        if not b.can_activate() then return false,"unavailable" end
        local _,prolongRate=b.skill_rates(true)
        if not policy.pay(b.state,prolongRate,reason or "activated",true,permit) then return false end
        st.activations=st.activations+1
        local plugin=mod.active_plugin
        if plugin and plugin.on_boost_start then
            local ok=pcall(plugin.on_boost_start,mod)
            if not ok and permit and mod.weapon_sdk then mod.weapon_sdk.presentation_failed(permit) end
        end
        return true
    end

    function b.deactivate(_,reason)
        local p=hosted();if p then return p.set_boost(false) end
        if b.state.phase=="inactive" then return false end
        policy.stop(b.state,reason or "ended")
        st.deactivations=st.deactivations+1
        local plugin=mod.active_plugin
        if plugin and plugin.on_boost_end then pcall(plugin.on_boost_end,mod,reason) end
        return true
    end

    function b.on_weapon_clear(reason)
        b.state.action_hits=0;b.state.last_action=nil;b.paused=false
        skills={};lastClock=nil
        if b.state.phase~="inactive" then b.deactivate(false,reason or "weapon_clear") end
    end
    -- Hand off reserve only within one hunter session. Checkpoints loaded by
    -- late hosted initialization must not supersede a live weapon switch.
    local function ledger(p)
        if not p or (p.bracer and p.bracer.external) then return nil end
        if p.hosted then return p.engine and p.engine.boost end
        return b
    end
    function b.leave(p,keep)
        local owner=ledger(p)
        if not keep then
            b.carry=nil;b.in_tent=false
            if mod.bracer_profiles then
                b.state.reserve=native.boost_initial;b.state.duration=native.boost_seconds
                b.state.serial=0
                if mod.cache.hunter then b.new_hunter=true end
            end
        elseif owner then
            -- Carry fractional stocks through the native observer without touching its gauge.
            local value=owner.state.reserve
            b.carry=mod.valid(value) and math.min(3,math.max(0,value/stock_cost(owner.state))) or nil
        end
        if not owner then return end
        if owner~=b then
            if owner.stop then owner.stop("weapon_change") else policy.stop(owner.state,"weapon_change") end
            owner.ignition=nil;owner.intent=nil;owner.dirty=true;owner.wb14_reserve=nil
        end
    end
    function b.enter(p)
        local owner=ledger(p)
        if not owner then return end
        -- Rebind only after the previous owner has surrendered its fractional stocks.
        local changed=owner==b and p.bracer and p.bracer.dev and p.bracer.dev~=native
        if changed then
            native=p.bracer.dev;mod.bracer_native=native
            b.state.duration=native.boost_seconds
        end
        if not changed and b.carry==nil and not b.new_hunter then return end
        local d=units(owner.state)
        local points=b.carry and b.carry*stock_cost(owner.state) or d.boost_initial or d.boost_capacity
        policy.stop(owner.state,"weapon_change")
        owner.state.reserve=points
        if owner~=b then
            owner.dirty=true
            if not owner.initialized then owner.wb14_reserve=points end
        end
        b.carry=nil;b.new_hunter=nil
    end
    function b.add_reserve(points)
        if mod.bracer_profiles and not mod.active_plugin then return 0 end
        if hosted() or b.paused or b.in_tent then return 0 end
        return policy.credit(b.state,points,b.skill_rates())
    end
    b.add=b.add_reserve
    function b.stop(reason) return b.deactivate(false,reason) end

    function b.record_hit(actionObj)
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return end
        if not mod.same(actionObj,b.state.last_action) then
            b.state.last_action=actionObj
            b.state.action_hits=0
        end
        local cap=mod.DEV.boost_hit_action_cap or 2
        if b.state.action_hits<cap then
            b.state.action_hits=b.state.action_hits+1
            mod.rules.reward(b.add_reserve,mod.DEV.boost_hit_points or 1)
            st.hits=st.hits+1
        end
    end

    function b.record_wound_break()
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return end
        st.wound_rewards=st.wound_rewards+1
        mod.rules.reward(b.add_reserve,native.boost_scar or stock_cost(b.state)*0.25)
    end

    function b.grant_counter(kind,points,extFrac)
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return false end
        local pts=tonumber(points) or 0
        if pts>0 then mod.rules.reward(b.add_reserve,pts) end
        st.counter_rewards=(st.counter_rewards or 0)+1
        b.state.last_counter_kind=kind
        return true
    end

    function b.observe_pause()
        local h=mod.cache.hunter
        if not h then b.paused=false;b.in_tent=false;return end
        local ok,tent=pcall(h.call,h,"get_IsInAllTent")
        if ok and type(tent)=="boolean" then b.in_tent=tent end
        local pm=mod.cache.pm
        local read,pause=pcall(function() return pm:get_field("_IsCurrentFramePause") end)
        local unknown=not ok or type(tent)~="boolean" or not read or type(pause)~="boolean"
        b.paused=b.in_tent or (read and pause==true) or (mod.player_attached~=nil and unknown)
    end
    function b.step(now)
        local dt=lastClock and now-lastClock or 0
        lastClock=now
        if hosted() then return end
        if not mod.cfg.enabled then
            if b.state.phase~="inactive" then b.stop("disabled") end
            return
        end
        if not mod.active_plugin or not mod.cache.hunter then return end
        local handling=mod.cache.handling
        if handling then
            local ok,ticks=pcall(handling.call,handling,"get_DeltaTime")
            if ok and mod.valid(ticks) then dt=ticks/60 end
        end
        local clip=mod.motion_player and mod.motion_player.active
        local finite=clip and (clip.stage=="spiral" or clip.stage=="kinsect_slash")
        policy.advance(b,dt,clip,finite,false)
    end

    function b.install()
        local htd=sdk.find_type_definition("app.HunterCharacter")
        if htd then
            local enterM=mod.try_bind_method("app.HunterCharacter","enterTent(app.mcHunterTentAction.TENT_TYPE)")
            if enterM then
                sdk.hook(enterM,function(args)
                    if mod.same(sdk.to_managed_object(args[2]),mod.cache.hunter) then b.in_tent=true end
                end,function(ret) return ret end)
            end
            local exitM=mod.try_bind_method("app.HunterCharacter","exitTent()") or mod.try_bind_method("app.HunterCharacter","exitTent")
            if exitM then
                sdk.hook(exitM,function(args)
                    if mod.same(sdk.to_managed_object(args[2]),mod.cache.hunter) then b.in_tent=false end
                end,function(ret) return ret end)
            end
        end
        b.ready=true
        return true
    end
end
end)()
initialize(mod)
end
