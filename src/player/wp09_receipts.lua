-- Inserted inside the reviewed wp09 input module. G is already separated
-- from the draw key, and driver_serial exists only for the explicit Z route.
do
    local api=assert(mod.wb14.weapon_sdk)
    local d=mod.driver115
    local last_generation,last_chord
    function d.offer(ticket,route,command)
        local driver=route~="neutral"
        if driver and not ticket.driver_restart then return true end
        local generation=mod.wb14.stats.player.generation
        if ticket.wb14_generation~=generation or ticket.boost_serial~=boost.state.serial
            or (ticket.driver_generation and ticket.driver_generation~=generation) then return false end
        if driver then
            local chord=command and command.chord
            if not mod.wb14.valid(chord) or (generation==last_generation and chord==last_chord) then return false end
            last_generation,last_chord=generation,chord
        end
        ticket.wb14_receipt=api.request("wp09",{boost_pressed=not driver,driver_pressed=driver},
            route,ticket.expires)
        local s=boost.current_state
        if driver and ticket.wb14_receipt and s then
            ticket.wb14_from_cat=s.category
            ticket.wb14_from_idx=s.index
        end
        return ticket.wb14_receipt~=nil
    end
    function d.cancel_receipt(ticket)
        if ticket and ticket.wb14_receipt then api.cancel(ticket.wb14_receipt) end
    end
    function d.owns_receipt(receipt,route)
        local owner
        if route=="neutral" then owner=boost.neutral
        elseif route=="sword" then owner=quick.pending
        elseif route=="axe" then owner=axe.pending end
        return owner and owner.wb14_receipt==receipt
    end
end
