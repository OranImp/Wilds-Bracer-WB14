-- Keep the first request and live attack session through repeated Z edges.
press(true)
local ticket=assert(control.pending)
local function again()
    release();press(true,true);press(true)
    assert(not o.intent and not o.key_pending and not cb.driver115.drawing,
        "a busy Z left another intent")
    assert(calls==1,"a busy Z requested another attack")
end
again()
assert(control.pending==ticket and ledger.serial==0)
o.current_state={category=2,index=axe and api.axe_attack_index or api.quick_attack_index}
confirm_driver()
assert(ledger.serial==1 and ledger.reserve==200)
local live=assert(control.session)
again()
assert(control.session==live)
control.session=nil
stow(false)
press(true);press(true)
assert(calls==1 and not control.pending and not o.intent)
release();press(true)
assert(calls==2 and control.pending and control.pending~=ticket)
confirm_driver()
assert(ledger.serial==2 and ledger.reserve==100 and mod.stats.weapon_sdk.paid==2)
assert(mod.stats.errors==0,mod.stats.error)
