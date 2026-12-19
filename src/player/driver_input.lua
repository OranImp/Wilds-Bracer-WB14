-- The retail input trace contains one physical Z and three simultaneous
-- merged attack buttons. Keep the Driver edge. Never edit a virtual key,
-- a command buffer, a binding or the Ascendance provider.
do
    local api={}
    local trace={revision=1,samples=0,shield=0,commands=0,branches=0}
    mod.driver_input=api
    mod.stats.driver_input=trace
    local key=mod.hotkey
    local z=mod.input.VK.Z
    local attack={}
    local tick=0
    local seen,owner,generation

    function api.clear()
        seen=nil;owner=nil;generation=nil
    end
    function api.begin_frame()
        tick=tick+1
        -- The merged release was one update late on some observed taps.
        -- A matching release sample must not extend its own lifetime.
        if seen and tick-seen>1 then api.clear() end
    end

    local function eligible()
        local p=mod.active_plugin
        local wp=mod.cache.wp_type
        if (wp~=9 and wp~=10) or not p or p~=mod.weapons[wp]
            or not mod.alive or not mod.cfg.enabled or mod.cfg.enable_driver_hotkey==false
            or mod.boost.paused or mod.boost.in_tent or key.capture or key.release_required
            or key.get("driver_key",p.id)~=z or key.conflict("driver_key",p.id) then return false end
        if wp==9 then
            local e=p.engine
            if not e or not e.alive or not e.cfg.enabled or e.cfg.driver_key~=z
                or e.hotkey.capture or e.hotkey.release_required or e.hotkey.driver_conflict()
                or not e.boost.ready or not e.boost.initialized or e.boost.paused
                or not e.input_compat or not e.input_compat.driver_map then return false end
        end
        return true
    end
    local function pending()
        return seen and owner==mod.cache.wp_type and generation==mod.stats.player.generation
    end
    local function independent()
        -- A mouse button, a rebound physical attack or a real controller
        -- press must still interrupt a draw, even while Z remains held.
        if key.down(1) or key.down(2) or key.down(0x10) or key.down(0x06) then return true end
        for vk,command in pairs(key.game_map or {}) do
            if vk~=z and command:match("^ATTACK_") and key.down(vk) then return true end
        end
        return false
    end
    local function button(stream,index)
        if not mod.live(stream) then return end
        local k=stream:call("getKey",index)
        if not mod.live(k) then return end
        local on=k:call("get_On")
        if mod.live(k) then return on end
    end
    local function child(obj,method)
        if mod.live(obj) then return obj:call(method) end
    end
    local function streams()
        local ctrl=child(mod.cache.player,"get_Controller")
        local holder=child(ctrl,"get_ControllerEntityHolder")
        local entity=child(holder,"get_Master")
        local cmd=child(entity,"get_CommandController")
        return child(cmd,"get_MergedVirtualInput"),child(cmd,"get_VirtualInput")
    end
    local function bound(stream,current)
        return mod.live(current) and (not stream or (mod.live(stream) and mod.same(stream,current)))
    end
    local function read(merged,pad)
        local wp=mod.cache.wp_type
        if (wp~=9 and wp~=10) or not trace.layout then return false end
        local held=key.down(z)
        if not held and not pending() then return false end
        if not eligible() or mod.input.is_ui_open() then return false,"inactive" end
        if independent() then return false,"manual" end
        local gen=mod.stats.player.generation
        local h=mod.cache.hunter
        if not mod.input_weapon_is_current(h) then return false,"owner" end
        local current,raw=streams()
        if not bound(merged,current) or not bound(pad,raw) then return false,"stream" end
        merged,pad=current,raw
        if not mod.live(merged) or merged:get_field("_SealAll")~=false
            or not mod.live(pad) or pad:get_field("_SealAll")~=false or mod.same(merged,pad) then return false,"sealed" end
        for _,i in ipairs(attack) do
            if button(merged,i)~=true then return false,"merged" end
            if button(pad,i)~=false then return false,"pad" end
        end
        current,raw=streams()
        if not bound(merged,current) or not bound(pad,raw) or gen~=mod.stats.player.generation
            or wp~=mod.cache.wp_type or not eligible() or not mod.input_weapon_is_current(h)
            or mod.input.is_ui_open() or independent() then return false,"changed" end
        if held then seen=tick;owner=wp;generation=gen end
        return true
    end
    function api.matches(merged,pad)
        local ok,match,reason=pcall(read,merged,pad)
        if not ok then trace.read_errors=(trace.read_errors or 0)+1 end
        if reason then trace.last_skip=reason end
        if not ok or not match then api.clear() end
        return ok and match==true
    end
    -- Sample before motion_player.step. An edge on the completion frame
    -- belongs to the old move. The normal sampler still tracks key release.
    function api.queue()
        local p=mod.active_plugin
        if p and p.driver_busy and p.driver_busy() then
            mod.input.consume("driver")
            return
        end
        mod.input.queue("driver")
    end
    function api.sample(primary,secondary,merged,pad)
        if primary and secondary and api.matches(merged,pad) then
            trace.samples=trace.samples+1
            return false,false
        end
        api.clear()
        return primary,secondary
    end
    function api.shield(merged,pad)
        if mod.cache.wp_type~=9 or not api.matches(merged,pad) then return false end
        trace.shield=trace.shield+1
        return true
    end

    -- Only the three observed PAD slots, checked against the runtime enum.
    -- No probing the extension's private high-numbered MKB slots.
    local names={"ATTACK_00","ATTACK_01","ATTACK_SP_B"}
    local slots={0,1,3}
    trace.layout=true
    for i,name in ipairs(names) do
        local id=mod.try_bind_enum("app.PlayerKey.PAD",name)
        if id~=slots[i] then trace.layout=false;break end
        attack[i]=id
    end
    local commands={}
    trace.command_count=0
    for _,name in ipairs({"ATTACK_00","ATTACK_01","ATTACK_00_01"}) do
        local id=mod.try_bind_enum("app.PlayerCommand.TYPE",name)
        if mod.valid(id) and id>=0 and id%1==0 and not commands[id] then
            commands[id]=true;trace.command_count=trace.command_count+1
        end
    end

    -- A single Z must not become a normal attack if the weapon refuses the
    -- Driver. Use the existing scoped BTable router. Never synthesize success.
    function api.interested(cmd)
        local wp=mod.cache.wp_type
        return commands[cmd] and (wp==9 or wp==10) and (pending() or key.down(z)) or false
    end
    mod.command_result.add_handler("driver_input",function()
        if api.matches() then return mod.stats.player.generation end
    end,function(ticket,cmd,opt,current)
        if current and ticket==mod.stats.player.generation and api.matches() then
            trace.commands=trace.commands+1
            trace.last_command=cmd
            return false
        end
    end,api.interested)
end
