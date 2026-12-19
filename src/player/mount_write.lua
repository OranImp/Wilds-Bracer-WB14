    -- Only scalar identities and successfully changed properties survive a call.
    -- Never resume a release on an object acquired by a different provider.
    local function authorized(auth,p,value)
        if not auth or auth.revoked or not p or p~=mod.active_plugin or p.wp_type~=auth.wp
            or owner(p,not value) then return false end
        if not value then return auth==restoring end
        return auth==lease and mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model
            and not mod.stats.player.leaving
    end
    local function change(key,f,value,wp)
        local p=mod.active_plugin
        local auth=value and lease or restoring
        if not authorized(auth,p,value) or auth.key~=key or auth.wp~=wp then return false end
        local prop=f[2]
        local b=resolve(not value,wp)
        if not b or b.key~=key or not authorized(auth,p,value) then return false end
        if b.values[prop]==value then return not value end
        if b.values[prop]~=(not value) then return false end
        -- Reading a property may synchronously cause a swap. Verify the full
        -- attachment again and perform the setter only on the new lookup.
        local target=resolve(not value,wp)
        if not target or target.key~=key or target.values[prop]~=(not value)
            or not mod.player_attached(mod.cache.hunter)
            or not live(target.object) or not live(target.mesh)
            or not authorized(auth,p,value) then return false end
        if target[f[1]]:call("set_"..prop,value)==false then return false end
        if value then
            auth[prop]=true
            st.writes=st.writes+1
        else
            st.restores=st.restores+1
        end
        if not authorized(auth,p,value) then return false end
        local after=resolve(not value,wp)
        return after and after.key==key and after.values[prop]==value
            and authorized(auth,p,value)
    end
    local function release()
        candidate=nil
        local old=lease
        lease=nil
        if not old then return end
        restoring=old
        st.last_release="restored"
        for i=#flags,1,-1 do
            local f=flags[i]
            if old.revoked then break end
            if old[f[2]] then
                local ok,restored=pcall(change,old.key,f,false,old.wp)
                if not ok or not restored then st.lost=st.lost+1;st.last_release="unverified";break end
            end
        end
        if old.revoked then st.last_release="revoked";st.revocations=(st.revocations or 0)+1 end
        restoring=nil
        mod.status_dirty=true
    end
