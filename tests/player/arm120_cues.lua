;(function()
    arm.kind="via.GameObject"
    -- EFFECT_FIXTURE
    function verify_sparks()
        local effect=shield_case and mod.bracer_fx or mod.glaive_fx
        local st=mod.stats.arm_effects[mod.active_plugin.id]
        local engine=shield_case and cb or mod
        local function frame()
            effect.maintain(engine)
            assert(effect.pending(),st.error or st.state)
            effect.post(engine,assert(effect.capture(hunterObj)))
        end
        frame();assert(plays==0,st.state)
        tick(1,.016);frame()
        assert(plays==2 and st.plays==1 and st.bursts==1,st.error or st.state)
        assert(st.mount=="gauntlet" and st.loop_asset=="000" and st.burst_asset=="020")
        assert(st.tint_000=="blue" and st.tint_020=="blue")
        if cleanup_case then
            local c=cleanup_case=="loop_empty" and first_container or current
            assert(c and first_container~=current)
            local call,read=c.call,0
            local expected=cleanup_case
            if cleanup_case=="finished" then c.get_isFinished=true
            elseif cleanup_case=="loop_empty" or cleanup_case=="empty" then
                c.getEPVDataElement.item=nil;expected="empty"
            elseif cleanup_case=="element_changed" then
                foreign=c;c.getEPVDataElement.item=obj("foreign")
            elseif cleanup_case=="list_lost" then c.getEPVDataElement.dead=true
            elseif cleanup_case=="container_lost" then c.dead=true
            elseif cleanup_case=="retire_during_flag" then expected="container_lost"
            elseif cleanup_case=="change_during_flag" then expected="element_changed" end
            function c:call(name,...)
                if name=="get_isFinished" then
                    read=read+1
                    check(self~=foreign and not self.dead and not self.getEPVDataElement.dead
                        and self.getEPVDataElement.item~=nil)
                    if cleanup_case=="error" then error("flag unavailable") end
                    if cleanup_case=="retire_during_flag" then self.dead=true;return false end
                    if cleanup_case=="change_during_flag" then
                        foreign=self;self.getEPVDataElement.item=obj("foreign");return true
                    end
                elseif name=="killAll()" then
                    check(cleanup_case=="refused")
                    return false
                end
                return call(self,name,...)
            end
            effect.stop();effect.stop()
            assert(not effect.pending() and kills==1 and plays==2 and unsafe==0)
            local loop=cleanup_case=="loop_empty"
            assert(st.cleanup_flash==(loop and "stopped" or expected),tostring(st.cleanup_flash))
            assert(st.cleanup_loop==(loop and expected or "stopped"),tostring(st.cleanup_loop))
            local ended=cleanup_case=="finished"
            assert(st.stops==1 and (st.ended or 0)==(ended and 1 or 0) and st.rejects==(ended and 0 or 1))
            local probe=ended or cleanup_case=="error" or cleanup_case=="refused"
                or cleanup_case=="retire_during_flag" or cleanup_case=="change_during_flag"
            assert(read==(probe and 1 or 0))
            return
        end
        if parked then
            ability._BoostCondition=1
            tick(1,.2)
            if effect.pending() then frame() end
            assert(not effect.pending() and kills==2 and plays==2)
        else effect.stop();assert(kills==2) end
        assert(st.cleanup_flash=="stopped" and st.cleanup_loop=="stopped" and unsafe==0)
    end
end)()
