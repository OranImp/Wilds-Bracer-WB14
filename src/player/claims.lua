    -- Requests may wait for a normal rollback. A live provider can revoke
    -- even rollback rights, including inside a managed getter or setter.
    -- Private creation precedes the display lease. Its destruction can
    -- call back into released() after the display lease was already cleared.
    local restoring,private_hold
    function api.claim(id,who,on,phase)
        if type(id)~="string" or not id:match("^wp%d%d$") or tonumber(id:sub(3))>13
            or type(who)~="string" or who=="" or type(on)~="boolean"
            or (phase~=nil and (phase~="active" or not on)) then return false end
        local list=claims[id] or {}
        if not on then
            list[who]=nil
        elseif phase=="active" or list[who]=="active" then
            list[who]="active"
            local wp=tonumber(id:sub(3))
            if lease and lease.wp==wp then lease.revoked=true end
            if restoring and restoring.wp==wp then restoring.revoked=true end
            if private_hold and private_hold.wp==wp then private_hold.revoked=true end
        else
            list[who]="requested"
        end
        claims[id]=next(list) and list or nil
        mod.status_dirty=true
        return true
    end
    function api.released(id,who)
        if not (claims[id] and claims[id][who]) then return false end
        local wp=tonumber(id:sub(3))
        return not (lease and lease.wp==wp or restoring and restoring.wp==wp
            or private_hold and private_hold.wp==wp)
    end
    local function claimed(id,releasing)
        local list=claims[id]
        if not list then return false end
        if not releasing then return true end
        for _,phase in pairs(list) do if phase=="active" then return true end end
        return false
    end
