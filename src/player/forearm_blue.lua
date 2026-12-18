        -- The 1.15 forearm 001 loop and 020 burst use ColorB (RGBA
        -- 00 00 FF FF). A bare EFX has no EPV color parameters. Apply
        -- this only to our two new private elements, before dispatch.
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
