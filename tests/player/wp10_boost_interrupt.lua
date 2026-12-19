-- G waits for a possible button chord. A hit can precede the offer, land
-- on the confirmation frame or arrive just after the first payment.
local s,mp,stats=b.state,mod.motion_player,mod.stats.weapon_sdk
local function idle()
    curActionCat,curActionIdx,curActionShort=drawn_g and 1 or 0,drawn_g and 14 or 1,"cIdle"
end
local function press(on,n)
    keyState[71]=on;tick(n or 1,.016)
end
local function hit()
    curActionCat,curActionIdx,curActionShort=0,17,"cDamaged"
    curBankId,curMotId=20,17
end
weaponDrawn=drawn_g
idle();s.reserve=600;press(false,3)
press(true)
assert(mod.input.pending_boost and stats.offered==0 and s.serial==0)
if player_case=="g_move" then
    -- Going from idle into a run while sheathed is still a valid opening.
    curActionCat,curActionIdx,curActionShort=0,8,"cRun"
    press(false,4)
    assert(mp.active and s.serial==1 and s.reserve==400 and stats.paid==1)
    return
end
local held=player_case=="g_hit_chord_hold"
local paid=player_case=="g_hit_paid"
if paid or player_case=="g_hit_pose" then
    press(false)
    assert(mp.active and mp.active.awaiting_entry and stats.pending and stats.paid==0)
    if paid then tick(3,.016);assert(stats.paid==1 and s.reserve==400) end
end
hit();press(held,6)
assert(not mod.input.pending_boost and not mod.input.peek(),"G survived an interrupted opening")
if held or player_case=="g_hit_chord_tap" then
    local d=mod.stats.wp10_driver
    assert(d.buffer_exit=="cDamaged" and d.buffer_exit_serial==0 and d.buffer_exit_generation==mod.stats.player.generation)
end
assert(not mp.active and not mp.pending and not stats.pending)
idle();press(held,24)
assert(stats.paid==(paid and 1 or 0) and s.serial==stats.paid)
assert(s.reserve==(paid and 400 or 600) and not mp.active and not mp.pending)
assert(stats.offered==((held or player_case=="g_hit_chord_tap") and 0 or 1))
if not paid then
    press(false,3);press(true);press(false,4)
    assert(s.serial==1 and s.reserve==400 and stats.paid==1 and mp.active)
end
assert(mod.stats.errors==0,mod.stats.error)
