-- Kept inside the existing private HUD owner. Do not release or edit a
-- provider object. Both catalogs point to WB14-owned, pure-via prefabs.
local catalog_path
local function select_catalog()
    if st.instantiate_failed then
        st.state="instantiate_blocked"
        return false
    end
    local source=mod.bracer_source()
    if source=="unknown" or (st.source and source~=st.source) then
        nh.disabled=true
        discard("unconfirmed_source")
        return false
    end
    st.source=source
    if source=="provider" then
        catalog_path="wb_boost/catalog/hud.user"
        uri="l0_bracer115/wb_boost/hud/wb14_hud_gui025000.pfb"
    elseif source=="standalone" then
        catalog_path="w14/catalog/hud.user"
        uri="w14/hud_only/wb_boost/hud/wb14_hud_gui025000.pfb"
    else
        return false
    end
    return true
end
local function instantiate_hud(obj,pos)
    -- A caught engine exception must never lead to a second attempt via a
    -- weapon switch, a HUD toggle, or the other catalog in the same session.
    local ok,inst=pcall(function() return obj:call("instantiate(via.vec3)",pos) end)
    if not ok then
        st.instantiate_failed=true
        st.instantiate_error=tostring(inst)
        error(inst,0)
    end
    return inst
end
