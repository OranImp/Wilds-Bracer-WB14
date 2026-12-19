    if cb_case=="g_submit_error" then
        local begin=cb.brace.begin
        local attempts=0
        cb.brace.begin=function(...)
            attempts=attempts+1
            if attempts==1 then error("gesture submission failure") end
            return begin(...)
        end
        key(true);key(false)
        local stats=mod.stats.weapon_sdk
        assert(attempts==1 and stats.last_error.stage=="submit" and not stats.pending)
        keyState[71]=true
        mod.input.update()
        mod.weapon_sdk.sync()
        stow(false)
        key(true)
        assert(attempts==1 and ledger.reserve==300 and not o.neutral)
        key(false);key(false)
        mod.input.update()
        key(true);key(false)
        assert(attempts==2 and o.neutral)
        o.maintain_neutral()
        assert(ledger.reserve==200 and stats.paid==1 and not stats.pending)
        return
    end
