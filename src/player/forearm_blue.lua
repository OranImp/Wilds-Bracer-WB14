        -- Only the particle-only WB14 resources reach this path. The
        -- original mixed effects contain camera filters and smoke.
        st.preset="sparks"
        if asset~="000" then
            -- A bare forearm joint is inside the skin. Move the origin
            -- slightly outside the sleeve. Never scale the whole provider.
            el:set_field("Offset",vector(0.08,0,0))
            el:set_field("Scale",vector(1.35,1.35,1.35))
        end
        local colorType=assert(sdk.find_type_definition("via.Color"))
        local blue=ValueType.new(colorType)
        blue:set_field("rgba",0xFFFF0000)
        assert(valid(el,elementType),"lost color target")
        el:set_field("Color",blue)
        el:set_field("ColorEnable",true)
        -- Some bindings expose Color as a value type only. Keep any
        -- readback failure diagnostic-only and independent for each asset.
        local ok,matched=pcall(function()
            if el:get_field("ColorEnable")~=true then return false end
            local read=assert(el:get_field("Color"))
            local rgba=sdk.get_native_field and sdk.get_native_field(read,colorType,"rgba")
                or read:get_field("rgba")
            return rgba%4294967296==0xFFFF0000
        end)
        st["tint_"..asset]=ok and (matched and "blue" or "mismatch") or "unreadable"
