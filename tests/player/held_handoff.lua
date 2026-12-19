-- A buffered request, a fractional reserve and a held physical key all
-- cross the same sequence of equipment changes. Only the reserve may cross.
local mode=player_case
local vk=mode=="held_z" and 90 or 71
local function close(a,wanted)
    assert(math.abs(a-wanted)<1e-5,tostring(a).." vs "..tostring(wanted))
end
local function clean()
    assert(not mod.input.peek() and not mod.motion_player.pending and not mod.motion_player.active)
    assert(not b.is_active() and o.state.phase~="active" and not o.key_pending and not o.intent)
    assert(not cb.driver115.drawing and not cb.quick.pending and not cb.axe.pending)
    assert(not mod.stats.player.blocked and mod.stats.errors==0,mod.stats.error)
end
local amount=397.125
s.reserve=amount
local paid=mod.stats.weapon_sdk.paid
mod.input.queue(vk==90 and "driver" or "boost")
keyState[vk]=true
for _,wp in ipairs({0,3,9,10,9,0,3,10}) do
    wpType=wp;mod.sync_player()
    clean()
    if wp==9 then
        close(o.state.reserve,amount*.5)
    elseif wp==10 then
        close(s.reserve,amount)
    else
        assert(not b.current() and not mod.native_hud.instance)
        close(b.carry,amount/200)
    end
    -- Sample the physical key while each weapon is actually active. Allow
    -- natural regeneration here, then compare the next conversion before
    -- the successor's first update. External weapons cannot modify carry.
    tick(4,.016)
    clean()
    if wp==9 or wp==10 then
        local after=wp==9 and o.state.reserve*2 or s.reserve
        assert(after>=amount and after-amount<1)
        amount=after
    else
        close(b.carry,amount/200)
    end
    assert(mod.stats.weapon_sdk.paid==paid)
end
weaponDrawn=true;curActionCat=1;curActionIdx=14;curActionShort="cIdle"
tick(8,.016)
assert(mod.hotkey.release_required and mod.stats.weapon_sdk.paid==paid)
clean()
keyState[vk]=false;tick(4,.016)
assert(not mod.hotkey.release_required and mod.stats.weapon_sdk.paid==paid)
clean()
local original=hunterObj.call
local requests=0
function hunterObj:call(name,...)
    if not name:find("^changeActionRequest") then return original(self,name,...) end
    local _,id=...
    assert(vk==90 and id._Category==2 and id._Index==22)
    requests=requests+1
    curActionCat,curActionIdx,curActionShort=2,22,"cHoldAttackSuper"
    return true
end
keyState[vk]=true;tick(4,.016);keyState[vk]=false;tick(3,.016)
if vk==90 then
    assert(requests==1 and mod.motion_player.active and mod.motion_player.active.stage=="spiral")
else assert(requests==0 and mod.motion_player.active and mod.motion_player.active.stage=="gesture") end
assert(b.is_active() and s.serial==1 and mod.stats.weapon_sdk.paid==paid+1)
local held=assert(mod.stats.player.handoffs[vk==90 and "wp10_driver" or "wp10_boost"])
assert(held.frames>=8 and held.generation==mod.stats.player.generation and held.from~="wp10")
assert(held.offered==held.release_offered and held.paid==paid and held.release_paid==paid)
assert(held.next_paid==paid+1 and held.next_offered==held.offered+1)
assert(held.route==(vk==90 and "spiral" or "gesture"))
assert(not mod.input.peek() and mod.stats.errors==0)
