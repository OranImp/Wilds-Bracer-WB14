local saved,writes,ok=false,0,true
local p=mod.active_plugin
imgui.checkbox=function(label,value)
    if label:find("###WB14_Yield_wp10",1,true) then return true,not value end
    return false,value
end
json.dump_file=function(name,data)
    if name==mod.CONFIG_FILE then
        writes=writes+1
        if ok then saved=data.yield_wp10 end
    end
    return ok
end
assert(b.activate("test"));tick(5,.05)
assert(sets==2 and mesh.Enabled)
mod.player_menu(p)
assert(sets==2 and saved and writes==1)
tick(3,.05)
assert(sets==4 and not mesh.Enabled and ms.state=="manual" and ms.last_release=="restored")
assert(not model.yielded("wp09") and not model.yielded("wp03") and b.is_active() and nh.is_drawing())
ok=false
mod.player_menu(p)
assert(model.yielded("wp10") and saved and writes==2)
ok=true
assert(model.claim("wp10","one",true) and model.claim("wp10","two",true,"active"))
mod.player_menu(p)
assert(not model.yielded("wp10") and not saved)
tick(3,.05)
assert(ms.state=="external" and model.released("wp10","one") and model.released("wp10","two"))
assert(model.claim("wp10","one",false));tick(2,.05);assert(sets==4)
assert(model.claim("wp10","two",false));tick(4,.05)
assert(sets==6 and mesh.Enabled)
mod.shutdown()
assert(not mesh.Enabled and stale==0)
