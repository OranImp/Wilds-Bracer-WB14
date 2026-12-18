-- Reproduce the rc.5 capture with the real sampler, motion player and SDK.
-- Detect free re-entry by counting carriers and comparing the clip itself.
local plugin=assert(mod.weapons[10])
local mp=mod.motion_player
local s=b.state
local vk=player_case=="rebound" and 88 or 90
if vk~=90 then mod.hotkey.set("driver_key",vk,plugin.id) end
local requests,draws,exits=0,0,0
local function pose(cat,idx,short)
    curActionCat,curActionIdx,curActionShort=cat,idx,short
end
local original=hunterObj.call
function hunterObj:call(name,...)
    if not name:find("^changeActionRequest") then return original(self,name,...) end
    local _,id=...
    if id._Category==1 and id._Index==0 then
        draws=draws+1;pose(1,0,"cWpOn")
    elseif id._Category==2 and id._Index==22 then
        requests=requests+1
        if player_case~="deferred" or requests>1 then pose(2,22,"cHoldAttackSuper") end
    elseif id._Category==1 and id._Index==14 then
        exits=exits+1;pose(1,14,"cIdle")
    else error("unexpected action "..id._Category.."/"..id._Index) end
    return true
end
local function sample(on)
    keyState[vk]=on
    set_driver_echo(on and player_case=="retail")
    tick(1,.016)
end
s.reserve=600
if player_case=="cadence" then
    -- Retail Z edges relative to tick 6321, before the first independent
    -- mouse attack. Extend the quiet tail to catch a buffered re-entry.
    local keys={[0]=true,[11]=false,[99]=true,[111]=false,[114]=true,[123]=false,[140]=true,[143]=false}
    local on,first=false,nil
    weaponDrawn=false;pose(0,1,"cRun");sample(false);sample(false)
    for frame=0,163 do
        if keys[frame]~=nil then on=keys[frame] end
        keyState[90]=on;set_driver_echo(on and frame~=0)
        if frame==2 then weaponDrawn=true end
        tick(1,1/60)
        if frame==8 then first=assert(mp.active) end
    end
    assert(draws==1 and requests==1 and mp.active==first and motionFrame>150 and not mod.input.peek())
    assert(plugin.stats.spirals==1 and s.serial==1 and mod.stats.weapon_sdk.paid==1)
    assert(mod.stats.errors==0,mod.stats.error)
    return
end
weaponDrawn=player_case~="retail"
if weaponDrawn then pose(1,14,"cIdle") else pose(0,1,"cRun") end
sample(false);sample(false);sample(true)
if not weaponDrawn then
    assert(draws==1 and requests==0)
    sample(false);sample(true);sample(false)
    assert(draws==1 and requests==0 and not mod.input.peek())
    weaponDrawn=true
    sample(true)
    assert(draws==1)
end
if player_case=="deferred" then
    local pending=assert(mp.pending)
    sample(false);sample(true)
    assert(mp.pending==pending and requests==1 and not mod.input.peek())
    pose(2,22,"cHoldAttackSuper")
end
sample(false);tick(3,.016)
local first=assert(mp.active)
assert(first.stage=="spiral" and s.serial==1 and requests==1 and s.reserve==400)
for _,f in ipairs({10,99,114,140,269}) do
    motionFrame=f;sample(true)
    assert(mp.active==first and not mp.pending and requests==1 and motionFrame>f,
        "Z restarted the spiral at frame "..f..", requests="..requests)
    assert(not mod.input.peek(),"Z queued at frame "..f)
    sample(false)
end
assert(not plugin.trigger_spiral() and not plugin.trigger_spiral(true) and mp.active==first)
if player_case=="interrupted" then
    pose(0,17,"cDamaged");curBankId=20;curMotId=17
    sample(true);assert(not mp.active and exits==0)
    pose(1,14,"cIdle")
else
    motionFrame=first.end_frame-1
    sample(true) -- sampled just before the completion tick
    assert(not mp.active and exits==1 and not mod.input.peek(),"end-frame edge leaked")
end
tick(30,.016) -- hold past the whole pre-input interval
assert(requests==1 and plugin.stats.spirals==1 and s.serial==1 and s.reserve==400)
sample(false);sample(true);tick(3,.016)
assert(requests==2 and plugin.stats.spirals==2 and s.serial==2 and s.reserve==200)
assert(mod.stats.weapon_sdk.paid==2 and not mod.stats.weapon_sdk.pending)
assert(mod.stats.errors==0,mod.stats.error)
