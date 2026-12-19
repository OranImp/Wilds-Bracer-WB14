-- Player-only recovery. The original 1.20 provider owns wp03. WB14 uses
-- each registered weapon's real ledger and never starts a second clock.
do
    local api={}
    mod.recovery=api
    local st={wounds=0,clashes=0,seconds=0,extensions=0,duplicates=0,errors=0,contacts=0,
        recent_hits={},recent_rewards={},timed={}}
    mod.stats.recovery=st
    local live=mod.live
    local function same(a,b) return live(a) and live(b) and mod.same(a,b) end
    local function field(obj,name)
        if live(obj) then return obj:get_field(name) end
    end
    local function call(obj,name,...)
        if live(obj) then return obj:call(name,...) end
    end
    -- Keep only scalar receipts. Multiple callbacks may run between status
    -- writes. Never store a live actor, controller or native hit in the log.
    local function remember(rows,event,limit)
        if #rows==limit then table.remove(rows,1) end
        rows[#rows+1]=event
    end
    local function current()
        local p=mod.active_plugin
        local b,c=mod.boost,mod.cache
        if not p or p.wp_type==3 or not p.bracer or p.bracer.external or mod.weapons[p.wp_type]~=p
            or mod.bracer_profiles[p.id]~=p.bracer or c.wp_type~=p.wp_type or not mod.alive or not mod.cfg.enabled
            or b.paused or b.in_tent or not mod.input_weapon_is_current(c.hunter)
            or field(c.pm,"_IsCurrentFramePause")~=false or call(c.hunter,"get_IsInAllTent")~=false then return end
        local owner=b
        if p.hosted then
            local e=p.engine
            if not (e and e.wb14==mod and e.alive and e.cfg.enabled and same(e.cache.hunter,c.hunter)
                and e.boost and e.boost.ready and e.boost.initialized and not e.boost.paused) then return end
            owner=e.boost
        end
        if p==mod.active_plugin and c==mod.cache and mod.input_weapon_is_current(c.hunter) then
            return owner,p
        end
    end
    -- The stock conversion is separate from real seconds. A full stock is
    -- 200 on the native HUD, 100 in the shield ledger.
    function api.rate(s)
        if s==mod.boost.state then return mod.bracer_rate() end
        local ok,combat=pcall(call,mod.cache.hunter,"get_IsCombat")
        local mode=ok and type(combat)=="boolean" and (combat and "combat" or "natural") or "unknown"
        return (ok and combat==true and 4 or 1)*mod.DEV.boost_cost/200,mode
    end
    function api.passive(owner,dt)
        local s=owner.state
        local rate,mode=api.rate(s)
        local before=s.reserve
        owner.add(rate*dt,"natural")
        local p=mod.active_plugin
        local focus=s.last_credit_rate
        local gen=mod.stats.player.generation
        local now=os.clock()
        local window=st.passive
        local units=s==mod.boost.state and mod.bracer_native or mod.DEV
        if not p or mode=="unknown" or s.reserve>=units.boost_capacity or s.reserve<=before
            or not mod.valid(focus) then st.passive=nil;return end
        if not window or window.generation~=gen or window.serial~=s.serial or window.weapon~=p.id
            or window.mode~=mode or window.after~=before or window.rate~=rate or window.focus~=focus
            or now<window.time or now-window.time>.3 then
            window={weapon=p.id,generation=gen,serial=s.serial,mode=mode,rate=rate,focus=focus,
                before=before,elapsed=0,frames=0}
            st.passive=window
        end
        window.frames=window.frames+1;window.time=now
        window.elapsed=window.elapsed+dt;window.after=s.reserve
        window.points=s.reserve-window.before
        if window.elapsed>=10-1e-6 then
            st.timed[p.id.."_"..mode]=window
            st.passive=nil;mod.status_dirty=true
        end
    end
    function api.reset(s)
        s.recovery_count=0;st.passive=nil
    end
    local function extend(owner,kind)
        local s=owner.state
        local count=s.recovery_count or 0
        if (kind~="wound" and kind~="clash") or s.phase~="active" or not mod.valid(s.remaining)
            or s.remaining<=0 or not mod.valid(s.duration) or s.duration<s.remaining
            or not mod.valid(count) or count<0 or count%1~=0 or count>=3 then return 0 end
        local seconds=kind=="wound" and 10 or 4
        -- Give back elapsed time first. If the grant exceeds it, the excess
        -- increases the span shown by GUI025000. No new payment or cue.
        s.recovery_count=count+1
        s.remaining=s.remaining+seconds
        s.duration=math.max(s.duration,s.remaining)
        st.extensions=st.extensions+1
        st.seconds=st.seconds+seconds
        return seconds
    end
    local function report(owner,p,kind,points,seconds,prior,before,requested)
        if kind=="clash" then st.clashes=st.clashes+1 else st.wounds=st.wounds+1 end
        st.last={weapon=p.id,kind=kind,points=points,seconds=seconds,
            count=owner.state.recovery_count or 0,serial=owner.state.serial,phase=owner.state.phase,
            seq=st.wounds+st.clashes,generation=mod.stats.player.generation,
            before=prior,after=owner.state.reserve,requested=requested,
            timer_before=before,timer_after=owner.state.remaining}
        remember(st.recent_rewards,st.last,8)
        st.passive=nil
        mod.status_dirty=true
    end
    local function award(owner,p,kind,points)
        -- The 1.20 event grants are fixed. Focus belongs to normal recovery.
        local prior,before=owner.state.reserve,owner.state.remaining
        local added=mod.boost.policy.credit(owner.state,points,1)
        local seconds=extend(owner,kind)
        report(owner,p,kind,added,seconds,prior,before,points)
        return added,seconds
    end
    function api.clash(owner,points)
        local now,p=current()
        if not now or owner~=now or not p.hosted or not mod.valid(points) or points<=0 then return 0,0 end
        return award(owner,p,"clash",points)
    end
    function api.wound(expected)
        local owner,p=current()
        if not owner or owner~=expected then return false end
        if p.hosted then
            local points,seconds=award(owner,p,"wound",p.engine.DEV.boost_wound_points)
            p.engine.rewards.wound_record(points,seconds)
        else
            local amount=mod.bracer_native.boost_scar or mod.bracer_native.boost_cost*.25
            mod.stats.boost.wound_rewards=mod.stats.boost.wound_rewards+1
            award(owner,p,"wound",amount)
        end
        return true
    end

    -- 1.20 uses the attack row coefficient (0.1 on all 138 rows), a
    -- weapon factor of 0.5, target class, weak hit and active-phase rates.
    -- Read named fields only. Never use a parts category as an enemy class.
    -- Capture 33172: the old get_ContextHolder-only lookup fell back
    -- on all 370 hits. Bind read-only properties of the actual enemy type
    -- once. Retain just the names, never an enemy, method or context.
    local contextType,holderType="app.cEnemyContext","app.cEnemyContextHolder"
    local manager="app.mcEnemyScarManager"
    local access={}
    -- Never follow target, parent or attacker context properties.
    local local_context={get_EnemyContext=true,get_EmContext=true,get_Context=true,get__Context=true,
        get_EnemyContextHolder=true,get_EmContextHolder=true,get__ContextHolder=true}
    -- ENEMY_CATEGORY
    local function bind_context(td,kind)
        local names={}
        local methods=td:get_methods()
        cache_layout(td,methods,kind,false)
        for _,m in ipairs(methods) do
            local name=m:get_name()
            if local_context[name] and m:get_num_params()==0 then
                local ret=m:get_return_type()
                local ty=ret and ret:get_full_name()
                if ty==contextType or ty==holderType then
                    names[#names+1]=name
                end
            end
        end
        table.sort(names)
        return names
    end
    local function read_context(enemy)
        local kind=mod.typename(enemy)
        if not kind then return nil,"component_type" end
        local names=access[kind]
        if not names then
            local ok,list=pcall(bind_context,enemy:get_type_definition(),kind)
            names=ok and list or {}
            names[#names+1]="get_ContextHolder"
            access[kind]=names
            st.context_getters=table.concat(names,",")
            st.context_metadata=ok
        end
        local reason="holder"
        for _,name in ipairs(names) do
            local ok,value=pcall(call,enemy,name)
            if not ok then reason="reflection"
            elseif live(value) then
                local ty=mod.typename(value)
                if ty==holderType then value=field(value,"_Em") end
                if live(value) and mod.typename(value)==contextType then
                    st.context_source=name
                    return value
                end
                reason=ty==holderType and "context" or "holder_type"
            end
        end
        return nil,reason
    end
    -- On the 29520 capture EnemyCharacter had no usable holder (88/88),
    -- but the scar hook resolved _Em eight times. Look up that exact
    -- component on this hit's damage owner only. Never reuse a hook's
    -- manager, follow parents or hold onto a previous target.
    local function scar_context(target)
        local typ=sdk.typeof(manager)
        local m=typ and call(target,"getComponent(System.Type)",typ)
        if not live(m) or mod.typename(m)~=manager then return nil,"component" end
        if not same(call(m,"get_GameObject"),target) then return nil,"owner" end
        local holder=call(m,"get__Context")
        if not live(holder) or mod.typename(holder)~=holderType then return nil,"holder" end
        local ctx=field(holder,"_Em")
        if not live(ctx) or mod.typename(ctx)~=contextType then return nil,"context" end
        if not same(call(m,"get_GameObject"),target) then return nil,"changed" end
        return ctx,"ready"
    end
    local function category_of(target,hit)
        local typ=sdk.typeof("app.EnemyCharacter")
        if not typ then return nil,"component_type" end
        local enemy=call(target,"getComponent(System.Type)",typ)
        if not live(enemy) then return nil,"component" end
        local ctx,reason=read_context(enemy)
        if not ctx then
            local ok,c,source,value=pcall(category120,enemy,hit,target)
            if ok and source then
                if not same(field(hit,"<DamageOwner>k__BackingField"),target)
                    or not same(call(target,"getComponent(System.Type)",typ),enemy) then return nil,"component" end
                st.context_source=source
                if value~=nil then return value end
                ctx=c
            end
        end
        if not ctx then
            local ok,other,result=pcall(scar_context,target)
            st.scar_lookup=ok and result or "reflection"
            if not ok or not other then return nil,reason end
            ctx=other
            st.context_source="mcEnemyScarManager.get__Context"
        end
        -- app.cEmModuleBasic.Category is app.EnemyDef.CATEGORY. Damage
        -- part indices and the two culling categories use different enums.
        local ok,cls=pcall(call,ctx,"get_Category")
        if ok and mod.valid(cls) then return cls end
        local basic=field(ctx,"Basic")
        if not live(basic) or mod.typename(basic)~="app.cEmModuleBasic" then return nil,"basic" end
        local category=field(basic,"Category")
        if category==nil then
            local ok,v=pcall(call,basic,"get_Category")
            if ok and mod.valid(v) then return v end
            return nil,"category"
        end
        return category
    end
    local function contact(owner,h,hit,fallback)
        local now,p=current()
        if not now or owner~=now or not same(h,mod.cache.hunter) or not live(hit) then return false end
        local epoch,serial=mod.stats.player.generation,owner.state.serial
        local attack=field(hit,"<AttackData>k__BackingField")
        if not live(attack) or mod.typename(attack)~="app.cAttackParamPl"
            or field(attack,"_WeaponType")~=p.wp_type or field(attack,"_IsSensor")==true
            or not same(field(hit,"<AttackOwner>k__BackingField"),mod.cache.go) then return false end
        local target=field(hit,"<DamageOwner>k__BackingField")
        local damage=field(hit,"<DamageData>k__BackingField")
        if not live(target) or not live(damage) or mod.typename(damage)~="app.cDamageParamEm" then return false end
        local tag=call(target,"get_Tag")
        if type(tag)~="string" or not tag:find("Enemy",1,true) or tag:find("Shell",1,true) then return false end
        local raw=field(attack,"_Attack")
        local fixed=field(attack,"_FixAttack")
        if not mod.valid(raw) or raw<0 or (p.hosted and raw<=0) or not mod.valid(fixed) or fixed<0 or raw+fixed<=0
            or field(damage,"IsSensorCollision")==true then return false end
        st.context_source=nil;st.scar_lookup=nil;st.key_lookup=nil
        local ok,category,reason=pcall(category_of,target,hit)
        -- A tag by itself is insufficient if the damage owner's concrete
        -- enemy component is gone, including a duplicate post-hit callback.
        if ok and reason=="component" then return false end
        local n,weak
        if not ok or category==nil then
            -- A confirmed enemy hit with an unavailable category retains the
            -- old weapon award. Never award this for an invalid hit or animal.
            n=fallback
        elseif category==0 or category==1 then
            weak=field(damage,"IsHitWeakPoint_Parts")==true or field(damage,"IsHitWeakPoint_Scar")==true
            n=(raw+fixed)*.1*.5*(category==0 and 1 or .1)*(weak and 1 or .5)
                *(owner.state.phase=="active" and .2 or 1)*mod.boost.profile().boost_cost/200
        end
        if not mod.valid(n) or n<=0 or not live(hit) or not live(attack) or not live(target) or not live(damage)
            or not same(field(hit,"<DamageOwner>k__BackingField"),target)
            or current()~=owner or epoch~=mod.stats.player.generation or serial~=owner.state.serial then return false end
        local before=owner.state.reserve
        owner.add(n,"hits")
        st.contacts=st.contacts+1
        if not ok or category==nil then
            st.fallbacks=(st.fallbacks or 0)+1
            st.last_fallback=ok and reason or "reflection"
            st.last_category=nil
        else
            st.last_fallback=nil
            st.last_category=category
            if st.scar_lookup=="ready" then st.scar_contacts=(st.scar_contacts or 0)+1 end
        end
        local s=owner.state
        remember(st.recent_hits,{seq=st.contacts,weapon=p.id,serial=serial,generation=epoch,phase=s.phase,
            category=st.last_category,source=st.context_source,fallback=st.last_fallback,weak=weak,
            attack=raw,fixed=fixed,requested=n,before=before,after=s.reserve,points=s.reserve-before,
            focus=s.reserve>before and s.last_credit_rate or nil},16)
        st.passive=nil
        return true
    end
    function api.hit(...)
        local ok,accepted=pcall(contact,...)
        if not ok then st.errors=st.errors+1;st.last_error="hit" end
        return ok and accepted==true
    end

    -- Read the same manager transaction as the provider. Only the local
    -- master hunter's completed RAW -> OLD change can issue a wound award.
    local method="changeState(System.Int32, app.cEmModuleScar.cScarParts.STATE, app.EnemyScar.CreateInfo, System.Boolean, System.Boolean)"
    local states="app.cEmModuleScar.cScarParts.STATE"
    local raw,old,lookup
    local seen,order={},{}
    local function part_of(m,index)
        local ctx=field(call(m,"get__Context"),"_Em")
        local ok,scar=pcall(call,ctx,"get_Scar")
        if not ok or not live(scar) then scar=field(ctx,"Scar") end
        local part=call(scar,"getScarPartsFromScarIndex(System.Int32)",index)
        if live(part) and mod.typename(part)=="app.cEmModuleScar.cScarParts"
            and field(part,"_ScarIndex")==index then return part end
    end
    local function before(args)
        local target=sdk.to_int64(args[4])%4294967296
        if target~=old and target~=raw then return end
        local owner,p=current()
        if not owner then return end
        local generation=mod.stats.player.generation
        local index=sdk.to_int64(args[3])%4294967296
        if index>2147483647 then return end
        local m=sdk.to_managed_object(args[2])
        if not live(m) or mod.typename(m)~=manager then return end
        local part=part_of(m,index)
        if not part then return end
        local previous=field(part,"_State")
        if target==old then
            if previous~=raw then return end
            local info=sdk.to_managed_object(args[5])
            if not live(info) or mod.typename(info)~="app.EnemyScar.CreateInfo" then return end
            local key=field(info,"_Attacker")
            if not key or not same(lookup:call(nil,key),mod.cache.hunter) then return end
        elseif previous==raw or not mod.valid(previous) then return end
        local addr=mod.address(part)
        if not mod.valid(addr) or addr<=0 or current()~=owner or mod.stats.player.generation~=generation then return end
        -- Regrowth on another weapon can happen while this observer is
        -- suspended. Native counters distinguish the next real wound.
        local tear=field(part,"<TearCount>k__BackingField")
        local recovery=field(part,"_RecoverCount")
        local key=table.concat({mod.address(mod.cache.hunter),addr,index,
            mod.valid(tear) and tear or -1,mod.valid(recovery) and recovery or -1},":")
        return {manager=m,part=part,key=key,target=target,index=index,owner=owner,plugin=p,
            hunter=mod.cache.hunter,generation=generation,serial=owner.state.serial,
            quest=owner.quest,session=owner.session}
    end
    local function after(event,ret)
        if not event or not (ret==true or (ret~=false and ret~=nil and sdk.to_int64(ret)%256==1)) then return end
        local owner,p=current()
        if not owner or event.owner~=owner or event.plugin~=p or event.generation~=mod.stats.player.generation
            or owner.state.serial~=event.serial or owner.session~=event.session or owner.quest~=event.quest
            or not same(event.hunter,mod.cache.hunter) then return end
        local part=part_of(event.manager,event.index)
        if not same(part,event.part) or field(part,"_State")~=event.target or current()~=owner
            or event.generation~=mod.stats.player.generation or owner.state.serial~=event.serial then return end
        local key=event.key
        if event.target==raw then
            seen[key]=nil
            return
        end
        if seen[key] then st.duplicates=st.duplicates+1;return end
        local entry={key=key}
        order[#order+1]=entry;seen[key]=entry
        if #order>256 then
            local expired=table.remove(order,1)
            if seen[expired.key]==expired then seen[expired.key]=nil end
        end
        if not api.wound(owner) then seen[key]=nil end
    end
    local function failure(where)
        st.errors=st.errors+1
        st.last_error=where
        mod.status_dirty=true
    end
    local function bind()
        local change=mod.bind_method(manager,method)
        raw=mod.bind_enum(states,"RAW");old=mod.bind_enum(states,"OLD")
        assert(raw==2 and old==3)
        lookup=mod.bind_method("app.TargetAccessKeyUtil","getHunterCharacter(app.TARGET_ACCESS_KEY)")
        assert(sdk.find_type_definition("app.EnemyScar.CreateInfo"):get_field("_Attacker"))
        return sdk.hook(change,function(args)
            local storage=thread.get_hook_storage()
            if not storage then return end
            storage.wb14_wound=nil
            local ok,event=pcall(before,args)
            if ok then storage.wb14_wound=event else failure("before") end
        end,function(ret)
            local storage=thread.get_hook_storage()
            local event=storage and storage.wb14_wound
            if event then
                storage.wb14_wound=nil
                if not pcall(after,event,ret) then failure("after") end
            end
            return ret
        end)~=false
    end
    function api.draw(zh)
        local mode=mod.stats.l0.mode
        local label=mode=="provider" and "1.20" or (mode=="standalone" and (zh and "独立" or "Standalone")
            or (zh and "未确认" or "Unknown"))
        local state=st.wound_ready and (zh and "已接入" or "Ready") or (zh and "未接入" or "Unavailable")
        imgui.text(string.format(zh and "L0 底座  %s  |  伤口回充  %s  |  异常  %d"
            or "L0  %s  |  Wound recovery  %s  |  Errors  %d",label,state,st.errors))
        imgui.text(string.format(zh and "L0 命中  %d  |  伤口  %d  |  累计补时  %d 秒"
            or "L0 hits  %d  |  Wounds  %d  |  Total time added  %d s",st.contacts,st.wounds,st.seconds))
        if st.fallbacks then
            imgui.text(string.format(zh and "使用原命中奖励  %d  |  %s" or "Fallback hit awards  %d  |  %s",
                st.fallbacks,st.last_fallback))
        end
    end
    function api.install()
        if st.wound_ready==nil then
            local ok,bound=pcall(bind)
            st.wound_ready=ok and bound==true
            if not st.wound_ready then st.last_error="wound_api_unavailable" end
        end
        return true
    end
end
