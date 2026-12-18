-- Hide both 1.15 declarations from real player boot. A partial install
-- must never be treated as an unowned forearm.
local definition=sdk.find_type_definition
local provider=provider_mode
local scarManager="app.mcEnemyScarManager"
local changeName="changeState(System.Int32, app.cEmModuleScar.cScarParts.STATE, app.EnemyScar.CreateInfo, System.Boolean, System.Boolean)"
local access="app.TargetAccessKeyUtil"
local hunterLookup=makeMethod(access,"getHunterCharacter(app.TARGET_ACCESS_KEY)",1)
function hunterLookup:call(receiver,k)
    assert(receiver==nil)
    return k.owner
end
if scar_api then
    mockMethods[scarManager]={makeMethod(scarManager,changeName,5)}
    mockMethods[access]={hunterLookup}
    enumVals["app.cEmModuleScar.cScarParts.STATE.RAW"]=2
    enumVals["app.cEmModuleScar.cScarParts.STATE.OLD"]=3
end
function sdk.find_type_definition(name)
    if name=="app.AscendanceLongSword.cHunterBoostAbility" then
        if provider=="broken" then error("no reflection") end
        if provider~="present" then return nil end
    end
    if name=="app.cHunterStatus" and provider=="partial" then
        return {get_field=function() return {} end}
    end
    if name=="app.EnemyScar.CreateInfo" and scar_api then
        return {get_field=function(_,k) if k=="_Attacker" then return {} end end}
    end
    return definition(name)
end
local scarHooks,oldHook=0,sdk.hook
function sdk.hook(m,...)
    if m.tname==scarManager then
        assert(m.mname==changeName)
        scarHooks=scarHooks+1
        if scar_api=="refused" then return false end
    end
    assert(m.tname~="app.cEmModuleScar.cScarParts","duplicate CB wound receiver")
    return oldHook(m,...)
end
