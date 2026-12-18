-- MODULE core/motion_banks
do
local initialize=(function()
-- Path-family isolated DynamicMotionBank pool supporting multi-rig weapons (hunter + weapon + sub/shield).
return function(mod)
    local pool={parts={},res_cache={}}
    mod.motion_banks=pool
    mod.stats.motion_banks={attached=0,recovered=0,rebound=0,retained=0,detached=0}
    local st=mod.stats.motion_banks

    local function normalize(path)
        if type(path)~="string" then return nil end
        return path:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.motbank%.4$",".motbank")
    end

    local function count(motion)
        if mod.live then assert(mod.live(motion),"Expired motion owner") end
        local n=motion:call("getDynamicMotionBankCount")
        assert(type(n)=="number" and n>=0 and n<=64 and n%1==0,"Invalid dynamic bank count: "..tostring(n))
        return n
    end

    local function load_holder(path)
        local key=normalize(path)
        if pool.res_cache[key] and (not mod.live or mod.live(pool.res_cache[key].holder)) then
            return pool.res_cache[key].holder
        end
        local res=sdk.create_resource("via.motion.MotionBankResource",key)
        if not res then
            -- Try explicit motbank extension fallback when required by runtime build
            res=assert(sdk.create_resource("via.motion.MotionBankResource",key..".4"),key)
        end
        local holder=assert(res:create_holder("via.motion.MotionBankResourceHolder"),key):add_ref()
        pool.res_cache[key]={resource=res,holder=holder}
        return holder
    end

    -- A setter can mutate the array and still throw. Only undo a verified
    -- append of our exact object, never a foreign or unidentifiable slot.
    local function append(part,n)
        local m,d=part.motion,part.dynamic
        assert(count(m)==n,"Motion bank changed before attach")
        assert(m:call("setDynamicMotionBankCount",n+1)~=false and count(m)==n+1,"Motion bank resize refused")
        assert(m:call("setDynamicMotionBank",n,d)~=false and count(m)==n+1
            and mod.live(d) and mod.same(m:call("getDynamicMotionBank",n),d),"Unconfirmed motion bank attachment")
        assert(m:call("setupMotionBank")~=false,"Motion bank setup refused")
    end
    local function rollback(part,n)
        local m=part.motion
        local size=count(m)
        if size==n then return true end
        if size~=n+1 or not mod.live(part.dynamic) then return false end
        if pool.detach(part)==false or count(m)~=n then return false end
        st.rolled_back=(st.rolled_back or 0)+1
        return true
    end

    function pool.attach(motion,familyKey,bankPath,knownIds,ownerTag)
        local path=assert(normalize(bankPath),"Invalid bank path")
        local n=count(motion)
        local found=nil
        local previous=nil
        for slot=0,n-1 do
            if mod.live then assert(count(motion)==n,"Motion bank changed during lookup") end
            local d=motion:call("getDynamicMotionBank",slot)
            local ok,p=pcall(function()
                local h=d and (not mod.live or mod.live(d)) and d:call("get_MotionBank")
                return h and (not mod.live or mod.live(h)) and h:call("get_ResourcePath")
            end)
            local np=ok and normalize(p) or nil
            if np and np==path then
                found={motion=motion,slot=slot,dynamic=d:add_ref(),path=path,family=familyKey,owner=ownerTag}
                previous=np
                break
            end
        end
        local holder=load_holder(path)
        if mod.live then assert(mod.live(holder) and mod.live(motion),"Expired bank resource") end
        if found then
            if previous~=path then
                found.dynamic:call("set_MotionBank",holder)
                st.rebound=st.rebound+1
            end
            local ready=motion:call("setupMotionBank")
            if mod.bracer_profiles then assert(ready~=false,"Motion bank setup refused") end
            st.recovered=st.recovered+1
        else
            if knownIds then
                for _,id in ipairs(knownIds) do
                    local existing=motion:call("findMotionBank",id)
                    if existing then
                        if mod.live then error("Bank ID collision: "..tostring(id)) end
                        mod.fail("motion_banks","Bank ID collision: "..tostring(id))
                    end
                end
            end
            assert(n<64,"Dynamic motion bank capacity (64) reached")
            local d=assert(sdk.create_instance("via.motion.DynamicMotionBank")):add_ref()
            local bound=d:call("set_MotionBank",holder)
            found={motion=motion,slot=n,dynamic=d,path=path,family=familyKey,owner=ownerTag,owned=true}
            if mod.bracer_profiles then
                assert(bound~=false and mod.live(d) and count(motion)==n,"Motion bank changed before attach")
                local ok,err=pcall(append,found,n)
                if not ok then
                    mod.cleanup_player("motion.rollback",rollback,found,n)
                    error(err)
                end
            else
                if mod.live then assert(count(motion)==n,"Motion bank changed before attach") end
                motion:call("setDynamicMotionBankCount",n+1)
                if mod.live then assert(count(motion)==n+1,"Motion bank resize refused") end
                motion:call("setDynamicMotionBank",n,d)
                if mod.live then
                    assert(count(motion)==n+1 and mod.same(motion:call("getDynamicMotionBank",n),d),
                        "Unconfirmed motion bank attachment")
                end
                motion:call("setupMotionBank")
            end
            st.attached=st.attached+1
        end
        local key=(ownerTag or "default")..":"..familyKey
        pool.parts[key]=found
        return found
    end

    function pool.detach(part)
        if not part or not part.motion or (mod.live and (not part.owned or not mod.live(part.dynamic))) then return end
        local okC,n=pcall(count,part.motion)
        if not okC then return end
        for slot=n-1,0,-1 do
            if mod.live and count(part.motion)~=n then return end
            local cur=part.motion:call("getDynamicMotionBank",slot)
            if (not mod.live or mod.live(cur)) and mod.same(cur,part.dynamic) then
                if slot==n-1 then
                    if mod.live and count(part.motion)~=n then return end
                    if mod.live then
                        if not mod.live(part.dynamic) or not mod.same(part.motion:call("getDynamicMotionBank",slot),part.dynamic)
                            or count(part.motion)~=n then return end
                        if part.motion:call("setDynamicMotionBankCount",slot)==false or count(part.motion)~=slot then
                            return false
                        end
                    else
                        part.motion:call("setDynamicMotionBankCount",slot)
                    end
                    if part.motion:call("setupMotionBank")==false then return false end
                    st.detached=st.detached+1
                else
                    st.retained=st.retained+1
                end
                break
            end
        end
    end

    local function drain(ownerTag)
        local clean=true
        for k,part in pairs(pool.parts) do
            if ownerTag==nil or part.owner==ownerTag then
                pool.parts[k]=nil
                local ok,result=pcall(pool.detach,part)
                if not ok or result==false then clean=false end
            end
        end
        -- Holders can be shared across rigs. Retire the cache when the last
        -- player binding leaves, even after a failed or interrupted attach.
        if mod.bracer_profiles and next(pool.parts)==nil then pool.res_cache={} end
        return clean
    end
    function pool.detach_owner(ownerTag) return drain(ownerTag) end
    function pool.detach_all() return drain(nil) end
end
end)()
initialize(mod)
end
