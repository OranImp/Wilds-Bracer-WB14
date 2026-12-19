-- REFramework logs a parser error for an absent file even inside pcall.
-- fs.read uses the same data directory and returns "" for a missing file.
function mod.read_optional_json(path)
    if fs and type(fs.read)=="function" then
        local ok,text=pcall(fs.read,path)
        if ok and type(text)=="string" then
            if not text:find("%S") then return nil end
            if json and type(json.load_string)=="function" then
                local parsed,data=pcall(json.load_string,text)
                if parsed and type(data)=="table" then return data end
            end
        end
    end
    -- Keep the framework's diagnostic for malformed nonempty data and
    -- support builds with only the original file API.
    return json.load_file(path)
end
