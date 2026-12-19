    -- Match the 1.20 hit path. Only bind the damage side of this HitInfo,
    -- never an attacker key or the monster's current combat target.
    local targetKey="app.TARGET_ACCESS_KEY"
    local enemyCategory="app.EnemyDef.CATEGORY"
    local miniType="app.EnemyCharacter.MINI_COMPONENT_HOLDER"
    local enemyLookup="getEnemyContext(app.TARGET_ACCESS_KEY, System.Boolean)"
    local layouts={}
    local function bind_layout(td,methods,hit,probe)
        local layout={}
        local function accept(name,typ,method)
            local short=name:gsub("^get_",""):gsub("^_",""):gsub("^<(.+)>k__BackingField$","%1")
            -- Keep a small type-only trace when a live build has no usable
            -- descriptors. These names never authorize invoking a getter.
            if #probe.candidates<12 and (typ==targetKey or typ==enemyCategory or typ==miniType
                or typ==contextType or typ==holderType or short:find("Context",1,true)
                or short:find("AccessKey",1,true) or short:find("MiniComponent",1,true)) then
                probe.candidates[#probe.candidates+1]=name:sub(1,68).."="..typ:sub(1,84)
            end
            local slot
            if typ==targetKey then
                if hit and (short=="DamageOwner" or short=="DamageOwnerKey" or short=="DamageKey"
                    or short=="DamageTargetKey" or short=="DamageOwnerTargetKey"
                    or short=="DamageTargetAccessKey" or short=="DamageOwnerAccessKey" or short=="DamageAccessKey")
                    or not hit and (short=="AccessKey" or short=="TargetAccessKey" or short=="SelfAccessKey") then
                    slot="key"
                end
            elseif not hit and typ==enemyCategory and short=="Category" then slot="category"
            elseif not hit and typ==miniType then slot="mini"
            elseif not hit and (typ==contextType or typ==holderType) and (not method or probe.layers>1)
                and (short=="Context" or short=="ContextHolder" or short=="EnemyContext" or short=="EmContext") then
                slot="context"
            end
            if slot and not layout[slot] then layout[slot]={name=name,method=method} end
        end
        local seen={}
        local function inspect(desc,getters,depth)
            if not desc or seen[desc] then return end
            seen[desc]=true
            probe.layers=depth
            for _,m in ipairs(getters) do
                local name=m:get_name()
                if name:match("^get_") and m:get_num_params()==0 then
                    local ret=m:get_return_type()
                    if ret then accept(name,ret:get_full_name(),true) end
                end
            end
            local ok=pcall(function()
                for _,f in ipairs(desc:get_fields()) do
                    if not f:is_static() then
                        local t=f:get_type()
                        if t then accept(f:get_name(),t:get_full_name(),false) end
                    end
                end
            end)
            if not ok then probe.fields_failed=true end
        end
        inspect(td,methods,1)
        -- Some type tables list only members declared at this level. Inspect
        -- a bounded chain of base declarations on the same object. Do not
        -- follow a game object parent, a combat target, or a prior enemy.
        -- A subclass can declare a key or mini holder while the inherited
        -- _Context is the only populated source (notably on small targets).
        -- A partial layout must not hide that context.
        local function complete()
            if hit then return layout.key end
            return layout.context or layout.category
        end
        if not complete() then
            for depth=2,4 do
                local ok,parent=pcall(function() return td:get_parent_type() end)
                if not ok then probe.parent_failed=true;break end
                if not parent or seen[parent] then break end
                local read=pcall(function() inspect(parent,parent:get_methods(),depth) end)
                if not read then probe.parent_failed=true;break end
                td=parent
                if complete() then break end
            end
        end
        return layout
    end
    local function cache_layout(td,methods,kind,isHit)
        if not layouts[kind] then
            local probe={kind=kind,candidates={}}
            local ok,found=pcall(bind_layout,td,methods,isHit,probe)
            st[isHit and "hit_schema" or "enemy_schema"]=probe
            layouts[kind]=ok and found or {}
            local names={}
            for slot,prop in pairs(layouts[kind]) do names[#names+1]=slot.."="..prop.name end
            table.sort(names)
            st[isHit and "hit_fields" or "enemy_fields"]=ok and table.concat(names,",") or "unavailable"
        end
    end
    local function layout_for(o,isHit)
        local kind=mod.typename(o)
        if not kind then return {} end
        if not layouts[kind] and isHit then
            local ok=pcall(function()
                local td=o:get_type_definition()
                cache_layout(td,td:get_methods(),kind,isHit)
            end)
            if not ok then layouts[kind]={} end
        end
        return layouts[kind] or {}
    end
    local function prop(o,d)
        if not d then return end
        local ok,v=pcall(d.method and call or field,o,d.name)
        if ok then return v end
    end
    local function unwrap(v)
        if live(v) and mod.typename(v)==holderType then v=field(v,"_Em") end
        if live(v) and mod.typename(v)==contextType then return v end
    end
    local function lookup_key(o,d)
        local key=prop(o,d)
        if not key then return end
        local method=sdk.find_type_definition("app.TargetAccessKeyUtil"):get_method(enemyLookup)
        if not method then return end
        return unwrap(method:call(nil,key,false))
    end
    local function category120(enemy,hit,target)
        local def=layout_for(enemy,false)
        local v=prop(enemy,def.category)
        if mod.valid(v) then return nil,def.category.name,v end
        local ctx=unwrap(prop(enemy,def.context))
        if ctx then return ctx,def.context.name end
        local hitDef=layout_for(hit,true)
        for _,entry in ipairs({{hit,hitDef.key},{enemy,def.key}}) do
            if entry[2] then
                local ok,c=pcall(lookup_key,entry[1],entry[2])
                st.key_lookup=not ok and "reflection" or c and "ready" or "missing"
                if ok and c then return c,"getEnemyContext:"..entry[2].name end
            end
        end
        -- A mini-component is embedded in the enemy, not a via.Component.
        local mini=prop(enemy,def.mini)
        if mini then
            local m
            if live(mini) and mod.typename(mini)==miniType then m=field(mini,"_ScarManager")
            elseif sdk.get_native_field then
                m=sdk.get_native_field(mini,sdk.find_type_definition(miniType),"_ScarManager")
            end
            if live(m) and mod.typename(m)==manager and same(call(m,"get_GameObject"),target) then
                ctx=unwrap(call(m,"get__Context"))
                if ctx and same(call(m,"get_GameObject"),target) and same(call(target,"getComponent(System.Type)",sdk.typeof("app.EnemyCharacter")),enemy) then
                    st.scar_lookup="ready"
                    return ctx,"MINI_COMPONENT_HOLDER._ScarManager"
                end
            end
        end
    end
