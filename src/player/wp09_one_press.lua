        -- A single Z owns both requests. A native input-only poll may
        -- witness the draw but must never dispatch a new action itself.
        local elapsed=now-r.start
        if not r.entered and elapsed>.35 then d.cancel_draw("unconfirmed_draw");return end
        local name=type(s.action)=="string" and s.action:match("([^.]+)$")
        local carrier=s.category==1 and s.bank==20 and (
            (s.index==0 and name=="cWpOn" and s.motion==1) or
            (s.index==1 and name=="cWpMoveOn" and s.motion==461))
        if carrier and pose_matches(h,s) then
            r.entered=true;st.carrier=name
        end
        if sample then return end
        if not r.entered then
            if s.category~=0 or not boost.neutral_state(s) then
                d.cancel_draw("unconfirmed_draw")
            elseif r.run_stop and not r.retried and elapsed>=.075 and s.index==8 and name=="cRun"
                and h:call("get_IsWeaponOn")==false and pose_matches(h,s) then
                -- Capture 33172 at 790071 ms: cRun superseded an accepted
                -- cRunStop draw, without any carrier. Retry only that draw,
                -- retaining the same edge, serial, generation and deadline.
                r.retried=true;st.redraws=(st.redraws or 0)+1
                send_draw(h,r)
            end
            return
        end
        if carrier then
            -- Waiting for idle loses the input when sprint automatically
            -- sheathes at 0.5 s. Use the first confirmed drawn frame.
            if h:call("get_IsWeaponOn")~=true then return end
        else
            if not boost.neutral_state(s) or (s.category~=1 and not boost.is_idle(s)) then
                d.cancel_draw("action_changed");return
            end
            if r.waiting and now-r.waiting>.1 then d.cancel_draw("draw_not_ready");return end
            if h:call("get_IsWeaponOn")~=true then
                r.waiting=r.waiting or now
                return
            end
        end
        st.attack_from=name
