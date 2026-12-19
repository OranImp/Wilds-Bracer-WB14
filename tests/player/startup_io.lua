local optional="mhwilds_charge_blade_offset.json"
local fileReads,stringReads,statusAttempts,first={},0,0,nil
local loadFile,dumpFile=json.load_file,json.dump_file
fs={read=function(path)
    if path~=optional then error("fallback to original reader") end
    first=first or now
    if player_case=="io_absent" then return "" end
    if player_case=="io_empty" then return " \n\t " end
    if player_case=="io_fallback" then error("API unavailable") end
    if player_case=="io_bad" then return "{" end
    return '{"phial_spacing":23}'
end}
json.load_string=function(text)
    stringReads=stringReads+1
    if text=='{"phial_spacing":23}' then return {phial_spacing=23} end
end
json.load_file=function(path)
    fileReads[path]=(fileReads[path] or 0)+1
    if path==optional and player_case=="io_fallback" then return {phial_spacing=27} end
    return loadFile(path)
end
local writes={}
json.dump_file=function(path,data)
    if path~="wb14_all_status.json" then return dumpFile(path,data) end
    statusAttempts=statusAttempts+1
    writes[statusAttempts]={time=now,failures=data.status_failures,recovered=data.status_recoveries}
    if statusAttempts==1 then return false end
    if statusAttempts==2 or statusAttempts==3 then error("rename denied") end
    if statusAttempts==4 then return false end
    return dumpFile(path,data)
end
-- AFTER_BOOT
assert(first and mod.stats.errors==0,mod.stats.error)
if player_case=="io_existing" then
    assert(cb.cfg.phial_spacing==23 and not fileReads[optional] and stringReads==1)
elseif player_case=="io_fallback" then
    assert(cb.cfg.phial_spacing==27 and fileReads[optional]==1 and stringReads==0)
elseif player_case=="io_bad" then
    assert(fileReads[optional]==1 and stringReads==1 and not savedFiles[optional])
else
    assert(not fileReads[optional] and stringReads==0 and not savedFiles[optional])
end
for i=1,12 do
    if statusAttempts>0 then break end
    tick(1,.1)
end
assert(statusAttempts==1 and writes[1].time-first>=.99 and mod.status_dirty,statusAttempts)
for i,delay in ipairs({2,4,8,8}) do
    now=writes[i].time+delay-.01
    for n=1,60 do mod.save_status() end
    assert(statusAttempts==i and mod.status_dirty and not mod.stats.status_recoveries)
    now=now+.02;mod.save_status()
    assert(statusAttempts==i+1)
end
assert(not mod.status_dirty and writes[5].recovered==1 and writes[5].failures==4)
assert(savedFiles[mod.STATUS_FILE].status_recoveries==1)
mod.save_status();assert(statusAttempts==5)
mod.save_status(true);assert(statusAttempts==6 and writes[6].recovered==1)
now=now+.51;mod.save_status();assert(statusAttempts==7)
