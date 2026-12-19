    -- Only the exact element registered at dispatch can authorize a stop.
    -- A retained reference, zero effects or an empty element list alone
    -- cannot prove that a one-shot finished or that we still own it.
    local function sole(list,expected)
        if not valid(list) then return false,"list_lost" end
        local count=list:call("get_Count")
        if not valid(list) then return false,"list_lost" end
        if count~=1 then return false,count==0 and "empty" or "not_single" end
        local el=list:call("get_Item",0)
        if not valid(el,elementType) or not expected or id(el)~=expected then
            return false,"element_changed"
        end
        if not valid(list) then return false,"list_lost" end
        return true
    end
    local function same_container(unit)
        local c=unit.container
        return unit.id and valid(c,containerType) and id(c)==unit.id
    end
    local function owned(unit)
        if not same_container(unit) then return false,"container_lost" end
        local list=unit.container:call("getEPVDataElement")
        if not same_container(unit) then return false,"container_lost" end
        local ok,why=sole(list,unit.element_id)
        if not same_container(unit) then return false,"container_lost" end
        return ok,why
    end
    local function retire(unit)
        local ok,why=owned(unit)
        if not ok then return why end
        -- The opening flash is a one-shot. Read its terminal flag only
        -- while it is ours. Revalidate after the getter before any write.
        if unit.asset=="020" and unit.confirmed then
            local ended=unit.container:call("get_isFinished")
            ok,why=owned(unit)
            if not ok then return why end
            if ended==true then return "finished" end
        end
        if unit.container:call("killAll()")==false then return "refused" end
        return "stopped"
    end
    local function release(unit)
        if not (unit and unit.container) then return end
        local ok,result=pcall(retire,unit)
        unit.container=nil
        if not ok then result="error" end
        if result=="finished" then st.ended=(st.ended or 0)+1
        elseif result=="stopped" then st.stops=st.stops+1
        else st.rejects=st.rejects+1 end
        if unit.asset=="020" then st.cleanup_flash=result else st.cleanup_loop=result end
        mod.status_dirty=true
    end
