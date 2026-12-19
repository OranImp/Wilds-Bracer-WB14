    -- Self-contained L0 arm. A native provider, when present, has first refusal.
    -- No writes to the hunter, slinger, provider ability or prefab fields.
    local armPath="w14/model/equip/_prefab/arm120/Gauntlet.pfb"
    local armCreate="instantiate(via.vec3, via.Quaternion, via.vec3, via.Folder)"
    local private,loading,failed
    local function owns(o)
        return o and go(o.object) and identify(o.object)==o.identity and o.object:call("get_Name")=="Gauntlet"
    end
    local function drop_private()
        local old,hold=private,private_hold
        if hold and hold.retiring then return end
        if hold then hold.retiring=true end
        private=nil;loading=nil;st.private=false;st.joints=nil;st.native_idle=nil
        if not old then private_hold=nil;return end
        local ok,done=pcall(function()
            if not owns(old) then return false end
            if old.object:call("destroy(via.GameObject)",old.object)==false then return false end
            return true
        end)
        if ok and done then st.destroys=(st.destroys or 0)+1
        else failed=true;st.cleanup_failed=true end
        if private_hold==hold then private_hold=nil end
        mod.status_dirty=true
    end
    -- After returning from Long Sword 1.20 an inactive Gauntlet can keep
    -- all three draw flags set without appearing in game. Authenticate it
    -- against the active hunter, then leave it entirely to its provider.
    local function version120()
        local td=sdk.find_type_definition("app.AscendanceLongSword.cHunterBoostAbility")
        return td and td:get_field("_TrainingBoostMode") and td:get_field("_TrainingBoostModeOld")
    end
    local function idle_pair(h,body,a,mount,arm)
        if not go(mount) or not go(arm) or same(arm,body) or same(arm,mount) or same(body,mount)
            or not version120() or not live(h) or checked_object(arm):call("get_Name")~="Gauntlet" then return end
        local slinger=component(checked_object(mount),"app.HunterSlinger")
        local current=optional(checked_object(h),"get_Slinger")
        if go(current) then current=component(checked_object(current),"app.HunterSlinger") end
        if not live(slinger,"app.HunterSlinger") or not same(slinger,current)
            or checked_object(slinger):call("get_Started")~=true
            or not same(checked_object(slinger):call("get_Hunter"),h)
            or not same(checked_object(slinger):call("get_GameObject"),mount) then return end
        local tr=checked_object(arm):call("get_Transform")
        local mesh=component(checked_object(arm),"via.render.Mesh")
        if not live(tr,"via.Transform") or not live(mesh,"via.render.Mesh")
            or not same(checked_object(tr):call("get_Parent"),checked_object(mount):call("get_Transform"))
            or not same(checked_object(mesh):call("get_GameObject"),arm)
            or optional(checked_object(arm),"get_DrawSelf")~=true
            or optional(checked_object(mesh),"get_Enabled")~=true
            or optional(checked_object(mesh),"get_DrawDefault")~=true then return end
        return identify(a,mount,arm,mesh,tr)
    end
    -- In a clean installation the hunter status itself identifies the owner.
    -- Never read an extension field on that path, even during rollback.
    local function ownership(status)
        local mode=mod.bracer_source()
        if not live(status) then return nil,nil,nil,"no_status" end
        if mode=="standalone" then return status end
        if mode~="provider" then return nil,nil,nil,"no_provider" end
        local a=checked_object(status):get_field("_AscendanceBoostAbility")
        if not live(a,"app.AscendanceLongSword.cHunterBoostAbility") then return nil,nil,nil,"no_ability" end
        if checked_object(a):get_field("_BoostCondition")~=0 or checked_object(a):get_field("_IsDisabled")~=false
            or checked_object(a):get_field("_BoostGauntletEffectContainer") then return nil,nil,nil,"native_owner" end
        return a,checked_object(a):get_field("_GauntletSlinger"),checked_object(a):get_field("_GauntletObject")
    end
    local function current_mount(h,body,a,wp,idle)
        if not mod.alive or not mod.cfg.enabled or not mod.cfg.gauntlet_model or mod.stats.player.leaving
            or mod.active_plugin~=mod.weapons[wp] or owner(mod.active_plugin)
            or not same(mod.cache.hunter,h) or not same(mod.cache.go,body)
            or not mod.player_attached(h) or not live(h) or h:call("get_WeaponType")~=wp
            or checked_object(h):call("get_IsInAllTent")~=false or checked_object(h):call("get_IsMaster")~=true
            or checked_object(h):call("get_IsUserControl")~=true then return end
        local status=checked_object(h):call("get_HunterStatus")
        local fresh,mounted,existing=ownership(status)
        if not same(fresh,a) then return end
        if idle then
            if idle_pair(h,body,a,mounted,existing)~=idle then return end
        elseif mounted or existing then return end
        st.mount_check="slinger"
        local slinger=optional(h,"get_Slinger")
        if go(slinger) then slinger=component(slinger,"app.HunterSlinger") end
        if not live(slinger,"app.HunterSlinger") then return end
        st.mount_check="hunter"
        if slinger:call("get_Started")~=true or not same(checked_object(slinger):call("get_Hunter"),h) then return end
        st.mount_check="component"
        local mount=checked_object(slinger):call("get_GameObject")
        if idle and not same(mounted,mount) then return end
        if not go(mount) or same(mount,body) or not same(component(mount,"app.HunterSlinger"),slinger) then return end
        st.mount_check="parent"
        local tr=checked_object(mount):call("get_Transform")
        if not live(tr,"via.Transform") then return end
        st.mount_check="verified"
        local key=identify(h,body,status,a,slinger,mount,tr,mod.cache.handling)
        if key then return mount,tr,key.."/"..wp.."/"..mod.stats.player.generation.."/"..(idle or "-") end
    end
    local function attach120(h,body,a,wp,idle)
        if failed then return nil,nil,"arm_blocked" end
        if private_hold and (private_hold.retiring or private_hold.revoked or private_hold.wp~=wp) then
            return nil,nil,"mount_changed"
        end
        local mount,parent,key=current_mount(h,body,a,wp,idle)
        if not key then return nil,nil,"no_slinger" end
        if private then
            if key~=private.key or not owns(private) then return nil,nil,"mount_changed" end
            return mount,private.object
        end
        -- Never allocate in the motion/FX resolver or while a lease is live.
        if lease or restoring then return nil,nil,"mount_changed" end
        if not loading or loading.key~=key then
            if mod.bracer_source()=="provider" and not version120() then return nil,nil,"provider_version" end
            -- Do not borrow the provider's prefab even when ready. Both entry
            -- paths exercise the same model, bank and four joint constraints.
            local cat=sdk.create_userdata("app.user_data.WeaponEquipUseAssets","w14/catalog/model.user")
            if not live(cat) then return nil,nil,"arm_catalog" end
            st.descriptor="w14";st.arm_path=armPath
            loading={key=key,catalog=cat:add_ref(),start=os.clock()}
            private_hold={wp=wp}
            return nil,nil,"arm_pending"
        end
        local load,hold=loading,private_hold
        local function yielded()
            return not hold or private_hold~=hold or hold.revoked or hold.retiring or loading~=load
                or mod.active_plugin~=mod.weapons[wp] or owner(mod.active_plugin)~=nil
        end
        assert(os.clock()-load.start<3,"arm load timeout")
        if not load.prefab then
            local data=live(load.catalog) and load.catalog:call("get_Data")
            local prefab=live(data) and data:call("get_EpvRef")
            if not live(prefab,"via.Prefab") then return nil,nil,"arm_pending" end
            assert(prefab:call("get_Path")==armPath,"wrong arm path")
            load.prefab=prefab:add_ref()
            checked_object(prefab)
            if yielded() then return nil,nil,"mount_changed" end
            assert(prefab:call("set_Standby(System.Boolean)",true)~=false,"arm standby rejected")
        end
        local prefab=load.prefab
        if not live(prefab,"via.Prefab") or prefab:call("get_Ready")~=true then return nil,nil,"arm_pending" end
        local folder=checked_object(mount):call("get_Folder")
        if not live(folder,"via.Folder") then return nil,nil,"arm_scene" end
        local pos=ValueType.new(assert(sdk.find_type_definition("via.vec3")))
        local rot=ValueType.new(assert(sdk.find_type_definition("via.Quaternion")))
        local scale=ValueType.new(assert(sdk.find_type_definition("via.vec3")))
        for _,k in ipairs({"x","y","z"}) do
            pos:set_field(k,0);rot:set_field(k,0);scale:set_field(k,1)
        end
        rot:set_field("w",1)
        local function attached()
            local _,_,fresh=current_mount(h,body,a,wp,idle)
            return key==fresh and loading==load and live(parent) and live(folder)
                and live(load.prefab,"via.Prefab")
        end
        if not attached() or not live(prefab) or prefab:call("get_Path")~=armPath
            or not live(prefab,"via.Prefab") or yielded() then return nil,nil,"mount_changed" end
        -- The only creation site. No fabricated via.Prefab or one-argument
        -- model overload. A rejection or exception permanently stops attempts.
        st.attempts=(st.attempts or 0)+1
        local arm=prefab:call(armCreate,pos,rot,scale,folder)
        assert(go(arm) and not same(arm,mount) and not same(arm,body)
            and arm:call("get_Name")=="Gauntlet" and identify(arm),"arm creation rejected")
        if mod.bracer_source()=="provider" then
            assert(not same(checked_object(a):get_field("_GauntletObject"),arm),"native arm returned")
        end
        private={key=key,object=arm:add_ref(),identity=identify(arm),idle=idle}
        local tr=checked_object(arm):call("get_Transform")
        local ready=live(tr,"via.Transform") and not tr:call("get_Parent") and attached()
            and owns(private) and live(tr,"via.Transform")
        if yielded() then return nil,nil,"mount_changed" end
        assert(ready,"arm ownership")
        assert(tr:call("setParent(via.Transform, System.Boolean)",parent,false)~=false,"arm parent rejected")
        local function connected()
            return attached() and owns(private) and live(tr,"via.Transform")
                and same(tr:call("get_Parent"),parent) and live(tr,"via.Transform")
        end
        ready=connected()
        if yielded() then return nil,nil,"mount_changed" end
        assert(ready,"arm parent lost")
        assert(tr:call("set_SameJointsConstraint(System.Boolean)",true)~=false,"arm joints rejected")
        ready=connected()
        if yielded() then return nil,nil,"mount_changed" end
        assert(ready,"arm changed")
        loading=nil;st.private=true;st.native_idle=idle~=nil;st.mount_check="attached";st.spawns=(st.spawns or 0)+1
        return mount,arm
    end
    local function private_pair(h,body,a,wp,idle)
        local ok,mount,arm,why=pcall(attach120,h,body,a,wp,idle)
        if not ok then
            failed=true;st.arm_error=tostring(mount)
            drop_private()
            return nil,nil,"arm_failed"
        end
        return mount,arm,why
    end
