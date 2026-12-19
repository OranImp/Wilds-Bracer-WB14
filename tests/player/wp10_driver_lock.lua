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
        if not player_case:match("^deferred") or requests>1 then pose(2,22,"cHoldAttackSuper") end
    elseif id._Category==1 and id._Index==14 then
        exits=exits+1;pose(1,14,"cIdle")
    else error("unexpected action "..id._Category.."/"..id._Index) end
    return true
end
local function sample(on)
    keyState[vk]=on
    if player_case=="dash_shift" or player_case=="dash_tap" or player_case=="dash_tap_move"
        or player_case=="dash_tap_damage" or player_case=="dash_tap_switch" or player_case=="dash_late" or player_case=="dash_mouse"
        or player_case=="dash_pad" or player_case=="dash_rebind" then
        -- Shift already holds DASH and ATTACK_SP_B. Physical Z adds
        -- only the merged primary and secondary at 29866 ms.
        keyState[16]=true;mergedState[11]=true;mergedState[3]=true
        local echo=on and (player_case~="dash_late" or draws>0)
        mergedState[0]=echo;mergedState[1]=echo
        if player_case=="dash_mouse" then keyState[1]=on end
        if player_case=="dash_pad" then padState[0]=on end
        if player_case=="dash_rebind" then mod.hotkey.game_map={[16]="ATTACK_00"}
        else mod.hotkey.game_map={[16]="ATTACK_SP_B"} end
    else set_driver_echo(on and player_case=="retail") end
    tick(1,.016)
end
s.reserve=600
-- Replay capture 33172. A moving draw may stay on cWpOn or become
-- cWpMoveOn. Neither sprint nor a repeated key pays for the carrier.
local sprint={
    dash_tap={0,9,"cDash"},dash_tap_move={0,9,"cDash"},dash_tap_damage={0,9,"cDash"},dash_tap_switch={0,9,"cDash"},
    dash_shift={0,9,"cDash"},dash_late={0,9,"cDash"},dash_mouse={0,9,"cDash"},
    dash_pad={0,9,"cDash"},dash_rebind={0,9,"cDash"},
    dash={0,9,"cDash"},dash_move={0,9,"cDash"},dash_stop={0,12,"cDashStop"},
    move_stop={1,16,"cMoveStop"},dash_interrupt={0,9,"cDash"},dash_empty={0,9,"cDash"},
    dash_alias={0,8,"cDash"},dash_drawn={0,9,"cDash"},move_alias={1,17,"cMoveStop"},
}
local start=sprint[player_case]
if start then
    weaponDrawn=start[1]==1 or player_case=="dash_drawn"
    if player_case=="dash_empty" then s.reserve=199 end
    pose(start[1],start[2],start[3])
    sample(false);sample(false);sample(true)
    if player_case=="dash_mouse" or player_case=="dash_pad" or player_case=="dash_rebind"
        or player_case=="dash_alias" or player_case=="dash_drawn" or player_case=="move_alias"
        or player_case=="dash_empty" then
        assert(requests==0 and draws==0 and not mp.active and not mp.pending and s.serial==0)
        return
    end
    if not weaponDrawn then
        assert(draws==1 and requests==0 and s.serial==0 and s.reserve==600,"missing sprint draw")
        if player_case=="dash_tap_switch" then
            wpType=0;sample(false);tick(4,.016)
            assert(not mod.active_plugin and not plugin.driver_busy() and not mp.pending)
            weaponDrawn=true;pose(1,14,"cIdle");wpType=10;tick(25,.016)
            assert(draws==1 and requests==0 and not mp.active and not mod.input.peek())
            assert(s.serial==0 and s.reserve==600 and mod.stats.weapon_sdk.paid==0)
            return
        end
        if player_case=="dash_interrupt" or player_case=="dash_tap_damage" then
            pose(0,17,"cDamaged");sample(false)
            weaponDrawn=true;pose(1,14,"cIdle");tick(25,.016)
            assert(requests==0 and not plugin.driver_busy() and s.serial==0 and s.reserve==600)
            assert(mod.stats.wp10_driver.draw_exit=="cDamaged" and mod.stats.wp10_driver.draw_exit_serial==0)
            return
        end
        if player_case=="dash_move" or player_case=="dash_tap_move" then pose(1,1,"cWpMoveOn") end
        if player_case=="dash_late" or player_case=="dash_shift" then
            sample(true);assert(mod.stats.driver_input.samples>0 and not evalCmd(112,true))
        end
        sample(false);weaponDrawn=true;sample(not player_case:match("^dash_tap"))
    end
    sample(false);tick(3,.016)
    local active=assert(mp.active)
    assert(active.stage=="spiral" and s.serial==1 and s.reserve==400 and requests==1)
    if player_case:match("^dash_tap") then
        for _=1,16 do sample(false) end
        assert(draws==1 and requests==1 and mp.active==active and not mod.input.peek())
        assert(mod.stats.weapon_sdk.paid==1 and mod.stats.errors==0 and keyState[16] and not keyState[vk])
        return
    end
    for _=1,4 do
        sample(true)
        if player_case=="dash_shift" then assert(not evalCmd(112,true),"held Shift leaked a Z attack") end
        sample(false)
    end
    assert(requests==1 and draws==(start[1]==0 and 1 or 0) and mp.active==active)
    assert(not mod.input.peek() and mod.stats.weapon_sdk.paid==1 and mod.stats.errors==0)
    return
end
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
if player_case=="deferred_combo" then
    -- Capture 15208. Keep the live source through the allowed cancel
    -- window until the native carrier has actually entered.
    pose(2,11,"cBatonSpinSlashSuper");curBankId=20;curMotId=260;motionFrame=26
    sample(false);sample(false);sample(true)
    local ticket=assert(mp.pending,"valid combo entry discarded")
    sample(false)
    assert(mp.pending==ticket and requests==1 and s.serial==0 and s.reserve==600)
    pose(2,22,"cHoldAttackSuper");sample(false);tick(3,.016)
    assert(mp.active and mp.active.stage=="spiral" and requests==1)
    assert(s.serial==1 and s.reserve==400 and mod.stats.weapon_sdk.paid==1 and mod.stats.errors==0)
    return
end
sample(false);sample(false);sample(true)
if not weaponDrawn then
    assert(draws==1 and requests==0)
    sample(false);sample(true);sample(false)
    assert(draws==1 and requests==0 and not mod.input.peek())
    weaponDrawn=true
    sample(true)
    assert(draws==1)
end
if player_case=="deferred_damage" or player_case=="deferred_damage_hook" then
    local pending=assert(mp.pending)
    pose(0,17,"cDamaged")
    if player_case=="deferred_damage_hook" then mp.on_action_enter(0,17,nil)
    else sample(false) end
    assert(now<pending.expires and not mp.pending and not mod.stats.weapon_sdk.pending,
        "a hit before the spiral left a billable request")
    local stats=mod.stats.wp10_driver
    assert(stats.entry_cancelled==1 and stats.interrupt_action=="cDamaged" and stats.interrupt_serial==0)
    pose(2,22,"cHoldAttackSuper");mp.on_action_enter(2,22,nil)
    sample(false);tick(3,.016)
    assert(not mp.active and requests==1 and s.serial==0 and s.reserve==600)
    assert(mod.stats.weapon_sdk.paid==0 and not mod.input.peek() and exits==0)
    pose(1,14,"cIdle");sample(false);sample(true);tick(3,.016)
    assert(requests==2 and mp.active and s.serial==1 and s.reserve==400)
    assert(mod.stats.weapon_sdk.paid==1 and mod.stats.errors==0)
    return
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
