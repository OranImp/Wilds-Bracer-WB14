-- Only the compiled player host receives this capability. No reference to
-- a hunter, layer, controller, engine ticket or payment function is retained.
do
    -- PLAYER_ROUTE_TABLE
    local api={version=mod.SDK_VERSION}
    local st={offered=0,confirmed=0,paid=0,cancelled=0,rejected=0}
    mod.weapon_sdk=api
    mod.stats.weapon_sdk=st
    local sequence,update=0,0
    local armed,pending,busy,retry,halt
    local function integer(v)
        return mod.valid(v) and v>=0 and v<9007199254740992 and v%1==0
    end
    local function read(id)
        local p=mod.active_plugin
        if retry or halt or not (routes[id] and p and p.id==id and p==mod.weapons[p.wp_type] and mod.cache.wp_type==p.wp_type
            and mod.alive and mod.cfg.enabled and not mod.input.is_ui_open()
            and not mod.hotkey.capture and not mod.boost.paused and not mod.boost.in_tent
            and mod.input_weapon_is_current(mod.cache.hunter)) then return end
        local owner=mod.boost
        if p.hosted then
            local engine=p.engine
            if not (engine and engine.wb14==mod and engine.alive and engine.cfg.enabled
                and engine.boost and not engine.boost.paused) then return end
            owner=engine.boost
        end
        local s=owner.state
        local generation=mod.stats.player.generation
        if not s or mod.active_plugin~=p or not integer(generation) or not integer(s.serial)
            or not mod.valid(s.reserve) or s.reserve<0 or not mod.valid(s.remaining) or s.remaining<0
            or (s.phase~="active" and s.phase~="inactive") then return end
        return {weapon=id,frame=update,generation=generation,serial=s.serial,phase=s.phase,
            reserve=s.reserve,remaining=s.remaining,can_pay=mod.boost.policy.can_pay(s,true)==true}
    end
    function api.current(id)
        local ok,view=pcall(read,id)
        if ok and view then return view end
        return nil,"unavailable"
    end
    local function report(row,result)
        st.last={weapon=row.weapon,route=row.route,kind=row.kind,id=row.id,frame=update,
            serial=row.serial,generation=row.generation,result=result}
        local samples=mod.stats.player.handoffs
        local held=samples and samples[row.weapon.."_"..row.kind]
        if held and held.generation==row.generation and held.release_paid and not held.next_paid and result=="paid" then
            held.next_paid=st.paid
            held.next_offered=st.offered
            held.route=row.route
        end
        mod.status_dirty=true
    end
    local function drop(reason)
        local row=pending or armed
        armed=nil;pending=nil;st.pending=nil
        if row then st.cancelled=st.cancelled+1;report(row,reason) end
    end
    -- Error history is bounded to one scalar record. Neither callbacks nor
    -- game objects survive an update. Native cleanup waits for the next sync.
    local function fault(r,stage,reason,uncertain)
        local player=mod.stats.player
        local recovery="release_required"
        if uncertain then
            halt=true;retry=nil
            player.blocked=player.blocked or "weapon_sdk."..reason
            player.recovery="reload"
            recovery="reload"
        elseif r.generation==player.generation and not r.revoked then
            mod.hotkey.release_required=true
            mod.input.buf=nil;mod.input.pending_boost=nil
            retry={weapon=r.weapon,route=r.route,id=r.id,generation=r.generation,
                serial=r.serial,paid=r.paid==true}
        else
            recovery="invalidated"
        end
        st.errors=(st.errors or 0)+1
        st.last_error={weapon=r.weapon,route=r.route,id=r.id,generation=r.generation,
            serial=r.serial,frame=update,stage=stage,reason=reason,recovery=recovery,paid=r.paid==true}
        mod.fail("weapon_sdk."..r.weapon,stage.." / "..reason)
    end
    function api.invalidate()
        retry=nil
        if busy then busy.revoked=true end
        drop("invalidated")
    end
    local function match(r,token)
        return r and type(token)=="table" and rawequal(r.token,token)
            and r.weapon==token.weapon and r.generation==token.generation and r.id==token.id
            and r.kind==token.kind and r.serial==token.serial and r.route==token.route
    end
    local function valid(r)
        local v=api.current(r.weapon)
        local now=os.clock()
        return v and v.generation==r.generation and v.serial==r.serial and v.phase==r.phase and v.can_pay
            and mod.valid(now) and now>=r.start and (not r.expires or now<=r.expires)
    end
    local function issue(r)
        local token={weapon=r.weapon,generation=r.generation,id=r.id,serial=r.serial,kind=r.kind,route=r.route}
        r.token=token
        return token
    end
    -- Called only by the trusted input router after it accepts a fresh edge.
    -- Passing raw key levels here would defeat the host's release/hold rules.
    function api.intent(id,boost_pressed,driver_pressed)
        if halt then return nil,"reload" end
        if retry then return nil,"release_required" end
        if busy or armed or pending then return nil,"busy" end
        if mod.hotkey.release_required then return nil,"release_required" end
        local kind=driver_pressed==true and "driver" or boost_pressed==true and "boost" or nil
        if not kind then return nil,"no_edge" end
        local v=api.current(id)
        if not v or not v.can_pay or armed or pending or busy then return nil,"unavailable" end
        sequence=sequence+1
        armed={id=sequence,kind=kind,weapon=id,frame=update,start=os.clock(),
            generation=v.generation,serial=v.serial,phase=v.phase}
        return issue(armed)
    end
    -- The weapon's own carrier/gesture supplies the deadline or owns the
    -- pending clip. The input token cannot also serve as an entry receipt.
    function api.offer(token,route,expires)
        local r=armed
        if not match(r,token) then return nil,"unmatched" end
        if r.frame~=update or routes[r.weapon][route]~=r.kind or not valid(r) or armed~=r
            or (expires~=nil and (not mod.valid(expires) or expires<os.clock())) then
            if armed==r then drop("refused") end
            return nil,"refused"
        end
        armed=nil;r.route=route;r.expires=expires;pending=r
        st.offered=st.offered+1;st.pending=r.id
        report(r,"pending")
        return issue(r)
    end
    -- Use only fresh, already routed command edges. Capture the receipt
    -- before submitting: a native enter callback may run synchronously.
    function api.request(id,command,route,expires)
        if type(command)~="table" or type(route)~="string" then return nil,"invalid_command" end
        local boost,driver=rawget(command,"boost_pressed"),rawget(command,"driver_pressed")
        if (boost~=nil and type(boost)~="boolean") or (driver~=nil and type(driver)~="boolean") then
            return nil,"invalid_command"
        end
        local token,reason=api.intent(id,boost,driver)
        if not token then return nil,reason end
        return api.offer(token,route,expires)
    end
    function api.submit_failed(token)
        local r=pending
        if not match(r,token) then return false end
        drop("submission_error")
        fault(r,"submit","callback_error")
        return true
    end
    function api.cancel(token)
        local r=pending or armed
        if not r or not rawequal(token,r.token) then return false end
        drop("cancelled");return true
    end
    -- Final check after any skill/scene lookups in the original payment
    -- path. Spend permission is consumed before calling into native code.
    function api.authorize(ledger,permit)
        if not busy then return permit==nil and not halt and not retry end
        local r=busy
        if r.revoked or r.used or not rawequal(permit,r.permit) then return false end
        r.used=true
        if not valid(r) or r.revoked or r~=busy then return false end
        local p=mod.active_plugin
        local owner=p.hosted and p.engine.boost or mod.boost
        if owner.state~=ledger or ledger.serial~=r.serial then return false end
        -- Only keep this Lua ledger during the synchronous payment call.
        if not rawequal(ledger,r.ledger) then return false end
        r.authorized=true
        return true
    end
    function api.paid(ledger,permit)
        if busy and busy.authorized and rawequal(ledger,busy.ledger) and rawequal(permit,busy.permit)
            and ledger.serial==busy.serial+1 and ledger.phase=="active" then busy.paid=true end
    end
    -- The boost-start callback is protected separately in the host. A
    -- presentation failure must not undo the debit or interrupt the action.
    function api.presentation_failed(permit)
        if busy and busy.paid and rawequal(permit,busy.permit) then busy.presentation_error=true end
    end
    -- A trusted weapon calls this at its existing confirmed pose / action
    -- entry. Retire the receipt before invoking the real single ledger.
    function api.settle(token,route,pay)
        local r=pending
        if busy or not match(r,token) or r.route~=route then return false,"unmatched" end
        pending=nil;st.pending=nil;busy=r;r.permit={}
        if type(pay)~="function" or not valid(r) or r.revoked or not match(r,token) then
            busy=nil;st.cancelled=st.cancelled+1;report(r,"expired")
            return false,"expired"
        end
        st.confirmed=st.confirmed+1
        local p=mod.active_plugin
        local owner=p.hosted and p.engine.boost or mod.boost
        local ledger=owner.state
        local reserve,remaining=ledger.reserve,ledger.remaining
        r.ledger=ledger
        local ok=pcall(pay,r.permit)
        busy=nil
        r.ledger=nil;r.permit=nil
        if not r.paid and (r.authorized or not r.revoked) and
            (owner.state~=ledger or ledger.serial~=r.serial or ledger.phase~=r.phase
            or ledger.reserve~=reserve or ledger.remaining~=remaining) then
            -- A write started but the normal payment acknowledgement never
            -- arrived. Never infer a refund or retry a possibly completed debit.
            st.rejected=st.rejected+1;report(r,"payment_unknown")
            fault(r,"payment","payment_unknown",true)
            return false,"payment_unknown"
        end
        if not ok or r.presentation_error then
            fault(r,r.paid and "after_payment" or "payment","callback_error")
        end
        -- A later presentation failure cannot turn a completed debit into
        -- a rejection, nor can a successful callback forge a real debit.
        if r.paid then
            st.paid=st.paid+1;report(r,"paid")
            return true
        end
        st.rejected=st.rejected+1;report(r,"payment_failed")
        return false,"payment_failed"
    end
    -- A live request must still belong to the weapon's pending action. No
    -- second clock, guessed move ID or new polling hook is needed.
    function api.sync()
        update=update+1
        if retry then
            local r,p=retry,mod.active_plugin
            -- Keep the paid action and timer. Clear only a failed, unpaid
            -- action on the original weapon, outside its native callback.
            if not r.paid and mod.stats.player.generation==r.generation then
                if not p or p.id~=r.weapon or not mod.input_weapon_is_current(mod.cache.hunter) then
                    fault(r,"cleanup","owner_unknown",true)
                else
                    local ok,result=pcall(p.on_controller_change)
                    if not ok or result==false then fault(r,"cleanup","cleanup_error",true) end
                end
            end
            retry=nil
        end
        if halt then
            if mod.active_plugin then mod.teardown_active("weapon_sdk_failed") end
            return
        end
        if armed then drop("unused") end
        local r=pending
        if not r then return end
        local p=mod.active_plugin
        if not valid(r) or pending~=r or not match(r,r.token) then
            if pending==r then drop("expired") end
            return
        end
        local ok,owned=pcall(p.owns_receipt,r.token,r.route)
        if pending==r and (not ok or owned~=true) then
            drop("interrupted")
            if not ok then fault(r,"ownership","callback_error") end
        end
    end
end
