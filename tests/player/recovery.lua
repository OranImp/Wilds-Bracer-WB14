-- Exercise registered manager callbacks across actual weapon switches.
local mode=player_case
local st=mod.stats.recovery
local hook=hooks[scarManager.."::changeState"]
if mode=="missing" or mode=="refused" then
    assert(not hook and not st.wound_ready and st.last_error=="wound_api_unavailable")
    assert(mod.alive and mod.stats.errors==0)
    return
end
assert(hook and scarHooks==1 and st.wound_ready)
local useCB=wpType==9
local owner=useCB and o or b
if useCB then
    switch(9)
    cb.cache.hunter=hunterObj;cb.cache.go=goObj
    local handling=mod.cache.handling
    function handling:get_type_definition() return {get_full_name=function()return "app.cHunterWp09Handling" end} end
    cb.cache.handling=handling
    o.restore(nil,"local","field");o.ready=true;o.paused=false;o.initialized=true
    o.session="local";o.quest="field"
else
    switch(test_slot or 10)
end
local s=owner.state
local cost=useCB and 100 or test_slot and 80 or 200
local seconds=useCB and 25 or test_slot and 17 or 24
local quarter=cost*.25
local function near(a,c) assert(math.abs(a-c)<1e-5,tostring(a).." expected "..tostring(c)) end
local function object(kind,addr,fields)
    local v=fields or {}
    function v:get_address() assert(not self.dead);return addr end
    function v:get_type_definition()
        assert(not self.dead);return {get_full_name=function()return kind end}
    end
    function v:get_field(k) assert(not self.dead);return self[k] end
    function v:call(k,...)
        assert(not self.dead)
        if type(self[k])=="function" then return self[k](self,...) end
        return self[k]
    end
    return v
end
local part=object("app.cEmModuleScar.cScarParts",3010,{_State=2,_ScarIndex=7})
local scar=object("app.cEmModuleScar",3011,{["getScarPartsFromScarIndex(System.Int32)"]=function(_,i)
    assert(i==7);return part
end})
-- The retail schema stores the enum on the Basic module, not the damage part.
local basic=object("app.cEmModuleBasic",3016,{Category=0})
local em=object("app.cEnemyContext",3012,{get_Scar=scar,Basic=basic})
local holder=object("app.cEnemyContextHolder",3013,{_Em=em})
local manager=object(scarManager,3014,{get__Context=holder})
local info=object("app.EnemyScar.CreateInfo",3015,{_Attacker={owner=hunterObj}})
local function pre(target)
    return hook.pre({[2]=manager,[3]=7,[4]=target,[5]=info})
end
local function post(result)
    assert(hook.post(result)==result and not threadStorage.wb14_wound)
end
local function change(target)
    pre(target)
    part._State=target
    post(1)
end
local function break_wound() change(3) end
local function grow() change(2) end
local function pay()
    assert(b.policy.pay(s,1,"verified",true))
    assert(s.duration==seconds and s.remaining==seconds and s.recovery_count==0)
end
s.phase="inactive";s.reserve=cost*2;s.remaining=0;s.duration=seconds
local function focus(value)
    if useCB then cb.skills.rate=function(key)return key=="focus" and value or 1 end
    else b.skill_rates=function()return value,1 end end
end
if mode=="timed" then
    for _,label in ipairs({"natural","combat"}) do
        combat=label=="combat"
        local from=s.reserve
        local rate=(combat and 4 or 1)*cost/200
        for n=1,40 do b.policy.advance(owner,.25) end
        local receipt=assert(st.timed[mod.active_plugin.id.."_"..label])
        near(receipt.elapsed,10);near(receipt.before,from);near(receipt.after,s.reserve)
        near(receipt.rate,rate);near(receipt.focus,1);near(receipt.points,10*rate)
        assert(receipt.frames==40 and not st.passive)
    end
    b.policy.advance(owner,.25);assert(st.passive.frames==1)
    s.reserve=cost*3-.01;b.policy.advance(owner,.25)
    assert(not st.passive and s.reserve==cost*3)
    pay();b.policy.advance(owner,.25);assert(not st.passive)
elseif mode=="split_window" then
    -- Neither combat, a change to the ledger, nor time spent paused can
    -- finish a natural window. Use a non-divisor of ten on the last step.
    local key=mod.active_plugin.id.."_natural"
    local function step(dt)
        now=now+dt
        b.policy.advance(owner,dt)
    end
    combat=false
    for i=1,39 do step(.25) end
    combat=true;step(.1);combat=false;step(.2)
    near(st.passive.elapsed,.2);assert(not st.timed[key])
    break_wound();assert(not st.passive)
    for i=1,39 do step(.25) end
    local before=s.reserve
    owner.paused=true;step(.2);step(.2);owner.paused=false
    near(s.reserve,before)
    for i=1,39 do step(.25) end
    step(.2);assert(not st.timed[key])
    step(.1)
    local receipt=assert(st.timed[key])
    near(receipt.elapsed,10.05);near(receipt.before,before)
    near(receipt.points,10.05*cost/200);near(receipt.after,s.reserve)
    assert(receipt.frames==41 and not st.passive)
elseif mode=="focus_window" then
    local key=mod.active_plugin.id.."_natural"
    combat=false
    for i=1,39 do b.policy.advance(owner,.25) end
    local before=s.reserve
    focus(1.25)
    for i=1,39 do b.policy.advance(owner,.25) end
    assert(not st.timed[key])
    b.policy.advance(owner,.25)
    local receipt=assert(st.timed[key])
    near(receipt.before,before);near(receipt.elapsed,10);near(receipt.focus,1.25)
    near(receipt.points,10*1.25*cost/200)
    -- The wound grant ignores Focus even when the routine rate is boosted.
    before=s.reserve;break_wound();near(s.reserve-before,quarter)
elseif mode=="inactive" then
    break_wound()
    near(s.reserve,cost*2+quarter);assert(s.remaining==0 and st.wounds==1 and st.seconds==0)
elseif mode=="natural" then
    b.policy.advance(owner,.25)
    near(s.reserve,cost*2+cost/200*.25)
    combat=true;b.policy.advance(owner,.25)
    near(s.reserve,cost*2+cost/200*1.25)
    pay();local prior=s.reserve
    b.policy.advance(owner,.25)
    near(s.reserve,prior);near(s.remaining,seconds-.25)
elseif mode=="capped_limit" then
    pay();s.reserve=3*cost-3.5*quarter
    for i=1,4 do
        if i>1 then grow() end
        b.policy.advance(owner,.1)
        local before=s.remaining
        break_wound()
        near(s.remaining-before,i<4 and 10 or 0)
        near(st.last.points,i<4 and quarter or quarter/2)
    end
    near(s.reserve,3*cost);assert(s.recovery_count==3 and st.wounds==4)
elseif mode=="clash_fourth" then
    pay();s.remaining=2
    for i=1,3 do if i>1 then grow() end;break_wound() end
    assert(useCB and cb.rewards.claim("clash","valid"))
    assert(s.remaining==32 and s.recovery_count==3 and st.last.kind=="clash")
    assert(st.last.points==100 and st.last.seconds==0 and st.wounds==3)
elseif mode=="limit" or mode=="mixed" then
    pay();s.remaining=2
    local held=s.serial
    if mode=="mixed" then
        assert(useCB and cb.rewards.claim("clash","valid"))
        assert(not cb.rewards.claim("clash","valid"))
        near(s.remaining,6)
    end
    for i=1,4 do
        if i>1 then grow() end
        break_wound()
        local sum=mode=="limit" and math.min(3,i)*10 or 4+math.min(2,i)*10
        near(s.remaining,2+sum);near(s.duration,math.max(seconds,2+sum))
        near(s.reserve,mode=="limit" and cost+i*quarter or math.min(3*cost,2*cost+i*quarter))
        assert(s.serial==held and st.wounds==i and st.seconds==sum and st.extensions<=3)
        local receipt=st.recent_rewards[#st.recent_rewards]
        assert(receipt==st.last and receipt.serial==held and receipt.kind=="wound")
        near(receipt.requested,quarter);near(receipt.after-receipt.before,receipt.points)
        near(receipt.timer_after-receipt.timer_before,receipt.seconds)
        assert(receipt.count==math.min(3,i+(mode=="mixed" and 1 or 0)))
        if i==4 then assert(receipt.seconds==0 and receipt.points==quarter) end
    end
    pay();grow();break_wound()
    assert(s.remaining==seconds+10 and s.duration==seconds+10 and s.recovery_count==1)
elseif mode=="checkpoint" or mode=="old_checkpoint" or mode=="bad_count" or mode=="big_duration" then
    assert(useCB)
    pay()
    for i=1,3 do if i>1 then grow() end;break_wound() end
    assert(s.recovery_count==3 and s.remaining==55)
    o.checkpoint()
    local saved=assert(savedFiles[o.state_file])
    assert(saved.recovery_count==3 and saved.remaining==55 and saved.duration==55)
    if mode=="old_checkpoint" then saved.recovery_count=nil;saved.duration=25;saved.remaining=17 end
    if mode=="bad_count" then saved.recovery_count=-1 end
    if mode=="big_duration" then saved.duration=131 end
    s.remaining=1;s.recovery_count=0
    o.restore(saved,"local","field")
    if mode=="big_duration" then
        assert(s.phase=="inactive" and s.remaining==0)
    else
        near(s.remaining,saved.remaining)
        assert(s.recovery_count==3)
        grow();break_wound();near(s.remaining,saved.remaining)
    end
elseif mode=="hud" then
    ready=true
    d2dInitCb();d2dPaintCb();d2dPaintCb();tick(3,.016)
    s.reserve=cost*2;pay()
    s.remaining=4
    tick(2,.016)
    local before=s.remaining
    local nh=mod.native_hud
    assert(nh.stats.controls==9 and nh.stats.binding=="catalog" and nh.is_drawing())
    break_wound();near(s.remaining,before+10)
    tick(2,.016)
    near(values.Gauge_Current,s.reserve*200/cost)
    near(values.Gauge_Timer,100*s.remaining/s.duration)
    assert(values.Gauge_Timer>50 and nh.is_drawing())
elseif mode=="full" then
    pay();s.reserve=cost*3;break_wound()
    near(s.reserve,cost*3);near(s.remaining,seconds+10)
    assert(st.last.points==0 and st.last.seconds==10)
elseif mode=="regrow_offscreen" then
    pay()
    part._RecoverCount=0;part["<TearCount>k__BackingField"]=1
    break_wound()
    part._State=2;part._RecoverCount=1
    break_wound()
    assert(st.wounds==2 and st.seconds==20)
elseif mode=="duplicate" then
    pay();break_wound();break_wound()
    part._State=2;break_wound()
    assert(st.wounds==1 and st.duplicates==1 and s.recovery_count==1)
    grow();break_wound();assert(st.wounds==2)
elseif mode=="timeout" or mode=="ending" then
    pay();s.remaining=0
    if mode=="ending" then s.phase="ending" end
    break_wound()
    near(s.reserve,cost+quarter);assert(s.remaining==0 and st.seconds==0)
elseif mode:match("^key_") or mode:match("^ctx_") or mode:match("^via_") or mode=="hit" or mode=="weak" or mode=="small" or mode=="sensor" or mode=="other_hit"
    or mode=="animal" or mode=="bad_damage" or mode=="shell" or mode=="sensor_contact" or mode=="contact_swap"
    or mode=="invalid_then_valid" or mode=="no_category" or mode=="stale_target" or mode=="bad_attack"
    or mode=="missing_basic" or mode=="missing_holder" or mode=="reflect_error" or mode=="wrong_basic" then
    local inherited=mode=="key_small" or mode=="key_small_weak" or mode=="key_small_change"
        or mode=="key_small_sequence"
    local category=(inherited or mode=="small" or mode=="via_small" or mode=="key_enum" or mode=="key_hit") and 1 or 0
    local attack=object("app.cAttackParamPl",3020,{_Attack=80,_FixAttack=20,_WeaponType=wpType,_IsSensor=mode=="sensor"})
    local damage=object("app.cDamageParamEm",3021,{IsHitWeakPoint_Parts=false,IsHitWeakPoint_Scar=mode=="weak"})
    basic.Category=category
    damage._Category=category==1 and 0 or 1
    local enemy=object("app.EnemyCharacter",3022,{get_ContextHolder=holder})
    local lookups=0
    if mode:match("^ctx_") then
        enemy.get_ContextHolder=nil
        local function getter(name,kind,params)
            return {get_name=function()return name end,get_num_params=function()return params or 0 end,
                get_return_type=function()return {get_full_name=function()return kind end} end}
        end
        local props={
            getter("get_EnemyContext","app.cEnemyContext"),
            getter("get__Context","app.cEnemyContextHolder"),
            getter("get_TargetContext","app.cEnemyContext"),
            getter("get_EmContext","app.cEnemyContext",1),
            getter("get_Context","app.cHunterContext"),
        }
        local td=enemy:get_type_definition()
        function td:get_methods() lookups=lookups+1;return props end
        function enemy:get_type_definition() return td end
        local function wrong() lookups=lookups+100;return em end
        enemy.get_TargetContext=wrong;enemy.get_EmContext=wrong;enemy.get_Context=wrong
        if mode=="ctx_direct" then enemy.get_EnemyContext=em
        elseif mode=="ctx_holder" then enemy.get__Context=holder
        elseif mode=="ctx_declined" then
            enemy.get_EnemyContext=object("app.cHunterContext",3040,{Basic=basic})
        elseif mode=="ctx_next" then
            enemy.get_EnemyContext=function() error("not ready") end
            enemy.get__Context=holder
        end
    end
    local target=object("via.GameObject",3023,{get_Tag="Enemy",["getComponent(System.Type)"]=enemy})
    local hit=object("app.HitInfo",3024,{["<AttackData>k__BackingField"]=attack,["<DamageData>k__BackingField"]=damage,
        ["<AttackOwner>k__BackingField"]=mode=="other_hit" and object("via.GameObject",3999) or goObj,["<DamageOwner>k__BackingField"]=target,
        ["<AttackIndex>k__BackingField"]=object("idx",3025,{_Index=2})})
    local key_fallback=mode=="key_ignored" or mode=="key_wrong_enum" or mode=="key_failed"
    if mode:match("^key_") then
        enemy.get_ContextHolder=nil
        local function member(name,kind)
            local function ty()return {get_full_name=function()return kind end}end
            return {get_name=function()return name end,get_num_params=function()return 0 end,
                is_static=function()return false end,get_type=ty,get_return_type=ty}
        end
        local function props(o,methods,fields)
            local td=o:get_type_definition()
            function td:get_methods()return methods end
            function td:get_fields()return fields end
            function o:get_type_definition()return td end
        end
        local kt="app.TARGET_ACCESS_KEY"
        local key={}
        local old=sdk.find_type_definition
        function sdk.find_type_definition(kind)
            if kind~="app.TargetAccessKeyUtil" then return old(kind) end
            return {get_method=function(_,name)
                assert(name=="getEnemyContext(app.TARGET_ACCESS_KEY, System.Boolean)")
                return {call=function(_,receiver,k,flag)
                    assert(not receiver and k==key and flag==false)
                    if mode=="key_failed" then error("not ready") end
                    if mode=="key_swapped" then hit["<DamageOwner>k__BackingField"]=goObj end
                    return em
                end}
            end}
        end
        local list={member("get_TargetContext","app.cEnemyContext")}
        local attrs={}
        if inherited then
            -- A child member exists, but the only populated context is
            -- declared on the parent. Never substitute the part's category.
            damage.IsHitWeakPoint_Parts=mode=="key_small_weak"
            attrs[1]=member("_AccessKey",kt)
            enemy._AccessKey=nil;enemy._Context=holder
            local base={get_methods=function()return {} end,
                get_fields=function()return {member("_Context","app.cEnemyContextHolder")} end}
            props(enemy,list,attrs)
            local td=enemy:get_type_definition()
            function td:get_parent_type()return base end
        elseif mode=="key_enum" or mode=="key_wrong_enum" then
            list[2]=member("get_Category",mode=="key_enum" and "app.EnemyDef.CATEGORY" or "app.user_data.EmParamParts.INDEX_CATEGORY")
            enemy.get_Category=1
        elseif mode=="key_mini" then
            local kind="app.EnemyCharacter.MINI_COMPONENT_HOLDER"
            attrs[1]=member("_MiniComponentHolder",kind)
            enemy._MiniComponentHolder=object(kind,3090,{_ScarManager=object(scarManager,3091,{get__Context=holder,get_GameObject=target})})
        elseif mode=="key_base" or mode=="key_base_ctx" or mode=="key_base_hit" then
            local receiver=mode=="key_base_hit" and hit or enemy
            local name=mode=="key_base_hit" and "get_DamageOwnerKey" or mode=="key_base_ctx"
                and "get_EnemyContext" or "get_SelfAccessKey"
            local base={get_methods=function()
                return {member("get_AttackOwnerKey",kt),member(name,mode=="key_base_ctx" and "app.cEnemyContext" or kt)}
            end,get_fields=function() return {} end}
            props(receiver,list,{})
            local td=receiver:get_type_definition()
            function td:get_parent_type() return base end
            receiver[name]=mode=="key_base_ctx" and em or key
            receiver.get_AttackOwnerKey=function() error("wrong side") end
        elseif mode=="key_self" then
            list[2]=member("get_TargetAccessKey",kt)
            enemy.get_TargetAccessKey=key
        else
            local side=mode=="key_ignored" and "Attack" or "Damage"
            if mode=="key_field" then
                props(hit,{},{member("<DamageOwnerKey>k__BackingField",kt)})
                hit["<DamageOwnerKey>k__BackingField"]=key
            else
                props(hit,{member("get_"..side.."OwnerKey",kt)},{})
                hit["get_"..side.."OwnerKey"]=key
            end
        end
        if not inherited and mode~="key_base" and mode~="key_base_ctx" then props(enemy,list,attrs) end
    end
    local lookup_error=({via_absent="component",via_foreign="owner",via_switched="changed",
        via_bad_holder="holder",via_bad_context="context",via_error="reflection"})[mode]
    local lookups_via=0
    if mode:match("^via_") then
        if mode~="via_direct" then enemy.get_ContextHolder=nil end
        -- Use the hit's own manager, not the one used by the wound hook.
        local m=object(scarManager,3050,{get_GameObject=target,get__Context=holder})
        local other=object("via.GameObject",3051,{get_Tag="Enemy"})
        target["getComponent(System.Type)"]=function(_,kind)
            if kind=="app.EnemyCharacter" then
                if mode=="via_tag_only" then return nil end
                return enemy
            end
            assert(kind==scarManager)
            lookups_via=lookups_via+1
            if mode=="via_absent" then return nil end
            if mode=="via_foreign" then m.get_GameObject=other end
            if mode=="via_switched" or mode=="via_retarget" then
                m.get_GameObject=target
                hit["<DamageOwner>k__BackingField"]=target
                function m:get__Context()
                    if mode=="via_switched" then self.get_GameObject=other
                    else hit["<DamageOwner>k__BackingField"]=other end
                    return holder
                end
            end
            if mode=="via_bad_holder" then m.get__Context=object("other",3052,{_Em=em}) end
            if mode=="via_bad_context" then
                m.get__Context=object("app.cEnemyContextHolder",3053,{_Em=object("other",3054,{Basic=basic})})
            end
            if mode=="via_error" then function m:get__Context() error("missing context") end end
            return m
        end
    end
    if mode=="animal" then basic.Category=2 end
    if mode=="shell" then target.get_Tag="EnemyShell" end
    if mode=="bad_damage" then damage.dead=true end
    if mode=="stale_target" then target.dead=true end
    if mode=="bad_attack" then attack._Attack=0/0 end
    if mode=="sensor_contact" then damage.IsSensorCollision=true end
    local fallback_reason=(key_fallback or lookup_error) and "holder" or ({ctx_declined="holder_type",no_category="category",missing_holder="holder",missing_basic="basic",
        wrong_basic="basic",reflect_error="reflection"})[mode]
    if mode=="no_category" then basic.Category=nil end
    if mode=="missing_holder" then enemy.get_ContextHolder=nil end
    if mode=="missing_basic" then em.Basic=nil end
    if mode=="wrong_basic" then em.Basic=object("other",3031,{Category=0}) end
    if mode=="reflect_error" then enemy.get_ContextHolder=function()error("unavailable")end end
    if mode=="contact_swap" then
        function basic:get_field(k) assert(k=="Category");wpType=3;return 0 end
    end
    local function strike()
        if useCB then
            o.unit={finite=true};o.hit_seen={};o.hit_awarded=0
            o.hit(hunterObj,hit);o.hit(hunterObj,hit)
        else
            local f=assert(hooks["app.HunterCharacter::evHit_AttackPostProcess"])
            f.pre({[2]=hunterObj,[3]=hit});f.post(0)
        end
    end
    if mode=="key_small_sequence" then
        -- One continuous ledger, including frame jitter and real countdown
        -- between four distinct wound events. No timer or stock resets.
        local function elapse(t)
            for i=1,60*t do
                local dt=1/60+(i%2==0 and .002 or -.002)
                now=now+dt;b.policy.advance(owner,dt)
            end
        end
        combat=false
        elapse(10)
        near(s.reserve,2*cost+cost/20)
        combat=true;strike()
        local added=.25*cost/200
        near(s.reserve,2*cost+cost/20+added)
        pay()
        local serial=s.serial
        for i,delay in ipairs({3,7,10,11}) do
            elapse(delay)
            if i>1 then grow() end
            break_wound()
            assert(s.serial==serial and st.last.kind=="wound" and st.last.seconds==(i<=3 and 10 or 0))
            near(st.last.points,quarter)
        end
        near(s.remaining,seconds+30-31)
        near(s.reserve,2*cost+cost/20+added)
        assert(st.contacts==1 and st.wounds==4 and st.extensions==3 and not st.fallbacks)
        return
    end
    if mode=="key_small_change" then
        -- Same reflection layout, different monster class on the next hit.
        -- A cached large-target multiplier would give ten times too much.
        basic.Category=0;strike()
        local first=assert(st.recent_hits[1])
        near(first.points,2.5*cost/200);assert(first.category==0)
        pay();focus(1.25)
        basic.Category=1;strike()
        local next_hit=assert(st.recent_hits[2])
        near(next_hit.requested,first.requested/50);near(next_hit.points,first.points/50*1.25)
        assert(next_hit.category==1 and not next_hit.weak and next_hit.focus==1.25 and not st.fallbacks)
        return
    end
    local reward=(mode:match("^key_") and not key_fallback and mode~="key_swapped" or mode=="weak" or mode=="small" or mode=="hit" or mode=="invalid_then_valid"
        or mode=="ctx_direct" or mode=="ctx_holder" or mode=="ctx_next"
        or mode=="via_direct" or mode=="via_large" or mode=="via_small") and
        ((mode=="weak" or mode=="key_small_weak") and 5 or 2.5)*(category==1 and .1 or 1)*cost/200 or (fallback_reason and 1 or 0)
    if mode=="invalid_then_valid" then
        damage.IsSensorCollision=true;strike();strike();damage.IsSensorCollision=false
        assert(st.contacts==0 and s.reserve==2*cost)
    end
    strike();near(s.reserve,2*cost+reward)
    if mode=="contact_swap" then wpType=useCB and 9 or 10 end
    if mode=="via_retarget" or mode=="key_swapped" then hit["<DamageOwner>k__BackingField"]=target end
    pay();strike();near(s.reserve,cost+reward*(fallback_reason and 2 or 1.2))
    if fallback_reason then
        assert(st.fallbacks==2 and st.last_fallback==fallback_reason)
    elseif reward>0 then assert((st.fallbacks or 0)==0 and st.last_category==category) end
    assert(st.contacts==(reward==0 and 0 or 2))
    assert(#st.recent_hits==st.contacts)
    for i,r in ipairs(st.recent_hits) do
        assert(r.weapon==mod.active_plugin.id and r.seq==i and r.attack==80 and r.fixed==20)
        assert(r.phase==(i==1 and "inactive" or "active"))
        local delta=reward*((i==1 or fallback_reason) and 1 or .2)
        near(r.requested,delta);near(r.points,delta);near(r.after-r.before,delta)
        if inherited then
            assert(r.source=="_Context" and r.category==1 and not r.fallback and r.focus==1)
            assert(r.weak==(mode=="key_small_weak"))
        end
    end
    if mode:match("^via_") then
        assert(st.errors==0 and not st.last_error)
        if mode=="via_direct" then
            assert(lookups_via==0 and not st.scar_lookup and st.context_source=="get_ContextHolder")
        elseif lookup_error then
            assert(st.scar_lookup==lookup_error and not st.scar_contacts and not st.context_source)
        elseif mode=="via_retarget" or mode=="via_tag_only" then
            assert(st.contacts==0 and not st.scar_contacts and not st.fallbacks)
        else
            assert(st.scar_contacts==2 and st.context_source=="mcEnemyScarManager.get__Context")
            assert(st.scar_lookup=="ready" and not st.last_fallback and lookups_via==2)
        end
    end
    if mode:match("^key_base") then
        local evidence=mode=="key_base_hit" and st.hit_schema or st.enemy_schema
        assert(evidence.layers==2 and #evidence.candidates>=2 and st.context_source)
    end
    if mode:match("^ctx_") then
        assert(lookups==1 and st.context_metadata)
        if mode=="ctx_declined" then assert(not st.context_source)
        else assert(st.context_source==(mode=="ctx_direct" and "get_EnemyContext" or "get__Context")) end
    end
    near(s.remaining,seconds);assert(st.seconds==0)
else
    pay()
    if mode=="foreign" then info._Attacker.owner={} end
    if mode=="no_key" then info._Attacker=nil end
    if mode=="no_context" then holder._Em=nil end
    if mode=="tent" then inTentFlag=true end
    if mode=="pause" then b.paused=true end
    if mode=="healed" then part._State=4 end
    if mode=="wrong_index" then part._ScarIndex=8 end
    if mode=="disabled" then mod.cfg.enabled=false end
    if mode=="unready" then o.ready=false end
    if mode=="no_master" then isMasterFlag=false end
    if mode=="failed_read" then manager.call=function()error("bad getter")end end
    if mode=="other_provider" then switch(3) end
    pre(3)
    if mode~="unchanged" then part._State=3 end
    if mode=="late_pause" then b.paused=true end
    if mode=="retired" then part.dead=true end
    if mode=="swap" then wpType=useCB and 10 or 9 end
    if mode=="roundtrip" then switch(3);switch(useCB and 9 or 10) end
    if mode=="serial" then s.serial=s.serial+1 end
    if mode=="session" then o.session="new" end
    if mode=="quest" then o.quest="new" end
    if mode=="lost_owner" then mod.active_plugin=nil end
    local prior,t=s.reserve,s.remaining
    post(mode=="denied" and 0 or 1)
    assert(st.wounds==0 and st.seconds==0 and not st.last)
    near(s.reserve,prior);near(s.remaining,t)
    if mode=="failed_read" then assert(st.errors==1 and st.last_error=="before") end
end
assert(st.errors==(mode=="failed_read" and 1 or 0) and mod.stats.errors==0,mod.stats.error)
