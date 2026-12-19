-- Play only the existing it5104_0000 clips on an exclusively controlled
-- gauntlet. This driver has no access to hunter or weapon motion layers.
do
    local chooser=mod.native2.animation
    mod.bracer_animation=chooser
    local model,live=mod.bracer_model,mod.live
    local state={phase="idle",plays=0,rejected=0}
    mod.stats.arm_motion=state
    local sources={}
    local running,current,enabled,failed,started
    local selected=mod.stats.native2.animation
    local path=chooser.resources().bank:lower()
    local function identity(o)
        if not live(o) then return end
        local id=mod.address(o)
        if mod.valid(id) and id>0 then return tostring(id) end
    end
    local function optional(o,method,...)
        local ok,value=pcall(o.call,o,method,...)
        if ok then return value end
    end
    local function read(id)
        state.check="mount"
        local switched=type(sources[id])=="table" and chooser.preference(id)=="common"
        local arm,key=model.motion_target(id,switched)
        if not arm then return end
        local owned=model.private_motion and model.private_motion(id,key,arm)
        state.check="component"
        local typ=sdk.typeof("via.motion.Motion")
        local m=typ and live(arm) and arm:call("getComponent(System.Type)",typ)
        local mid=identity(m)
        if not mid or mod.typename(m)~="via.motion.Motion" or not live(m) then return end
        state.check="started"
        if m:call("get_Started")~=true or not live(m) then return end
        state.check="parent"
        local parent=m:call("get_GameObject")
        if not live(parent) or not live(arm) or not mod.same(parent,arm) or not live(m) then return end
        state.check="bank"
        local readable,asset=pcall(m.call,m,"get_MotionBankAsset")
        if not readable then
            -- A failing getter must not look like an absent API.
            if not owned or not live(m) then return end
            local td=m:get_type_definition()
            if not td or td:get_method("get_MotionBankAsset") then return end
            asset=nil
        end
        if asset~=nil then
            if not live(asset) then return end
            local bank=asset:call("get_ResourcePath")
            if type(bank)~="string" or bank:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.motbank%.4$",".motbank")~=(owned or path) then return end
            state.bank_source=owned and "private_path" or "registered_path"
        elseif owned then
            -- This component belongs to the pinned private PFB. Its single
            -- bank is verified at build time. Some runtimes expose clips
            -- and the layer but not the optional bank asset getter.
            state.bank_source="private_prefab"
        else return end
        for i=0,2 do
            state.check="clip_"..i
            if not live(m) or (asset and not live(asset)) then return end
            local ok
            if owned then ok=optional(m,"hasMotion(System.UInt32, System.UInt32)",0,i) end
            if ok==nil and live(m) then ok=m:call("hasMotion(System.UInt32,System.UInt32)",0,i) end
            if ok~=true then return end
        end
        -- The count must still be exact immediately before indexing.
        state.check="layer"
        local layer=mod.checked_layer(m,0,1)
        local lid=identity(layer)
        if not lid or not live(layer) then return end
        state.check="current_clip"
        local motion
        if owned and optional(layer,"get_TreeEmpty")==true then
            -- Never read a current clip from an unpopulated tree. Only
            -- the initial deploy may use this sentinel as its source.
            motion=-1
        else
            if not live(layer) or layer:call("get_MotionBankID")~=0 or not live(layer) then return end
            motion=layer:call("get_MotionID")
            if motion~=0 and motion~=1 and motion~=2 then return end
        end
        state.check="identity"
        if not live(m) or m:call("getLayerCount")~=1 or not live(m) or not live(layer)
            or not live(arm) or (asset and not live(asset)) or not model.motion_current(id,key)
            or (owned and model.private_motion(id,key,arm)~=owned) then return end
        state.check="ready";state.clip=motion
        return key.."/"..mid.."/"..lid,layer,motion,arm,key,owned
    end
    local function request(id,key,from,to)
        local check,layer,motion,arm,mount=read(id)
        if check~=key or motion~=from or not live(layer) or (from==-1 and to~=0) then return false end
        local switched=type(sources[id])=="table" and chooser.preference(id)=="common"
        local currentArm,currentMount=model.motion_target(id,switched)
        if currentMount~=mount or not live(currentArm) or not live(arm) or not mod.same(currentArm,arm)
            or not live(layer) then return false end
        -- The last lookup may have selected another layer or provider.
        local checkKey,checkLayer,checkMotion=read(id)
        if checkKey~=key or checkMotion~=from or not live(layer) or not live(checkLayer)
            or not mod.same(layer,checkLayer) or not mod.input_weapon_is_current(mod.cache.hunter)
            or not live(arm) or not live(layer) or not model.motion_current(id,mount) then return false end
        state.check="change"
        if layer:call("changeMotion(System.UInt32, System.UInt32, System.Single)",0,to,0.0)==false then return false end
        state.check="requested";state.requested=to
        state.plays=state.plays+1
        return true
    end
    local function stop()
        running=nil;enabled=nil;state.phase="idle"
        return true
    end
    local function ready(id)
        if failed or not current or current.weapon_id~=id or not current.active
            or current.generation~=mod.stats.player.generation then return false end
        return read(id)~=nil
    end
    chooser.provide_common({
        ready=ready,
        set_enabled=function(id,on,resources)
            if not on then return stop() end
            if not resources or resources.bank:lower()~=path or not ready(id) then return false end
            enabled=id
            return true
        end
    })
    local function own(p)
        if p.bracer_animation~=nil then return p.bracer_animation end
        if p.engine and p.engine.bracer_animation~=nil then return p.engine.bracer_animation end
        -- Only these two audited adapters predate the capability flag.
        return p.id~="wp09" and p.id~="wp10"
    end
    local function register(p)
        if not p or p.external_hud then return end
        local id=p.id
        local provider=own(p)
        -- Unknown declarations are native and unswitchable by default.
        if type(provider)~="boolean" and (type(provider)~="table"
            or type(provider.ready)~="function" or type(provider.set_enabled)~="function") then
            provider=true
        end
        if sources[id]==nil then
            chooser.register(id,provider)
        elseif provider~=sources[id] and not chooser.rebind(id,provider) then
            return
        end
        sources[id]=provider
        return id
    end
    local function finished(layer,frame)
        if not live(layer) then return false end
        if optional(layer,"get_StateEndOfMotion")==true then return true end
        if not live(layer) then return false end
        local at=layer:call("get_Frame")
        return mod.valid(at) and at>=frame
    end
    local function play(id,s,now)
        local key,layer,clip,_,_,owned=read(id)
        if not key or (running and running.key~=key) then return false end
        if not running or running.serial~=s.serial then
            if not request(id,key,clip,0) then return false end
            running={key=key,serial=s.serial,owned=owned,from=clip,until_time=now+.15}
            started=s.serial;state.serial=s.serial;state.weapon=id
            state.phase="deploy";state.initial=clip;state.finish=nil
        elseif state.phase=="deploy" then
            if owned and clip~=0 and clip==running.from and now<=running.until_time then return true end
            if clip~=0 then return false end
            if finished(layer,25) then
                if not request(id,key,0,1) then return false end
                state.phase="loop";running.until_time=now+.15
            end
        elseif clip~=1 then
            return owned and clip==0 and now<=running.until_time or false
        elseif not running.loop_seen then
            running.loop_seen=true;state.loops=(state.loops or 0)+1
        end
        return true
    end
    -- The private mesh would otherwise be destroyed in the same call as
    -- changeMotion(2). Retain only a verified, still-owned mesh, never the
    -- paid state, FX or sound. The 1.20 close clip runs for 15 frames at 60 Hz.
    local function closing(id,now)
        local key,layer,clip,_,_,owned=read(id)
        if not owned or key~=running.key or owned~=running.owned then
            state.finish="lost"
        elseif clip==2 and finished(layer,15) then
            state.finish="complete";state.closed=(state.closed or 0)+1
        elseif now<running.close_start or now-running.close_start>=.45 then
            state.finish="timeout"
        elseif clip==2 or (clip==running.last and now-running.close_start<=.1) then
            return true
        else state.finish="interrupted" end
        return false
    end
    local function update(now,s)
        local p=mod.active_plugin
        local id=register(p)
        local safe=id and s and s.weapon_id==id and s.visible and not s.in_tent and not s.paused
            and mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model and not model.has_provider(p)
            and s.generation==mod.stats.player.generation
        -- Retract only on a normal finish while the same attachment is still
        -- leased. A swap, pause, ownership change or unload never writes a clip.
        if enabled and running and safe and id==enabled and s.serial==running.serial
            and not s.active and (s.phase=="inactive" or s.phase=="ending") then
            if running.close_start then
                if closing(id,now) then return end
            else
                local last=state.phase=="loop" and 1 or 0
                if request(id,running.key,last,2) then
                    state.retracts=(state.retracts or 0)+1
                    if running.owned then
                        running.close_start=now;running.last=last;state.phase="retract"
                        return
                    end
                else state.rejected=state.rejected+1 end
            end
        elseif running and running.close_start then
            state.finish=safe and s.active and "restart" or "interrupted"
            chooser.release()
        end
        model.sync(now,s)
        -- A pause or handoff can end the lease without ending the paid
        -- interval. Never replay its opening on a replacement attachment.
        if not safe or not s.active or failed or (not running and started==s.serial) then
            if enabled then chooser.release() end
            return
        end
        current=s
        chooser.select(id)
        current=nil
        if enabled and (id~=enabled or not play(id,s,now)) then
            failed=true;state.rejected=state.rejected+1;chooser.release()
        end
    end
    function mod.sync_bracer(now,s)
        mod.bracer_cues.sync(now,s)
        if mod.stats.player.blocked then return end
        local ok=pcall(update,now,s)
        current=nil
        if not ok then
            failed=true;state.error="animation_callback";chooser.release()
            model.sync(now,s)
        end
        if selected.effective=="unknown" then
            -- The provider already reported refusal. Never retry it inside
            -- shutdown, or transfer a live resource into a new session.
            local player,resources=mod.stats.player,mod.stats.resources
            player.blocked=player.blocked or "arm."..selected.state
            player.recovery="reload"
            resources.failures=resources.failures+1
            resources.last_failure={stage=player.blocked,weapon=player.active_wp,
                generation=player.generation,reason=selected.state}
            mod.teardown_active("animation_failed",false)
        end
    end
    function mod.release_bracer()
        current=nil;started=nil;failed=nil
        local ok=selected.effective=="unknown" and mod.stats.player.blocked~=nil
        if selected.effective~="unknown" then ok=chooser.release() end
        model.release()
        return ok
    end
    function mod.player_menu(p)
        -- No provider callbacks or acquisition from inside an ImGui draw.
        local id=p and p.id
        if id and sources[id]==nil then return end
        if not id then return end
        local zh=mod.cfg.language=="zh"
        local label=zh and "让出护腕模型、动画和前臂特效" or "Leave bracer model, animation and effects to other mods"
        local changed,on=imgui.checkbox(label.."###WB14_Yield_"..id,model.yielded(id))
        if changed then
            local key="yield_"..id
            local old=mod.cfg[key]
            mod.cfg[key]=on
            state.save_error=not mod.save_config()
            if state.save_error then mod.cfg[key]=old end
        end
        if state.save_error then imgui.text(zh and "让出设置未保存" or "Preference not saved") end
        if model.yielded(id) then return end
        chooser.draw(id)
        local st=mod.stats.bracer_model
        if st.state=="already_enabled" and not enabled then
            imgui.text(zh and "已有护腕保持原样" or "Existing gauntlet preserved")
        end
    end
end
