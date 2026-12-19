-- MODULE weapons/wp10_insect_glaive
do
local initialize=(function()
-- Wp10 Insect Glaive (操虫棍) Boost Bracer plugin based on Beta guide & Retail schema.
return function(mod)
    local p={
        id="wp10",
        wp_type=10, -- app.WeaponDef.TYPE.ROD
        short_tag="Wp10 虫棍",
        name="Insect Glaive",
        name_zh="操虫棍 (Insect Glaive)",
        bank_id=9600,
        bank_path="wb_boost/wp10/wb10_ex.motbank",
        bank_part=nil,
        ready=false,
        action_map={},
        slot=1,
        aerial_speed=1.20,
        tornado_mv=mod.rules.demo.wp10.tornado,
        thrust_mv=mod.rules.demo.wp10.thrust,
        aerial_slash_mv=mod.rules.demo.wp10.jump,
        spiral_mv=mod.rules.demo.wp10.spiral,
        kinsect_combo_mv=mod.rules.demo.wp10.combo,
        stats={
            gestures=0, spirals=0, kinsect_slashes=0,
            spiral_hits=0, kinsect_hits=0, carriers_mapped=0,
            offsets=0, multi_extracts=0, powder_triggers=0, aerial_boosts=0,
        },
        state={
            stage=nil,          -- "gesture" | "spiral" | "kinsect_slash" | "preview"
            mot_id=nil,
            end_frame=0.0,
            carrier_action=nil,
            speed_applied=false,
            powder_fired=false,
            triple_up=false,
            charge_lv=0,
            kinsect_charge=0.0,
            preview_id=nil,
        },
    }

    local TORNADO_CLASSES={cBatonSpinSlashSuper=true,cBatonWSlashSuper=true}
    local DESC_SLASH_CLASSES={cHoldAttack=true,cHoldAttackSuper=true}
    local AERIAL_SLASH_CLASSES={cBatonJSlash=true,cBatonJSlashSuper=true}
    local AERIAL_CLASSES={cSelfJump=true,cSelfJumpNoCombo=true,cBatonJMoveSlash=true,cBatonJMoveSlashSuper=true,cBatonJSlash=true,cBatonJSlashSuper=true}
    local INSECT_CLASSES={cInsectAttackPenetrate=true,cGunShot=true,cGunShotAim=true,cGunShotAir=true,cAimAttack=true,cAimAttackAir=true}
    local TORNADO_CANCEL_FRAME=26.0
    local DESC_CANCEL_FRAME=24.0

    local Wp10Catalog={
        {0,"wpEX10_00_000",110},{1,"wpEX10_00_000",110},{2,"wpEX10_00_002",104},{3,"wpEX10_00_002",104},
        {4,"wpEX10_00_004",130},{5,"wpEX10_00_004",130},{8,"wpEX10_00_010",274},{10,"wpEX10_00_012",217},
        {15,"wpEX10_00_015",150},{16,"wpEX10_00_016",150},{20,"wpEX10_00_020",218},{23,"wpEX10_00_023",62},
        {24,"wpEX10_00_024",150},{30,"wpEX10_00_030",126},{31,"wpEX10_00_031",204},{32,"wpEX10_00_032",169},
        {33,"wpEX10_00_033",165},{34,"wpEX10_00_034",183},{40,"wpEX10_00_040",45},{41,"wpEX10_00_041",84},
        {43,"wpEX10_00_043",45},{44,"wpEX10_00_044",84},{46,"wpEX10_00_046",45},{47,"wpEX10_00_047",84},
        {49,"wpEX10_00_049",45},{50,"wpEX10_00_050",81},{51,"wpEX10_00_051_Loop",30},{52,"wpEX10_00_052",45},
        {53,"wpEX10_00_053",81},{54,"wpEX10_00_054_Loop",30},{56,"wpEX10_00_056",271},{57,"wpEX10_00_057",243},
        {60,"wpEX10_00_060",22},{61,"wpEX10_00_061",20},{62,"wpEX10_00_062",67},{63,"wpEX10_00_063",27},
        {64,"wpEX10_00_064",21},{65,"wpEX10_00_065",22},{66,"wpEX10_00_066",23},{67,"wpEX10_00_067",18},
        {70,"wpEX10_00_070",45},{71,"wpEX10_00_071",17},{72,"wpEX10_00_072",10},
    }

    local KNOWN_WP10_ACTIONS={
        cWpOn={cat=1,idx=0}, -- Verified draw carrier in HUD02 and ARM01.
        cIdle={cat=1,idx=14},
        cBatonUSlash={cat=2,idx=0},
        cBatonWSlash={cat=2,idx=2},
        cBatonFinish={cat=2,idx=4},
        cBatonFSlash={cat=2,idx=8},
        cBatonSSlashSuper={cat=2,idx=10},
        cBatonSpinSlashSuper={cat=2,idx=11},
        cHoldAttackSuper={cat=2,idx=22},
    }

    local function scan_actions(ctrl)
        p.action_map={}
        if ctrl and not mod.bracer_profiles then
            for cat=0,12 do
                local okN,n=pcall(function() return ctrl:call("getActionNum",cat) end)
                if okN and type(n)=="number" and n>0 and n<4096 then
                    for idx=0,n-1 do
                        local okA,act=pcall(function() return ctrl:call("getAction",cat,idx) end)
                        if okA and act then
                            local nm=mod.typename(act) or ""
                            local short=nm:match("([^.]+)$") or nm
                            if short~="" and not p.action_map[short] then
                                p.action_map[short]={cat=cat,idx=idx}
                            end
                        end
                    end
                end
            end
        end
        -- Retail ace.cActionController does not expose getActionNum/getAction; seed live-verified Wp10 carriers.
        for short,spec in pairs(KNOWN_WP10_ACTIONS) do
            if not p.action_map[short] then
                p.action_map[short]={cat=spec.cat,idx=spec.idx}
            end
        end
        local cnt=0
        for _ in pairs(p.action_map) do cnt=cnt+1 end
        p.stats.carriers_mapped=cnt
    end

    local function ensure_actions()
        if not next(p.action_map) then
            scan_actions(mod.cache.action_ctrl)
        end
    end

    local function request_carrier(shortName)
        ensure_actions()
        local entry=p.action_map[shortName]
        if not entry then return false end
        if mod.motion_player and mod.motion_player.handoff_carrier then
            return mod.motion_player.handoff_carrier(entry.cat,entry.idx,shortName)
        end
        return false
    end

    local function play_ex(motId,endFrame,stageName,carrierShort,opts)
        if not (p.ready and mod.motion_player) then return false end
        opts=opts or {}
        ensure_actions()
        local entry=carrierShort and p.action_map[carrierShort] or nil
        local carrier=entry and {short=carrierShort,cat=entry.cat,idx=entry.idx} or nil
        if carrierShort and not entry then return false end
        local player=mod.bracer_profiles~=nil
        local serial=mod.boost.state.serial
        local play=mod.play_glaive or mod.motion_player.play
        local ok=play({
            confirm_pose=player and (stageName=="gesture" or stageName=="spiral"),
            can_enter=function()
                if not p.ready or mod.active_plugin~=p then return false end
                if player and (not mod.cfg.enabled or mod.boost.paused or mod.boost.in_tent
                    or mod.input.is_ui_open() or serial~=mod.boost.state.serial
                    or not mod.input_weapon_is_current(mod.cache.hunter)) then return false end
                if stageName=="gesture" then return mod.boost.can_activate() end
                if stageName=="spiral" then
                    if opts.manual then return mod.boost.can_activate() end
                    if opts.already_active then return mod.boost.is_active() end
                    return mod.boost.is_active() or mod.boost.can_activate()
                end
                return true
            end,
            bank_id=p.bank_id,
            mot_id=motId,
            end_frame=endFrame or 120.0,
            stage=stageName,
            carrier=carrier,
            reenter=opts.reenter==true,
            start_frame=opts.start_frame or 0.0,
            exit_to_idle=(stageName=="spiral" or stageName=="kinsect_slash") and p.action_map.cIdle or nil,
            blend_in=opts.blend_in or (stageName=="kinsect_slash" and 8.0 or 6.0),
            blend_out=opts.blend_out or 5.0,
            root_rate=opts.root_rate or {1.0,1.0,1.0},
            ex_window=(stageName=="spiral" or stageName=="kinsect_slash") and ("wp10_"..stageName) or nil,
            lock_weapon_constraint=opts.lock_weapon_constraint==true,
            on_entered=function(_,permit)
                if opts.enter and opts.enter(permit)==false then return false end
                p.state.stage=stageName
                p.state.mot_id=motId
                p.state.end_frame=endFrame or 120.0
                p.state.carrier_action=mod.current_action(mod.cache.hunter)
            end,
            on_finished=function()
                p.state.stage=nil
                p.state.mot_id=nil
            end,
        },opts)
        if not mod.motion_player.active then
            p.state.stage=nil;p.state.mot_id=nil;p.state.carrier_action=nil
        end
        return ok
    end

    local function speed(h)
        local ok,v=pcall(function() return h:call("get_ActionMotionSpeed") end)
        return ok and mod.scalar(v) or nil
    end
    local function restore_speed()
        local saved=p.state.speed_applied
        if not saved then return end
        p.state.speed_applied=false
        if mod.live and (not mod.live(saved.hunter) or not mod.live(mod.cache.hunter)) then return end
        if not mod.same(saved.hunter,mod.cache.hunter) then return end
        local current=speed(saved.hunter)
        if current and math.abs(current-saved.target)<0.0001 then
            pcall(function() saved.hunter:call("set_ActionMotionSpeed",saved.base) end)
        end
    end
    local function apply_speed(h)
        if not h or p.state.speed_applied then return end
        if mod.owns_glaive and not mod.owns_glaive(h) then return end
        local base=speed(h)
        if not base or base<=0 then return end
        local target=base*p.aerial_speed
        local ok,result=pcall(function() return h:call("set_ActionMotionSpeed",target) end)
        if ok and result~=false then
            p.state.speed_applied={hunter=h,base=base,target=target}
            p.stats.aerial_boosts=p.stats.aerial_boosts+1
        end
    end
    local function get_frame(layer)
        if not layer then return 0 end
        local ok,v=pcall(layer.call,layer,"get_Frame")
        return ok and mod.scalar(v) or 0
    end
    local function clear_handling()
        p.state.triple_up=false;p.state.charge_lv=0
        p.state.kinsect_charge=0;p.state.powder_fired=false
    end
    local function sync_handling()
        local hnd=mod.cache.handling
        if not hnd or (mod.live and not mod.live(hnd)) then clear_handling();return end
        local okT,t=pcall(hnd.get_field,hnd,"TrippleUpTimer")
        p.state.triple_up=(okT and mod.scalar(t) or 0)>0
        local okC,clv=pcall(function() return hnd:get_field("ChargeAttackLv") end)
        p.state.charge_lv=(okC and mod.valid(clv)) and clv or 0
        local okIC,ict=pcall(function() return hnd:get_field("InsectChargeTimer") end)
        p.state.kinsect_charge=(okIC and mod.scalar(ict)) or 0.0
    end

    local function trigger_multi_extract(hnd)
        if not hnd then return end
        if mod.owns_glaive and (not mod.owns_glaive() or not mod.live(hnd) or not mod.same(hnd,mod.cache.handling)) then return end
        local okI,ins=pcall(function() return hnd:call("get_Insect") or hnd:get_field("_Insect") end)
        if mod.owns_glaive and not mod.owns_glaive() then return end
        if okI and ins and (not mod.live or mod.live(ins)) then
            pcall(function() ins:set_field("IsAimAttackTrippleExtraGet",true) end)
        end
        if mod.owns_glaive and not mod.owns_glaive() then return end
        pcall(function() hnd:set_field("IsChargePreSucess",true) end)
        p.stats.multi_extracts=p.stats.multi_extracts+1
    end

    -- Key by the unmodified retail attack packet, never by number of hits:
    -- missing a swing or hitting several targets must not advance the preset.
    local stops={spiral={},kinsect_slash={}}
    local function bind_stops()
        local ids={}
        for _,name in ipairs({"W_SLASH_00","W_SLASH_01","W_SLASH_02","SLASH_10",
            "INVALID","THRUST_03","THRUST_02"}) do
            ids[name]=mod.try_bind_enum("app.PlayerDef.HIT_STOP_TYPE_Fixed",name)
        end
        local function map(stage,mv,from,to)
            if ids[from]~=nil and ids[to]~=nil then
                stops[stage][mv]={from=ids[from],value=ids[to],name=to,disable=to=="INVALID"}
            end
        end
        -- Retail request IDs 29,31,32(x3),33 -> Beta 906,907,908,909.
        map("spiral",32,"W_SLASH_02","W_SLASH_01")
        map("spiral",12,"W_SLASH_01","INVALID")
        map("spiral",18,"W_SLASH_00","INVALID")
        map("spiral",46,"SLASH_10","THRUST_03")
        -- Current EX024 uses 915 and 924..927, not EX012's 916..919.
        map("kinsect_slash",12,"W_SLASH_00","THRUST_02")
        map("kinsect_slash",24,"W_SLASH_01","THRUST_02")
    end
    function p.install(m)
        bind_stops()
        -- Hook Descending Thrust landing & Kinsect extract penetrate for multi-extract enhancement during Boost
        local mPen=mod.try_bind_method("app.Wp10Action.cInsectAttackPenetrate","doEnter")
        if mPen then
            sdk.hook(mPen,function(args)
                if mod.alive and mod.active_plugin==p and mod.boost.is_active()
                    and (not mod.owns_glaive or mod.owns_glaive()) then
                    trigger_multi_extract(mod.cache.handling)
                    if p.state.kinsect_charge>0 then p.stats.powder_triggers=p.stats.powder_triggers+1 end
                end
            end,function(ret) return ret end)
        end
    end

    function p.on_activate(m)
        local motion=mod.cache.motion
        if motion and mod.motion_banks then
            local okB,part=pcall(mod.motion_banks.attach,motion,"wb10_ex",p.bank_path,{p.bank_id},p.id)
            if okB and part then
                p.bank_part=part
                p.ready=true
            else
                p.ready=false
                mod.fail("wp10.attach",part)
            end
        end
        scan_actions(mod.cache.action_ctrl)
    end

    local function clear_action(reason)
        if p.cancel_draw then p.cancel_draw(reason) end
        p.state.driver_input=nil
        restore_speed()
        if mod.motion_player then mod.motion_player.stop(reason,false) end
        p.state.stage=nil;p.state.mot_id=nil;p.state.carrier_action=nil;p.state.preview_id=nil
    end
    function p.on_controller_change()
        clear_action("controller_changed")
    end
    function p.on_teardown(m,reason)
        clear_action(reason or "teardown")
        clear_handling()
        p.bank_part=nil
        p.ready=false
    end

    function p.on_emergency_reset(m)
        if p.cancel_draw then p.cancel_draw("reset") end
        restore_speed()
        clear_handling()
        if mod.motion_player then mod.motion_player.stop("emergency_reset",false) end
        p.state.stage=nil;p.state.mot_id=nil;p.state.preview_id=nil
        if mod.cache.hunter then pcall(function() mod.cache.hunter:call("setBaseActionToIdle") end) end
    end

    function p.trigger_gesture(seamless)
        local drawn=mod.is_weapon_drawn()
        local mot=drawn and 0 or 4 -- wpEX10_00_000 (drawn) / 004 (stowed)
        return play_ex(mot,drawn and 110 or 130,"gesture",drawn and not seamless and "cIdle" or nil,{
            lock_weapon_constraint=not drawn,
            enter=function(permit)
                if not mod.boost.activate("gesture",false,permit) then return false end
                p.stats.gestures=p.stats.gestures+1
            end})
    end

    function p.trigger_spiral(manual)
        local active=mod.boost.is_active()
        if not p.ready or ((manual or not active) and not mod.boost.can_activate()) then return false end
        ensure_actions()
        local carrier=p.action_map["cHoldAttackSuper"] and "cHoldAttackSuper" or (p.action_map["cBatonSpinSlashSuper"] and "cBatonSpinSlashSuper" or "cIdle")
        return play_ex(8,274,"spiral",carrier,{reenter=carrier~="cIdle",already_active=active,manual=manual,
            enter=function(permit)
                if (manual or not mod.boost.is_active()) and not mod.boost.activate("boost_driver",false,permit) then return false end
                p.stats.spirals=p.stats.spirals+1
            end})
    end

    function p.trigger_kinsect_slash()
        if not mod.boost.is_active() or mod.boost.paused then return false end
        ensure_actions()
        local carrier=p.action_map["cBatonSSlashSuper"] and "cBatonSSlashSuper" or (p.action_map["cBatonSpinSlashSuper"] and "cBatonSpinSlashSuper" or "cIdle")
        return play_ex(24,150,"kinsect_slash",carrier,{reenter=carrier~="cIdle",
            enter=function()
                p.stats.kinsect_slashes=p.stats.kinsect_slashes+1
                trigger_multi_extract(mod.cache.handling)
            end})
    end

    function p.is_offset_window(m,act,cat,idx,short,frame)
        if p.state.stage=="spiral" then
            return frame>=10.0 and frame<=48.0
        end
        if mod.boost.is_active() and DESC_SLASH_CLASSES[short] then
            if p.state.charge_lv>=2 then
                return frame>=8.0 and frame<=46.0
            end
            return frame>=10.0 and frame<=34.0
        end
        return false
    end

    function p.on_offset_success(m,act,frame)
        p.stats.offsets=p.stats.offsets+1
    end

    -- Exclude other hits (including insects) during the same animation.
    local carriers={spiral={[32]=true,[12]=true,[18]=true,[46]=true},
                    kinsect_slash={[12]=true,[24]=true}}
    function p.get_damage_mod(m,hit,atk,boosted)
        local stage=p.state.stage
        if stage=="spiral" or stage=="kinsect_slash" then
            local clip=mod.motion_player.active
            if not clip or clip.stage~=stage then return nil end
            local layer=mod.cache.layer
            if not layer or layer:call("get_MotionBankID")~=clip.bank_id or
                layer:call("get_MotionID")~=clip.mot_id then return nil end
            local mv=atk:get_field("_Attack")
            if not carriers[stage][mv] then return nil end
            local mapped=stops[stage][mv]
            if mapped and atk:get_field("_HitStopTypeFixed")~=mapped.from then return nil end
            return {mv_scale=stage=="spiral" and p.spiral_mv or p.kinsect_combo_mv,
                skip_base_boost=true,hitstop_map=stops[stage]}
        end
        if not boosted then return nil end
        local _,_,_,short=mod.current_action(mod.cache.hunter)
        if short=="cBatonSpinSlashSuper" then
            return {mv_scale=p.tornado_mv,skip_base_boost=true}
        elseif DESC_SLASH_CLASSES[short] then
            local mv=atk:get_field("_Attack")
            local target=mod.rules.demo.wp10.desc_hits[mv]
            if short=="cHoldAttackSuper" and target then
                return {mv_scale=target/mv,skip_base_boost=true}
            end
            -- Keep the native charge reduction if it is already baked in.
            if short=="cHoldAttackSuper" then
                for base,value in pairs(mod.rules.demo.wp10.desc_hits) do
                    if math.abs(mv-base*.6)<.001 then return {mv_scale=value/base,skip_base_boost=true} end
                end
            end
            return nil
        elseif short=="cBatonJDiveAttack" then
            return {mv_scale=p.thrust_mv,skip_base_boost=true}
        elseif AERIAL_SLASH_CLASSES[short] then
            return {mv_scale=p.aerial_slash_mv,skip_base_boost=true}
        end
        return nil
    end

    function p.on_attack_hit(m,hit,act)
        if p.state.stage=="spiral" then
            p.stats.spiral_hits=(p.stats.spiral_hits or 0)+1
        elseif p.state.stage=="kinsect_slash" then
            p.stats.kinsect_hits=(p.stats.kinsect_hits or 0)+1
        end
        if not mod.boost.is_active() then return end
        local _,_,_,short=mod.current_action(mod.cache.hunter)
        if short=="cBatonJDiveAttack" or p.state.stage=="kinsect_slash" then
            trigger_multi_extract(mod.cache.handling)
        end
    end

    function p.on_cancel_check(m,ctrl,cancelIdx)
        -- Allow Descending Slash to cancel after hit 1 when Boosted
        if mod.owns_glaive and (not mod.owns_glaive() or not mod.live(mod.cache.layer)) then return end
        if mod.boost.is_active() then
            local _,_,_,short=mod.current_action(mod.cache.hunter)
            if DESC_SLASH_CLASSES[short] and mod.cache.layer then
                local f=get_frame(mod.cache.layer)
                if f>=24.0 then return true end
            end
        end
        return nil
    end

    if mod.bind_draw_driver then
        mod.bind_draw_driver(p,request_carrier,function(short)
            return TORNADO_CLASSES[short] or DESC_SLASH_CLASSES[short]
        end)
    end
    function p.on_tick(m,now)
        if mod.boost.paused or mod.boost.in_tent then return end
        sync_handling()
        local act,cat,idx,short=mod.current_action(mod.cache.hunter)
        local layer=mod.cache.layer
        if p.step_draw and p.step_draw(now,short) then return end

        -- 3-Extract + Boost aerial attack speed bonus
        if mod.boost.is_active() and p.state.triple_up and AERIAL_CLASSES[short] then
            apply_speed(mod.cache.hunter)
        else
            restore_speed()
        end

        -- Boosted Kinsect Harvest / GunShot pierce & powder tracking
        if mod.boost.is_active() and INSECT_CLASSES[short] then
            if p.state.kinsect_charge>0 and not p.state.powder_fired then
                p.state.powder_fired=true
                p.stats.powder_triggers=p.stats.powder_triggers+1
            end
        else
            p.state.powder_fired=false
        end

        -- Active EX stage progression (using L0 motion_player stale-guarded frame sampling)
        if mod.motion_player and p.state.stage=="spiral" and mod.motion_player.active then
            local f,ready=mod.motion_player.sample_frame()
            if ready and f and f>=48.0 then
                local fu=mod.input.consume_followup and mod.input.consume_followup({"dodge","primary","secondary"})
                if fu=="dodge" then
                    mod.motion_player.stop("dodge_cancel",true)
                    return
                elseif fu=="primary" or mod.input.attack_down("primary") then
                    p.trigger_kinsect_slash();return
                elseif fu=="secondary" or mod.input.attack_down("secondary") then
                    request_carrier(p.state.triple_up and "cBatonSpinSlashSuper" or "cBatonFSlash")
                    return
                end
            end
        elseif mod.motion_player and not mod.motion_player.stage() and p.state.stage then
            p.state.stage=nil;p.state.mot_id=nil
        end

        -- Handle buffered Boost / Driver inputs
        local cmd=mod.input.peek()
        if cmd=="boost" then
            if mod.bracer_profiles and (mod.motion_player.active or mod.motion_player.pending) then
                -- A custom clip can still report cIdle as its underlying action.
                -- Do not restart the gesture or spend again before it finishes.
                mod.input.consume("boost")
            elseif mod.boost.is_active() and not mod.bracer_profiles then
                mod.input.consume("boost")
                mod.boost.activate("restart")
            elseif TORNADO_CLASSES[short] or DESC_SLASH_CLASSES[short] then
                if not mod.boost.is_active() and mod.boost.can_activate() then
                    mod.input.consume("boost")
                    mod.boost.activate("mid_combo_seamless",false)
                end
            elseif short=="cIdle" or short=="cMove" or (not mod.is_weapon_drawn()
                and (not mod.bracer_profiles or short=="cRun" or short=="cRunStop")) then
                mod.input.consume("boost")
                if mod.boost.can_activate() then
                    p.trigger_gesture(false)
                end
            end
        elseif cmd=="driver" then
            if p.handle_driver and p.handle_driver(now,short) then return end
            if short=="cIdle" or short=="cMove" then
                mod.input.consume("driver")
                p.trigger_spiral()
            elseif TORNADO_CLASSES[short] or DESC_SLASH_CLASSES[short] then
                local gate=TORNADO_CLASSES[short] and TORNADO_CANCEL_FRAME or DESC_CANCEL_FRAME
                local cf=get_frame(mod.cache.layer)
                if cf>=gate then
                    mod.input.consume("driver")
                    p.trigger_spiral()
                end
            end
        end
    end

    local STAGE_LABELS_ZH={
        spiral="相杀大车轮",
        kinsect_slash="猎虫连斩",
        gesture="增幅启动",
        preview="动作预览",
    }
    local STAGE_LABELS_EN={
        spiral="Offset Spiral",
        kinsect_slash="Kinsect Slash",
        gesture="Boost",
        preview="Preview",
    }

    function p.draw_hud_badge(m,font,x,y,sc)
        if not font then return end
        local isEn=(m.cfg and m.cfg.language=="en")
        local tbl=isEn and STAGE_LABELS_EN or STAGE_LABELS_ZH
        local st=p.state.stage
        local label=(st and (tbl[st] or st)) or (isEn and "ready" or "待机")
        local txt=string.format("%s%s",p.state.triple_up and (isEn and "3-Extract " or "3灯 ") or "",label)
        local col=(st=="kinsect_slash" and 0xFF66F2FF) or (st=="spiral" and 0xFFFFE066) or (p.state.triple_up and 0xFFFFD066) or 0xFFB8C0C8
        d2d.text(font,txt,x,y,col)
    end

    function p.draw_menu(m,t)
        if mod.bracer_profiles then
            local zh=mod.cfg.language~="en"
            local key=m.hotkey.name(m.hotkey.get("driver_key",p.id),m.hotkey.defaults.driver_key)
            local names=zh and STAGE_LABELS_ZH or STAGE_LABELS_EN
            imgui.text(string.format(zh and "单按 %s 可从收刀或拔刀状态发动螺旋。" or
                "Press %s to start the spiral sheathed or drawn.",key))
            imgui.text(zh and "主动重开消耗一格，普通派生不重复扣除。" or
                "Manual restarts cost one stock. Follow-ups do not spend another.")
            imgui.text((zh and "当前动作  " or "Current move  ")..(names[p.state.stage] or (zh and "待机" or "Idle")))
            if not p.ready then imgui.text(zh and "动作资源未就绪" or "Motion resources unavailable") end
            return
        end
        local ds=mod.damage
        imgui.text(string.format("Beta hit stop: %d applied, %d unmatched, last %s",
            ds.stop_applied or 0,ds.stop_unmatched or 0,ds.stop_last or "-"))
        imgui.text(string.format("Bank %d Ready: %s | Carriers: %d | 3-Extract: %s | Stage: %s",
            p.bank_id,tostring(p.ready),p.stats.carriers_mapped or 0,tostring(p.state.triple_up),tostring(p.state.stage or "idle")))
        imgui.text(string.format("Gestures %d | Spirals %d (hits %d) | KinsectCombo %d (hits %d) | Offsets %d | MultiExtract %d | AerialBoost %d",
            p.stats.gestures,p.stats.spirals,p.stats.spiral_hits or 0,p.stats.kinsect_slashes,p.stats.kinsect_hits or 0,
            p.stats.offsets,p.stats.multi_extracts,p.stats.aerial_boosts))
        local dName=m.hotkey and m.hotkey.name(m.hotkey.get("driver_key",p.id),m.hotkey.defaults.driver_key) or "Z"
        if imgui.button("Trigger Boosted Offset Spiral ("..dName..")###Wp10Spiral") then p.trigger_spiral() end
        if imgui.button("Trigger Kinsect Slash Combo (24)###Wp10KCombo") then p.trigger_kinsect_slash() end
        local cr,nv=imgui.slider_float("EX Slot (1-43)###Wp10Slot",p.slot,1,#Wp10Catalog)
        if cr then p.slot=math.floor(nv+0.5) end
        local cur=Wp10Catalog[p.slot]
        imgui.text(string.format("Slot %d: ID %d (%s, %df)",p.slot,cur[1],cur[2],cur[3]))
        if imgui.button("Preview Selected EX Motion###Wp10Preview") then
            play_ex(cur[1],cur[3],"preview",nil)
        end
    end

    p.catalog=Wp10Catalog
    p.owns_receipt=mod.glaive_owns_receipt
    mod.register_weapon(p)
end
end)()
initialize(mod)
end
