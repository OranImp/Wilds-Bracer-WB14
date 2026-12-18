-- Offline only. The test harness supplies a free slot and a synthetic route
-- in memory. There is no real action ID, guessed window or runtime grant.
local api=mod.weapon_sdk
local sample={id=example_key,wp_type=example_slot}
local route="example_driver"
local function finish()
    if sample.pending then api.cancel(sample.pending) end
    sample.pending=nil
end
sample.on_controller_change=finish
sample.on_teardown=finish
function sample.owns_receipt(token,name)
    return sample.pending==token and name==route
end
function sample.begin(command,submit)
    local ticket,reason=api.request(sample.id,command,route)
    if not ticket then return false,reason end
    -- The real adapter must bind its evidence before submit can re-enter.
    sample.pending=ticket
    local ok,accepted=pcall(submit,ticket)
    if not ok or not accepted then
        if sample.pending==ticket then
            sample.pending=nil
            if ok then api.cancel(ticket) else api.submit_failed(ticket) end
        end
        return false
    end
    return true
end
function sample.entered(ticket,confirmed)
    -- A real weapon checks its own carrier, action and pose here.
    if not ticket or ticket~=sample.pending then return false end
    if not confirmed then finish();return false end
    sample.pending=nil
    return api.settle(ticket,route,function(permit)
        return b.activate("example_driver",false,permit)
    end)
end

-- Only the test fixture supplies a profile and borrows the native test ledger.
assert(not mod.weapons[example_slot] and not mod.bracer_profiles[example_key])
mod.bracer_profiles[example_key]={owner="offline",hud="catalog"}
mod.register_weapon(sample)
wpType=example_slot
assert(mod.sync_player() and mod.active_plugin==sample)
mod.hotkey.release_required=false
local ledger,st=b.state,mod.stats.weapon_sdk
local unit=mod.bracer_native.boost_cost
ledger.reserve=unit*3
local before=ledger.serial
local function accepted() return true end
local command={driver_pressed=true}
assert(not sample.begin({boost_pressed=true},accepted))
assert(not sample.begin(command,function() return false end))
assert(sample.begin(command,accepted))
local old=sample.pending
assert(not sample.entered(old,false))
assert(sample.begin(command,accepted))
api.sync()
assert(sample.pending and not sample.entered(old,true) and st.paid==0)
assert(ledger.reserve==unit*3 and ledger.serial==before)
local ticket=sample.pending
assert(sample.entered(ticket,true) and not sample.entered(ticket,true))
assert(ledger.reserve==unit*2 and ledger.serial==before+1)
assert(not sample.begin(command,function() error("submit failed") end))
assert(st.last_error.stage=="submit" and not sample.pending and not st.pending)
assert(not sample.begin(command,accepted))
api.sync()
mod.input.update()
assert(sample.begin(command,function(token) return sample.entered(token,true) end))
assert(st.paid==2 and ledger.reserve==unit and ledger.serial==before+2)
assert(sample.begin(command,accepted))
local late=sample.pending
wpType=3
assert(mod.sync_player())
assert(not sample.entered(late,true) and not api.current("wp03") and not st.pending)
assert(st.paid==2 and not mod.weapons[3].engine)
