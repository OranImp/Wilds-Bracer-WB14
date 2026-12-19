local call=hunterObj.call
local attempts=0
function hunterObj:call(name,...)
    if name=="test_"..route then
        attempts=attempts+1
        if attempts==1 then error("test submission error") end
    end
    return call(self,name,...)
end
start()
local serial=ledger.serial
press(true)
local stats=mod.stats.weapon_sdk
assert(stats.last_error and stats.last_error.stage=="submit")
assert(not control.pending and not stats.pending and ledger.reserve==200)
mod.input.update()
mod.weapon_sdk.sync()
stow(false) -- The engine resamples current_state after clearing failed commands.
press(true)
assert(attempts==1 and not control.pending and ledger.serial==serial)
release()
mod.input.update()
press(true)
assert(control.pending and attempts==2 and stats.offered==2)
confirm_driver()
assert(ledger.reserve==100 and stats.paid==1 and ledger.serial==serial+1)
